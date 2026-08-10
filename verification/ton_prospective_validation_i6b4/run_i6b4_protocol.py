#!/usr/bin/env python3
"""Freeze the i6B-4 prospective scientific protocol before simulation.

This phase reads only frozen i6A..i6B-3 evidence.  It never reads model
predictions for family selection and never launches Simulink or Vivado.
"""
from __future__ import annotations

import argparse
import io
import hashlib
import json
import math
import subprocess
import zipfile
from pathlib import Path

import numpy as np
import pandas as pd


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUT = ROOT / "results" / "ton_prospective_validation_i6b4"
BASE = "a270a52e1ee4a66dc879df5e596b0ab4250b7a2d"
BRANCH = "research/ton-prospective-validation-i6b4"
SEED = 20260810
CODEBOOK = np.array([28, 32, 36, 40, 44, 46, 48, 50, 52, 54], dtype=float)
BASELINE = 46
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
TOL = 1e-12


def sha_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest().upper()


def canonical_bytes(value) -> bytes:
    return json.dumps(value, ensure_ascii=False, sort_keys=True,
                      separators=(",", ":"), allow_nan=False).encode("utf-8")


def sha_value(value) -> str:
    return hashlib.sha256(canonical_bytes(value)).hexdigest().upper()


def write_json(path: Path, value) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2,
                               allow_nan=False) + "\n", encoding="utf-8")


def git(*args: str) -> str:
    return subprocess.check_output(["git", *args], cwd=ROOT, text=True,
                                   encoding="utf-8").strip()


def audit_git() -> None:
    if git("branch", "--show-current") != BRANCH:
        raise RuntimeError("i6B-4 protocol must be frozen on the dedicated branch")
    if git("rev-parse", "HEAD") != BASE:
        raise RuntimeError("Phase A must start exactly from the frozen i6B-3 commit")
    if git("status", "--porcelain"):
        # The script itself may be untracked while first executed.  Reject only
        # changes outside the two authorized i6B-4 directories.
        changed = git("status", "--porcelain").splitlines()
        bad = [x for x in changed if "verification/ton_prospective_validation_i6b4/" not in x
               and "results/ton_prospective_validation_i6b4/" not in x]
        if bad:
            raise RuntimeError(f"Protected working tree changes: {bad}")


def historical_catalog() -> pd.DataFrame:
    state_path = ROOT / "results/ton_code_only_vivado_cosim_i6a/ton_state_catalog.csv"
    matrix_path = ROOT / "results/ton_post_trigger_i6b1/post_trigger_state_action_matrix.csv"
    stage_files = {
        "i6A": state_path,
        "i6B-0": ROOT / "results/ton_value_learning_i6b/ton_causal_identifiability_summary_i6b.json",
        "i6B-1": matrix_path,
        "i6B-2": ROOT / "results/ton_value_learning_i6b2/ton_value_learning_dataset.csv",
        "i6B-3": ROOT / "results/ton_advantage_ranking_i6b3/advantage_training_dataset.csv",
    }
    missing = [str(p.relative_to(ROOT)) for p in stage_files.values() if not p.is_file()]
    if missing:
        raise RuntimeError(f"Missing frozen historical evidence: {missing}")
    states = pd.read_csv(state_path)
    matrix = pd.read_csv(matrix_path)
    state_split = matrix[["state_id", "split"]].drop_duplicates()
    states = states.merge(state_split, on="state_id", how="left", validate="one_to_one")
    keys = ["transition_group", "initial_load_A", "final_load_A", "slew_A_per_us", "direction", "split"]
    rows = []
    for key, group in states.groupby(keys, sort=True, dropna=False):
        transition, initial, final, slew, direction, split = key
        rows.append({
            "historical_family_id": f"H_{transition}_R{int(round(slew)):03d}",
            "transition_group": transition,
            "initial_load_A": float(initial),
            "final_load_A": float(final),
            "direction": direction,
            "amplitude_A": abs(float(final) - float(initial)),
            "slew_A_per_us": float(slew),
            "state_count": int(group.state_id.nunique()),
            "split": split,
            "source_stage": ";".join(stage_files.keys()),
            "used_for_training": bool(split == "TRAIN"),
            "used_for_test": bool(split == "TEST_HELD_OUT"),
            "used_for_ood": bool(split == "OOD"),
        })
    catalog = pd.DataFrame(rows).sort_values(
        ["initial_load_A", "final_load_A", "slew_A_per_us"]).reset_index(drop=True)
    if len(catalog) != 14 or not (catalog.state_count == 14).all():
        raise RuntimeError("Historical complete-triple catalog is not 14 families x 14 states")
    catalog.to_csv(OUT / "historical_transition_family_catalog.csv", index=False)
    return catalog


