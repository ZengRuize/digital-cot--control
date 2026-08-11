# i6B-4 figure generation attempt 01 failure

- Stage: generate the required 19 PNG figures
- Completed before failure: figures 01 through 06
- Failure point: figure 07, NN distance versus B5 regret
- MATLAB error: `gscatter` requires Statistics and Machine Learning Toolbox
- Scientific protocol/data/statistics changed: false
- Repair: replace the two `gscatter` calls with a local loop using base
  MATLAB `scatter`, `lines`, and `legend`.

All figures are regenerated from the same frozen CSV/MAT evidence.
