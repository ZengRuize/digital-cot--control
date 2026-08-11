# i6B-4 waveform attempt 01 failure

- Stage: materialize and start the 21-pair real waveform runner
- Pair completion: 0/21
- Execution result: implementation failure before any waveform simulation
- MATLAB error: generated runner line 509 contained an unterminated character
  vector.
- Root cause: the materializer wrapped the extractor source in an outer
  `sprintf`, but the two inner signal-name formats used `%d` instead of
  `%%d`. The outer formatter consumed the percent token and corrupted the
  generated MATLAB source.
- Scientific protocol changed: false
- Model/RTL/control semantics changed: false
- Repair: escape only the two nested percent tokens in
  `materialize_i6b4_waveform_runner.m`.

The generated runtime file is never edited directly.
