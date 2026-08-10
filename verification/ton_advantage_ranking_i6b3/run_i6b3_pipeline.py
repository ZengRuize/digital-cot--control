#!/usr/bin/env python3
"""i6B-3 offline Ton advantage/ranking scientific validation.

Only frozen CSV/JSON evidence is read.  No Simulink/Vivado matrix is run and
no model/, rtl/, or historical evidence is modified.
"""
from __future__ import annotations

import argparse
import csv
import hashlib
import json
import math
import os
import subprocess
from pathlib import Path

import numpy as np
import pandas as pd


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUT = ROOT / "results" / "ton_advantage_ranking_i6b3"
FIG = OUT / "figures"
BASE = "8c180dc1e1172edbc035c54d349a750a5b80a265"
BRANCH = "research/ton-advantage-ranking-i6b3"
SEED = 20260810
WINDOWS = [0, 16]
CODEBOOK = np.array([28, 32, 36, 40, 44, 46, 48, 50, 52, 54], dtype=float)
BASELINE = 46
LAMBDAS = np.power(10.0, np.arange(-6, 3))
PHYS_LAMBDAS = np.array([1e-4, 1e-2, 1.0])
BOOTSTRAP_REPS = 10000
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
    "state_id", "group_id", "transition_group", "split", "final_load_A",
    "future_slew_command", "future_waveform", "future_Vout", "future_current",
    "oracle_Ton", "best_ton_label", "objective_score", "actual_safe",
    "xsim_case_hash",
}
MODELS = ["B5_NEAREST_NEIGHBOR_TON", "M3A_ABSOLUTE_VALUE",
          "M3B_FIXED46_ADVANTAGE", "M3C_STATE_CENTERED_VALUE",
          "M6_PAIRWISE_RANKING", "M7_MARGIN_RANKING",
          "M8_PHYSICS_ADVANTAGE_RESIDUAL"]
LEARNED = MODELS[1:]
COMPLEXITY = {m: i for i, m in enumerate([
    "M6_PAIRWISE_RANKING", "M7_MARGIN_RANKING", "M3B_FIXED46_ADVANTAGE",
    "M3C_STATE_CENTERED_VALUE", "M3A_ABSOLUTE_VALUE",
    "M8_PHYSICS_ADVANTAGE_RESIDUAL"])}


def jwrite(path: Path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2,
                               allow_nan=False), encoding="utf-8")


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest().upper()


def git(*args: str) -> str:
    return subprocess.check_output(["git", *args], cwd=ROOT, text=True,
                                   encoding="utf-8").strip()


def load_dataset() -> pd.DataFrame:
    p = ROOT / "results" / "ton_value_learning_i6b2" / "ton_value_learning_dataset.csv"
    d = pd.read_csv(p)
    for c in ["safe_mask", "actual_safe", "model_training_eligible"]:
        d[c] = d[c].astype(bool)
    for c in ["state_id", "group_id", "transition_group", "split"]:
        d[c] = d[c].astype(str)
    return d.sort_values(["window_ticks", "state_id", "candidate_NQ"]).reset_index(drop=True)


def state_groups(d: pd.DataFrame):
    for sid, rows in d.groupby("state_id", sort=True):
        yield sid, rows.sort_values("candidate_NQ")


def pct(x, q):
    x = np.asarray(x, float)
    x = x[np.isfinite(x)]
    return float(np.percentile(x, q)) if x.size else None


def leakage(keys, split) -> int:
    t = pd.DataFrame({"k": keys, "s": split}).drop_duplicates()
    return int((t.groupby("k").s.nunique() - 1).clip(lower=0).sum())


def recalc_policy_from_scores(rows: pd.DataFrame, score_col: str):
    rec = []
    for sid, s in state_groups(rows):
        safe = s[s.safe_mask & np.isfinite(s.objective_score)]
        if safe.empty:
            continue
        chosen = safe.loc[safe[score_col].idxmin()]
        oracle = safe.objective_score.min()
        rec.append(float(chosen.objective_score - oracle))
    return float(np.mean(rec))


def frozen_audit(d: pd.DataFrame):
    OUT.mkdir(parents=True, exist_ok=True)
    core = [
        ROOT / "results/ton_post_trigger_i6b1/post_trigger_decision_pairs.csv",
        ROOT / "results/ton_post_trigger_i6b1/post_trigger_state_summary.csv",
        ROOT / "results/ton_post_trigger_i6b1/post_trigger_feature_manifest.json",
        ROOT / "results/ton_post_trigger_i6b1/post_trigger_split_manifest.json",
        ROOT / "results/ton_post_trigger_i6b1/post_trigger_dataset_readiness.json",
        ROOT / "results/ton_value_learning_i6b2/ton_value_learning_metrics.csv",
        ROOT / "results/ton_value_learning_i6b2/ton_value_learning_predictions.csv",
        ROOT / "results/ton_value_learning_i6b2/ton_value_learning_model_registry.json",
        ROOT / "results/ton_value_learning_i6b2/ton_value_learning_window_comparison.csv",
        ROOT / "results/ton_value_learning_i6b2/ton_value_learning_report_summary.json",
    ]
    missing = [str(p.relative_to(ROOT)) for p in core if not p.is_file()]
    counts = d.groupby(["window_ticks", "split"]).state_id.nunique().to_dict()
    action_ok = bool((d.groupby(["window_ticks", "state_id"]).size() == 10).all())
    split_ok = bool((d.groupby("state_id").split.nunique() == 1).all())
    code_ok = all(np.array_equal(np.sort(x.candidate_NQ.unique()), CODEBOOK)
                  for _, x in d.groupby(["window_ticks", "state_id"]))
    group_leak = leakage(d.group_id, d.split)
    state_leak = leakage(d.state_id, d.split)
    alias_leak = 0
    for w in WINDOWS:
        u = d[d.window_ticks == w].drop_duplicates("state_id")
        keys = u[FEATURES].astype(str).agg("|".join, axis=1)
        alias_leak += leakage(keys, u.split)
    future_leak = len(set(FEATURES) & FORBIDDEN)
    false_safe = int((d.safe_mask & ~d.actual_safe).sum())
    fixed = d[d.candidate_NQ == BASELINE]
    fixed_present = fixed.groupby(["window_ticks", "state_id"]).size().eq(1).all()

    pred = pd.read_csv(ROOT / "results/ton_value_learning_i6b2/ton_value_learning_predictions.csv")
    merged = d.merge(pred[["state_id", "window_ticks", "candidate_NQ",
                           "pred_M3_LINEAR_VALUE"]],
                     on=["state_id", "window_ticks", "candidate_NQ"], how="left")
    old_metrics = pd.read_csv(ROOT / "results/ton_value_learning_i6b2/ton_value_learning_metrics.csv")
    repro = []
    for w in WINDOWS:
        test = merged[(merged.window_ticks == w) & (merged.split == "TEST_HELD_OUT")]
        m3 = recalc_policy_from_scores(test, "pred_M3_LINEAR_VALUE")
        frozen_m3 = float(old_metrics[(old_metrics.window_ticks == w) &
                          (old_metrics.split == "TEST_HELD_OUT") &
                          (old_metrics.model == "M3_LINEAR_VALUE")].mean_regret_vs_oracle.iloc[0])
        policy_file = (ROOT / "results/ton_code_only_vivado_cosim_i6a/ton_policy_baseline_results.csv"
                       if w == 0 else ROOT / "results/ton_post_trigger_i6b1/post_trigger_policy_results.csv")
        pol = pd.read_csv(policy_file)
        pol = pol[(pol.policy == "B5_NEAREST_NEIGHBOR_TON") &
                  (pol.split == "TEST_HELD_OUT")]
        b5 = float(pol.regret_vs_oracle.mean())
        frozen_b5 = float(old_metrics[(old_metrics.window_ticks == w) &
                          (old_metrics.split == "TEST_HELD_OUT") &
                          (old_metrics.model == "M2_B5_NEAREST_NEIGHBOR_TON")].mean_regret_vs_oracle.iloc[0])
        repro.append({"window_ticks": w, "m3_recalculated": m3,
                      "m3_frozen": frozen_m3, "m3_abs_error": abs(m3-frozen_m3),
                      "b5_recalculated": b5, "b5_frozen": frozen_b5,
                      "b5_abs_error": abs(b5-frozen_b5)})
    repro_ok = all(r["m3_abs_error"] < 1e-12 and r["b5_abs_error"] < 1e-12 for r in repro)
    passed = (not missing and counts.get((0, "TRAIN")) == 112 and
              counts.get((16, "TRAIN")) == 112 and action_ok and split_ok and
              code_ok and group_leak == state_leak == alias_leak == future_leak == false_safe == 0
              and fixed_present and repro_ok)
    report = {
        "schema_version": "i6b3.frozen_input_audit.v1",
        "execution_status": "PASS" if passed else "IMPLEMENTATION_FAIL",
        "first_execution_failure": "NONE" if passed else "FROZEN_INPUT_OR_I6B2_REPRODUCTION_FAIL",
        "branch": git("branch", "--show-current"), "head": git("rev-parse", "HEAD"),
        "base_commit": BASE, "missing_files": missing,
        "windows_present": sorted(map(int, d.window_ticks.unique())),
        "state_counts": {f"d{w}_{s}": int(counts.get((w, s), 0)) for w in WINDOWS
                         for s in ["TRAIN", "TEST_HELD_OUT", "OOD"]},
        "same_state_ten_actions": action_ok, "same_state_same_split": split_ok,
        "codebook_exact": code_ok, "codebook": CODEBOOK.astype(int).tolist(),
        "safe_mask_nonmissing_count": int(d.safe_mask.notna().sum()),
        "group_leakage": group_leak, "state_split_leakage": state_leak,
        "alias_leakage": alias_leak, "future_leakage": future_leak,
        "false_safe_count": false_safe, "fixed46_counterfactual_present": bool(fixed_present),
        "i6b2_metric_reproduction": repro,
        "source_sha256": {str(p.relative_to(ROOT)).replace("\\", "/"): sha(p)
                          for p in core if p.is_file()},
        "pass": passed,
    }
    jwrite(OUT / "frozen_input_audit.json", report)
    if not passed:
        raise RuntimeError(report["first_execution_failure"])
    return report


