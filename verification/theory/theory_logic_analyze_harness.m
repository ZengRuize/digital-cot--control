function [eventRows, phaseRows, areaRows, diagnostics] = ...
        theory_logic_analyze_harness(harness)
%THEORY_LOGIC_ANALYZE_HARNESS Derive exact event/slot/area observations.

names = string(harness.signal_names);
stateColumn = find(names == "state_mon", 1);
accColumn = find(names == "accumulator_mon", 1);
vtrColumn = find(names == "vtr_bus_mon", 1);
setColumn = find(names == "set_bus_mon", 1);
assert(~isempty(stateColumn) && ~isempty(accColumn) && ...
    ~isempty(vtrColumn) && ~isempty(setColumn), ...
    'TheoryLogic:MissingHarnessSignals', ...
    'The constant-u cache lacks state/accumulator/vtr/set signals.');

native = double(harness.native);
rtl = double(harness.rtl);
state = native(:, stateColumn);
accumulator = native(:, accColumn);
vtrBus = native(:, vtrColumn);
setBus = native(:, setColumn);
TsLogic = harness.constants.Ts_logic_s;
Tu = harness.constants.Tu_s;
AT = harness.constants.AT;
cases = harness.cases;
segments = harness.segments;
caseCount = height(cases);

eventData = nan(caseCount, 27);
phaseData = nan(4 * caseCount, 29);
areaCount = sum(cases.M_target);
areaData = nan(areaCount, 30);
phaseCursor = 0;
areaCursor = 0;

