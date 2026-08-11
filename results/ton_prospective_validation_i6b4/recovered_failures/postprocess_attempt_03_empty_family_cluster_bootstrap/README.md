# i6B-4 postprocess attempt 03 quality failure

- Stage: post-analysis audit of the required state-cluster bootstrap
- Symptom: NumPy warned about the mean of an empty slice; the generated
  bootstrap mean and 95% confidence interval were null.
- Root cause: PF03 has zero valid safe states, but the secondary cluster
  bootstrap still sampled PF03 and attempted to resample an empty vector.
- Primary scientific consequence: none. PF03 remains a preregistered invalid
  family and the overall scientific status remains `INCONCLUSIVE` with
  `PRIMARY_FAMILY_HAS_NO_VALID_STATE`.
- Scientific protocol changed: false
- Statistical method changed: false. The state-cluster bootstrap still samples
  transition families and then states within family; it now explicitly uses
  only families containing valid paired observations and records PF03 in
  `excluded_family_ids_no_valid_state`.
- Reporting repair: the PF03 family winner is `NO_VALID_STATE`, not `TIE`.

The five-family secondary bootstrap cannot override the preregistered
requirement that all six prospective families have valid primary states.