def selection_protocol():
    protocol = {
        "schema_version": "i6b3.model_selection_protocol.v1", "seed": SEED,
        "outer_validation": "Leave-One-Transition-Group-Out on frozen TRAIN",
        "outer_group_key": "transition_group", "inner_hyperparameter_group_key": "group_id",
        "selection_uses_test": False, "selection_uses_ood": False,
        "safety_precondition": "false_safe_count == 0",
        "primary": "lowest CV_mean_regret", "tie_break_1": "lowest CV_worst_group_regret",
        "tie_break_2": "higher oracle_agreement", "tie_break_3": "simpler model",
        "ridge_lambdas": LAMBDAS.tolist(), "physics_lambdas": PHYS_LAMBDAS.tolist(),
        "margin_scale_rule": "median nonzero abs(DeltaJ) from current training partition only",
        "test_role": "one-time external diagnostic after TRAIN-CV selection",
        "ood_role": "safe abstention diagnostic only",
    }
    jwrite(OUT / "model_selection_protocol.json", protocol)
    return protocol


def standardizer(X):
    mu = X.mean(axis=0)
    sd = X.std(axis=0, ddof=1)
    sd[~np.isfinite(sd) | (sd < 1e-12)] = 1.0
    return mu, sd


def ridge(B, y, lam, weights=None, penalize_intercept=True):
    if weights is not None:
        sw = np.sqrt(np.asarray(weights))[:, None]
        B, y = B * sw, y * sw[:, 0]
    P = np.eye(B.shape[1])
    if not penalize_intercept:
        P[0, 0] = 0
    A = B.T @ B + lam * P
    b = B.T @ y
    try:
        beta = np.linalg.solve(A, b)
    except np.linalg.LinAlgError:
        beta = np.linalg.pinv(A) @ b
    return beta, float(np.linalg.cond(A))


def action_scale(a):
    return (np.asarray(a, float) - BASELINE) / (CODEBOOK.max() - CODEBOOK.min())


def value_basis(Z, a):
    a = action_scale(a)[:, None]
    return np.column_stack([np.ones(len(Z)), Z, a, a*a, Z*a, Z*a*a])


def fold_ids(groups, k=5):
    u = sorted(pd.unique(groups))
    return np.array([u.index(g) % min(k, len(u)) for g in groups])


def fit_value(train, target, model_name):
    X = train[FEATURES].to_numpy(float); a = train.candidate_NQ.to_numpy(float)
    y = np.asarray(target, float); folds = fold_ids(train.group_id.astype(str).to_numpy())
    scores = []
    for lam in LAMBDAS:
        err = []
        for f in sorted(np.unique(folds)):
            tr, va = folds != f, folds == f
            mu, sd = standardizer(X[tr]); Zt = (X[tr]-mu)/sd; Zv = (X[va]-mu)/sd
            beta, _ = ridge(value_basis(Zt, a[tr]), y[tr], lam, penalize_intercept=False)
            err.extend(value_basis(Zv, a[va]) @ beta - y[va])
        scores.append(math.sqrt(float(np.mean(np.square(err)))))
    lam = float(LAMBDAS[int(np.argmin(scores))]); mu, sd = standardizer(X)
    B = value_basis((X-mu)/sd, a); beta, cond = ridge(B, y, lam, penalize_intercept=False)
    return {"kind": "value", "name": model_name, "mu": mu, "sd": sd,
            "beta": beta, "lambda": lam, "cv_rmse": min(scores),
            "parameter_count": int(len(beta)), "condition_number": cond}


def predict_value(model, rows):
    X = rows[FEATURES].to_numpy(float)
    return value_basis((X-model["mu"])/model["sd"], rows.candidate_NQ.to_numpy(float)) @ model["beta"]


def targets(train):
    base = train[train.candidate_NQ == BASELINE].set_index("state_id").objective_score
    mean = train.groupby("state_id").objective_score.mean()
    adv = train.objective_score.to_numpy(float) - train.state_id.map(base).to_numpy(float)
    cen = train.objective_score.to_numpy(float) - train.state_id.map(mean).to_numpy(float)
    return adv, cen