for caseIndex = 1:caseCount
    M = cases.M_target(caseIndex);
    u = cases.u(caseIndex);
    releaseSample = segments.reset_release_sample(caseIndex);
    stopSample = segments.sample_stop(caseIndex);
    segmentStart = segments.sample_start(caseIndex);

    candidateSamples = (releaseSample:stopSample)';
    candidateRows = candidateSamples + 1;
    valid = candidateRows > 1;
    candidateSamples = candidateSamples(valid);
    candidateRows = candidateRows(valid);
    isUpdate = state(candidateRows - 1) == 4 & ...
        state(candidateRows) == 0;
    updateSamples = candidateSamples(isUpdate);
    updateRows = updateSamples + 1;
    accumulatorAtUpdate = accumulator(updateRows);
    rtlAccumulatorAtUpdate = rtl(updateRows, accColumn);

    expectedUpdateCount = 4 * M;
    enoughUpdates = numel(updateSamples) >= expectedUpdateCount;
    if enoughUpdates
        observedUpdateSamples = updateSamples(1:expectedUpdateCount);
        updateSpacingError = max(abs(diff(observedUpdateSamples) - 5));
    else
        updateSpacingError = inf;
    end

    segmentRows = (segmentStart:stopSample)' + 1;
    segmentMismatch = nnz(native(segmentRows, :) ~= rtl(segmentRows, :));
    segmentUnknown = nnz(~isfinite(native(segmentRows, :))) + ...
        nnz(~isfinite(rtl(segmentRows, :)));

    firstSetSamples = nan(4, 1);
    secondSetSamples = nan(4, 1);
    firstCrossSamples = nan(4, 1);
    secondCrossSamples = nan(4, 1);
    firstCrossOrdinals = nan(4, 1);
    secondCrossOrdinals = nan(4, 1);
    firstVtrSamples = nan(4, 1);
    secondVtrSamples = nan(4, 1);
    predictedMp = nan(4, 1);
    predictedSlots = nan(4, 1);
    setRiseSeries = cell(4, 1);
    crossOrdinalSeries = cell(4, 1);

    previousMp = 0;
    for p = 1:4
        phase = 5 - p;
        threshold = p * AT / 4;
        busValue = 2^(phase - 1);
        predictedMp(p) = ceil(threshold / u);
        predictedSlots(p) = predictedMp(p) - previousMp;
        previousMp = predictedMp(p);

        crossings = nan(4, 1);
        for cycleIndex = 1:4
            firstOrdinal = (cycleIndex - 1) * M + 1;
            lastOrdinal = cycleIndex * M;
            if numel(accumulatorAtUpdate) >= lastOrdinal
                crossingInCycle = find(accumulatorAtUpdate( ...
                    firstOrdinal:lastOrdinal) >= threshold, 1, 'first');
                if ~isempty(crossingInCycle)
                    crossings(cycleIndex) = ...
                        firstOrdinal + crossingInCycle - 1;
                end
            end
        end
        crossOrdinalSeries{p} = crossings;
        firstCrossOrdinals(p) = crossings(1);
        secondCrossOrdinals(p) = crossings(2);
        if isfinite(crossings(1))
            firstCrossSamples(p) = updateSamples(crossings(1));
        end
        if isfinite(crossings(2))
            secondCrossSamples(p) = updateSamples(crossings(2));
        end

        [vtrRises, ~] = theory_logic_bus_edges( ...
            vtrBus, busValue, releaseSample, stopSample);
        [setRises, ~] = theory_logic_bus_edges( ...
            setBus, busValue, releaseSample, stopSample);
        if numel(vtrRises) >= 2
            firstVtrSamples(p) = vtrRises(1);
            secondVtrSamples(p) = vtrRises(2);
        end
        setRiseSeries{p} = setRises(1:min(4, numel(setRises)));
        if numel(setRises) >= 2
            firstSetSamples(p) = setRises(1);
            secondSetSamples(p) = setRises(2);
        end
    end

    [~, measuredOrder] = sort(firstSetSamples);
    orderRank = nan(4, 1);
    if all(isfinite(firstSetSamples))
        orderRank(measuredOrder) = (1:4)';
    end

    allPeriodTicks = [];
    allUpdatePeriods = [];
    setRiseCounts = zeros(4, 1);
    adjacentPeriodCounts = zeros(4, 1);
    for p = 1:4
        setRiseCounts(p) = numel(setRiseSeries{p});
        phasePeriods = diff(setRiseSeries{p});
        phaseUpdatePeriods = diff(crossOrdinalSeries{p});
        phasePeriods = phasePeriods(isfinite(phasePeriods));
        phaseUpdatePeriods = phaseUpdatePeriods( ...
            isfinite(phaseUpdatePeriods));
        adjacentPeriodCounts(p) = numel(phasePeriods);
        allPeriodTicks = [allPeriodTicks; phasePeriods(:)]; %#ok<AGROW>
        allUpdatePeriods = [allUpdatePeriods; ...
            phaseUpdatePeriods(:)]; %#ok<AGROW>
    end
    validPeriods = allPeriodTicks(isfinite(allPeriodTicks));
    if numel(validPeriods) == 12
        periodTicksMeasured = mean(validPeriods);
        periodSpread = max(validPeriods) - min(validPeriods);
        maxPeriodError = max(abs(validPeriods - 5 * M));
        measuredFrequency = 1 / (periodTicksMeasured * TsLogic);
    else
        periodTicksMeasured = NaN;
        periodSpread = inf;
        maxPeriodError = inf;
        measuredFrequency = NaN;
    end
    validUpdatePeriods = allUpdatePeriods(isfinite(allUpdatePeriods));
    if numel(validUpdatePeriods) == 12
        updatesMeasured = mean(validUpdatePeriods);
        updatePeriodSpread = max(validUpdatePeriods) - ...
            min(validUpdatePeriods);
    else
        updatesMeasured = NaN;
        updatePeriodSpread = inf;
    end

    formulaM = ceil(AT / u);
    predictedFrequency = 1 / (M * Tu);
    frequencyError = measuredFrequency - predictedFrequency;
    periodTickError = periodTicksMeasured - 5 * M;
    updateCountError = updatesMeasured - M;
    frequencyTolerance = 16 * eps(predictedFrequency);
    eventPass = cases.encoding_pass(caseIndex) && formulaM == M && ...
        enoughUpdates && updateSpacingError == 0 && ...
        all(setRiseCounts >= 4) && sum(adjacentPeriodCounts) == 12 && ...
        periodTickError == 0 && maxPeriodError == 0 && periodSpread == 0 && ...
        updateCountError == 0 && updatePeriodSpread == 0 && ...
        abs(frequencyError) <= frequencyTolerance && ...
        segmentMismatch == 0 && ...
        segmentUnknown == 0;

    eventData(caseIndex, :) = [M, u, cases.e(caseIndex), ...
        cases.r(caseIndex), cases.V_FB(caseIndex), ...
        cases.iL_each(caseIndex), formulaM, expectedUpdateCount, ...
        numel(updateSamples), updateSpacingError, min(setRiseCounts), ...
        sum(adjacentPeriodCounts), updatesMeasured, updateCountError, ...
        5 * M, periodTicksMeasured, periodTickError, ...
        maxPeriodError, periodSpread, M * Tu, ...
        predictedFrequency, measuredFrequency, frequencyError, ...
        segmentMismatch, segmentUnknown, enoughUpdates, eventPass];

    maxSlot = max(predictedSlots);
    minSlot = min(predictedSlots);
    for p = 1:4
        phaseCursor = phaseCursor + 1;
        phase = 5 - p;
        busValue = 2^(phase - 1);
        measuredSlot = firstCrossOrdinals(p);
        if p > 1
            measuredSlot = firstCrossOrdinals(p) - ...
                firstCrossOrdinals(p - 1);
        end
        setDelay = firstSetSamples(p) - firstCrossSamples(p);
        vtrDelay = firstVtrSamples(p) - firstCrossSamples(p);
        vtrToSetDelay = firstSetSamples(p) - firstVtrSamples(p);
        phasePeriods = diff(setRiseSeries{p});
        phaseUpdatePeriods = diff(crossOrdinalSeries{p});
        finitePhasePeriods = phasePeriods(isfinite(phasePeriods));
        finitePhaseUpdatePeriods = phaseUpdatePeriods( ...
            isfinite(phaseUpdatePeriods));
        if numel(finitePhasePeriods) == 3
            phasePeriodTicks = mean(finitePhasePeriods);
            phasePeriodMaxError = max(abs(finitePhasePeriods - 5 * M));
        else
            phasePeriodTicks = NaN;
            phasePeriodMaxError = inf;
        end
        if numel(finitePhaseUpdatePeriods) == 3
            phaseUpdatePeriod = mean(finitePhaseUpdatePeriods);
            phaseUpdateMaxError = max(abs(finitePhaseUpdatePeriods - M));
        else
            phaseUpdatePeriod = NaN;
            phaseUpdateMaxError = inf;
        end
        phasePass = firstCrossOrdinals(p) == predictedMp(p) && ...
            measuredSlot == predictedSlots(p) && ...
            orderRank(p) == p && vtrDelay == 1 && ...
            vtrToSetDelay == 1 && setDelay == 2 && ...
            setRiseCounts(p) >= 4 && adjacentPeriodCounts(p) == 3 && ...
            phasePeriodTicks == 5 * M && phasePeriodMaxError == 0 && ...
            phaseUpdatePeriod == M && phaseUpdateMaxError == 0 && ...
            maxSlot - minSlot <= 1 && segmentMismatch == 0;
        phaseData(phaseCursor, :) = [M, u, p, phase, busValue, ...
            p * AT / 4, predictedMp(p), firstCrossOrdinals(p), ...
            predictedSlots(p), measuredSlot, minSlot, maxSlot, ...
            maxSlot - minSlot, p, orderRank(p), ...
            firstCrossSamples(p), firstVtrSamples(p), ...
            firstSetSamples(p), vtrDelay, vtrToSetDelay, setDelay, ...
            secondSetSamples(p), setRiseCounts(p), ...
            adjacentPeriodCounts(p), phasePeriodTicks, ...
            phasePeriodMaxError, phaseUpdatePeriod, ...
            phaseUpdateMaxError, phasePass];
    end

    firstCycleActual = nan(M, 1);
    firstCycleRtl = nan(M, 1);
    firstCycleSamples = nan(M, 1);
    available = min(M, numel(accumulatorAtUpdate));
    if available > 0
        firstCycleActual(1:available) = accumulatorAtUpdate(1:available);
        firstCycleRtl(1:available) = rtlAccumulatorAtUpdate(1:available);
        firstCycleSamples(1:available) = updateSamples(1:available);
    end
    expectedArea = (1:M)' * u;
    previousExpectedArea = (0:M-1)' * u;
    previousNativeArea = [0; firstCycleActual(1:end-1)];
    belowBefore = previousExpectedArea < AT;
    belowUntilCross = firstCycleActual < AT;
    belowUntilCross(end) = firstCycleActual(end) >= AT;
    firstCrossMeasured = find(firstCycleActual >= AT, 1, 'first');
    if isempty(firstCrossMeasured)
        firstCrossMeasured = NaN;
    end

    % Mark the first crossing of each of the four area thresholds directly
    % on the corresponding S4 update row.  This keeps accumulated_area.csv
    % a true one-row-per-S4 trace while making every threshold proof
    % explicit and independently diagnosable.
    thresholdP = zeros(M, 1);
    thresholdArea = nan(M, 1);
    thresholdOrdinalTheory = nan(M, 1);
    thresholdOrdinalMeasured = nan(M, 1);
    thresholdAreaPre = nan(M, 1);
    thresholdAreaPost = nan(M, 1);
    thresholdOvershoot = nan(M, 1);
    thresholdRelationPass = true(M, 1);
    thresholdOrdinalPass = true(M, 1);
    thresholdOvershootPass = true(M, 1);
    for p = 1:4
        targetArea = p * AT / 4;
        ordinalTheory = ceil(targetArea / u);
        ordinalMeasured = find(firstCycleActual >= targetArea, ...
            1, 'first');
        if isempty(ordinalMeasured)
            annotationRow = min(ordinalTheory, M);
            ordinalMeasuredValue = NaN;
        else
            annotationRow = ordinalMeasured;
            ordinalMeasuredValue = ordinalMeasured;
        end
        thresholdP(annotationRow) = p;
        thresholdArea(annotationRow) = targetArea;
        thresholdOrdinalTheory(annotationRow) = ordinalTheory;
        thresholdOrdinalMeasured(annotationRow) = ...
            ordinalMeasuredValue;
        thresholdAreaPre(annotationRow) = ...
            previousNativeArea(annotationRow);
        thresholdAreaPost(annotationRow) = ...
            firstCycleActual(annotationRow);
        thresholdOvershoot(annotationRow) = ...
            firstCycleActual(annotationRow) - targetArea;
        thresholdRelationPass(annotationRow) = ...
            previousNativeArea(annotationRow) < targetArea && ...
            firstCycleActual(annotationRow) >= targetArea;
        thresholdOrdinalPass(annotationRow) = ...
            ordinalMeasuredValue == ordinalTheory;
        thresholdOvershootPass(annotationRow) = ...
            thresholdOvershoot(annotationRow) >= 0 && ...
            thresholdOvershoot(annotationRow) < u;
    end
    clearSample = NaN;
    clearDelay = NaN;
    clearNative = NaN;
    clearRtl = NaN;
    if isfinite(firstCycleSamples(end))
        crossSample = firstCycleSamples(end);
        searchSamples = (crossSample + 1):min(crossSample + 5, stopSample);
        searchRows = searchSamples + 1;
        clearIndex = find(accumulator(searchRows) == 0, 1, 'first');
        if ~isempty(clearIndex)
            clearSample = searchSamples(clearIndex);
            clearDelay = clearSample - crossSample;
            clearNative = accumulator(clearSample + 1);
            clearRtl = rtl(clearSample + 1, accColumn);
        end
    end

    for updateIndex = 1:M
        areaCursor = areaCursor + 1;
        isFirstCross = updateIndex == firstCrossMeasured;
        relationPass = belowBefore(updateIndex) && ...
            ((updateIndex < M && firstCycleActual(updateIndex) < AT) || ...
            (updateIndex == M && firstCycleActual(updateIndex) >= AT));
        rowClearSample = NaN;
        rowClearDelay = NaN;
        rowClearNative = NaN;
        rowClearRtl = NaN;
        if updateIndex == M
            rowClearSample = clearSample;
            rowClearDelay = clearDelay;
            rowClearNative = clearNative;
            rowClearRtl = clearRtl;
        end
        rowPass = firstCycleActual(updateIndex) == ...
            expectedArea(updateIndex) && ...
            firstCycleRtl(updateIndex) == ...
            firstCycleActual(updateIndex) && relationPass;
        if updateIndex == M
            rowPass = rowPass && firstCrossMeasured == M && ...
                clearDelay == 2 && clearNative == 0 && clearRtl == 0;
        end
        if thresholdP(updateIndex) > 0
            rowPass = rowPass && ...
                thresholdRelationPass(updateIndex) && ...
                thresholdOrdinalPass(updateIndex) && ...
                thresholdOvershootPass(updateIndex);
        end
        areaData(areaCursor, :) = [M, u, updateIndex, ...
            firstCycleSamples(updateIndex), previousExpectedArea(updateIndex), ...
            previousNativeArea(updateIndex), expectedArea(updateIndex), ...
            firstCycleActual(updateIndex), firstCycleRtl(updateIndex), AT, ...
            belowBefore(updateIndex), belowUntilCross(updateIndex), ...
            isFirstCross, firstCrossMeasured, ...
            firstCycleActual(updateIndex) - expectedArea(updateIndex), ...
            rowClearSample, rowClearDelay, rowClearNative, rowClearRtl, ...
            thresholdP(updateIndex), thresholdArea(updateIndex), ...
            thresholdOrdinalTheory(updateIndex), ...
            thresholdOrdinalMeasured(updateIndex), ...
            thresholdAreaPre(updateIndex), ...
            thresholdAreaPost(updateIndex), ...
            thresholdOvershoot(updateIndex), ...
            thresholdRelationPass(updateIndex), ...
            thresholdOrdinalPass(updateIndex), ...
            thresholdOvershootPass(updateIndex), ...
            rowPass];
    end
