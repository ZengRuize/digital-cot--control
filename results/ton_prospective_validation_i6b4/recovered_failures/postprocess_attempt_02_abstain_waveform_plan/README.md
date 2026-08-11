# i6B-4 postprocess attempt 02 failure

- Stage: frozen-model inference after safety closure, while building the real
  waveform plan
- Execution result: implementation failure before final scientific summary
- Error: `ValueError: cannot convert float NaN to integer`
- Root cause: PF03 has zero robust-safe Ton actions for every one of its
  14 states in both P0 and P16. The policy layer correctly emitted
  `ABSTAIN_REQUIRED` with `selected_NQ=NaN`, but the waveform-plan builder
  incorrectly assumed every policy had an integer selected action.
- Scientific protocol changed: false
- Family/model/objective/safety threshold/statistical method changed: false
- Repair: preserve the NaN policy action and explicit abstention. For waveform
  evidence only, execute Fixed46 as the underlying baseline diagnostic trace,
  set `abstain_policy_action_forced=false`, and label every affected policy
  `ABSTAIN_REQUIRED (diagnostic Fixed46)`.

No unsafe Ton is promoted to a selected supervisory action.