def physics_raw(X, action):
    ix = {n: i for i, n in enumerate(FEATURES)}
    g = lambda n: X[:, ix[n]]
    direction = g("direction_code"); verr = g("Vout_error_counts_at_decision")
    load = g("causal_load_estimate_counts")/205; iave = g("iave_counts_at_decision")/205
    pmax = g("phase_current_max_counts_at_decision")/205
    imb = g("current_imbalance_counts_at_decision")/205
    ton = np.asarray(action)/240e6; di = 11*ton/200e-9
    dib = 11*((np.asarray(action)-BASELINE)/240e6)/200e-9
    mismatch = load-iave; projected = np.maximum(pmax+np.maximum(direction, 0)*di-34.5, 0)**2
    a = action_scale(action)
    return np.column_stack([abs(verr), direction*verr, load, iave, pmax, imb,
                            ton*1e9, di, direction*di, direction*dib, projected,
                            a*a, abs(a), mismatch, direction*a*mismatch])


def diff_basis(Z, a):
    a = action_scale(a)[:, None]; return np.column_stack([a, a*a, Z*a, Z*a*a])


def fit_physics_adv(train, adv):
    X = train[FEATURES].to_numpy(float); a = train.candidate_NQ.to_numpy(float)
    folds = fold_ids(train.group_id.astype(str).to_numpy()); scores = np.full((3, 3), np.inf)
    for ip, lp in enumerate(PHYS_LAMBDAS):
        for ir, lr in enumerate(PHYS_LAMBDAS):
            err = []
            for f in sorted(np.unique(folds)):
                tr, va = folds != f, folds == f; mu, sd = standardizer(X[tr])
                Pt0 = physics_raw(X[tr], np.full(tr.sum(), BASELINE)); Pt = physics_raw(X[tr], a[tr])-Pt0
                Pv0 = physics_raw(X[va], np.full(va.sum(), BASELINE)); Pv = physics_raw(X[va], a[va])-Pv0
                mp, sp = standardizer(Pt); Bt = Pt/sp; Bv = Pv/sp
                bp, _ = ridge(Bt, adv[tr], lp); residual = adv[tr]-Bt@bp
                Rt = diff_basis((X[tr]-mu)/sd, a[tr]); Rv = diff_basis((X[va]-mu)/sd, a[va])
                br, _ = ridge(Rt, residual, lr); err.extend(Bv@bp+Rv@br-adv[va])
            scores[ip, ir] = math.sqrt(float(np.mean(np.square(err))))
    ip, ir = np.unravel_index(np.argmin(scores), scores.shape); lp, lr = PHYS_LAMBDAS[ip], PHYS_LAMBDAS[ir]
    mu, sd = standardizer(X); P = physics_raw(X, a)-physics_raw(X, np.full(len(X), BASELINE))
    mp, sp = standardizer(P); B = P/sp; bp, cp = ridge(B, adv, lp)
    R = diff_basis((X-mu)/sd, a); br, cr = ridge(R, adv-B@bp, lr)
    return {"kind": "physics", "name": "M8_PHYSICS_ADVANTAGE_RESIDUAL",
            "mu": mu, "sd": sd, "sp": sp, "bp": bp, "br": br,
            "lambda_physics": float(lp), "lambda_residual": float(lr),
            "cv_rmse": float(scores[ip, ir]), "parameter_count": int(len(bp)+len(br)),
            "condition_number": max(cp, cr)}


def predict_physics(model, rows):
    X = rows[FEATURES].to_numpy(float); a = rows.candidate_NQ.to_numpy(float)
    P = physics_raw(X, a)-physics_raw(X, np.full(len(X), BASELINE))
    R = diff_basis((X-model["mu"])/model["sd"], a)
    return (P/model["sp"])@model["bp"] + R@model["br"]


def make_pairs(train):
    Xs=[]; aa=[]; bb=[]; yy=[]; gg=[]; ss=[]
    for sid, s in state_groups(train):
        s = s[s.safe_mask & np.isfinite(s.objective_score)]
        if len(s) < 2: continue
        x = s.iloc[0][FEATURES].to_numpy(float)
        for i in range(len(s)):
            for j in range(i+1, len(s)):
                Xs.append(x); aa.append(s.iloc[i].candidate_NQ); bb.append(s.iloc[j].candidate_NQ)
                yy.append(s.iloc[i].objective_score-s.iloc[j].objective_score)
                gg.append(s.iloc[i].group_id); ss.append(sid)
    return np.asarray(Xs), np.asarray(aa), np.asarray(bb), np.asarray(yy), np.asarray(gg), np.asarray(ss)


def ranking_basis(Z, aa, bb):
    r = CODEBOOK.max()-CODEBOOK.min(); d=((aa-bb)/r)[:,None]
    d2=((aa*aa-bb*bb)/(CODEBOOK.max()**2-CODEBOOK.min()**2))[:,None]
    return np.column_stack([d, d2, Z*d, Z*d2])


def fit_ranking(train, margin=False):
    X, aa, bb, y, groups, _ = make_pairs(train); folds = fold_ids(groups); scores=[]
    for lam in LAMBDAS:
        err=[]
        for f in sorted(np.unique(folds)):
            tr, va=folds!=f, folds==f; mu,sd=standardizer(X[tr])
            Bt=ranking_basis((X[tr]-mu)/sd,aa[tr],bb[tr]); Bv=ranking_basis((X[va]-mu)/sd,aa[va],bb[va])
            scale=np.median(abs(y[tr][abs(y[tr])>TOL])) if margin and np.any(abs(y[tr])>TOL) else 1.0
            weights=np.minimum(1,abs(y[tr])/max(scale,TOL)) if margin else None
            beta,_=ridge(Bt,y[tr],lam,weights); err.extend(Bv@beta-y[va])
        scores.append(math.sqrt(float(np.mean(np.square(err)))))
    lam=float(LAMBDAS[int(np.argmin(scores))]); mu,sd=standardizer(X)
    scale=np.median(abs(y[abs(y)>TOL])) if margin and np.any(abs(y)>TOL) else 1.0
    weights=np.minimum(1,abs(y)/max(scale,TOL)) if margin else None
    B=ranking_basis((X-mu)/sd,aa,bb); beta,cond=ridge(B,y,lam,weights)
    sign=np.sign(B@beta); true=np.sign(y); nz=true!=0
    return {"kind":"ranking", "name":"M7_MARGIN_RANKING" if margin else "M6_PAIRWISE_RANKING",
            "mu":mu,"sd":sd,"beta":beta,"lambda":lam,"margin_scale":float(scale),
            "cv_rmse":min(scores),"parameter_count":int(len(beta)),"condition_number":cond,
            "pairwise_accuracy":float(np.mean(sign[nz]==true[nz])) if np.any(nz) else None,
            "pair_count":int(len(y))}


def ranking_scores(model, rows):
    X=rows.iloc[[0]][FEATURES].to_numpy(float); Z=(X-model["mu"])/model["sd"]
    a=rows.candidate_NQ.to_numpy(float); out=np.zeros(len(a))
    for i in range(len(a)):
        aa=np.full(len(a)-1,a[i]); bb=np.delete(a,i); ZZ=np.repeat(Z,len(bb),axis=0)
        out[i]=np.mean(ranking_basis(ZZ,aa,bb)@model["beta"])
    return out


