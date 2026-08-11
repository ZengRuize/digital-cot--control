# i6B-4 figure generation attempt 02 failure

- Stage: generate figure 12, prospective safety closure by family
- Completed before failure: figures 01 through 11
- Failure: `groupsummary(..., 'sum')` received `safe_mask` and
  `false_safe` as text values (`True`/`False`) and could not sum them.
- Scientific protocol/data/safety result changed: false
- Repair: parse the frozen CSV booleans explicitly and use a base MATLAB
  per-family/per-window summation loop.

All 19 figures are regenerated from the same evidence after repair.
