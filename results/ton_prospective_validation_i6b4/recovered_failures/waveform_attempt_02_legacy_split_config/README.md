# i6B-4 waveform attempt 02 failure

- Stage: aggregate the 21 completed real waveform pairs
- Pair completion: 21/21
- Execution result: implementation failure during aggregation; all pair case
  files remain valid in the content-addressed waveform case bank.
- Root cause: the generated runner inherited i6B-1 `splitForState` logic and
  attempted to read `safety_calibration_transition_groups` from the frozen
  prospective configuration. That historical field is intentionally absent.
- Scientific protocol changed: false
- Frozen configuration changed: false
- Model/RTL/control semantics changed: false
- Repair: materialize the same constant `PROSPECTIVE_TEST` split function
  already used by the formal i6B-4 matrix runner.

The failed 21-pair case bank is preserved. The generated runner's complete
script SHA is part of the content-addressed run key, so repairing the
aggregation helper correctly creates a new run key. Reusing the old cases
under the new hash would violate case validation; the frozen waveform plan is
therefore re-executed without changing any requested state/window/Ton tuple.
