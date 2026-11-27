"""Condition monitoring: a local drag on the rail, found from telemetry.

Host-side analysis, not part of the firmware. Input: the telemetry of an
inspection run (100 Hz, integer units, as the host receives it). Only the
constant-speed parts are used: there the force command is what the axis
friction takes, so a local defect shows up as extra force at one position.

Feature vector per run: in 32 position bins of 25 mm, the mean of
F sign(v) - (c |v| + fc) with the nominal friction model, minus the run
median (friction level changes with temperature and lubrication).

Three detectors are compared on the same features. The feature vectors of
the study are published in data/condition_monitoring.npz; the inspection
runs that produced them come from the simulation rig of the core
repository (python/crane/inspection.py there).
"""

from __future__ import annotations

import numpy as np

EDGES = np.linspace(-0.40, 0.40, 33)
CENTRES = 0.5 * (EDGES[1:] + EDGES[:-1])


def features(tel: list, c: float, fc: float) -> np.ndarray:
    """tel: host.Telemetry records of one inspection run; c, fc: nominal
    viscous (N s/m) and Coulomb (N) friction of the axis."""
    x = np.array([t.x_m for t in tel])
    v = np.array([t.v_m_s for t in tel])
    f = np.array([t.f_n for t in tel])
    xr = np.array([t.x_ref_m for t in tel])
    dt = 0.01
    vr = np.gradient(xr, dt)
    ar = np.gradient(vr, dt)
    cruise = (np.abs(vr) > 0.3) & (np.abs(ar) < 0.05) & (np.abs(v) > 0.2)
    res = f * np.sign(v) - (c * np.abs(v) + fc)
    idx = np.digitize(x, EDGES) - 1
    out = np.full(len(CENTRES), np.nan)
    for b in range(len(CENTRES)):
        sel = cruise & (idx == b)
        if sel.sum() >= 2:
            out[b] = res[sel].mean()
    med = np.nanmedian(out)
    out = np.where(np.isnan(out), med, out)
    return out - med


# --- detectors: fit on healthy runs, score = larger is more anomalous -------
class FixedThreshold:
    """Physics residual only: the largest bin value."""

    name = "physics residual, fixed threshold"

    def fit(self, healthy: np.ndarray) -> "FixedThreshold":
        return self

    def score(self, feats: np.ndarray) -> np.ndarray:
        return feats.max(axis=1)

    def locate(self, feats: np.ndarray) -> np.ndarray:
        return CENTRES[feats.argmax(axis=1)]


class LearnedBaseline:
    """Per-bin mean and spread of healthy runs (statistical process monitoring)."""

    name = "physics residual, learned baseline"

    def fit(self, healthy: np.ndarray) -> "LearnedBaseline":
        self.mu = healthy.mean(axis=0)
        self.sd = healthy.std(axis=0, ddof=1) + 1e-3
        return self

    def z(self, feats: np.ndarray) -> np.ndarray:
        return (feats - self.mu) / self.sd

    def score(self, feats: np.ndarray) -> np.ndarray:
        return self.z(feats).max(axis=1)

    def locate(self, feats: np.ndarray) -> np.ndarray:
        return CENTRES[self.z(feats).argmax(axis=1)]


class Forest:
    """Isolation forest on the same feature vector (scikit-learn)."""

    name = "isolation forest"

    def fit(self, healthy: np.ndarray) -> "Forest":
        from sklearn.ensemble import IsolationForest
        self.m = IsolationForest(n_estimators=300, random_state=0).fit(healthy)
        return self

    def score(self, feats: np.ndarray) -> np.ndarray:
        return -self.m.score_samples(feats)

    def locate(self, feats: np.ndarray) -> np.ndarray | None:
        return None


def study(data: dict) -> dict:
    """Thresholds from the healthy validation runs only (no false alarm
    there); false alarms on new healthy runs; detection per defect size;
    position error over detected runs of 1 N and more."""
    sizes = [float(s) for s in data["sizes"]]
    res = {}
    for det in (FixedThreshold(), LearnedBaseline(), Forest()):
        det.fit(data["train"])
        thr = det.score(data["valid"]).max()
        fa = float((det.score(data["test_healthy"]) > thr).mean())
        rates, loc = [], []
        for j, s in enumerate(sizes):
            feats, pos = data[f"defect_{j}"], data[f"defect_pos_{j}"]
            hit = det.score(feats) > thr
            rates.append(float(hit.mean()))
            where = det.locate(feats)
            if where is not None and s >= 1.0:
                loc += list(np.abs(where[hit] - pos[hit]) * 1e3)
        res[det.name] = {"false_alarm": fa, "detection": rates,
                         "loc_err_mm": (float(np.median(loc)), float(np.max(loc))) if loc else None}
    return res
