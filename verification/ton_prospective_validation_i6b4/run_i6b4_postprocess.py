#!/usr/bin/env python3
"""Frozen-model prospective analysis for i6B-4.

This stage consumes only completed real Simulink + HDL Verifier + xsim
evidence.  It never fits a model, updates a scaler/reference bank, changes
the registered protocol, or writes outside the i6B-4 result directory.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import subprocess
from pathlib import Path

import numpy as np
import pandas as pd


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUT = ROOT / "results" / "ton_prospective_validation_i6b4"
FIG = OUT / "figures"
SEED = 20260810
BOOTSTRAP_REPS = 10000
CODEBOOK = np.array([28, 32, 36, 40, 44, 46, 48, 50, 52, 54], dtype=float)
BASELINE = 46.0
TOL = 1e-12
FEATURES = [
    "direction_code", "operating_mode_code", "causal_load_estimate_counts",
    "Vout_error_counts_at_decision", "iave_counts_at_decision",
    "phase_current_max_counts_at_decision", "phase_current_min_counts_at_decision",
    "current_imbalance_counts_at_decision", "Q_pattern_at_decision",
    "Q_age_min_ticks_at_decision", "Q_age_max_ticks_at_decision",
    "Q_age_mean_ticks_at_decision", "trigger_feature_quality_pass",
    "delta_Vout_error_counts", "delta_iave_counts",
    "delta_phase_current_max_counts", "delta_phase_current_min_counts",
    "delta_current_imbalance_counts", "dVout_error_counts_per_tick",
    "diave_counts_per_tick", "dphase_current_max_counts_per_tick",
    "dcurrent_imbalance_counts_per_tick", "q_rising_edge_count",
    "q_falling_edge_count", "phase_start_count",
    "first_q_event_latency_ticks", "last_q_event_latency_ticks",
]
FORBIDDEN = {
    "family_id", "state_id", "transition_group", "split",
    "initial_load_A", "final_load_A", "slew_A_per_us", "direction",
    "future_waveform", "future_current", "future_voltage", "oracle_Ton",
    "objective_score", "actual_safe", "latch_delay", "future_Q_events",
}


def _clean_json(value):
    if isinstance(value, dict):
        return {str(k): _clean_json(v) for k, v in value.items()}
    if isinstance(value, (list, tuple)):
        return [_clean_json(v) for v in value]
    if isinstance(value, np.ndarray):
        return [_clean_json(v) for v in value.tolist()]
    if isinstance(value, (np.bool_, bool)):
        return bool(value)
    if isinstance(value, (np.integer,)):
        return int(value)
    if isinstance(value, (np.floating, float)):
        return float(value) if math.isfinite(float(value)) else None
    return value


def jwrite(path: Path, value) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(_clean_json(value), ensure_ascii=False, indent=2),
                    encoding="utf-8")


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest().upper()


def git(*args: str) -> str:
    return subprocess.check_output(["git", *args], cwd=ROOT, text=True,
                                   encoding="utf-8").strip()


def bool_series(series: pd.Series) -> pd.Series:
    if pd.api.types.is_bool_dtype(series):
        return series.fillna(False)
    if pd.api.types.is_numeric_dtype(series):
        return series.fillna(0).astype(float).ne(0)
    return series.astype(str).str.strip().str.lower().isin(
        ["1", "true", "yes", "pass"])


def standardizer(values: np.ndarray):
    mu = np.mean(values, axis=0)
    sd = np.std(values, axis=0, ddof=1)
    sd[~np.isfinite(sd) | (sd < 1e-12)] = 1.0
    return mu, sd


def action_scale(action):
    return (np.asarray(action, float) - BASELINE) / (CODEBOOK.max() - CODEBOOK.min())


def value_basis(z: np.ndarray, action) -> np.ndarray:
    a = action_scale(action)[:, None]
    return np.column_stack([np.ones(len(z)), z, a, a * a, z * a, z * a * a])


def diff_basis(z: np.ndarray, action) -> np.ndarray:
    a = action_scale(action)[:, None]
    return np.column_stack([a, a * a, z * a, z * a * a])


def ranking_basis(z: np.ndarray, aa, bb) -> np.ndarray:
    span = CODEBOOK.max() - CODEBOOK.min()
    d = ((np.asarray(aa) - np.asarray(bb)) / span)[:, None]
    d2 = ((np.asarray(aa) ** 2 - np.asarray(bb) ** 2) /
          (CODEBOOK.max() ** 2 - CODEBOOK.min() ** 2))[:, None]
    return np.column_stack([d, d2, z * d, z * d2])


def physics_raw(x: np.ndarray, action) -> np.ndarray:
    index = {name: i for i, name in enumerate(FEATURES)}
    get = lambda name: x[:, index[name]]
    direction = get("direction_code")
    verr = get("Vout_error_counts_at_decision")
    load = get("causal_load_estimate_counts") / 205.0
    iave = get("iave_counts_at_decision") / 205.0
    pmax = get("phase_current_max_counts_at_decision") / 205.0
    imbalance = get("current_imbalance_counts_at_decision") / 205.0
    action = np.asarray(action, float)
    ton = action / 240e6
    delta_i = 11.0 * ton / 200e-9
    delta_i_base = 11.0 * ((action - BASELINE) / 240e6) / 200e-9
    mismatch = load - iave
    projected = np.maximum(pmax + np.maximum(direction, 0) * delta_i - 34.5, 0) ** 2
    a = action_scale(action)
    return np.column_stack([
        abs(verr), direction * verr, load, iave, pmax, imbalance,
        ton * 1e9, delta_i, direction * delta_i, direction * delta_i_base,
        projected, a * a, abs(a), mismatch, direction * a * mismatch,
    ])


def require_file(path: Path) -> None:
    if not path.is_file():
        raise RuntimeError(f"MISSING_REQUIRED_ARTIFACT:{path.relative_to(ROOT)}")


def load_protocol():
    path = OUT / "prospective_validation_protocol_i6b4.json"
    require_file(path)
    return json.loads(path.read_text(encoding="utf-8-sig"))


def protocol_immutability() -> dict:
    record_path = OUT / "protocol_commit_record.json"
    require_file(record_path)
    record = json.loads(record_path.read_text(encoding="utf-8-sig"))
    rows = []
    for item in record["files"]:
        path = ROOT / item["path"]
        current = sha(path)
        rows.append({"path": item["path"], "commit_sha256": item["commit_sha256"],
                     "current_sha256": current,
                     "match": current.upper() == item["commit_sha256"].upper()})
    mutations = sum(not row["match"] for row in rows)
    return {"protocol_commit_sha": record["protocol_commit_sha"],
            "protocol_mutation_count": mutations,
            "scientific_protocol_unchanged": mutations == 0,
            "files": rows}


def validate_matrix() -> tuple[pd.DataFrame, dict]:
    matrix_path = OUT / "prospective_state_action_matrix.csv"
    summary_path = OUT / "prospective_matrix_summary.json"
    require_file(matrix_path)
    require_file(summary_path)
    summary = json.loads(summary_path.read_text(encoding="utf-8-sig"))
    smoke_path = OUT / "prospective_matrix_summary_smoke.json"
    smoke = (json.loads(smoke_path.read_text(encoding="utf-8-sig"))
             if smoke_path.is_file() else {})
    resume_count = len(list((OUT / "recovered_failures").glob(
        "formal_matrix_attempt_*"))) if (OUT / "recovered_failures").is_dir() else 0
    matrix = pd.read_csv(matrix_path)
    for name in ["actual_safe", "shoot_through_any", "ocp_any",
                 "interface_bypass_detected"] + [f"latch_boundary_legal_phase{i}" for i in range(1, 5)]:
        matrix[name] = bool_series(matrix[name])
    matrix["state_id"] = matrix.state_id.astype(str)
    matrix["direction"] = matrix.direction.astype(str).str.upper()
    state_catalog = pd.read_csv(OUT / "prospective_state_catalog.csv")
    matrix = matrix.merge(state_catalog[["state_id", "family_id"]], on="state_id",
                          how="left", validate="many_to_one")
    duplicate_count = int(matrix.duplicated(["state_id", "window_ticks", "candidate_NQ"]).sum())
    group_sizes = matrix.groupby(["state_id", "window_ticks"]).size()
    codebook_ok = all(np.array_equal(np.sort(group.candidate_NQ.unique()), CODEBOOK)
                      for _, group in matrix.groupby(["state_id", "window_ticks"]))
    report = {
        "schema_version": "i6b4.matrix_validation.v1",
        "matrix_summary_execution_status": summary.get("execution_status"),
        "matrix_summary_pass": bool(summary.get("pass")),
        "row_count": int(len(matrix)),
        "state_count": int(matrix.state_id.nunique()),
        "family_count": int(matrix.family_id.nunique()),
        "windows_ticks": sorted(map(int, matrix.window_ticks.unique())),
        "p0_pair_count": int((matrix.window_ticks == 0).sum()),
        "p16_pair_count": int((matrix.window_ticks == 16).sum()),
        "completed_pair_count": int(summary.get("completed_pair_count", 0)),
        "smoke_pair_count": int(smoke.get("completed_pair_count", 0)),
        "matrix_elapsed_s_total": float(summary.get("elapsed_s_total", math.nan)),
        "case_reuse_count": int(summary.get("i6b4_case_reuse_count", 0)),
        "new_simulation_count": int(summary.get("new_simulation_count", 0)),
        "resume_count": resume_count,
        "duplicate_pair_count": duplicate_count,
        "ten_actions_per_state_window": bool((group_sizes == 10).all()),
        "codebook_exact": bool(codebook_ok),
        "unknown_count": int(matrix.unknown_count.sum()),
        "interface_bypass_count": int(matrix.interface_bypass_detected.sum()),
        "pass": bool(summary.get("pass") and len(matrix) == 1680 and
                     matrix.state_id.nunique() == 84 and matrix.family_id.nunique() == 6 and
                     set(matrix.window_ticks.unique()) == {0, 16} and
                     duplicate_count == 0 and (group_sizes == 10).all() and codebook_ok),
    }
    if not report["pass"]:
        raise RuntimeError("PROSPECTIVE_MATRIX_VALIDATION_FAIL")
    jwrite(OUT / "prospective_matrix_validation.json", report)
    return matrix, report


def load_observations() -> tuple[pd.DataFrame, dict]:
    feature_path = OUT / "prospective_observation_features.csv"
    summary_path = OUT / "prospective_observation_scan.json"
    require_file(feature_path)
    require_file(summary_path)
    observations = pd.read_csv(feature_path)
    summary = json.loads(summary_path.read_text(encoding="utf-8-sig"))
    missing = sorted(set(FEATURES) - set(observations.columns))
    finite = bool(not missing and np.isfinite(observations[FEATURES].to_numpy(float)).all())
    duplicate_count = int(observations.duplicated(["state_id", "window_ticks"]).sum())
    report = {
        "schema_version": "i6b4.observation_validation.v1",
        "summary_pass": bool(summary.get("pass")),
        "feature_row_count": int(len(observations)),
        "state_count": int(observations.state_id.nunique()),
        "windows_ticks": sorted(map(int, observations.window_ticks.unique())),
        "feature_count": len(FEATURES),
        "missing_features": missing,
        "all_online_features_finite": finite,
        "duplicate_state_window_count": duplicate_count,
        "pass": bool(summary.get("pass") and len(observations) == 168 and
                     observations.state_id.nunique() == 84 and
                     set(observations.window_ticks.unique()) == {0, 16} and
                     finite and duplicate_count == 0),
    }
    if not report["pass"]:
        raise RuntimeError("PROSPECTIVE_OBSERVATION_VALIDATION_FAIL")
    jwrite(OUT / "prospective_observation_validation.json", report)
    return observations, report


def safety_closure(matrix: pd.DataFrame, observations: pd.DataFrame) -> tuple[pd.DataFrame, dict]:
    features = observations[["state_id", "window_ticks", "Vout_at_decision"] + FEATURES].copy()
    features = features.rename(columns={
        "Vout_at_decision": "Vout_at_decision_observation",
    })
    rows = matrix.merge(features, on=["state_id", "window_ticks"], how="left",
                        validate="many_to_one")
    if not np.allclose(rows.Vout_at_decision,
                       rows.Vout_at_decision_observation,
                       rtol=0.0, atol=1e-12, equal_nan=False):
        raise RuntimeError("PROSPECTIVE_VOUT_DECISION_MISMATCH")
    fixed = rows[rows.candidate_NQ == BASELINE][
        ["state_id", "window_ticks", "maximum_phase_current_A"]].rename(
            columns={"maximum_phase_current_A": "fixed46_actual_peak_A"})
    rows = rows.merge(fixed, on=["state_id", "window_ticks"], how="left",
                      validate="many_to_one")
    p0 = pd.read_csv(ROOT / "results/ton_code_only_vivado_cosim_i6a/ton_safety_residual_ucb.csv")
    p0 = p0.rename(columns={"ton_nq_cmd": "candidate_NQ"})
    p0["window_ticks"] = 0
    p16 = pd.read_csv(ROOT / "results/ton_post_trigger_i6b1/post_trigger_safety_residual_ucb.csv")
    ucb = pd.concat([p0[["window_ticks", "direction", "candidate_NQ", "residual_ucb_A"]],
                     p16[["window_ticks", "direction", "candidate_NQ", "residual_ucb_A"]]],
                    ignore_index=True)
    ucb["direction"] = ucb.direction.astype(str).str.upper()
    rows = rows.merge(ucb, on=["window_ticks", "direction", "candidate_NQ"],
                      how="left", validate="many_to_one")
    if rows.residual_ucb_A.isna().any():
        raise RuntimeError("PROSPECTIVE_SAFETY_UCB_JOIN_FAIL")
    rows["Iphase_at_decision_A"] = rows.phase_current_max_counts_at_decision / 205.0
    rows["projected_current_slope_A_per_s"] = (
        12.0 - rows.Vout_at_decision - 0.011 * rows.Iphase_at_decision_A) / 200e-9
    rows["fixed46_single_peak_A"] = rows.Iphase_at_decision_A + (
        rows.projected_current_slope_A_per_s * BASELINE / 240e6)
    rows["candidate_single_peak_A"] = rows.Iphase_at_decision_A + (
        rows.projected_current_slope_A_per_s * rows.candidate_NQ / 240e6)
    rows["Ipk_pred_A"] = rows.candidate_single_peak_A + (
        rows.fixed46_actual_peak_A - rows.fixed46_single_peak_A)
    rows["Ipk_robust_A"] = rows.Ipk_pred_A + rows.residual_ucb_A
    rows["safe_mask"] = rows.Ipk_robust_A <= 34.5 + TOL
    rows["false_safe"] = rows.safe_mask & ~rows.actual_safe
    rows["min_off_violation"] = rows.minimum_q_low_ticks < 21
    rows["dead_time_violation"] = rows.minimum_dead_time_s < (10e-9 - 2e-9)
    normal_high_matches = np.logical_and.reduce([
        rows[f"actual_q_high_ticks_phase{i}"].eq(rows.candidate_NQ) for i in range(1, 5)
    ])
    # OCP may legally truncate a pulse.  The frozen 46/21 semantics are an
    # implementation gate for non-truncated (actual-safe) pairs; unsafe/OCP
    # truncations remain visible in their own safety category.
    rows["q_high_semantics_ok"] = rows.ocp_any | normal_high_matches
    rows.to_csv(OUT / "prospective_safety_action_results.csv", index=False)
    groups = []
    for key, group in rows.groupby(["window_ticks", "direction", "family_id"], sort=True):
        groups.append({
            "window_ticks": int(key[0]), "direction": key[1], "family_id": key[2],
            "pair_count": int(len(group)), "robust_safe_pair_count": int(group.safe_mask.sum()),
            "actual_safe_pair_count": int(group.actual_safe.sum()),
            "false_safe_count": int(group.false_safe.sum()),
            "ocp_pair_count": int(group.ocp_any.sum()),
            "shoot_through_count": int(group.shoot_through_any.sum()),
            "min_off_violation_count": int(group.min_off_violation.sum()),
            "dead_time_violation_count": int(group.dead_time_violation.sum()),
            "interface_bypass_count": int(group.interface_bypass_detected.sum()),
            "unknown_count": int(group.unknown_count.sum()),
        })
    by_window = {}
    for window, group in rows.groupby("window_ticks", sort=True):
        state_safe_counts = group.groupby("state_id").safe_mask.sum()
        by_window[f"P{int(window)}"] = {
            "pair_count": int(len(group)), "false_safe_count": int(group.false_safe.sum()),
            "abstain_state_count": int((state_safe_counts == 0).sum()),
            "shoot_through_count": int(group.shoot_through_any.sum()),
            "min_off_violation_count": int(group.min_off_violation.sum()),
            "dead_time_violation_count": int(group.dead_time_violation.sum()),
            "interface_bypass_count": int(group.interface_bypass_detected.sum()),
            "unknown_count": int(group.unknown_count.sum()),
        }
    state_safe = rows.groupby(["window_ticks", "family_id", "state_id"], sort=True).safe_mask.sum()
    abstain_by_family = []
    for (window, family), values in state_safe.groupby(level=[0, 1]):
        abstain_by_family.append({"window_ticks": int(window), "family_id": family,
                                  "state_count": int(len(values)),
                                  "abstain_state_count": int((values == 0).sum())})
    report = {
        "schema_version": "i6b4.prospective_safety_closure.v1",
        "formula": "Iphase=phase_current_max_counts/205; slope=(12-Vout-0.011*Iphase)/200e-9; Ipk_pred=Iphase+slope*NQ/240e6+(Fixed46_actual-Fixed46_single); Ipk_robust=Ipk_pred+frozen_UCB",
        "projected_peak_limit_A": 34.5,
        "ucb_recalibrated_with_prospective_data": False,
        "false_safe_count": int(rows.false_safe.sum()),
        "shoot_through_count": int(rows.shoot_through_any.sum()),
        "min_off_violation_count": int(rows.min_off_violation.sum()),
        "dead_time_violation_count": int(rows.dead_time_violation.sum()),
        "interface_bypass_count": int(rows.interface_bypass_detected.sum()),
        "unknown_count": int(rows.unknown_count.sum()),
        "q_high_candidate_semantics_mismatch_count": int((~rows.q_high_semantics_ok).sum()),
        "minimum_observed_q_low_ticks": float(rows.minimum_q_low_ticks.min()),
        "abstain_state_count": int((state_safe == 0).sum()),
        "abstain_by_window_family": abstain_by_family,
        "by_window": by_window, "by_window_direction_family": groups,
        "pass": bool(rows.false_safe.sum() == 0 and rows.shoot_through_any.sum() == 0 and
                     rows.min_off_violation.sum() == 0 and rows.dead_time_violation.sum() == 0 and
                     rows.interface_bypass_detected.sum() == 0 and rows.unknown_count.sum() == 0 and
                     (~rows.q_high_semantics_ok).sum() == 0),
    }
    jwrite(OUT / "prospective_safety_closure.json", report)
    return rows, report


class FrozenModels:
    def __init__(self):
        manifest_path = OUT / "frozen_model_manifest_i6b4.json"
        archive_path = OUT / "frozen_model_parameters_i6b4.npz"
        bank_path = OUT / "frozen_b5_reference_i6b4.csv"
        for path in [manifest_path, archive_path, bank_path]:
            require_file(path)
        self.manifest = json.loads(manifest_path.read_text(encoding="utf-8-sig"))
        expected = self.manifest["model_parameter_archive_sha256"]
        if sha(archive_path) != expected:
            raise RuntimeError("FROZEN_MODEL_ARCHIVE_SHA_MISMATCH")
        self.parameters = np.load(archive_path, allow_pickle=False)
        self.bank = pd.read_csv(bank_path)
        self.bank["direction_code"] = self.bank.direction_code.astype(float)

    def m3c(self, rows: pd.DataFrame) -> np.ndarray:
        x = rows[FEATURES].to_numpy(float)
        z = (x - self.parameters["m3c_mu"]) / self.parameters["m3c_sd"]
        return value_basis(z, rows.candidate_NQ.to_numpy(float)) @ self.parameters["m3c_beta"]

    def m8(self, rows: pd.DataFrame) -> np.ndarray:
        x = rows[FEATURES].to_numpy(float)
        action = rows.candidate_NQ.to_numpy(float)
        p = physics_raw(x, action) - physics_raw(x, np.full(len(rows), BASELINE))
        z = (x - self.parameters["m8_mu"]) / self.parameters["m8_sd"]
        return ((p / self.parameters["m8_sp"]) @ self.parameters["m8_bp"] +
                diff_basis(z, action) @ self.parameters["m8_br"])

    def m6(self, rows: pd.DataFrame) -> np.ndarray:
        x = rows.iloc[[0]][FEATURES].to_numpy(float)
        z = (x - self.parameters["m6_mu"]) / self.parameters["m6_sd"]
        action = rows.candidate_NQ.to_numpy(float)
        score = np.zeros(len(action))
        for i in range(len(action)):
            aa = np.full(len(action) - 1, action[i])
            bb = np.delete(action, i)
            zz = np.repeat(z, len(bb), axis=0)
            score[i] = np.mean(ranking_basis(zz, aa, bb) @ self.parameters["m6_beta"])
        return score

    def b5(self, rows: pd.DataFrame) -> tuple[float, float, str]:
        query = rows.iloc[[0]]
        direction = float(query.direction_code.iloc[0])
        bank = self.bank[self.bank.direction_code == direction].copy()
        if bank.empty:
            return BASELINE, math.nan, ""
        x = bank[FEATURES].to_numpy(float)
        q = query[FEATURES].to_numpy(float)
        mu, sd = standardizer(x)
        distance2 = np.sum(((x - mu) / sd - (q - mu) / sd) ** 2, axis=1)
        location = int(np.argmin(distance2))
        return (float(bank.iloc[location].candidate_NQ),
                float(math.sqrt(distance2[location])),
                str(bank.iloc[location].state_id))


def choose_policy(rows: pd.DataFrame, policy: str, scores: np.ndarray | None,
                  desired: float | None = None, nn_distance: float | None = None,
                  nn_state: str = "") -> dict:
    safe_locations = np.where(rows.safe_mask.to_numpy(bool))[0]
    oracle_locations = np.where(rows.safe_mask.to_numpy(bool) &
                                np.isfinite(rows.objective_score.to_numpy(float)))[0]
    base = {
        "state_id": rows.state_id.iloc[0], "group_id": rows.group_id.iloc[0],
        "transition_group": rows.transition_group.iloc[0],
        "family_id": rows.family_id.iloc[0], "direction": rows.direction.iloc[0],
        "window_ticks": int(rows.window_ticks.iloc[0]), "policy": policy,
        "desired_NQ": desired, "nearest_train_distance": nn_distance,
        "nearest_train_state_id": nn_state,
        "robust_safe_action_count": int(len(safe_locations)),
    }
    if len(oracle_locations) == 0:
        base.update({"selected_NQ": math.nan, "selected_objective": math.nan,
                     "oracle_NQ": math.nan, "oracle_objective": math.nan,
                     "regret": math.nan, "fixed46_objective": math.nan,
                     "selected_actual_safe": False, "selected_robust_safe": False,
                     "false_safe": 0, "abstain_required": 1})
        return base
    oracle = oracle_locations[int(np.argmin(rows.objective_score.to_numpy(float)[oracle_locations]))]
    if policy == "ORACLE_SAFE":
        selected = oracle
    elif policy == "FIXED46":
        match = np.where(rows.candidate_NQ.to_numpy(float) == BASELINE)[0]
        selected = int(match[0]) if len(match) else -1
    else:
        if len(safe_locations) == 0:
            selected = -1
        elif scores is not None:
            selected = safe_locations[int(np.argmin(scores[safe_locations]))]
        elif desired is not None:
            distance = abs(rows.candidate_NQ.to_numpy(float) - desired)
            selected = safe_locations[int(np.argmin(distance[safe_locations]))]
        else:
            selected = -1
    fixed_rows = rows[rows.candidate_NQ == BASELINE]
    fixed_value = float(fixed_rows.objective_score.iloc[0]) if len(fixed_rows) else math.nan
    if selected < 0:
        base.update({"selected_NQ": math.nan, "selected_objective": math.nan,
                     "oracle_NQ": float(rows.candidate_NQ.iloc[oracle]),
                     "oracle_objective": float(rows.objective_score.iloc[oracle]),
                     "regret": math.nan, "fixed46_objective": fixed_value,
                     "selected_actual_safe": False, "selected_robust_safe": False,
                     "false_safe": 0, "abstain_required": 1})
        return base
    selected_objective = float(rows.objective_score.iloc[selected])
    selected_actual = bool(rows.actual_safe.iloc[selected])
    selected_robust = bool(rows.safe_mask.iloc[selected])
    regret = (selected_objective - float(rows.objective_score.iloc[oracle])
              if math.isfinite(selected_objective) else math.nan)
    base.update({
        "selected_NQ": float(rows.candidate_NQ.iloc[selected]),
        "selected_objective": selected_objective,
        "oracle_NQ": float(rows.candidate_NQ.iloc[oracle]),
        "oracle_objective": float(rows.objective_score.iloc[oracle]),
        "regret": regret, "fixed46_objective": fixed_value,
        "selected_actual_safe": selected_actual,
        "selected_robust_safe": selected_robust,
        "false_safe": int(selected_robust and not selected_actual),
        "abstain_required": 0,
    })
    return base


def evaluate_models(rows: pd.DataFrame, models: FrozenModels) -> tuple[pd.DataFrame, pd.DataFrame]:
    policies = []
    prediction_rows = []
    for (state_id, window), group in rows.groupby(["state_id", "window_ticks"], sort=True):
        group = group.sort_values("candidate_NQ").reset_index(drop=True)
        b5_nq, b5_distance, b5_state = models.b5(group)
        m3 = models.m3c(group) if window == 0 else np.full(len(group), np.nan)
        m6 = models.m6(group) if window == 0 else np.full(len(group), np.nan)
        m8 = models.m8(group) if window == 16 else np.full(len(group), np.nan)
        for i, row in group.iterrows():
            prediction_rows.append({
                "state_id": state_id, "family_id": row.family_id,
                "window_ticks": int(window), "candidate_NQ": float(row.candidate_NQ),
                "objective_score": float(row.objective_score), "safe_mask": bool(row.safe_mask),
                "actual_safe": bool(row.actual_safe), "pred_M3C_STATE_CENTERED_VALUE": m3[i],
                "pred_M6_PAIRWISE_RANKING": m6[i],
                "pred_M8_PHYSICS_ADVANTAGE_RESIDUAL": m8[i],
                "b5_desired_NQ": b5_nq, "b5_nn_distance": b5_distance,
            })
        policies.append(choose_policy(group, "FIXED46", None))
        policies.append(choose_policy(group, "B5_NEAREST_NEIGHBOR_TON", None,
                                      b5_nq, b5_distance, b5_state))
        policies.append(choose_policy(group, "ORACLE_SAFE", None))
        if window == 0:
            policies.append(choose_policy(group, "M3C_STATE_CENTERED_VALUE", m3))
            policies.append(choose_policy(group, "M6_PAIRWISE_RANKING", m6))
        else:
            policies.append(choose_policy(group, "M8_PHYSICS_ADVANTAGE_RESIDUAL", m8))
    policy = pd.DataFrame(policies)
    predictions = pd.DataFrame(prediction_rows)
    policy.to_csv(OUT / "prospective_policy_state_results.csv", index=False)
    predictions.to_csv(OUT / "prospective_model_predictions.csv", index=False)
    return policy, predictions


def deterministic_repeat_audit(rows: pd.DataFrame, predictions: pd.DataFrame,
                               models: FrozenModels) -> dict:
    errors = {"M3C_max_abs_error": 0.0, "M6_max_abs_error": 0.0,
              "M8_max_abs_error": 0.0, "B5_desired_NQ_mismatch_count": 0,
              "B5_distance_max_abs_error": 0.0}
    for (state_id, window), group in rows.groupby(["state_id", "window_ticks"], sort=True):
        group = group.sort_values("candidate_NQ").reset_index(drop=True)
        saved = predictions[(predictions.state_id == state_id) &
                            (predictions.window_ticks == window)].sort_values("candidate_NQ")
        b5_nq, b5_distance, _ = models.b5(group)
        errors["B5_desired_NQ_mismatch_count"] += int(
            not np.all(saved.b5_desired_NQ.to_numpy(float) == b5_nq))
        errors["B5_distance_max_abs_error"] = max(
            errors["B5_distance_max_abs_error"],
            float(np.max(abs(saved.b5_nn_distance.to_numpy(float) - b5_distance))))
        if window == 0:
            errors["M3C_max_abs_error"] = max(errors["M3C_max_abs_error"], float(np.max(abs(
                models.m3c(group) - saved.pred_M3C_STATE_CENTERED_VALUE.to_numpy(float)))))
            errors["M6_max_abs_error"] = max(errors["M6_max_abs_error"], float(np.max(abs(
                models.m6(group) - saved.pred_M6_PAIRWISE_RANKING.to_numpy(float)))))
        else:
            errors["M8_max_abs_error"] = max(errors["M8_max_abs_error"], float(np.max(abs(
                models.m8(group) - saved.pred_M8_PHYSICS_ADVANTAGE_RESIDUAL.to_numpy(float)))))
    errors["pass"] = bool(errors["B5_desired_NQ_mismatch_count"] == 0 and
                          all(errors[name] == 0 for name in ["M3C_max_abs_error",
                              "M6_max_abs_error", "M8_max_abs_error",
                              "B5_distance_max_abs_error"]))
    return errors


def historical_frozen_reproduction(models: FrozenModels) -> dict:
    dataset = pd.read_csv(ROOT / "results/ton_value_learning_i6b2/ton_value_learning_dataset.csv")
    old_predictions = pd.read_csv(
        ROOT / "results/ton_advantage_ranking_i6b3/model_predictions_i6b3.csv")
    keys = ["state_id", "window_ticks", "candidate_NQ"]
    result = {}
    for window, name, function in [
        (0, "M3C_STATE_CENTERED_VALUE", models.m3c),
        (16, "M8_PHYSICS_ADVANTAGE_RESIDUAL", models.m8),
    ]:
        rows = dataset[dataset.window_ticks == window].sort_values(keys).copy()
        old = old_predictions[old_predictions.window_ticks == window].sort_values(keys)
        result[name + "_max_abs_prediction_error"] = float(np.max(abs(
            function(rows) - old["pred_" + name].to_numpy(float))))
    rows = dataset[dataset.window_ticks == 0].sort_values(keys).copy()
    ranking = []
    for _, group in rows.groupby("state_id", sort=True):
        ranking.extend(models.m6(group.sort_values("candidate_NQ")))
    old = old_predictions[old_predictions.window_ticks == 0].sort_values(keys)
    result["M6_PAIRWISE_RANKING_max_abs_prediction_error"] = float(np.max(abs(
        np.asarray(ranking) - old.pred_M6_PAIRWISE_RANKING.to_numpy(float))))
    old_policy = pd.read_csv(
        ROOT / "results/ton_advantage_ranking_i6b3/final_policy_state_results.csv")
    old_policy = old_policy[(old_policy.window_ticks == 0) &
                            (old_policy.model == "B5_NEAREST_NEIGHBOR_TON")].set_index("state_id")
    rows["safe_mask"] = bool_series(rows.safe_mask)
    mismatches = 0
    for state_id, group in rows.groupby("state_id", sort=True):
        group = group.sort_values("candidate_NQ").reset_index(drop=True)
        desired, _, _ = models.b5(group)
        valid = np.where(group.safe_mask.to_numpy(bool) &
                         np.isfinite(group.objective_score.to_numpy(float)))[0]
        selected = (float(group.candidate_NQ.iloc[
            valid[int(np.argmin(abs(group.candidate_NQ.to_numpy(float) - desired)[valid]))]])
                    if len(valid) else math.nan)
        expected = float(old_policy.loc[state_id].selected_NQ)
        mismatches += int(not (math.isnan(selected) and math.isnan(expected)) and selected != expected)
    result["B5_P0_selected_NQ_mismatch_count"] = mismatches
    result["B5_P0_state_count"] = int(rows.state_id.nunique())
    result["pass"] = bool(mismatches == 0 and all(
        result[name] < 1e-12 for name in [
            "M3C_STATE_CENTERED_VALUE_max_abs_prediction_error",
            "M8_PHYSICS_ADVANTAGE_RESIDUAL_max_abs_prediction_error",
            "M6_PAIRWISE_RANKING_max_abs_prediction_error"]))
    return result


def metric_record(group: pd.DataFrame) -> dict:
    valid = group[np.isfinite(group.regret)]
    return {
        "state_count": int(len(group)), "valid_state_count": int(len(valid)),
        "mean_regret": float(valid.regret.mean()) if len(valid) else math.nan,
        "median_regret": float(valid.regret.median()) if len(valid) else math.nan,
        "worst_regret": float(valid.regret.max()) if len(valid) else math.nan,
        "oracle_agreement": float((valid.selected_NQ == valid.oracle_NQ).mean()) if len(valid) else math.nan,
        "mean_selected_objective": float(valid.selected_objective.mean()) if len(valid) else math.nan,
        "mean_gain_vs_fixed46": float((valid.fixed46_objective - valid.selected_objective).mean()) if len(valid) else math.nan,
        "false_safe_count": int(group.false_safe.sum()),
        "abstain_count": int(group.abstain_required.sum()),
    }


def build_metrics(policy: pd.DataFrame) -> tuple[pd.DataFrame, pd.DataFrame]:
    family_rows = []
    for (window, family, model), group in policy.groupby(["window_ticks", "family_id", "policy"], sort=True):
        row = metric_record(group)
        row.update({"window_ticks": int(window), "family_id": family, "policy": model})
        family_rows.append(row)
    policy_family = pd.DataFrame(family_rows)
    policy_family.to_csv(OUT / "prospective_policy_family_metrics.csv", index=False)
    overall_rows = []
    for (window, model), group in policy.groupby(["window_ticks", "policy"], sort=True):
        row = metric_record(group)
        row.update({"window_ticks": int(window), "policy": model})
        overall_rows.append(row)
    overall = pd.DataFrame(overall_rows)
    overall.to_csv(OUT / "prospective_overall_metrics.csv", index=False)
    p0 = policy[policy.window_ticks == 0]
    m3 = p0[p0.policy == "M3C_STATE_CENTERED_VALUE"].set_index("state_id")
    b5 = p0[p0.policy == "B5_NEAREST_NEIGHBOR_TON"].set_index("state_id")
    paired = m3.join(b5[["regret", "selected_NQ"]], rsuffix="_B5")
    paired["DeltaR"] = paired.regret - paired.regret_B5
    primary_rows = []
    for family, group in paired.groupby("family_id", sort=True):
        valid = group[np.isfinite(group.DeltaR)]
        delta = float(valid.DeltaR.mean()) if len(valid) else math.nan
        primary_rows.append({
            "family_id": family, "direction": group.direction.iloc[0],
            "state_count": int(len(group)), "valid_state_count": int(len(valid)),
            "M3C_mean_regret": float(valid.regret.mean()) if len(valid) else math.nan,
            "B5_mean_regret": float(valid.regret_B5.mean()) if len(valid) else math.nan,
            "DeltaR": delta,
            "winner": ("NO_VALID_STATE" if not len(valid) else
                       ("M3C" if delta < -TOL else
                        ("B5" if delta > TOL else "TIE"))),
        })
    primary_family = pd.DataFrame(primary_rows)
    primary_family.to_csv(OUT / "prospective_family_metrics.csv", index=False)
    return primary_family, overall


def exact_sign_diagnostic(delta: np.ndarray) -> dict:
    wins = int(np.sum(delta < -TOL))
    losses = int(np.sum(delta > TOL))
    ties = int(len(delta) - wins - losses)
    n = wins + losses
    p = (sum(math.comb(n, k) for k in range(wins, n + 1)) / (2 ** n)) if n else 1.0
    return {"wins": wins, "ties": ties, "losses": losses,
            "non_tie_family_count": n,
            "one_sided_exact_binomial_p_M3C_better": float(p)}


def primary_statistics(policy: pd.DataFrame, family: pd.DataFrame) -> dict:
    delta_all = family.DeltaR.to_numpy(float)
    delta = delta_all[np.isfinite(delta_all)]
    if len(delta) == 0:
        raise RuntimeError("NO_VALID_PRIMARY_FAMILY_STATISTICS")
    rng = np.random.default_rng(SEED)
    samples = np.empty(BOOTSTRAP_REPS)
    for index in range(BOOTSTRAP_REPS):
        samples[index] = np.mean(rng.choice(delta, size=len(delta), replace=True))
    pd.DataFrame({"bootstrap_mean_family_DeltaR": samples}).to_csv(
        OUT / "prospective_family_bootstrap_samples.csv", index=False)
    p0 = policy[policy.window_ticks == 0]
    m3 = p0[p0.policy == "M3C_STATE_CENTERED_VALUE"].set_index("state_id")
    b5 = p0[p0.policy == "B5_NEAREST_NEIGHBOR_TON"].set_index("state_id")
    paired = m3.join(b5[["regret"]], rsuffix="_B5")
    paired["DeltaR"] = paired.regret - paired.regret_B5
    clusters = {}
    excluded_clusters = []
    for family_id, group in paired.groupby("family_id"):
        values = group.DeltaR.dropna().to_numpy(float)
        if len(values):
            clusters[family_id] = values
        else:
            excluded_clusters.append(family_id)
    rng_cluster = np.random.default_rng(SEED + 1)
    cluster_samples = np.empty(BOOTSTRAP_REPS)
    keys = sorted(clusters)
    if not keys:
        raise RuntimeError("NO_VALID_STATE_CLUSTER_BOOTSTRAP_FAMILY")
    for index in range(BOOTSTRAP_REPS):
        sampled_families = rng_cluster.choice(keys, size=len(keys), replace=True)
        family_means = []
        for key in sampled_families:
            values = clusters[key]
            family_means.append(np.mean(rng_cluster.choice(values, size=len(values), replace=True)))
        cluster_samples[index] = np.mean(family_means)
    pd.DataFrame({"state_cluster_bootstrap_mean_DeltaR": cluster_samples}).to_csv(
        OUT / "prospective_state_cluster_bootstrap_samples.csv", index=False)
    valid = paired[np.isfinite(paired.DeltaR)]
    ci = np.percentile(samples, [2.5, 97.5])
    cluster_ci = np.percentile(cluster_samples, [2.5, 97.5])
    sign = exact_sign_diagnostic(delta)
    result = {
        "schema_version": "i6b4.primary_statistics.v1",
        "primary_independent_unit": "transition family",
        "family_count": int(len(family)),
        "valid_family_count": int(len(delta)),
        "state_count_secondary": int(len(valid)),
        "M3C_overall_mean_regret": float(valid.regret.mean()),
        "B5_overall_mean_regret": float(valid.regret_B5.mean()),
        "overall_DeltaR": float(valid.DeltaR.mean()),
        "mean_family_DeltaR": float(np.mean(delta)),
        "median_family_DeltaR": float(np.median(delta)),
        "best_family_DeltaR": float(np.min(delta)),
        "worst_family_DeltaR": float(np.max(delta)),
        "std_family_DeltaR": float(np.std(delta, ddof=1)),
        "family_win_tie_loss": sign,
        "family_bootstrap": {
            "repetitions": BOOTSTRAP_REPS, "seed": SEED,
            "bootstrap_mean": float(samples.mean()),
            "ci95_low": float(ci[0]), "ci95_high": float(ci[1]),
            "probability_mean_DeltaR_lt_0": float(np.mean(samples < 0)),
        },
        "state_cluster_bootstrap_secondary": {
            "repetitions": BOOTSTRAP_REPS, "seed": SEED + 1,
            "valid_family_count": len(keys),
            "excluded_family_ids_no_valid_state": sorted(excluded_clusters),
            "bootstrap_mean": float(cluster_samples.mean()),
            "ci95_low": float(cluster_ci[0]), "ci95_high": float(cluster_ci[1]),
            "probability_mean_DeltaR_lt_0": float(np.mean(cluster_samples < 0)),
        },
    }
    jwrite(OUT / "prospective_primary_statistics.json", result)
    return result


def paired_secondary(policy: pd.DataFrame, window: int, learned: str,
                     baseline: str) -> dict:
    subset = policy[policy.window_ticks == window]
    left = subset[subset.policy == learned].set_index("state_id")
    right = subset[subset.policy == baseline].set_index("state_id")
    joined = left.join(right[["regret", "selected_NQ"]], rsuffix="_baseline")
    joined["DeltaR"] = joined.regret - joined.regret_baseline
    valid = joined[np.isfinite(joined.DeltaR)]
    return {
        "window_ticks": window, "learned_policy": learned, "baseline_policy": baseline,
        "state_count": int(len(joined)), "valid_state_count": int(len(valid)),
        "learned_mean_regret": float(valid.regret.mean()) if len(valid) else math.nan,
        "baseline_mean_regret": float(valid.regret_baseline.mean()) if len(valid) else math.nan,
        "mean_DeltaR": float(valid.DeltaR.mean()) if len(valid) else math.nan,
        "win_count": int((valid.DeltaR < -TOL).sum()),
        "tie_count": int((abs(valid.DeltaR) <= TOL).sum()),
        "loss_count": int((valid.DeltaR > TOL).sum()),
    }


def correlation_record(x: pd.Series, y: pd.Series) -> dict:
    mask = np.isfinite(x.to_numpy(float)) & np.isfinite(y.to_numpy(float))
    if mask.sum() < 2:
        return {"count": int(mask.sum()), "pearson": math.nan, "spearman": math.nan}
    xx = x.to_numpy(float)[mask]
    yy = y.to_numpy(float)[mask]
    pearson = float(np.corrcoef(xx, yy)[0, 1])
    spearman = float(np.corrcoef(pd.Series(xx).rank().to_numpy(),
                                pd.Series(yy).rank().to_numpy())[0, 1])
    return {"count": int(mask.sum()), "pearson": pearson, "spearman": spearman}


def nn_analysis(policy: pd.DataFrame) -> tuple[pd.DataFrame, dict]:
    rows = []
    for window in [0, 16]:
        subset = policy[policy.window_ticks == window]
        b5 = subset[subset.policy == "B5_NEAREST_NEIGHBOR_TON"].set_index("state_id")
        learned_name = "M3C_STATE_CENTERED_VALUE" if window == 0 else "M8_PHYSICS_ADVANTAGE_RESIDUAL"
        learned = subset[subset.policy == learned_name].set_index("state_id")
        joined = b5.join(learned[["regret", "selected_NQ"]], rsuffix="_learned")
        joined["DeltaR_learned_minus_B5"] = joined.regret_learned - joined.regret
        for state_id, row in joined.iterrows():
            rows.append({
                "state_id": state_id, "family_id": row.family_id,
                "window_ticks": window, "direction": row.direction,
                "nearest_train_distance": row.nearest_train_distance,
                "nearest_train_state_id": row.nearest_train_state_id,
                "B5_selected_NQ": row.selected_NQ,
                "B5_regret": row.regret,
                "learned_policy": learned_name,
                "learned_selected_NQ": row.selected_NQ_learned,
                "learned_regret": row.regret_learned,
                "DeltaR_learned_minus_B5": row.DeltaR_learned_minus_B5,
            })
    analysis = pd.DataFrame(rows)
    analysis.to_csv(OUT / "prospective_nn_distance_analysis.csv", index=False)
    correlations = []
    for window, group in analysis.groupby("window_ticks", sort=True):
        correlations.append({
            "window_ticks": int(window),
            "distance_vs_B5_regret": correlation_record(group.nearest_train_distance, group.B5_regret),
            "distance_vs_learned_regret": correlation_record(group.nearest_train_distance, group.learned_regret),
            "distance_vs_DeltaR": correlation_record(group.nearest_train_distance,
                                                       group.DeltaR_learned_minus_B5),
        })
    report = {"schema_version": "i6b4.nn_distance.v1", "rows": correlations,
              "historical_reference_correlation_d0_logo": 0.963,
              "historical_value_assumed_to_repeat": False}
    return analysis, report


def leakage_audit(observations: pd.DataFrame, models: FrozenModels,
                  immutability: dict) -> dict:
    bank_keys = set(models.bank[FEATURES].astype(str).agg("|".join, axis=1))
    prospective_keys = set(observations[FEATURES].astype(str).agg("|".join, axis=1))
    historical = pd.read_csv(OUT / "historical_transition_family_catalog.csv")
    selected = json.loads((OUT / "prospective_family_selection.json").read_text(encoding="utf-8-sig"))
    historical_triplets = set(zip(historical.initial_load_A, historical.final_load_A,
                                  historical.slew_A_per_us))
    selected_triplets = {(row["initial_load_A"], row["final_load_A"], row["slew_A_per_us"])
                         for row in selected["families"]}
    group_leakage = len(historical_triplets & selected_triplets)
    alias_leakage = len(bank_keys & prospective_keys)
    future_leakage = len(set(FEATURES) & FORBIDDEN)
    prospective_training = int(models.manifest.get("prospective_rows_used_for_training", -1))
    audit = {
        "schema_version": "i6b4.model_inference_audit.v1",
        "inference_only": True, "fit_called": False, "retrain_called": False,
        "scaler_updated": False, "b5_reference_updated": False,
        "prospective_rows_used_for_training": prospective_training,
        "group_leakage": group_leakage, "alias_leakage": alias_leakage,
        "future_leakage": future_leakage,
        "prospective_training_leakage": int(prospective_training != 0),
        "protocol_mutation_count": immutability["protocol_mutation_count"],
        "selection_used_model_predictions": False,
        "selection_used_test_performance": False,
        "selection_used_ood_performance": False,
        "p16_b5_reference_policy": "SAME_FROZEN_P0_TRAIN_BANK_NO_REFIT",
        "pass": bool(group_leakage == alias_leakage == future_leakage == 0 and
                     prospective_training == 0 and immutability["protocol_mutation_count"] == 0),
    }
    jwrite(OUT / "prospective_model_inference_audit.json", audit)
    return audit


def representative_state(group: pd.DataFrame) -> str:
    target = float(group.nearest_train_distance.median())
    ordered = group.assign(distance_to_median=abs(group.nearest_train_distance - target)).sort_values(
        ["distance_to_median", "state_id"])
    return str(ordered.iloc[0].state_id)


def build_candidate_and_waveform_plans(policy: pd.DataFrame, predictions: pd.DataFrame,
                                       nn: pd.DataFrame) -> None:
    curve_states = []
    p0nn = nn[nn.window_ticks == 0]
    for family, group in p0nn.groupby("family_id", sort=True):
        ordered = group.sort_values(["nearest_train_distance", "state_id"]).reset_index(drop=True)
        for quantile, label in [(0.25, "LOWER_DISTANCE"), (0.75, "UPPER_DISTANCE")]:
            target = float(ordered.nearest_train_distance.quantile(quantile))
            row = ordered.assign(delta=abs(ordered.nearest_train_distance - target)).sort_values(
                ["delta", "state_id"]).iloc[0]
            curve_states.append({"family_id": family, "state_id": row.state_id,
                                 "selection_role": label,
                                 "selection_basis": "FROZEN_NN_DISTANCE_QUANTILE"})
    curve_manifest = pd.DataFrame(curve_states).drop_duplicates(["state_id"])
    curve = predictions[(predictions.window_ticks == 0) &
                        predictions.state_id.isin(curve_manifest.state_id)].merge(
                            curve_manifest, on=["family_id", "state_id"], how="left")
    p0policy = policy[policy.window_ticks == 0]
    selections = p0policy.pivot(index="state_id", columns="policy", values="selected_NQ")
    curve = curve.merge(selections, left_on="state_id", right_index=True, how="left")
    curve.to_csv(OUT / "prospective_candidate_curve_data.csv", index=False)

    policy_rows = []
    for family, group in p0nn.groupby("family_id", sort=True):
        state_id = representative_state(group)
        subset = policy[(policy.state_id == state_id) & (policy.window_ticks == 0)]
        for name in ["FIXED46", "B5_NEAREST_NEIGHBOR_TON",
                     "M3C_STATE_CENTERED_VALUE", "ORACLE_SAFE"]:
            row = subset[subset.policy == name].iloc[0]
            abstain = bool(row.abstain_required)
            policy_rows.append({"waveform_group": f"{family}_P0", "family_id": family,
                                "state_id": state_id, "window_ticks": 0,
                                "policy": name,
                                "candidate_NQ": BASELINE if abstain else int(row.selected_NQ),
                                "policy_selected_NQ": None if abstain else int(row.selected_NQ),
                                "abstain_required": int(abstain),
                                "waveform_execution_role": (
                                    "ABSTAIN_DIAGNOSTIC_FALLBACK_FIXED46" if abstain
                                    else "SELECTED_ROBUST_SAFE_ACTION"),
                                "representative_selection": "MEDIAN_FROZEN_NN_DISTANCE"})
    for family in ["PF02", "PF05"]:
        group = nn[(nn.window_ticks == 16) & (nn.family_id == family)]
        state_id = representative_state(group)
        subset = policy[(policy.state_id == state_id) & (policy.window_ticks == 16)]
        for name in ["FIXED46", "B5_NEAREST_NEIGHBOR_TON",
                     "M8_PHYSICS_ADVANTAGE_RESIDUAL", "ORACLE_SAFE"]:
            row = subset[subset.policy == name].iloc[0]
            abstain = bool(row.abstain_required)
            policy_rows.append({"waveform_group": f"{family}_P16", "family_id": family,
                                "state_id": state_id, "window_ticks": 16,
                                "policy": name,
                                "candidate_NQ": BASELINE if abstain else int(row.selected_NQ),
                                "policy_selected_NQ": None if abstain else int(row.selected_NQ),
                                "abstain_required": int(abstain),
                                "waveform_execution_role": (
                                    "ABSTAIN_DIAGNOSTIC_FALLBACK_FIXED46" if abstain
                                    else "SELECTED_ROBUST_SAFE_ACTION"),
                                "representative_selection": "MEDIAN_FROZEN_NN_DISTANCE"})
    policy_manifest = pd.DataFrame(policy_rows)
    policy_manifest.to_csv(OUT / "prospective_waveform_policy_manifest.csv", index=False)
    plan_rows = []
    for key, group in policy_manifest.groupby(["family_id", "state_id", "window_ticks", "candidate_NQ"], sort=True):
        plan_rows.append({"pair_id": f"{key[1]}_W{int(key[2]):03d}_NQ{int(key[3]):02d}",
                          "family_id": key[0], "state_id": key[1],
                          "window_ticks": int(key[2]), "candidate_NQ": int(key[3]),
                          "policy_labels": ";".join(sorted(group.policy.astype(str))),
                          "waveform_groups": ";".join(sorted(group.waveform_group.astype(str)))})
    pd.DataFrame(plan_rows).to_csv(OUT / "prospective_waveform_plan.csv", index=False)


def secondary_statistics(policy: pd.DataFrame, nn_report: dict) -> dict:
    result = {
        "schema_version": "i6b4.secondary_statistics.v1",
        "P16_M8_vs_B5": paired_secondary(policy, 16, "M8_PHYSICS_ADVANTAGE_RESIDUAL",
                                           "B5_NEAREST_NEIGHBOR_TON"),
        "P0_M6_vs_B5": paired_secondary(policy, 0, "M6_PAIRWISE_RANKING",
                                          "B5_NEAREST_NEIGHBOR_TON"),
        "P0_M3C_vs_Fixed46": paired_secondary(policy, 0, "M3C_STATE_CENTERED_VALUE",
                                                "FIXED46"),
        "P0_M3C_vs_P16_M8": None,
        "nn_distance": nn_report,
    }
    p0 = policy[(policy.window_ticks == 0) & (policy.policy == "M3C_STATE_CENTERED_VALUE")].set_index("state_id")
    p16 = policy[(policy.window_ticks == 16) & (policy.policy == "M8_PHYSICS_ADVANTAGE_RESIDUAL")].set_index("state_id")
    joined = p0.join(p16[["regret", "selected_NQ"]], rsuffix="_P16")
    joined["DeltaR_P0_minus_P16"] = joined.regret - joined.regret_P16
    valid = joined[np.isfinite(joined.DeltaR_P0_minus_P16)]
    result["P0_M3C_vs_P16_M8"] = {
        "state_count": int(len(joined)), "valid_state_count": int(len(valid)),
        "P0_mean_regret": float(valid.regret.mean()),
        "P16_mean_regret": float(valid.regret_P16.mean()),
        "mean_DeltaR_P0_minus_P16": float(valid.DeltaR_P0_minus_P16.mean()),
        "P0_latency_ns": 0.0, "P16_latency_ns": 16 / 240e6 * 1e9,
    }
    jwrite(OUT / "prospective_secondary_statistics.json", result)
    return result


def analyze() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    FIG.mkdir(parents=True, exist_ok=True)
    protocol = load_protocol()
    immutability = protocol_immutability()
    matrix, matrix_report = validate_matrix()
    observations, observation_report = load_observations()
    safety_rows, safety = safety_closure(matrix, observations)
    models = FrozenModels()
    inference = leakage_audit(observations, models, immutability)
    policy, predictions = evaluate_models(safety_rows, models)
    inference["deterministic_repeat"] = deterministic_repeat_audit(
        safety_rows, predictions, models)
    inference["historical_frozen_reproduction"] = historical_frozen_reproduction(models)
    inference["frozen_model_archive_sha256"] = models.manifest[
        "model_parameter_archive_sha256"]
    inference["frozen_b5_reference_sha256"] = sha(
        OUT / "frozen_b5_reference_i6b4.csv")
    inference["pass"] = bool(inference["pass"] and
                             inference["deterministic_repeat"]["pass"] and
                             inference["historical_frozen_reproduction"]["pass"])
    jwrite(OUT / "prospective_model_inference_audit.json", inference)
    family, overall = build_metrics(policy)
    primary = primary_statistics(policy, family)
    nn, nn_report = nn_analysis(policy)
    secondary = secondary_statistics(policy, nn_report)
    build_candidate_and_waveform_plans(policy, predictions, nn)

    criteria = {
        "false_safe_zero": safety["false_safe_count"] == 0,
        "all_six_families_have_valid_primary_states": bool(
            len(family) == 6 and (family.valid_state_count > 0).all()),
        "family_wins_at_least_4_of_6": primary["family_win_tie_loss"]["wins"] >= 4,
        "overall_m3c_mean_regret_lt_b5": primary["M3C_overall_mean_regret"] < primary["B5_overall_mean_regret"] - TOL,
        "worst_family_delta_r_le_0p05": primary["worst_family_DeltaR"] <= 0.05 + TOL,
        "all_leakage_zero": all(inference[name] == 0 for name in [
            "group_leakage", "alias_leakage", "future_leakage", "prospective_training_leakage"]),
        "protocol_mutation_zero": immutability["protocol_mutation_count"] == 0,
    }
    if not criteria["all_six_families_have_valid_primary_states"]:
        science = "INCONCLUSIVE"
        first_science = "PRIMARY_FAMILY_HAS_NO_VALID_STATE"
    elif safety["false_safe_count"] != 0:
        science = "PROSPECTIVE_SAFETY_MODEL_FAIL"
        first_science = "FALSE_SAFE_COUNT_NONZERO"
    elif not criteria["overall_m3c_mean_regret_lt_b5"]:
        science = "NO_PROSPECTIVE_GAIN_OVER_B5"
        first_science = "OVERALL_M3C_REGRET_NOT_BELOW_B5"
    elif not criteria["family_wins_at_least_4_of_6"]:
        science = "PROSPECTIVE_GAIN_NOT_GROUP_ROBUST"
        first_science = "FEWER_THAN_4_OF_6_FAMILY_WINS"
    elif not criteria["worst_family_delta_r_le_0p05"]:
        science = "PROSPECTIVE_GAIN_NOT_GROUP_ROBUST"
        first_science = "WORST_FAMILY_DEGRADATION_EXCEEDS_0P05"
    elif not criteria["all_leakage_zero"] or not criteria["protocol_mutation_zero"]:
        science = "INCONCLUSIVE"
        first_science = ("LEAKAGE_GATE_FAIL" if not criteria["all_leakage_zero"]
                         else "PROTOCOL_MUTATION_NONZERO")
    elif all(criteria.values()):
        science = "PROSPECTIVE_GROUP_ROBUST_GAIN"
        first_science = "NONE"
    else:
        science = "STATISTICALLY_INCONCLUSIVE"
        first_science = next(name for name, passed in criteria.items() if not passed)
    summary = {
        "schema_version": "i6b4.summary.v1",
        "execution_status": "ANALYSIS_PASS_PENDING_WAVEFORMS_REGRESSION",
        "scientific_status": science,
        "first_execution_failure": "NONE",
        "first_scientific_failure": first_science,
        "branch": git("branch", "--show-current"),
        "start_head": protocol["scientific_payload"]["base_commit"],
        "protocol_commit_sha": immutability["protocol_commit_sha"],
        "analysis_head": git("rev-parse", "HEAD"),
        "protocol_mutation_count": immutability["protocol_mutation_count"],
        "matrix": matrix_report, "observation": observation_report,
        "safety": safety, "inference_audit": inference,
        "primary": primary, "secondary": secondary,
        "pre_registered_success_criteria": criteria,
        "learning_gt_deterministic_rule_claim": science == "PROSPECTIVE_GROUP_ROBUST_GAIN",
        "waveform_validation_pass": False, "figure_count": 0,
        "full_regression_pass": False, "protected_diff_count": None,
        "sha_verify_pass": False, "commit_artifact_verify_pass": False,
        "pass": False,
    }
    jwrite(OUT / "ton_prospective_validation_summary.json", summary)
    print("I6B4_POSTPROCESS_ANALYSIS_PASS=1")


def report() -> None:
    summary_path = OUT / "ton_prospective_validation_summary.json"
    require_file(summary_path)
    summary = json.loads(summary_path.read_text(encoding="utf-8-sig"))
    family = pd.read_csv(OUT / "prospective_family_metrics.csv")
    selection = json.loads((OUT / "prospective_family_selection.json").read_text(encoding="utf-8-sig"))
    frozen = json.loads((OUT / "frozen_model_manifest_i6b4.json").read_text(encoding="utf-8-sig"))
    waveform_summary_path = OUT / "prospective_waveform_summary.json"
    waveform = (json.loads(waveform_summary_path.read_text(encoding="utf-8-sig"))
                if waveform_summary_path.is_file() else {"pass": False})
    regression_path = OUT / "final_full_regression_i6b4.json"
    regression = (json.loads(regression_path.read_text(encoding="utf-8-sig"))
                  if regression_path.is_file() else {})
    figure_paths = sorted(FIG.glob("*.png"))
    waveform_manifest_path = OUT / "prospective_waveform_manifest.csv"
    waveform_manifest = (pd.read_csv(waveform_manifest_path)
                         if waveform_manifest_path.is_file() else pd.DataFrame())
    summary["waveform_validation_pass"] = bool(waveform.get("pass"))
    summary["real_waveform_group_count"] = int(waveform.get("waveform_group_count", 0))
    summary["figure_count"] = len(figure_paths)
    summary["full_regression_pass"] = bool(regression.get("FULL_REGRESSION_PASS") == 1)
    summary["full_regression_run_count_this_stage"] = int(regression.get("run_count_this_stage", 0))
    summary["pass"] = bool(summary["waveform_validation_pass"] and len(figure_paths) >= 19 and
                           summary["full_regression_pass"] and
                           summary["protocol_mutation_count"] == 0)
    summary["execution_status"] = "PASS" if summary["pass"] else "IN_PROGRESS"
    jwrite(summary_path, summary)
    lines = [
        "# i6B-4 预注册式独立负载转换族前瞻验证报告", "",
        f"- execution_status: `{summary['execution_status']}`",
        f"- scientific_status: `{summary['scientific_status']}`",
        f"- first_scientific_failure: `{summary['first_scientific_failure']}`",
        f"- protocol_mutation_count: `{summary['protocol_mutation_count']}`", "",
        "## 冻结 Protocol", "",
        f"历史 family `{selection['historical_family_count']}` 个，候选 `{selection['candidate_family_count']}` 个，正式 prospective family `{selection['selected_family_count']}` 个。选择过程未读取模型预测、TEST 或 OOD 性能。", "",
        "| family | direction | initial A | final A | amplitude A | slew A/us |", "|---|---|---:|---:|---:|---:|",
    ]
    for row in selection["families"]:
        lines.append(f"| {row['family_id']} | {row['direction']} | {row['initial_load_A']} | {row['final_load_A']} | {row['amplitude_A']} | {row['slew_A_per_us']} |")
    model_rows = {row["model_name"]: row for row in frozen["models"]}
    m3c = model_rows["M3C_STATE_CENTERED_VALUE"]
    b5_model = model_rows["B5_NEAREST_NEIGHBOR_TON"]
    lines += ["", "## Frozen Model", "",
              f"- P0 primary: `{m3c['model_name']}`",
              f"- training states/groups: `{m3c['training_state_count']}/{m3c['training_group_count']}`",
              f"- feature/hyperparameter/parameter SHA: `{m3c['feature_manifest_sha256']}` / `{m3c['hyperparameter_sha256']}` / `{m3c['parameter_sha256']}`",
              f"- B5 frozen reference count: `{b5_model['reference_count']}`",
              f"- prospective rows used for training: `{summary['inference_audit']['prospective_rows_used_for_training']}`", "",
              "## 真实仿真矩阵", "",
              f"- states: `{summary['matrix']['state_count']}`",
              f"- P0/P16/completed pairs: `{summary['matrix']['p0_pair_count']}/{summary['matrix']['p16_pair_count']}/{summary['matrix']['completed_pair_count']}`",
              f"- smoke pairs: `{summary['matrix']['smoke_pair_count']}`",
              f"- matrix elapsed: `{summary['matrix']['matrix_elapsed_s_total']:.3f} s`",
              f"- resume count / reused cases: `{summary['matrix']['resume_count']}/{summary['matrix']['case_reuse_count']}`", ""]
    lines += ["", "## Primary: P0 M3C vs P0 B5", "",
              "| family | M3C regret | B5 regret | DeltaR | winner |", "|---|---:|---:|---:|---|"]
    for _, row in family.iterrows():
        lines.append(f"| {row.family_id} | {row.M3C_mean_regret:.9g} | {row.B5_mean_regret:.9g} | {row.DeltaR:.9g} | {row.winner} |")
    primary = summary["primary"]
    boot = primary["family_bootstrap"]
    sign = primary["family_win_tie_loss"]
    lines += ["", f"- family W/T/L: `{sign['wins']}/{sign['ties']}/{sign['losses']}`",
              f"- overall DeltaR: `{primary['overall_DeltaR']:.9g}`",
              f"- mean/median family DeltaR: `{primary['mean_family_DeltaR']:.9g}` / `{primary['median_family_DeltaR']:.9g}`",
              f"- best/worst family DeltaR: `{primary['best_family_DeltaR']:.9g}` / `{primary['worst_family_DeltaR']:.9g}`",
              f"- family bootstrap 95% CI: `[{boot['ci95_low']:.9g}, {boot['ci95_high']:.9g}]`",
              f"- P(mean DeltaR < 0): `{boot['probability_mean_DeltaR_lt_0']:.6f}`",
              f"- exact sign/binomial p: `{sign['one_sided_exact_binomial_p_M3C_better']:.6f}`", "",
              "## Secondary", "",
              f"- P16 M8 vs B5 mean DeltaR: `{summary['secondary']['P16_M8_vs_B5']['mean_DeltaR']:.9g}`",
              f"- P0 M6 vs B5 mean DeltaR: `{summary['secondary']['P0_M6_vs_B5']['mean_DeltaR']:.9g}`",
              f"- P0 M3C vs Fixed46 mean DeltaR: `{summary['secondary']['P0_M3C_vs_Fixed46']['mean_DeltaR']:.9g}`",
              f"- P0 M3C vs P16 M8 mean DeltaR: `{summary['secondary']['P0_M3C_vs_P16_M8']['mean_DeltaR_P0_minus_P16']:.9g}`", "",
              "## 安全与泄漏", "",
              f"- false-safe: `{summary['safety']['false_safe_count']}`",
              f"- ABSTAIN states: `{summary['safety']['abstain_state_count']}`",
              f"- shoot-through/min-off/dead-time/interface/XZ: `{summary['safety']['shoot_through_count']}/{summary['safety']['min_off_violation_count']}/{summary['safety']['dead_time_violation_count']}/{summary['safety']['interface_bypass_count']}/{summary['safety']['unknown_count']}`",
              f"- group/alias/future/training leakage: `{summary['inference_audit']['group_leakage']}/{summary['inference_audit']['alias_leakage']}/{summary['inference_audit']['future_leakage']}/{summary['inference_audit']['prospective_training_leakage']}`", "",
              "| window | family | false-safe | shoot | min-off | dead-time | bypass | X/Z |",
              "|---:|---|---:|---:|---:|---:|---:|---:|"]
    for row in summary["safety"]["by_window_direction_family"]:
        lines.append(f"| {row['window_ticks']} | {row['family_id']} | {row['false_safe_count']} | {row['shoot_through_count']} | {row['min_off_violation_count']} | {row['dead_time_violation_count']} | {row['interface_bypass_count']} | {row['unknown_count']} |")
    lines += ["", "## 预注册成功判据", ""]
    for name, passed in summary["pre_registered_success_criteria"].items():
        lines.append(f"- {name}: `{str(bool(passed)).lower()}`")
    lines += ["",
              "## 真实波形与图", "",
              f"真实波形组 `{summary.get('real_waveform_group_count', 0)}`，PNG `{summary['figure_count']}`。波形比较包含 Fixed46、B5、学习策略和 Oracle；动作重合在图例中合并标注。", "",
              "波形组：" + (", ".join(sorted(waveform_manifest.waveform_group.unique()))
                          if not waveform_manifest.empty else "PENDING"), "",
              "## 最终完整回归", "",
              f"- FULL_REGRESSION_PASS: `{int(summary['full_regression_pass'])}`",
              f"- run count this stage: `{summary.get('full_regression_run_count_this_stage', 0)}`"]
    if regression.get("checks"):
        checks = regression["checks"]
        lines += [f"- Q high/low: `{checks['q_high_ticks']}/{checks['q_low_ticks']}`",
                  f"- native/RTL mismatch and X/Z: `{checks['native_rtl_total_mismatches']}/{checks['native_rtl_unknown_count']}`",
                  f"- joint cosim mismatch and X/Z: `{checks['joint_cosim_total_mismatches']}/{checks['joint_cosim_unknown_count']}`",
                  f"- closed-loop Q/internal mismatch: `{checks['closed_loop_q_mismatch']}/{checks['closed_loop_internal_mismatch']}`",
                  f"- Vout/phase-current max diff: `{checks['closed_loop_vout_max_delta_mV']} mV / {checks['closed_loop_phase_current_max_delta_A']} A`", ""]
    lines += [
              "## 本阶段证明了什么", "",
              f"按预注册 family 级判据，本阶段科学状态为 `{summary['scientific_status']}`。只有该状态为 `PROSPECTIVE_GROUP_ROBUST_GAIN` 时，才声明学习策略在独立 transition families 上优于确定性 B5。", "",
              "## 本阶段没有证明什么", "",
              "本阶段不证明 deployable trigger、OOD 自动动作、器件失配鲁棒性或在线自适应；trigger 仍为 `ORACLE_ALIGNED_DIAGNOSTIC`，prospective 数据未参与训练或安全 UCB 重标定。", "",
              "## 是否应继续扩大 AI", "",
              "若预注册 family 级成功判据未全部满足，应停止增加模型复杂度，优先增加真正独立的 transition families 或解决可部署触发器；若全部满足，也应先做部署触发器与额外外部 family 复现，而不是直接扩大网络。", ""]
    (OUT / "TON_PROSPECTIVE_VALIDATION_REPORT_I6B4.md").write_text("\n".join(lines), encoding="utf-8")
    print("I6B4_POSTPROCESS_REPORT_PASS=1")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--stage", choices=["analyze", "report", "all"], default="all")
    args = parser.parse_args()
    if args.stage in ("analyze", "all"):
        analyze()
    if args.stage in ("report", "all"):
        report()


if __name__ == "__main__":
    main()