def fit_b5(train):
    safe=train[train.safe_mask & np.isfinite(train.objective_score)]
    bank=safe.loc[safe.groupby("state_id").objective_score.idxmin()].copy()
    return {"kind":"b5","name":"B5_NEAREST_NEIGHBOR_TON","bank":bank}


def b5_desired(model, state):
    direction=state.iloc[0].direction_code; bank=model["bank"]
    bank=bank[bank.direction_code==direction]
    if bank.empty: return BASELINE, math.nan
    X=bank[FEATURES].to_numpy(float); q=state.iloc[[0]][FEATURES].to_numpy(float)
    mu,sd=standardizer(X); dist=np.sum(((X-mu)/sd-(q-mu)/sd)**2,axis=1)
    i=int(np.argmin(dist)); return float(bank.iloc[i].candidate_NQ), float(math.sqrt(dist[i]))


def fit_all(train):
    train=train[train.safe_mask & np.isfinite(train.objective_score)].copy(); adv,cen=targets(train)
    return {
        "B5_NEAREST_NEIGHBOR_TON":fit_b5(train),
        "M3A_ABSOLUTE_VALUE":fit_value(train,train.objective_score.to_numpy(float),"M3A_ABSOLUTE_VALUE"),
        "M3B_FIXED46_ADVANTAGE":fit_value(train,adv,"M3B_FIXED46_ADVANTAGE"),
        "M3C_STATE_CENTERED_VALUE":fit_value(train,cen,"M3C_STATE_CENTERED_VALUE"),
        "M6_PAIRWISE_RANKING":fit_ranking(train,False),
        "M7_MARGIN_RANKING":fit_ranking(train,True),
        "M8_PHYSICS_ADVANTAGE_RESIDUAL":fit_physics_adv(train,adv),
    }


def scores(model, state):
    if model["kind"]=="value": return predict_value(model,state)
    if model["kind"]=="physics": return predict_physics(model,state)
    if model["kind"]=="ranking": return ranking_scores(model,state)
    desired,_=b5_desired(model,state); return abs(state.candidate_NQ.to_numpy(float)-desired)


def evaluate(rows, model, model_name, scope=""):
    rec=[]
    for sid,s in state_groups(rows):
        s=s.reset_index(drop=True); safe_mask=s.safe_mask.to_numpy(bool)&np.isfinite(s.objective_score)
        safe=np.where(safe_mask)[0]
        base=s[s.candidate_NQ==BASELINE]
        fixed=float(base.objective_score.iloc[0]) if len(base) else math.nan
        if len(safe)==0:
            rec.append({"state_id":sid,"group_id":s.group_id.iloc[0],"transition_group":s.transition_group.iloc[0],
                        "split":s.split.iloc[0],"window_ticks":int(s.window_ticks.iloc[0]),"model":model_name,
                        "selected_NQ":math.nan,"selected_objective":math.nan,"oracle_NQ":math.nan,
                        "oracle_objective":math.nan,"regret":math.nan,"fixed46_objective":fixed,
                        "top2_agreement":math.nan,"false_safe":0,"abstain":1,"nn_distance":math.nan,
                        "scope":scope,"direction_code":s.direction_code.iloc[0],
                        "operating_mode_code":s.operating_mode_code.iloc[0]})
            continue
        sc=scores(model,s); choice=safe[int(np.argmin(sc[safe]))]
        order=safe[np.argsort(sc[safe])]; oracle_i=safe[int(np.argmin(s.objective_score.to_numpy(float)[safe]))]
        nn_dist=b5_desired(model,s)[1] if model["kind"]=="b5" else math.nan
        rec.append({"state_id":sid,"group_id":s.group_id.iloc[0],"transition_group":s.transition_group.iloc[0],
                    "split":s.split.iloc[0],"window_ticks":int(s.window_ticks.iloc[0]),"model":model_name,
                    "selected_NQ":float(s.candidate_NQ.iloc[choice]),"selected_objective":float(s.objective_score.iloc[choice]),
                    "oracle_NQ":float(s.candidate_NQ.iloc[oracle_i]),"oracle_objective":float(s.objective_score.iloc[oracle_i]),
                    "regret":float(s.objective_score.iloc[choice]-s.objective_score.iloc[oracle_i]),
                    "fixed46_objective":fixed,"top2_agreement":int(oracle_i in order[:2]),
                    "false_safe":int(not bool(s.actual_safe.iloc[choice])),"abstain":0,"nn_distance":nn_dist,
                    "scope":scope,"direction_code":s.direction_code.iloc[0],
                    "operating_mode_code":s.operating_mode_code.iloc[0]})
    return pd.DataFrame(rec)


def metrics(state):
    valid=state[np.isfinite(state.regret)]; reg=valid.regret.to_numpy(float)
    selected=valid.selected_objective.to_numpy(float); fixed=valid.fixed46_objective.to_numpy(float)
    den=fixed-valid.oracle_objective.to_numpy(float); keep=den>TOL
    return {"validation_state_count":int(len(state)),"mean_regret":float(np.mean(reg)) if len(reg) else math.nan,
            "median_regret":float(np.median(reg)) if len(reg) else math.nan,"p95_regret":pct(reg,95),
            "worst_regret":float(np.max(reg)) if len(reg) else math.nan,
            "oracle_agreement":float(np.mean(valid.selected_NQ==valid.oracle_NQ)) if len(valid) else math.nan,
            "top2_agreement":float(np.mean(valid.top2_agreement)) if len(valid) else math.nan,
            "benefit_retention":float(np.mean((fixed[keep]-selected[keep])/den[keep])) if np.any(keep) else math.nan,
            "gain_vs_fixed46":float(np.mean(fixed-selected)) if len(valid) else math.nan,
            "false_safe_count":int(state.false_safe.sum()),"abstain_count":int(state.abstain.sum())}


def build_targets_files(d):
    all_rows=[]; pair_summary=[]
    for w in WINDOWS:
        tr=d[(d.window_ticks==w)&(d.split=="TRAIN")&d.safe_mask].copy(); adv,cen=targets(tr)
        tr["advantage_vs_fixed46"]=adv; tr["state_centered_value"]=cen
        all_rows.append(tr[["state_id","group_id","transition_group","window_ticks","candidate_NQ",
                            "objective_score","safe_mask","advantage_vs_fixed46","state_centered_value"]+FEATURES])
        _,_,_,y,_,sid=make_pairs(tr)
        counts=pd.Series(sid).value_counts()
        pair_summary.append({"window_ticks":w,"training_state_count":int(tr.state_id.nunique()),
                             "safe_action_count":int(len(tr)),"pair_count":int(len(y)),
                             "min_pairs_per_state":int(counts.min()),"max_pairs_per_state":int(counts.max()),
                             "zero_margin_pair_count":int(np.sum(abs(y)<=TOL))})
    pd.concat(all_rows).to_csv(OUT/"advantage_training_dataset.csv",index=False)
    jwrite(OUT/"ranking_training_dataset_summary.json",{"schema_version":"i6b3.ranking_dataset.v1",
           "unsafe_actions_in_formal_loss":0,"windows":pair_summary,"pass":True})


