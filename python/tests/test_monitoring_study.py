"""Condition-monitoring study on the published feature vectors
(experiment, not a product requirement)."""

from __future__ import annotations

from pathlib import Path

import numpy as np

from crane.monitoring import study

DATA = Path(__file__).resolve().parents[2] / "data" / "condition_monitoring.npz"


def test_study_reproduces_the_published_finding():
    with np.load(DATA) as f:
        data = {k: f[k] for k in f.files}
    assert data["train"].shape == (60, 32)
    res = study(data)
    i1 = [float(s) for s in data["sizes"]].index(1.0)
    base = res["physics residual, learned baseline"]
    forest = res["isolation forest"]
    assert base["false_alarm"] <= 0.05 and base["detection"][i1] >= 0.9
    assert base["loc_err_mm"][1] < 40.0
    assert forest["detection"][i1] < base["detection"][i1]