end

eventRows = array2table(eventData, 'VariableNames', { ...
    'M_target', 'u', 'e', 'r', 'V_FB', 'iL_each', 'M_formula', ...
    'updates_expected_four_cycles', 'updates_available', ...
    'update_spacing_error_ticks', 'set_rises_per_phase_min', ...
    'adjacent_period_count', 'updates_per_event_measured', ...
    'update_count_error', 'period_ticks_theory', ...
    'period_ticks_measured', 'period_tick_error', ...
    'max_adjacent_period_error_ticks', ...
    'period_spread_all_phases_ticks', 'period_s_theory', ...
    'frequency_hz_theory', 'frequency_hz_measured', ...
    'frequency_error_hz', 'native_rtl_mismatch_count', ...
    'unknown_count', 'enough_updates', 'pass'});

phaseRows = array2table(phaseData, 'VariableNames', { ...
    'M_target', 'u', 'threshold_index_p', 'phase', 'set_bus_value', ...
    'threshold_area', 'Mp_theory', 'Mp_measured', 'Sp_theory', ...
    'Sp_measured', 'min_slot', 'max_slot', 'slot_spread', ...
    'order_rank_theory', 'order_rank_measured', ...
    'cross_sample', 'vtr_rise_sample', 'set_rise_sample', ...
    'vtr_delay_ticks', 'vtr_to_set_delay_ticks', ...
    'cross_to_set_delay_ticks', 'next_set_rise_sample', ...
    'set_rise_count_measured', 'adjacent_period_count', ...
    'period_ticks_measured', 'period_max_abs_error_ticks', ...
    'update_period_measured', 'update_period_max_abs_error', 'pass'});

