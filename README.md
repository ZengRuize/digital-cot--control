# Four-Phase Digital COT Control

Validated four-phase digital constant-on-time (DCOT) research baseline containing synthesizable Verilog, a bit-true native Simulink controller, ModelSim HDL Cosimulation, and matched Buck closed-loop verification.

当前版本：`v1.0.1`。中文完整说明见 [README_CN.md](README_CN.md)。

The `research/theory-validation-i1` branch adds a non-invasive theory
validation layer while keeping the released RTL/models and the actual
46-clock-high / 21-clock-low Q semantics unchanged.
Six theory checks pass; the completed 40-point CCM FRF check reports a
scientific FAIL from 0.5 kHz, while the final release regression remains PASS.

The `research/ccm-frf-diagnostics-i2` branch adds a non-invasive diagnostic
layer for that CCM FRF result. It separates `PASS`, `MODEL_FAIL`, and
`INCONCLUSIVE`; reports acceptance-prefix and physical-model limits
independently; and adds 32/64/128-cycle convergence, five-amplitude frequency
code analysis, local static slopes, and M0/M1 comparison. The released
`model/` and `rtl/` trees remain frozen to commit `b5b3fc1`. Reproduction and
result indexing are under
[`verification/ccm_frf_diagnostics_i2/`](verification/ccm_frf_diagnostics_i2/),
with final evidence under `results/ccm_frf_diagnostics_i2/`.

The i2 workflow completes with execution **PASS** and scientific state
`MODEL_FAIL_AT_PRIMARY_ELIGIBLE_POINTS`. At 128 cycles, 6/12 low-frequency
points meet the fixed data-quality gates. The amplitude sweep has 25/60
quality-qualified points (`LINEAR=0`, `CROSS_CODE=2`,
`STRONG_NONLINEAR=10`, with 48 total `INCONCLUSIVE` conditions). M0 has one
`MODEL_FAIL` among the 12 primary acceptance points; all 12 M1 primary points
remain `INCONCLUSIVE`. The acceptance-prefix limit is 0 Hz for both models,
and neither physical-model limit is established. This does not isolate code
quantization as the sole cause: the final causal state is
`MISMATCH_REMAINS_WITH_CODE_QUANTIZATION_CONFOUNDING`. The release regression
still reports `FULL_REGRESSION_PASS=1` with zero native/RTL and closed-loop A/B
mismatch.

## Web / GPT research entry points

1. [PROJECT_MANIFEST.json](PROJECT_MANIFEST.json) — machine-readable parameters, artifacts, results, constraints, and next research topics.
2. [Research handoff (Chinese)](docs/RESEARCH_HANDOFF_CN.md) — repository taxonomy and proposed research roadmap.
3. [Verification report (Chinese)](verification/VERIFICATION_REPORT_CN.md) — test methodology and acceptance evidence.
4. [CHANGELOG.md](CHANGELOG.md) — semantic version history.
5. [SHA256SUMS.txt](results/equivalence/SHA256SUMS.txt) — release artifact integrity.
6. [Theory validation index (Chinese)](verification/theory/README_CN.md) — Q timing, event/slot/area proofs, mode boundary, DCM charge, and CCM FRF; aggregate evidence is under `results/theory_validation/`.
7. [CCM FRF diagnostics i2 index (Chinese)](verification/ccm_frf_diagnostics_i2/README_CN.md) — tri-state classification, convergence, frequency-code occupancy, local static slopes, and M0/M1 comparison.

## Primary models

| Artifact | Purpose |
|---|---|
| [`model/four_phase_dcot_native_bittrue.slx`](model/four_phase_dcot_native_bittrue.slx) | Native Simulink bit-true four-phase DCOT closed loop |
| [`model/four_phase_dcot_rtl_cosim.slx`](model/four_phase_dcot_rtl_cosim.slx) | Live ModelSim RTL with the same four-phase Buck plant |
| [`model/four_phase_dcot_logic_native.slx`](model/four_phase_dcot_logic_native.slx) | Standalone native bit-true controller |
| [`model/four_phase_dcot_logic_equiv.slx`](model/four_phase_dcot_logic_equiv.slx) | Native/RTL joint cycle-by-cycle comparison |
| [`rtl/dcot_4phase_top.v`](rtl/dcot_4phase_top.v) | Synthesizable four-phase RTL top |

## Validated results

- 12,000 cycles and 12 compared logic signals: `0 mismatch`, `0 unknown`.
- Live HDL Cosimulation: `0 mismatch`, `0 X/Z`.
- Closed-loop load profile: `10 → 60 → 100 → 50 → 20 A` over 2.05 ms.
- Native vs RTL closed loop: `0` Q mismatch, `0` internal mismatch, `0 mV` Vout delta.
- Native controller: no MATLAB Function, Fcn, MATLAB System, or S-Function blocks.
- Full regression result: `FULL_REGRESSION_PASS=1`.

## Reproduce

Required local toolchain: MATLAB/Simulink/HDL Verifier R2024b Update 1 and ModelSim SE-64 10.6d.

```powershell
# Run from the repository root.
.\verification\run_full_regression.ps1
```

Version `v1.0.1` is a documentation-only Web/GPT entry-point patch; its unchanged model and verification evidence is the `v1.0.0` baseline. The full regression was validated in the recorded Windows environment. Generated HDL Verifier files retain absolute workspace paths, and the launcher records local ModelSim installation/license paths. After cloning to another path or machine, update those settings in `verification/generate_modelsim_cosim.m` and `verification/launch_modelsim_cosim_batch.m`, regenerate the HDL Verifier artifacts, and run logic-level cosimulation before the complete regression.

ModelSim 10.6d is not a currently certified simulator for R2024b, but FLI loading, shared-memory cosimulation, 1 fs timing resolution, RTL recompilation, and the complete regression were verified on the recorded environment.