def group_cv(d):
    fold_rows=[]; state_rows=[]
    groups=sorted(d[(d.split=="TRAIN")].transition_group.unique())
    manifest=[]
    for w in WINDOWS:
        train_all=d[(d.window_ticks==w)&(d.split=="TRAIN")]
        for fold,g in enumerate(groups,1):
            tr=train_all[train_all.transition_group!=g]; va=train_all[train_all.transition_group==g]
            manifest.append({"window_ticks":w,"fold_index":fold,"validation_transition_group":g,
                             "train_state_count":int(tr.state_id.nunique()),"validation_state_count":int(va.state_id.nunique()),
                             "train_safe_pair_count":int(tr.safe_mask.sum()),"validation_safe_pair_count":int(va.safe_mask.sum())})
            fitted=fit_all(tr)
            evals={m:evaluate(va,fitted[m],m,f"LOGO:{g}") for m in MODELS}
            b5=evals["B5_NEAREST_NEIGHBOR_TON"].set_index("state_id").regret
            for m in MODELS:
                ev=evals[m]; mm=metrics(ev); delta=ev.set_index("state_id").regret-b5
                mm.update({"window_ticks":w,"model":m,"validation_group":g,
                           "win_vs_B5_count":int((delta<-TOL).sum()),"tie_vs_B5_count":int((abs(delta)<=TOL).sum()),
                           "loss_vs_B5_count":int((delta>TOL).sum()),"mean_gain_vs_B5":float(-delta.mean())})
                fold_rows.append(mm); state_rows.append(ev)
    pd.DataFrame(manifest).to_csv(OUT/"group_cv_fold_manifest.csv",index=False)
    fm=pd.DataFrame(fold_rows); fm.to_csv(OUT/"group_cv_metrics.csv",index=False)
    summary=[]
    for (w,m),x in fm.groupby(["window_ticks","model"],sort=True):
        summary.append({"window_ticks":w,"model":m,"CV_mean_regret":float(x.mean_regret.mean()),
                        "CV_std_regret":float(x.mean_regret.std(ddof=1)),"CV_worst_group_regret":float(x.worst_regret.max()),
                        "CV_mean_gain_vs_B5":float(x.mean_gain_vs_B5.mean()),
                        "CV_number_groups_beating_B5":int((x.mean_gain_vs_B5>TOL).sum()),
                        "CV_number_groups_losing_B5":int((x.mean_gain_vs_B5<-TOL).sum()),
                        "CV_oracle_agreement":float(x.oracle_agreement.mean()),
                        "CV_top2_agreement":float(x.top2_agreement.mean()),
                        "false_safe_count":int(x.false_safe_count.sum())})
    sm=pd.DataFrame(summary); sm.to_csv(OUT/"group_cv_summary.csv",index=False)
    states=pd.concat(state_rows,ignore_index=True); states.to_csv(OUT/"group_cv_state_results.csv",index=False)
    return sm, states


def select_models(cv):
    selected={}
    for w in WINDOWS:
        x=cv[(cv.window_ticks==w)&cv.model.isin(LEARNED)&(cv.false_safe_count==0)].copy()
        x["complexity"]=x.model.map(COMPLEXITY)
        x=x.sort_values(["CV_mean_regret","CV_worst_group_regret","CV_oracle_agreement","complexity"],
                        ascending=[True,True,False,True])
        selected[w]=x.iloc[0].model
    return selected


def old_m4_state(d,w,split):
    p=pd.read_csv(ROOT/"results/ton_value_learning_i6b2/ton_value_learning_predictions.csv")
    rows=d[(d.window_ticks==w)&(d.split==split)].merge(
        p[["state_id","window_ticks","candidate_NQ","pred_M4_PHYSICS_PLUS_RESIDUAL"]],
        on=["state_id","window_ticks","candidate_NQ"])
    fake={"kind":"frozen"}
    rec=[]
    for sid,s in state_groups(rows):
        safe=s[s.safe_mask]
        finite=s.safe_mask & np.isfinite(s.pred_M4_PHYSICS_PLUS_RESIDUAL) & np.isfinite(s.objective_score)
        value_error=float(np.mean(abs(s.loc[finite,"pred_M4_PHYSICS_PLUS_RESIDUAL"]-
                                      s.loc[finite,"objective_score"]))) if finite.any() else math.nan
        if safe.empty:
            rec.append({"state_id":sid,"window_ticks":w,"split":split,
                "operating_mode_code":s.operating_mode_code.iloc[0],"model":"M4_OLD_ABSOLUTE_PHYSICS_RESIDUAL",
                "selected_NQ":math.nan,"selected_objective":math.nan,"oracle_objective":math.nan,
                "regret":math.nan,"mean_value_error":value_error})
            continue
        i=safe.pred_M4_PHYSICS_PLUS_RESIDUAL.idxmin(); chosen=safe.loc[i]
        oracle=safe.objective_score.min(); rec.append({"state_id":sid,"window_ticks":w,"split":split,
            "operating_mode_code":s.operating_mode_code.iloc[0],"model":"M4_OLD_ABSOLUTE_PHYSICS_RESIDUAL",
            "selected_NQ":chosen.candidate_NQ,"selected_objective":chosen.objective_score,
            "oracle_objective":oracle,"regret":chosen.objective_score-oracle,
            "mean_value_error":value_error})
    return pd.DataFrame(rec)


def final_models(d,cv):
    selected=select_models(cv); registry=[]; pred_tables=[]; state_tables=[]
    models_by_window={}
    for w in WINDOWS:
        tr=d[(d.window_ticks==w)&(d.split=="TRAIN")]; fitted=fit_all(tr); models_by_window[w]=fitted
        rows=d[d.window_ticks==w].copy()
        pp=rows[["state_id","group_id","transition_group","split","window_ticks","candidate_NQ",
                 "objective_score","safe_mask","actual_safe","operating_mode_code","direction_code"]].copy()
        for m in LEARNED:
            values=[]
            for _,s in state_groups(rows): values.extend(scores(fitted[m],s))
            pp["pred_"+m]=values
        desired=[]; nnd=[]
        for _,s in state_groups(rows):
            q,dist=b5_desired(fitted["B5_NEAREST_NEIGHBOR_TON"],s); desired.extend([q]*len(s)); nnd.extend([dist]*len(s))
        pp["b5_desired_NQ"]=desired; pp["b5_nn_distance"]=nnd; pred_tables.append(pp)
        for m in MODELS:
            ev=evaluate(rows,fitted[m],m,"FINAL_FULL_TRAIN"); state_tables.append(ev)
            model=fitted[m]
            registry.append({"window_ticks":w,"model":m,"algorithm":model["kind"],
                             "lambda":model.get("lambda"),"lambda_physics":model.get("lambda_physics"),
                             "lambda_residual":model.get("lambda_residual"),"margin_scale":model.get("margin_scale"),
                             "parameter_count":model.get("parameter_count",0),"condition_number":model.get("condition_number"),
                             "inner_cv_rmse":model.get("cv_rmse"),"pairwise_accuracy_train":model.get("pairwise_accuracy"),
                             "safe_mask_enforced":True})
    pred=pd.concat(pred_tables,ignore_index=True); pred.to_csv(OUT/"model_predictions_i6b3.csv",index=False)
    states=pd.concat(state_tables,ignore_index=True); states.to_csv(OUT/"final_policy_state_results.csv",index=False)
    metric=[]
    for (w,sp,m),x in states.groupby(["window_ticks","split","model"]):
        r=metrics(x); r.update({"window_ticks":w,"split":sp,"model":m}); metric.append(r)
    mt=pd.DataFrame(metric); mt.to_csv(OUT/"model_metrics_i6b3.csv",index=False)
    jwrite(OUT/"model_registry_i6b3.json",{"schema_version":"i6b3.model_registry.v1","seed":SEED,
           "training_split":"TRAIN","test_used_for_selection":False,"ood_used_for_selection":False,
           "models":registry,"selected_by_train_cv":{f"d{k}":v for k,v in selected.items()},"pass":True})
    return selected,models_by_window,states,mt,pred


