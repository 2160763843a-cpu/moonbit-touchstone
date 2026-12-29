#!/usr/bin/env python3
"""Generate independent numeric reference values for moonbit-touchstone.

scikit-rf is preferred when available, but this environment does not have it
installed; the script therefore implements the standard 2-port formulas with
NumPy and records the engine used in evidence/reference.json.  The MoonBit
test suite asserts against the generated JSON values (tolerance 1e-9).

Reference operations on the same 1 GHz complex 2-port networks:
  - S -> Z and S -> Y conversions (reference impedance 50 ohm)
  - cascade(A, B) (A first, then B) through ABCD matrices
  - renormalize(A, 75 ohm) using the standard matrix formula
"""

import json
from pathlib import Path

import numpy as np

try:  # pragma: no cover - optional cross-check library
    import skrf as rf  # type: ignore
    ENGINE = f"scikit-rf {rf.__version__}"
except Exception:  # scikit-rf is not installed in this environment
    ENGINE = f"numpy {np.__version__} (scikit-rf not installed)"


def mat_to_json(m):
    """Complex 2x2 ndarray -> nested lists of [re, im] pairs."""
    return [[[float(np.real(x)), float(np.imag(x))] for x in row] for row in m]


def s_to_z(s, z0):
    eye = np.eye(s.shape[0], dtype=complex)
    return z0 * (eye + s) @ np.linalg.inv(eye - s)


def s_to_y(s, z0):
    eye = np.eye(s.shape[0], dtype=complex)
    return (1.0 / z0) * (eye - s) @ np.linalg.inv(eye + s)


def s_to_abcd(s, z0):
    s11, s12 = s[0, 0], s[0, 1]
    s21, s22 = s[1, 0], s[1, 1]
    denom = 2.0 * s21
    a = ((1.0 + s11) * (1.0 - s22) + s12 * s21) / denom
    b = ((1.0 + s11) * (1.0 + s22) - s12 * s21) * z0 / denom
    c = ((1.0 - s11) * (1.0 - s22) - s12 * s21) / z0 / denom
    d = ((1.0 - s11) * (1.0 + s22) + s12 * s21) / denom
    return np.array([[a, b], [c, d]], dtype=complex)


def abcd_to_s(abcd, z0):
    a, b = abcd[0, 0], abcd[0, 1]
    c, d = abcd[1, 0], abcd[1, 1]
    b_over_z0 = b / z0
    c_times_z0 = c * z0
    denom = a + b_over_z0 + c_times_z0 + d
    return np.array(
        [
            [
                (a + b_over_z0 - c_times_z0 - d) / denom,
                2.0 * (a * d - b * c) / denom,
            ],
            [2.0 / denom, (-a + b_over_z0 - c_times_z0 + d) / denom],
        ],
        dtype=complex,
    )


def cascade(s_a, s_b, z0):
    abcd = s_to_abcd(s_a, z0) @ s_to_abcd(s_b, z0)
    return abcd_to_s(abcd, z0)


def renormalize(s, old_z0, new_z0):
    r = (new_z0 - old_z0) / (new_z0 + old_z0)
    eye = np.eye(s.shape[0], dtype=complex)
    return (s - r * eye) @ np.linalg.inv(eye - r * s)


def main():
    z0 = 50.0
    new_z0 = 75.0
    freq_hz = 1.0e9
    s_a = np.array(
        [
            [0.20 + 0.10j, 0.05 - 0.03j],
            [0.75 + 0.20j, -0.10 + 0.08j],
        ],
        dtype=complex,
    )
    s_b = np.array(
        [
            [-0.15 + 0.05j, 0.10 + 0.02j],
            [0.60 - 0.15j, 0.25 - 0.10j],
        ],
        dtype=complex,
    )

    results = {
        "a_to_z": s_to_z(s_a, z0),
        "a_to_y": s_to_y(s_a, z0),
        "b_to_z": s_to_z(s_b, z0),
        "b_to_y": s_to_y(s_b, z0),
        "a_cascade_b": cascade(s_a, s_b, z0),
        "a_renormalize_75": renormalize(s_a, z0, new_z0),
        "b_renormalize_75": renormalize(s_b, z0, new_z0),
    }

    payload = {
        "description": "Independent NumPy reference values for moonbit-touchstone validation",
        "engine": ENGINE,
        "scikit_rf_available": not ENGINE.startswith("numpy"),
        "frequency_hz": freq_hz,
        "z0": z0,
        "new_z0": new_z0,
        "input_a_s": mat_to_json(s_a),
        "input_b_s": mat_to_json(s_b),
        "results": {name: mat_to_json(mat) for name, mat in results.items()},
    }

    root = Path(__file__).resolve().parent.parent
    out_dir = root / "evidence"
    out_dir.mkdir(exist_ok=True)
    out_path = out_dir / "reference.json"
    with out_path.open("w", encoding="utf-8") as f:
        json.dump(payload, f, indent=2, sort_keys=True)
        f.write("\n")
    print(f"wrote {out_path}")
    print(f"engine: {ENGINE}")


if __name__ == "__main__":
    main()