def candidate_pool(catalog: pd.DataFrame) -> pd.DataFrame:
    historical = {
        (round(r.initial_load_A, 9), round(r.final_load_A, 9), round(r.slew_A_per_us, 9))
        for r in catalog.itertuples(index=False)
    }
    loads = np.arange(10.0, 100.0 + TOL, 5.0)
    slews = np.arange(10.0, 100.0 + TOL, 5.0)
    rows = []
    for initial in loads:
        for final in loads:
            if initial == final:
                continue
            amplitude = abs(final - initial)
            if amplitude < 20 or amplitude > 60:
                continue
            direction = "UP" if final > initial else "DOWN"
            for slew in slews:
                triple = (round(initial, 9), round(final, 9), round(slew, 9))
                if triple in historical:
                    continue
                rows.append({
                    "candidate_id": f"C_{direction[0]}{int(initial):03d}_{int(final):03d}_R{int(slew):03d}",
                    "initial_load_A": initial,
                    "final_load_A": final,
                    "direction": direction,
                    "amplitude_A": amplitude,
                    "slew_A_per_us": slew,
                    "historical_complete_triple_match": False,
                    "physical_load_range_pass": True,
                    "minimum_amplitude_pass": True,
                    "selection_eligible": True,
                })
    pool = pd.DataFrame(rows).sort_values(
        ["direction", "initial_load_A", "final_load_A", "slew_A_per_us"]
    ).reset_index(drop=True)
    pool.to_csv(OUT / "prospective_family_candidate_pool.csv", index=False)
    return pool


def select_families(pool: pd.DataFrame) -> pd.DataFrame:
    # Targets are physical strata anchors, not outputs from M3C, B5, TEST, or OOD.
    strata = [
        ("PF01", "UP", 15, 40, 20, (10, 25), (20, 30), (15, 35)),
        ("PF02", "UP", 35, 75, 70, (25, 45), (35, 45), (60, 80)),
        ("PF03", "UP", 40, 95, 35, (35, 55), (50, 60), (25, 45)),
        ("PF04", "DOWN", 40, 15, 85, (35, 55), (20, 30), (80, 95)),
        ("PF05", "DOWN", 75, 35, 20, (65, 85), (35, 45), (15, 35)),
        ("PF06", "DOWN", 95, 40, 70, (85, 100), (50, 60), (60, 80)),
    ]
    selected = []
    used = set()
    for family_id, direction, ti, tf, ts, initial_band, amplitude_band, slew_band in strata:
        subset = pool[
            (pool.direction == direction)
            & pool.initial_load_A.between(*initial_band)
            & pool.amplitude_A.between(*amplitude_band)
            & pool.slew_A_per_us.between(*slew_band)
        ].copy()
        subset = subset[~subset.candidate_id.isin(used)]
        if subset.empty:
            raise RuntimeError(f"No candidate for stratum {family_id}")
        subset["selection_distance"] = (
            ((subset.initial_load_A - ti) / 5.0) ** 2
            + ((subset.final_load_A - tf) / 5.0) ** 2
            + ((subset.slew_A_per_us - ts) / 5.0) ** 2
        )
        row = subset.sort_values(
            ["selection_distance", "initial_load_A", "final_load_A", "slew_A_per_us", "candidate_id"]
        ).iloc[0].to_dict()
        used.add(row["candidate_id"])
        row.update({
            "family_id": family_id,
            "transition_group": f"P_{family_id}_{direction[0]}{int(row['initial_load_A']):03d}_{int(row['final_load_A']):03d}_R{int(row['slew_A_per_us']):03d}",
            "selection_stratum": f"{direction}_I{initial_band[0]}-{initial_band[1]}_A{amplitude_band[0]}-{amplitude_band[1]}_R{slew_band[0]}-{slew_band[1]}",
        })
        selected.append(row)
    selection = pd.DataFrame(selected).sort_values("family_id").reset_index(drop=True)
    if len(selection) != 6 or (selection.direction == "UP").sum() != 3 or (selection.direction == "DOWN").sum() != 3:
        raise RuntimeError("Prospective family direction coverage is invalid")
    payload = {
        "schema_version": "i6b4.family_selection.v1",
        "random_seed": SEED,
        "selection_rule": "deterministic stratified nearest-anchor over physical candidate grid",
        "selection_deterministic": True,
        "selection_used_model_predictions": False,
        "selection_used_existing_test_performance": False,
        "selection_used_test_performance": False,
        "selection_used_ood_performance": False,
        "historical_family_count": 14,
        "candidate_family_count": int(len(pool)),
        "selected_family_count": 6,
        "families": selection[[
            "family_id", "transition_group", "direction", "initial_load_A",
            "final_load_A", "amplitude_A", "slew_A_per_us", "selection_stratum",
            "selection_distance"
        ]].to_dict(orient="records"),
    }
    write_json(OUT / "prospective_family_selection.json", payload)
    return selection