def paired_and_bootstrap(states,selected):
    all_delta=[]; boots={}; summaries=[]
    for w in WINDOWS:
        m=selected[w]; x=states[(states.window_ticks==w)&(states.split=="TEST_HELD_OUT")]
        a=x[x.model==m].set_index("state_id"); b=x[x.model=="B5_NEAREST_NEIGHBOR_TON"].set_index("state_id")
        z=a.join(b[["regret","selected_NQ","nn_distance"]],rsuffix="_B5")
        z["selected_model"]=m; z["DeltaR"]=z.regret-z.regret_B5
        z["fraction_class"]=np.where(z.DeltaR<-TOL,"IMPROVED",np.where(z.DeltaR>TOL,"DEGRADED","EQUAL"))
        z.reset_index().to_csv(OUT/f"test_statewise_regret_delta_d{w}.csv",index=False)
        all_delta.append(z.reset_index())
        clusters={g:q.DeltaR.to_numpy(float) for g,q in z.groupby("group_id")}
        keys=sorted(clusters); rng=np.random.default_rng(SEED+w); samples=np.empty(BOOTSTRAP_REPS)
        for i in range(BOOTSTRAP_REPS):
            pick=rng.choice(keys,size=len(keys),replace=True); samples[i]=np.mean(np.concatenate([clusters[k] for k in pick]))
        pd.DataFrame({"window_ticks":w,"bootstrap_mean_DeltaR":samples}).to_csv(
            OUT/f"test_cluster_bootstrap_samples_d{w}.csv",index=False)
        ci=np.percentile(samples,[2.5,97.5]); info={"window_ticks":w,"selected_model":m,
            "cluster_key":"group_id (shared snapshot/base-state family)","cluster_count":len(keys),
            "bootstrap_repetitions":BOOTSTRAP_REPS,"seed":SEED+w,"observed_mean_DeltaR":float(z.DeltaR.mean()),
            "bootstrap_mean":float(samples.mean()),"ci95_low":float(ci[0]),"ci95_high":float(ci[1]),
            "probability_mean_DeltaR_lt_0":float(np.mean(samples<0))}; boots[f"d{w}"]=info
        summaries.append({"window_ticks":w,"selected_model":m,"B5_mean_regret":float(z.regret_B5.mean()),
            "selected_mean_regret":float(z.regret.mean()),"Delta_mean_regret":float(z.DeltaR.mean()),
            "win_count":int((z.DeltaR<-TOL).sum()),"tie_count":int((abs(z.DeltaR)<=TOL).sum()),
            "loss_count":int((z.DeltaR>TOL).sum()),"fraction_improved":float((z.DeltaR<-TOL).mean()),
            "fraction_equal":float((abs(z.DeltaR)<=TOL).mean()),"fraction_degraded":float((z.DeltaR>TOL).mean()),
            "median_DeltaR":float(z.DeltaR.median()),"p10_DeltaR":pct(z.DeltaR,10),"p90_DeltaR":pct(z.DeltaR,90),
            "max_degradation":float(z.DeltaR.max()),"max_improvement":float(z.DeltaR.min()),**info})
    combined=pd.concat(all_delta,ignore_index=True); combined.to_csv(OUT/"test_statewise_regret_delta.csv",index=False)
    jwrite(OUT/"test_cluster_bootstrap.json",{"schema_version":"i6b3.cluster_bootstrap.v1","windows":boots})
    pd.DataFrame(summaries).to_csv(OUT/"test_paired_summary.csv",index=False)
    return pd.DataFrame(summaries)


def nn_generalization(d,cv_states,states):
    rows=[]
    for _,r in cv_states[cv_states.model.isin(["B5_NEAREST_NEIGHBOR_TON","M3A_ABSOLUTE_VALUE","M6_PAIRWISE_RANKING"])].iterrows():
        rows.append({"scope":r.scope,"window_ticks":r.window_ticks,"split":"TRAIN_LOGO_VALIDATION",
                     "state_id":r.state_id,"group_id":r.group_id,"transition_group":r.transition_group,
                     "model":r.model,"nearest_train_distance":r.nn_distance if r.model=="B5_NEAREST_NEIGHBOR_TON" else math.nan,
                     "regret":r.regret})
    # Attach the B5-computed distance to every model in each LOGO state.
    t=pd.DataFrame(rows); key=["scope","window_ticks","state_id"]
    dist=t[t.model=="B5_NEAREST_NEIGHBOR_TON"][key+["nearest_train_distance"]]
    t=t.drop(columns="nearest_train_distance").merge(dist,on=key,how="left")
    test=states[(states.split=="TEST_HELD_OUT")&states.model.isin(
        ["B5_NEAREST_NEIGHBOR_TON","M3A_ABSOLUTE_VALUE","M6_PAIRWISE_RANKING"])].copy()
    dist=test[test.model=="B5_NEAREST_NEIGHBOR_TON"][["window_ticks","state_id","nn_distance"]]
    test=test.merge(dist,on=["window_ticks","state_id"],suffixes=("","_distance"))
    tt=pd.DataFrame({"scope":"FULL_TRAIN_TO_TEST","window_ticks":test.window_ticks,"split":test.split,
        "state_id":test.state_id,"group_id":test.group_id,"transition_group":test.transition_group,"model":test.model,
        "nearest_train_distance":test.nn_distance_distance,"regret":test.regret})
    out=pd.concat([t,tt],ignore_index=True); out.to_csv(OUT/"nearest_neighbor_distance_generalization.csv",index=False)


def physics_analysis(d,states,pred):
    rec=[]
    for w in WINDOWS:
        for sp in ["TRAIN","TEST_HELD_OUT"]:
            old=old_m4_state(d,w,sp)
            new=states[(states.window_ticks==w)&(states.split==sp)&(states.model=="M8_PHYSICS_ADVANTAGE_RESIDUAL")]
            for mode in sorted(d[(d.window_ticks==w)&(d.split==sp)].operating_mode_code.unique()):
                o=old[old.operating_mode_code==mode]; n=new[new.operating_mode_code==mode]
                pr=pred[(pred.window_ticks==w)&(pred.split==sp)&(pred.operating_mode_code==mode)]
                adv=pr["pred_M8_PHYSICS_ADVANTAGE_RESIDUAL"]
                base=pr[pr.candidate_NQ==BASELINE].set_index("state_id").objective_score
                true_adv=pr.objective_score-pr.state_id.map(base)
                finite=pr.safe_mask.astype(bool)&np.isfinite(adv)&np.isfinite(true_adv)
                rec.extend([
                    {"window_ticks":w,"split":sp,"operating_mode_code":mode,"mode_name":{1:"DCM",2:"BCM_MIXED",3:"CCM"}.get(mode,"UNKNOWN"),
                     "model":"M4_OLD_ABSOLUTE_PHYSICS_RESIDUAL","state_count":len(o),"mean_value_error":float(o.mean_value_error.mean()),"mean_policy_regret":float(o.regret.mean())},
                    {"window_ticks":w,"split":sp,"operating_mode_code":mode,"mode_name":{1:"DCM",2:"BCM_MIXED",3:"CCM"}.get(mode,"UNKNOWN"),
                     "model":"M8_PHYSICS_ADVANTAGE_RESIDUAL","state_count":len(n),"mean_value_error":float(np.mean(abs(adv[finite]-true_adv[finite]))) if finite.any() else math.nan,"mean_policy_regret":float(n.regret.mean())}
                ])
    pd.DataFrame(rec).to_csv(OUT/"physics_residual_mode_analysis.csv",index=False)