areaRows = array2table(areaData, 'VariableNames', { ...
    'M_target', 'u', 'update_index', 'logic_sample', ...
    'area_before_theory', 'accumulator_previous_native', ...
    'area_after_theory', 'accumulator_native', 'accumulator_rtl', ...
    'AT', 'area_before_below_AT', 'area_after_relation_pass', ...
    'is_first_AT_crossing', 'first_crossing_update_measured', ...
    'accumulator_error', 'clear_sample', 'clear_delay_ticks', ...
    'clear_accumulator_native', 'clear_accumulator_rtl', ...
    'threshold_p', 'threshold_area', 'threshold_ordinal_theory', ...
    'threshold_ordinal_measured', 'threshold_area_pre_native', ...
    'threshold_area_post_native', 'threshold_overshoot', ...
    'threshold_relation_pass', 'threshold_ordinal_pass', ...
    'threshold_overshoot_pass', 'pass'});

eventRows.enough_updates = logical(eventRows.enough_updates);
eventRows.pass = logical(eventRows.pass);
phaseRows.pass = logical(phaseRows.pass);
areaRows.area_before_below_AT = logical(areaRows.area_before_below_AT);
areaRows.area_after_relation_pass = ...
    logical(areaRows.area_after_relation_pass);
areaRows.is_first_AT_crossing = logical(areaRows.is_first_AT_crossing);
areaRows.threshold_relation_pass = ...
    logical(areaRows.threshold_relation_pass);
areaRows.threshold_ordinal_pass = ...
    logical(areaRows.threshold_ordinal_pass);
areaRows.threshold_overshoot_pass = ...
    logical(areaRows.threshold_overshoot_pass);
areaRows.pass = logical(areaRows.pass);

diagnostics = struct();
diagnostics.case_count = caseCount;
diagnostics.area_update_count = height(areaRows);
diagnostics.phase_row_count = height(phaseRows);
diagnostics.native_rtl_total_mismatches = ...
    harness.equivalence.total_mismatches;
diagnostics.native_rtl_unknown_count = harness.equivalence.unknown_count;
diagnostics.harness_pass = harness.pass;
end

function [rises, falls] = theory_logic_bus_edges( ...
        bus, busValue, firstSample, lastSample)
samples = (firstSample:lastSample)';
rows = samples + 1;
level = bitand(uint8(bus), uint8(busValue)) ~= 0;
previous = level(rows - 1);
current = level(rows);
rises = samples(current & ~previous);
falls = samples(~current & previous);
end