def build_state_catalog(selection: pd.DataFrame) -> pd.DataFrame:
    source = pd.read_csv(ROOT / "results/ton_code_only_vivado_cosim_i6a/ton_state_catalog.csv")
    template = source[(source.transition_group == "T020_080") & (source.slew_A_per_us == 50)].copy()
    template = template.sort_values("snapshot_case_id")
    if len(template) != 14:
        raise RuntimeError("Expected exactly 14 frozen snapshot suffix templates")
    rows = []
    for family in selection.itertuples(index=False):
        for t in template.itertuples(index=False):
            row = t._asdict()
            suffix = str(t.snapshot_case_id).split("_", 1)[1]
            load_token = f"L{int(round(family.initial_load_A)):03d}_{suffix}"
            row.update({
                "state_id": f"STATE_{family.transition_group}_{load_token}",
                "base_case_id": f"{family.transition_group}_{load_token}",
                "group_id": f"{load_token}__{family.transition_group}",
                "transition_group": family.transition_group,
                "transition_id": family.transition_group,
                "direction": family.direction,
                "initial_load_A": family.initial_load_A,
                "final_load_A": family.final_load_A,
                "slew_A_per_us": family.slew_A_per_us,
                "snapshot_case_id": load_token,
                "event_start_s": 2e-6,
                "ramp_end_s": 2e-6 + family.amplitude_A / (family.slew_A_per_us * 1e6),
                "stop_time_s": 32e-6,
                "event_start_absolute_s": float(t.snapshot_absolute_time_s) + 2e-6,
                "ramp_end_absolute_s": float(t.snapshot_absolute_time_s) + 2e-6
                                           + family.amplitude_A / (family.slew_A_per_us * 1e6),
                "simulation_stop_time_s": float(t.snapshot_absolute_time_s) + 32e-6,
                "operating_mode": "DCM" if family.initial_load_A <= 20 else (
                    "BCM" if family.initial_load_A <= 30 else "CCM"),
                "architecture_LB_mV": 0.0,
                "physics_LB_mV": 0.0,
                "controllable_residual_mV": 0.0,
                "source_snapshot_content_hash": "I6B4_PROSPECTIVE_PENDING",
                "source_snapshot_request_hash": "I6B4_PROSPECTIVE_PENDING",
                "bound_interpolation_method": "I6B4_REAL_VIVADO_PROSPECTIVE",
                "event_evidence_hash": sha_value({"family": family.family_id, "suffix": suffix}),
                "family_id": family.family_id,
                "split": "PROSPECTIVE_TEST",
                "direction_code": 1 if family.direction == "UP" else -1,
            })
            rows.append(row)
    states = pd.DataFrame(rows).sort_values(["family_id", "snapshot_case_id"]).reset_index(drop=True)
    if len(states) != 84 or states.state_id.nunique() != 84:
        raise RuntimeError("Prospective state catalog must contain 84 unique states")
    if not (states.groupby("family_id").state_id.nunique() == 14).all():
        raise RuntimeError("Each prospective family must contain 14 states")
    states.to_csv(OUT / "prospective_state_catalog.csv", index=False)
    return states


def standardizer(x: np.ndarray):
    mu = x.mean(axis=0)
    sd = x.std(axis=0, ddof=1)
    sd[~np.isfinite(sd) | (sd < 1e-12)] = 1.0
    return mu, sd


def ridge(basis: np.ndarray, target: np.ndarray, lam: float,
          penalize_intercept: bool = True):
    penalty = np.eye(basis.shape[1])
    if not penalize_intercept:
        penalty[0, 0] = 0
    normal = basis.T @ basis + lam * penalty
    rhs = basis.T @ target
    try:
        beta = np.linalg.solve(normal, rhs)
    except np.linalg.LinAlgError:
        beta = np.linalg.pinv(normal) @ rhs
    return beta, float(np.linalg.cond(normal))


def action_scale(action):
    return (np.asarray(action, float) - BASELINE) / (CODEBOOK.max() - CODEBOOK.min())


def value_basis(z, action):
    a = action_scale(action)[:, None]
    return np.column_stack([np.ones(len(z)), z, a, a * a, z * a, z * a * a])