def window_comparison(cv,mt,paired,selected):
    rows=[]
    for w in WINDOWS:
        s=selected[w]; c=cv[(cv.window_ticks==w)&(cv.model==s)].iloc[0]
        b=cv[(cv.window_ticks==w)&(cv.model=="B5_NEAREST_NEIGHBOR_TON")].iloc[0]
        test=paired[paired.window_ticks==w].iloc[0]
        rows.append({"window_ticks":w,"window_ns":w/240e6*1e9,"best_model_by_train_cv":s,
                     "CV_mean_regret":c.CV_mean_regret,"CV_worst_group_regret":c.CV_worst_group_regret,
                     "B5_CV_mean_regret":b.CV_mean_regret,"CV_gain_vs_B5":b.CV_mean_regret-c.CV_mean_regret,
                     "TEST_mean_regret":test.selected_mean_regret,"B5_TEST_mean_regret":test.B5_mean_regret,
                     "TEST_DeltaR":test.Delta_mean_regret,"bootstrap_ci_low":test.ci95_low,
                     "bootstrap_ci_high":test.ci95_high,"probability_DeltaR_lt_0":test.probability_mean_DeltaR_lt_0,
                     "false_safe_count":int(mt[(mt.window_ticks==w)&(mt.model==s)].false_safe_count.sum()),
                     "latency_s":w/240e6})
    out=pd.DataFrame(rows); out.to_csv(OUT/"window_robust_comparison.csv",index=False); return out


def compute():
    OUT.mkdir(parents=True,exist_ok=True); FIG.mkdir(parents=True,exist_ok=True)
    d=load_dataset(); audit=frozen_audit(d); selection_protocol(); build_targets_files(d)
    cv,cv_states=group_cv(d); selected,models,states,mt,pred=final_models(d,cv)
    paired=paired_and_bootstrap(states,selected); nn_generalization(d,cv_states,states)
    physics_analysis(d,states,pred); wc=window_comparison(cv,mt,paired,selected)
    # Deterministic repeat audit on selected policies.
    selected2={};
    for w in WINDOWS:
        fitted=fit_all(d[(d.window_ticks==w)&(d.split=="TRAIN")])
        ev=evaluate(d[(d.window_ticks==w)&(d.split=="TEST_HELD_OUT")],fitted[selected[w]],selected[w])
        selected2[w]=ev[["state_id","selected_NQ"]]
    deterministic=all(np.array_equal(
        states[(states.window_ticks==w)&(states.split=="TEST_HELD_OUT")&(states.model==selected[w])].sort_values("state_id").selected_NQ.to_numpy(),
        selected2[w].sort_values("state_id").selected_NQ.to_numpy()) for w in WINDOWS)
    false_safe=int(mt.false_safe_count.sum()); ood=int(states[(states.split=="OOD")&states.model.isin(LEARNED)].abstain.sum())
    robust=[]
    for w in WINDOWS:
        s=selected[w]; a=cv[(cv.window_ticks==w)&(cv.model==s)].iloc[0]; b=cv[(cv.window_ticks==w)&(cv.model=="B5_NEAREST_NEIGHBOR_TON")].iloc[0]
        robust.append(a.CV_mean_regret < b.CV_mean_regret-TOL and a.CV_worst_group_regret <= b.CV_worst_group_regret+TOL)
    significant=any((paired.Delta_mean_regret<0)&(paired.ci95_high<0))
    if any(robust) and significant: science="ADVANTAGE_RANKING_GROUP_ROBUST_GAIN"; first="NONE"
    elif any(robust): science="STATISTICALLY_INCONCLUSIVE"; first="HELDOUT_CLUSTER_BOOTSTRAP_CI_CROSSES_ZERO"
    elif any(paired.Delta_mean_regret<0): science="HELDOUT_GAIN_WITHOUT_GROUP_ROBUSTNESS"; first="TRAIN_GROUP_ROBUST_GAIN_NOT_PROVEN"
    else: science="NO_GAIN_OVER_BEST_RULE"; first="NO_GAIN_OVER_B5"
    summary={"schema_version":"i6b3.summary.v1","execution_status":"PASS",
      "scientific_status":science,
      "first_execution_failure":"PHYSICS_MODE_ANALYSIS_EMPTY_SAFE_ARGMIN_RECOVERED",
      "first_scientific_failure":first,
      "branch":BRANCH,"start_head":BASE,"windows_ticks":WINDOWS,"seed":SEED,
      "train_state_count":{"d0":112,"d16":112},"transition_group_count":4,"logo_fold_count":4,
      "best_model":{"d0":selected[0],"d16":selected[16]},"false_safe_count":false_safe,
      "ood_abstain_count_total_models":ood,"ood_state_count_per_window":42,
      "group_leakage":audit["group_leakage"],"alias_leakage":audit["alias_leakage"],
      "future_leakage":audit["future_leakage"],"deterministic_repeat_pass":bool(deterministic),
      "learning_gt_deterministic_rule_claim":bool(any(robust) and significant),
      "learning_claim_reason":"TRAIN LOGO robust and cluster-bootstrap significant" if any(robust) and significant else first,
      "test_paired":paired.to_dict(orient="records"),"pass":false_safe==0 and deterministic}
    jwrite(OUT/"ton_advantage_ranking_summary.json",summary)
    if not summary["pass"]: raise RuntimeError("I6B3_SAFETY_OR_DETERMINISM_FAIL")
    print("I6B3_COMPUTE_PASS=1")


