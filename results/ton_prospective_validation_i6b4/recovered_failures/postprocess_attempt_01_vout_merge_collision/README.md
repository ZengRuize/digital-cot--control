# i6B-4 postprocess attempt 01 failure

- Stage: frozen-model inference / safety closure
- Command: `evaluate_prospective_models_i6b4()`
- Execution result: implementation failure before any scientific status was produced
- Root cause: both the prospective pair matrix and observation table contained
  `Vout_at_decision`; pandas suffixed the merged columns to `_x` and `_y`,
  while the safety closure still referenced the unsuffixed name.
- Scientific protocol changed: false
- Family/model/objective/safe threshold/statistical method changed: false
- Data audit before repair:
  - maximum matrix-versus-observation `Vout_at_decision` difference: 0 V
  - nonzero difference count: 0
  - maximum within-state/window candidate spread: 0 V
- Repair: rename the observation copy explicitly, assert equality within
  1e-12 V, and retain the matrix column used by the existing safety formula.

The failure evidence is retained and must not be deleted or hidden.