def physics_raw(x, action):
    ix = {name: i for i, name in enumerate(FEATURES)}
    get = lambda name: x[:, ix[name]]
    direction = get("direction_code")
    verr = get("Vout_error_counts_at_decision")
    load = get("causal_load_estimate_counts") / 205
    iave = get("iave_counts_at_decision") / 205
    pmax = get("phase_current_max_counts_at_decision") / 205
    imbalance = get("current_imbalance_counts_at_decision") / 205
    ton = np.asarray(action) / 240e6
    delta_i = 11 * ton / 200e-9
    delta_i_baseline = 11 * ((np.asarray(action) - BASELINE) / 240e6) / 200e-9
    mismatch = load - iave
    projected = np.maximum(pmax + np.maximum(direction, 0) * delta_i - 34.5, 0) ** 2
    a = action_scale(action)
    return np.column_stack([
        abs(verr), direction * verr, load, iave, pmax, imbalance,
        ton * 1e9, delta_i, direction * delta_i, direction * delta_i_baseline,
        projected, a * a, abs(a), mismatch, direction * a * mismatch,
    ])


def diff_basis(z, action):
    a = action_scale(action)[:, None]
    return np.column_stack([a, a * a, z * a, z * a * a])


def ranking_basis(z, action_a, action_b):
    span = CODEBOOK.max() - CODEBOOK.min()
    delta = ((action_a - action_b) / span)[:, None]
    delta2 = ((action_a * action_a - action_b * action_b)
              / (CODEBOOK.max() ** 2 - CODEBOOK.min() ** 2))[:, None]
    return np.column_stack([delta, delta2, z * delta, z * delta2])


def parameter_hash(arrays) -> str:
    h = hashlib.sha256()
    for name, array in sorted(arrays.items()):
        h.update(name.encode("utf-8"))
        value = np.asarray(array)
        h.update(str(value.dtype).encode("ascii"))
        h.update(str(value.shape).encode("ascii"))
        h.update(value.tobytes(order="C"))
    return h.hexdigest().upper()