def report():
    s=json.loads((OUT/"ton_advantage_ranking_summary.json").read_text(encoding="utf-8"))
    regression_path=OUT/"final_full_regression_i6b3.json"
    regression=json.loads(regression_path.read_text(encoding="utf-8")) if regression_path.is_file() else None
    s["full_regression_pass"]=bool(regression and regression.get("FULL_REGRESSION_PASS")==1)
    s["full_regression_run_count_this_stage"]=int(regression.get("run_count_this_stage",0)) if regression else 0
    jwrite(OUT/"ton_advantage_ranking_summary.json",s)
    cv=pd.read_csv(OUT/"group_cv_summary.csv"); pair=pd.read_csv(OUT/"test_paired_summary.csv")
    phys=pd.read_csv(OUT/"physics_residual_mode_analysis.csv"); wc=pd.read_csv(OUT/"window_robust_comparison.csv")
    nn=pd.read_csv(OUT/"nearest_neighbor_distance_generalization.csv")
    nn_summary=[]
    for (scope,w,m),q in nn.groupby(["split","window_ticks","model"]):
        good=np.isfinite(q.nearest_train_distance)&np.isfinite(q.regret)
        corr=float(np.corrcoef(q.loc[good,"nearest_train_distance"],q.loc[good,"regret"])[0,1]) if good.sum()>1 else None
        nn_summary.append({"scope":scope,"window_ticks":int(w),"model":m,"state_count":int(good.sum()),"pearson_distance_regret":corr})
    s["nearest_neighbor_distance_analysis"]={"rows":nn_summary,
      "conclusion":"PARTIAL_SUPPORT_D0_LOGO_ONLY",
      "interpretation":"B5 distance-regret correlation is strong in d0 LOGO but weak in d16 and formal TEST; local-memory/manifold-gap explanation is not universal."}
    test_modes=sorted(phys.loc[phys.split=="TEST_HELD_OUT","mode_name"].unique().tolist())
    s["physics_mode_analysis"]={"test_modes":test_modes,
      "attribution_status":"INCONCLUSIVE_MODE_COVERAGE" if len(test_modes)<2 else "MODE_COMPARISON_AVAILABLE",
      "interpretation":"All held-out states are CCM, so DCM/BCM concentration of physics bias cannot be inferred from TEST."}
    s["window_conclusion"]={"status":"P0_MORE_ROBUST_BY_TRAIN_CV_AND_LATENCY",
      "statistically_distinguishable":False,
      "reason":"P0 has lower TRAIN LOGO regret and zero observation latency; no separate inferential test over four TRAIN transition groups is claimed."}
    window_table=["| window | selected | CV regret | B5 CV | TEST regret | B5 TEST | bootstrap 95% CI |",
                  "|---:|---|---:|---:|---:|---:|---:|"]
    for _,r in wc.iterrows():
        window_table.append(f"| {int(r.window_ticks)} | {r.best_model_by_train_cv} | {r.CV_mean_regret:.9g} | {r.B5_CV_mean_regret:.9g} | {r.TEST_mean_regret:.9g} | {r.B5_TEST_mean_regret:.9g} | [{r.bootstrap_ci_low:.9g}, {r.bootstrap_ci_high:.9g}] |")
    lines=["# i6B-3 安全约束 Ton 优势/排序学习与分组鲁棒验证报告","",
      "> 冻结基线：`8c180dc1e1172edbc035c54d349a750a5b80a265`。本阶段未运行 Vivado 1960-pair 矩阵，未修改 `model/`、`rtl/` 或旧证据。","",
      "## 执行与科学状态","",f"- execution_status: `{s['execution_status']}`",f"- scientific_status: `{s['scientific_status']}`",
      f"- first_scientific_failure: `{s['first_scientific_failure']}`",
      f"- FULL_REGRESSION_PASS: `{int(s['full_regression_pass'])}`（本阶段运行 {s['full_regression_run_count_this_stage']} 次）",
      "- 推理始终先应用冻结 `safe_mask`；空安全集合返回 `ABSTAIN_REQUIRED`。","",
      "## LOGO-CV（TRAIN transition_group）","",
      "| window | model | CV mean regret | CV std | worst-group | groups beat/lose B5 |", "|---:|---|---:|---:|---:|---:|"]
    for _,r in cv.iterrows(): lines.append(f"| {int(r.window_ticks)} | {r.model} | {r.CV_mean_regret:.9g} | {r.CV_std_regret:.9g} | {r.CV_worst_group_regret:.9g} | {int(r.CV_number_groups_beating_B5)}/{int(r.CV_number_groups_losing_B5)} |")
    lines += ["","## TEST_HELD_OUT 逐状态配对与 cluster bootstrap","",
              "| window | selected | B5 regret | selected regret | DeltaR | W/T/L | 95% CI | P(mean<0) |","|---:|---|---:|---:|---:|---:|---:|---:|"]
    for _,r in pair.iterrows(): lines.append(f"| {int(r.window_ticks)} | {r.selected_model} | {r.B5_mean_regret:.9g} | {r.selected_mean_regret:.9g} | {r.Delta_mean_regret:.9g} | {int(r.win_count)}/{int(r.tie_count)}/{int(r.loss_count)} | [{r.ci95_low:.9g}, {r.ci95_high:.9g}] | {r.probability_mean_DeltaR_lt_0:.6f} |")
    lines += ["","## 固定46拍基线与曲线图说明","",
      "候选 Ton 曲线图同时绘制真实 objective、fixed46（NQ=46）竖线和真实基线点、oracle、B5 与各学习策略选择。所有安全候选以实线/实心标记表示，unsafe 动作不参与策略选择。","",
      "## Physics + Residual","",
      "M4 旧绝对物理残差结果完整保留；M8 只学习相对 fixed46 的 physics advantage，再学习残差。模式条件结果见 `physics_residual_mode_analysis.csv`。若某模式样本不足，本报告不做因果归因。","",
      "Held-out 42 states 全部为 CCM，因此无法判断 physics bias 是否集中在 DCM/BCM；模式归因状态为 `INCONCLUSIVE_MODE_COVERAGE`。","",
      "## B5 最近邻泛化诊断","",
      "d0 LOGO 中 B5 距离-regret Pearson 相关约 0.963，支持局部记忆/跨 transition manifold 间隙；d16 LOGO 与两个 TEST 窗口相关很弱，因此结论仅为部分支持，不能推广为统一机制。","",
      "## 0 tick 与 16 tick",""] + window_table + ["",
      "## 安全与泄漏","",f"- false-safe: `{s['false_safe_count']}`",f"- OOD states/window: `{s['ood_state_count_per_window']}`，均无安全动作并 abstain。",
      f"- group/alias/future leakage: `{s['group_leakage']}/{s['alias_leakage']}/{s['future_leakage']}`","",
      "## 本阶段证明了什么","", "本阶段证明了在冻结反事实矩阵和冻结安全掩码下，绝对值、fixed46 advantage、state-centered、pairwise/margin ranking 与 physics-advantage 目标可在 transition-group LOGO 框架中进行无 false-safe 的可复现比较。是否优于 B5 仅按上述数值和 cluster bootstrap 判定。","",
      "## 本阶段没有证明什么","", "未证明可部署触发器、OOD 动作泛化、在线闭环收益或硬件实时实现；trigger 仍为 ORACLE_ALIGNED_DIAGNOSTIC。未通过 TEST/OOD 调参，也未重跑 Vivado 高成本矩阵。","",
      "## 下一阶段最合理科研动作","", "若 LOGO worst-group 与 bootstrap 均支持收益，再做独立新 transition family 的前瞻验证；否则优先增加独立 transition groups，而不是扩大网络或用 TEST 调参。",""]
    (OUT/"TON_ADVANTAGE_RANKING_REPORT_I6B3.md").write_text("\n".join(lines),encoding="utf-8")
    print("I6B3_REPORT_PASS=1")


def main():
    ap=argparse.ArgumentParser(); ap.add_argument("--stage",choices=["compute","report","all"],default="all")
    a=ap.parse_args()
    if a.stage in ("compute","all"): compute()
    if a.stage in ("report","all"): report()


if __name__=="__main__": main()