def write_deterministic_npz(path: Path, arrays) -> None:
    """Write an NPZ whose bytes do not depend on wall-clock ZIP metadata."""
    with zipfile.ZipFile(path, "w", compression=zipfile.ZIP_STORED) as archive:
        for name, array in sorted(arrays.items()):
            stream = io.BytesIO()
            np.lib.format.write_array(stream, np.asarray(array), allow_pickle=False)
            info = zipfile.ZipInfo(f"{name}.npy", date_time=(1980, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_STORED
            info.external_attr = 0o100644 << 16
            archive.writestr(info, stream.getvalue())


def m6_scores(mu, sd, beta, state: pd.DataFrame) -> np.ndarray:
    x = state.iloc[[0]][FEATURES].to_numpy(float)
    z = (x - mu) / sd
    actions = state.candidate_NQ.to_numpy(float)
    values = np.zeros(len(actions))
    for i, action in enumerate(actions):
        aa = np.full(len(actions) - 1, action)
        bb = np.delete(actions, i)
        zz = np.repeat(z, len(bb), axis=0)
        values[i] = np.mean(ranking_basis(zz, aa, bb) @ beta)
    return values


def freeze_models() -> dict:
    dataset_path = ROOT / "results/ton_value_learning_i6b2/ton_value_learning_dataset.csv"
    feature_manifest = ROOT / "results/ton_post_trigger_i6b1/post_trigger_feature_manifest.json"
    registry_path = ROOT / "results/ton_advantage_ranking_i6b3/model_registry_i6b3.json"
    all_data = pd.read_csv(dataset_path)
    all_data["safe_mask"] = all_data.safe_mask.astype(bool)
    training_data = all_data[all_data.safe_mask & np.isfinite(all_data.objective_score)].copy()
    train0 = training_data[(training_data.window_ticks == 0) & (training_data.split == "TRAIN")].copy()
    train16 = training_data[(training_data.window_ticks == 16) & (training_data.split == "TRAIN")].copy()
    registry = json.loads(registry_path.read_text(encoding="utf-8"))

    def registry_entry(window, model):
        rows = [r for r in registry["models"] if r["window_ticks"] == window and r["model"] == model]
        if len(rows) != 1:
            raise RuntimeError(f"Missing frozen registry entry {window}/{model}")
        return rows[0]

    m3c_reg = registry_entry(0, "M3C_STATE_CENTERED_VALUE")
    m8_reg = registry_entry(16, "M8_PHYSICS_ADVANTAGE_RESIDUAL")
    m6_reg = registry_entry(0, "M6_PAIRWISE_RANKING")
    if m3c_reg["lambda"] != 0.01 or m8_reg["lambda_physics"] != 1.0 \
            or m8_reg["lambda_residual"] != 0.01 or m6_reg["lambda"] != 1e-5:
        raise RuntimeError("Frozen i6B-3 hyperparameters do not match the predeclared i6B-4 model set")

    # P0 M3C fixed-hyperparameter deterministic final refit.
    x0 = train0[FEATURES].to_numpy(float)
    a0 = train0.candidate_NQ.to_numpy(float)
    state_mean = train0.groupby("state_id").objective_score.mean()
    centered = train0.objective_score.to_numpy(float) - train0.state_id.map(state_mean).to_numpy(float)
    m3c_mu, m3c_sd = standardizer(x0)
    m3c_beta, m3c_cond = ridge(value_basis((x0 - m3c_mu) / m3c_sd, a0), centered,
                               0.01, penalize_intercept=False)

    # P16 M8 fixed-hyperparameter deterministic final refit.
    x16 = train16[FEATURES].to_numpy(float)
    a16 = train16.candidate_NQ.to_numpy(float)
    base16 = train16[train16.candidate_NQ == BASELINE].set_index("state_id").objective_score
    advantage16 = train16.objective_score.to_numpy(float) - train16.state_id.map(base16).to_numpy(float)
    m8_mu, m8_sd = standardizer(x16)
    p16 = physics_raw(x16, a16) - physics_raw(x16, np.full(len(x16), BASELINE))
    _, m8_sp = standardizer(p16)
    m8_bp, m8_cp = ridge(p16 / m8_sp, advantage16, 1.0)
    m8_residual_basis = diff_basis((x16 - m8_mu) / m8_sd, a16)
    m8_br, m8_cr = ridge(m8_residual_basis,
                         advantage16 - (p16 / m8_sp) @ m8_bp, 0.01)

    # P0 M6 fixed-hyperparameter deterministic final refit.
    pair_x, pair_a, pair_b, pair_y = [], [], [], []
    for _, state in train0.groupby("state_id", sort=True):
        state = state.sort_values("candidate_NQ")
        feature = state.iloc[0][FEATURES].to_numpy(float)
        for i in range(len(state)):
            for j in range(i + 1, len(state)):
                pair_x.append(feature)
                pair_a.append(state.iloc[i].candidate_NQ)
                pair_b.append(state.iloc[j].candidate_NQ)
                pair_y.append(state.iloc[i].objective_score - state.iloc[j].objective_score)
    pair_x = np.asarray(pair_x, float)
    pair_a = np.asarray(pair_a, float)
    pair_b = np.asarray(pair_b, float)
    pair_y = np.asarray(pair_y, float)
    m6_mu, m6_sd = standardizer(pair_x)
    m6_beta, m6_cond = ridge(ranking_basis((pair_x - m6_mu) / m6_sd, pair_a, pair_b), pair_y, 1e-5)

    # B5 reference bank is frozen from original P0 TRAIN only.
    bank = train0.loc[train0.groupby("state_id").objective_score.idxmin()].copy()
    bank = bank.sort_values("state_id")
    bank.to_csv(OUT / "frozen_b5_reference_i6b4.csv", index=False)

    arrays = {
        "m3c_mu": m3c_mu, "m3c_sd": m3c_sd, "m3c_beta": m3c_beta,
        "m8_mu": m8_mu, "m8_sd": m8_sd, "m8_sp": m8_sp,
        "m8_bp": m8_bp, "m8_br": m8_br,
        "m6_mu": m6_mu, "m6_sd": m6_sd, "m6_beta": m6_beta,
    }
    archive_path = OUT / "frozen_model_parameters_i6b4.npz"
    write_deterministic_npz(archive_path, arrays)

    # Reproduce the committed i6B-3 full-TRAIN prediction columns exactly.
    frozen_predictions = pd.read_csv(
        ROOT / "results/ton_advantage_ranking_i6b3/model_predictions_i6b3.csv")
    reproduction = {}
    rows0 = all_data[all_data.window_ticks == 0].sort_values(
        ["state_id", "candidate_NQ"]).reset_index(drop=True)
    rows16 = all_data[all_data.window_ticks == 16].sort_values(
        ["state_id", "candidate_NQ"]).reset_index(drop=True)
    fp0 = frozen_predictions[frozen_predictions.window_ticks == 0].sort_values(
        ["state_id", "candidate_NQ"]).reset_index(drop=True)
    fp16 = frozen_predictions[frozen_predictions.window_ticks == 16].sort_values(
        ["state_id", "candidate_NQ"]).reset_index(drop=True)
    pred_m3c = value_basis((rows0[FEATURES].to_numpy(float) - m3c_mu) / m3c_sd,
                           rows0.candidate_NQ.to_numpy(float)) @ m3c_beta
    pred_m8 = ((physics_raw(rows16[FEATURES].to_numpy(float),
                            rows16.candidate_NQ.to_numpy(float))
                - physics_raw(rows16[FEATURES].to_numpy(float),
                              np.full(len(rows16), BASELINE))) / m8_sp) @ m8_bp \
              + diff_basis((rows16[FEATURES].to_numpy(float) - m8_mu) / m8_sd,
                           rows16.candidate_NQ.to_numpy(float)) @ m8_br
    pred_m6 = []
    for _, state in rows0.groupby("state_id", sort=True):
        pred_m6.extend(m6_scores(m6_mu, m6_sd, m6_beta,
                                 state.sort_values("candidate_NQ")))
    pred_m6 = np.asarray(pred_m6)
    reproduction["M3C_max_abs_prediction_error"] = float(np.max(np.abs(
        pred_m3c - fp0.pred_M3C_STATE_CENTERED_VALUE.to_numpy(float))))
    reproduction["M8_max_abs_prediction_error"] = float(np.max(np.abs(
        pred_m8 - fp16.pred_M8_PHYSICS_ADVANTAGE_RESIDUAL.to_numpy(float))))
    reproduction["M6_max_abs_prediction_error"] = float(np.max(np.abs(
        pred_m6 - fp0.pred_M6_PAIRWISE_RANKING.to_numpy(float))))
    if max(reproduction.values()) > 1e-9:
        raise RuntimeError(f"Frozen model prediction reproduction failed: {reproduction}")
    model_records = [
        {
            "model_name": "M3C_STATE_CENTERED_VALUE", "window_ticks": 0,
            "source_stage": "i6B-3", "training_state_count": int(train0.state_id.nunique()),
            "training_safe_state_count": int(train0.state_id.nunique()),
            "training_group_count": int(train0.transition_group.nunique()),
            "hyperparameters": {"lambda": 0.01, "formulation": "state-centered value"},
            "parameter_count": int(len(m3c_beta)), "condition_number": m3c_cond,
            "parameter_sha256": parameter_hash({"mu": m3c_mu, "sd": m3c_sd, "beta": m3c_beta}),
        },
        {
            "model_name": "M8_PHYSICS_ADVANTAGE_RESIDUAL", "window_ticks": 16,
            "source_stage": "i6B-3", "training_state_count": int(train16.state_id.nunique()),
            "training_safe_state_count": int(train16.state_id.nunique()),
            "training_group_count": int(train16.transition_group.nunique()),
            "hyperparameters": {"lambda_physics": 1.0, "lambda_residual": 0.01,
                                "formulation": "fixed46 physics advantage plus residual"},
            "parameter_count": int(len(m8_bp) + len(m8_br)),
            "condition_number": max(m8_cp, m8_cr),
            "parameter_sha256": parameter_hash({"mu": m8_mu, "sd": m8_sd, "sp": m8_sp,
                                                 "bp": m8_bp, "br": m8_br}),
        },
        {
            "model_name": "M6_PAIRWISE_RANKING", "window_ticks": 0,
            "source_stage": "i6B-3", "training_state_count": int(train0.state_id.nunique()),
            "training_safe_state_count": int(train0.state_id.nunique()),
            "training_group_count": int(train0.transition_group.nunique()),
            "hyperparameters": {"lambda": 1e-5, "formulation": "pairwise objective difference"},
            "parameter_count": int(len(m6_beta)), "condition_number": m6_cond,
            "pair_count": int(len(pair_y)),
            "parameter_sha256": parameter_hash({"mu": m6_mu, "sd": m6_sd, "beta": m6_beta}),
        },
        {
            "model_name": "B5_NEAREST_NEIGHBOR_TON", "window_ticks": 0,
            "source_stage": "i6B-3", "training_state_count": int(train0.state_id.nunique()),
            "training_safe_state_count": int(train0.state_id.nunique()),
            "training_group_count": int(train0.transition_group.nunique()),
            "hyperparameters": {"distance": "per-direction standardized Euclidean", "k": 1},
            "parameter_count": 0, "reference_count": int(len(bank)),
            "parameter_sha256": sha_file(OUT / "frozen_b5_reference_i6b4.csv"),
        },
    ]
    for record in model_records:
        record["training_data_sha256"] = sha_file(dataset_path)
        record["feature_manifest_sha256"] = sha_file(feature_manifest)
        record["feature_list_sha256"] = sha_value(FEATURES)
        record["hyperparameter_sha256"] = sha_value(record["hyperparameters"])
        record["random_seed"] = SEED
    manifest = {
        "schema_version": "i6b4.frozen_model_manifest.v1",
        "source_commit": BASE,
        "prospective_rows_used_for_training": 0,
        "feature_names": FEATURES,
        "model_parameter_archive": "results/ton_prospective_validation_i6b4/frozen_model_parameters_i6b4.npz",
        "model_parameter_archive_sha256": sha_file(archive_path),
        "b5_reference_path": "results/ton_prospective_validation_i6b4/frozen_b5_reference_i6b4.csv",
        "i6b3_prediction_reproduction": reproduction,
        "models": model_records,
        "pass": True,
    }
    write_json(OUT / "frozen_model_manifest_i6b4.json", manifest)
    return manifest


def freeze_protocol(catalog, pool, selection, states, models) -> dict:
    families = selection[["family_id", "transition_group", "direction", "initial_load_A",
                          "final_load_A", "amplitude_A", "slew_A_per_us"]].to_dict(orient="records")
    scientific_payload = {
        "stage": "i6B-4 Pre-registered Prospective Transition-Family Validation",
        "base_commit": BASE,
        "random_seed": SEED,
        "historical_family_count": int(len(catalog)),
        "candidate_family_count": int(len(pool)),
        "selected_family_count": int(len(selection)),
        "selected_families": families,
        "prospective_state_count": int(len(states)),
        "states_per_family": 14,
        "windows_ticks": [0, 16],
        "window_16_ns": 16 / 240e6 * 1e9,
        "ton_codebook": CODEBOOK.astype(int).tolist(),
        "baseline_nq": BASELINE,
        "primary_model": "P0 M3C_STATE_CENTERED_VALUE",
        "primary_baseline": "P0 B5_NEAREST_NEIGHBOR_TON",
        "primary_independent_unit": "transition family",
        "primary_endpoint": "mean_family(DeltaR_g), DeltaR_g=R_M3C,g-R_B5,g",
        "primary_null": "mean_family(DeltaR_g) >= 0",
        "primary_alternative": "mean_family(DeltaR_g) < 0",
        "success_criteria": {
            "false_safe_count_equals": 0,
            "minimum_family_wins": 4,
            "family_count": 6,
            "overall_m3c_mean_regret_lt_b5": True,
            "worst_family_delta_r_max": 0.05,
            "group_leakage_equals": 0,
            "alias_leakage_equals": 0,
            "future_leakage_equals": 0,
            "prospective_training_leakage_equals": 0,
            "protocol_mutation_count_equals": 0,
        },
        "statistics": {
            "family_win_tie_loss": True,
            "exact_sign_binomial_diagnostic": True,
            "family_bootstrap_repetitions": 10000,
            "state_cluster_bootstrap_secondary": True,
            "bootstrap_seed": SEED,
        },
        "secondary_hypotheses": [
            "P16 M8 vs P16 B5", "P0 M6 vs P0 B5", "P0 M3C vs Fixed46",
            "P0 B5 NN distance vs B5 regret", "P0 versus P16 information-latency tradeoff",
        ],
        "safety": {
            "ocp_limit_A": 35.0, "projected_peak_limit_A": 34.5,
            "minimum_q_low_ticks": 21, "dead_time_s": 10e-9,
            "shoot_through_required": 0, "interface_bypass_required": 0,
            "unknown_count_required": 0,
        },
        "simulation": {
            "logic_clock_hz": 240e6, "logic_tick_s": 1 / 240e6,
            "power_sample_s": 2e-9, "maximum_solver_step_s": 2e-9,
            "smoke_pair_count": 6, "formal_p0_pair_count": 840,
            "formal_p16_pair_count": 840, "formal_total_pair_count": 1680,
            "engine": "Simulink + HDL Verifier + Vivado Simulator/xsim + dynamic-Ton RTL",
            "surrogate_labels_allowed": False,
        },
        "frozen_model_archive_sha256": models["model_parameter_archive_sha256"],
        "selection_used_model_predictions": False,
        "selection_used_existing_test_performance": False,
        "selection_used_test_performance": False,
        "selection_used_ood_performance": False,
        "prospective_data_used_for_training": False,
    }
    protocol = {
        "schema_version": "i6b4.prospective_protocol.v1",
        "phase": "PHASE_A_PROTOCOL_FREEZE",
        "protocol_mutation_count": 0,
        "scientific_payload_sha256": sha_value(scientific_payload),
        "scientific_payload": scientific_payload,
        "allowed_scientific_status": [
            "PROSPECTIVE_GROUP_ROBUST_GAIN", "PROSPECTIVE_GAIN_NOT_GROUP_ROBUST",
            "NO_PROSPECTIVE_GAIN_OVER_B5", "PROSPECTIVE_SAFETY_MODEL_FAIL",
            "STATISTICALLY_INCONCLUSIVE", "IMPLEMENTATION_FAIL", "INCONCLUSIVE",
        ],
        "protocol_commit_required_before_simulation": True,
        "pass": True,
    }
    write_json(OUT / "prospective_validation_protocol_i6b4.json", protocol)
    lines = [
        "# i6B-4 预注册式独立负载转换族前瞻验证协议",
        "",
        f"- 冻结基线：`{BASE}`",
        f"- 科学载荷 SHA256：`{protocol['scientific_payload_sha256']}`",
        "- 协议变更计数：`0`",
        "- family 选择不使用模型预测、旧 TEST 性能或 OOD 性能。",
        "- 本文件与 JSON 必须先提交，正式 prospective pair 才能运行。",
        "",
        "## 正式 prospective families",
        "",
        "| family | direction | initial A | final A | amplitude A | slew A/us |",
        "|---|---:|---:|---:|---:|---:|",
    ]
    for family in families:
        lines.append(f"| {family['family_id']} | {family['direction']} | {family['initial_load_A']:.0f} | "
                     f"{family['final_load_A']:.0f} | {family['amplitude_A']:.0f} | "
                     f"{family['slew_A_per_us']:.0f} |")
    lines += [
        "", "## Primary hypothesis", "",
        "P0 M3C 与 P0 B5 按 transition-family mean regret 比较。独立统计单位为 6 个 family，"
        "不是 84 个 state 或 1680 个 pair。",
        "", "## 预注册成功条件", "",
        "1. false-safe = 0；",
        "2. 至少 4/6 family 的 DeltaR_g < 0；",
        "3. overall M3C mean regret < B5；",
        "4. worst-family DeltaR <= 0.05；",
        "5. group/alias/future/prospective-training leakage 均为 0；",
        "6. protocol mutation count = 0。",
        "", "## 正式统计", "",
        "报告 family W/T/L、均值/中位数/最好/最坏/标准差、exact sign/binomial diagnostic、"
        "10,000 次 family bootstrap，以及 secondary state-cluster bootstrap。",
        "", "## 冻结仿真语义", "",
        "240 MHz、2 ns、NQ=46、Q-low=21 ticks、OCP=35 A、projected peak=34.5 A、"
        "Ton codebook 与历史 objective/safety 定义均保持不变。",
    ]
    (OUT / "PROSPECTIVE_VALIDATION_PROTOCOL_I6B4.md").write_text(
        "\n".join(lines) + "\n", encoding="utf-8")
    return protocol


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--stage", choices=["all", "audit", "freeze"], default="all")
    parser.parse_args()
    audit_git()
    OUT.mkdir(parents=True, exist_ok=True)
    catalog = historical_catalog()
    pool = candidate_pool(catalog)
    selection = select_families(pool)
    states = build_state_catalog(selection)
    models = freeze_models()
    protocol = freeze_protocol(catalog, pool, selection, states, models)
    summary = {
        "schema_version": "i6b4.phase_a_summary.v1",
        "execution_status": "PASS",
        "first_execution_failure": "NONE",
        "historical_family_count": int(len(catalog)),
        "candidate_family_count": int(len(pool)),
        "selected_family_count": int(len(selection)),
        "prospective_state_count": int(len(states)),
        "protocol_scientific_payload_sha256": protocol["scientific_payload_sha256"],
        "formal_simulation_started": False,
        "pass": True,
    }
    write_json(OUT / "protocol_phase_a_summary.json", summary)
    print("I6B4_PHASE_A_PROTOCOL_READY=1")
    print(f"I6B4_HISTORICAL_FAMILY_COUNT={len(catalog)}")
    print(f"I6B4_CANDIDATE_FAMILY_COUNT={len(pool)}")
    print(f"I6B4_SELECTED_FAMILY_COUNT={len(selection)}")
    print(f"I6B4_PROSPECTIVE_STATE_COUNT={len(states)}")
    print(f"I6B4_PROTOCOL_PAYLOAD_SHA256={protocol['scientific_payload_sha256']}")


if __name__ == "__main__":
    main()
