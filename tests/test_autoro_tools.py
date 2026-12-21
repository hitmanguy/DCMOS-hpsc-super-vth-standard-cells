"""Offline unit tests for SKILL helper scripts and Cadence library integrity."""

from __future__ import annotations

import math
import py_compile
from pathlib import Path

import pytest

from scripts.autoro_tools import measure_one, parse

REPO_ROOT = Path(__file__).resolve().parent.parent
SCRIPTS_DIR = REPO_ROOT / "scripts"
LIB_DIR = REPO_ROOT / "hpsc_cells"

CORE_CELLS = ["XOR2", "XNR2", "XOR3", "XNR3", "HA", "FA", "MAC1", "MAC2"]


def test_python_scripts_compile() -> None:
    py_files = sorted(SCRIPTS_DIR.glob("*.py"))
    assert len(py_files) == 3
    for py_file in py_files:
        py_compile.compile(str(py_file), doraise=True)


def test_autoro_parse_and_measure_synthetic_ring_oscillator(tmp_path: Path) -> None:
    # Synthesize a 1 GHz ring oscillator (T = 1 ns) over 10 ns with constant 20 uA supply current.
    vdd = 1.0
    freq_expected = 1.0e9
    i_supply = 20.0e-6
    tstop = 10.0e-9
    dt = 0.05e-9

    ro_scs = tmp_path / "ro.scs"
    ro_scs.write_text(
        f"parameters VDD={vdd}\n"
        f"save n0 midnode V_DUT:p\n"
        f"tran tran stop={tstop}\n",
        encoding="utf-8",
    )

    psf_dir = tmp_path / "psf"
    psf_dir.mkdir()
    lines = ["HEADER", "VALUE"]
    n_steps = int(round(tstop / dt)) + 1
    for k in range(n_steps):
        t = k * dt
        v_mid = vdd * (0.5 + 0.5 * math.sin(2.0 * math.pi * freq_expected * t))
        lines.append(f'"time" {t:.12e}')
        lines.append(f'"midnode" {v_mid:.8e}')
        lines.append(f'"V_DUT:p" {-i_supply:.8e}')
    psf_file = psf_dir / "tran.tran.tran"
    psf_file.write_text("\n".join(lines) + "\n", encoding="utf-8")

    ts, data = parse(str(psf_file), ["midnode", "V_DUT:p"])
    assert len(ts) == n_steps
    assert len(data["midnode"]) == n_steps

    res = measure_one(str(tmp_path))
    assert res is not None
    f_hz, p_w, periods = res
    assert f_hz == pytest.approx(freq_expected, rel=0.02)
    assert p_w == pytest.approx(vdd * i_supply, rel=0.01)
    assert periods >= 6


def test_core_eight_cells_present_with_schematics() -> None:
    for cell in CORE_CELLS:
        sch = LIB_DIR / cell / "schematic" / "sch.oa"
        assert sch.exists(), f"Missing OpenAccess schematic for {cell}: {sch}"


def test_no_windows_unsafe_colons_or_lockfiles() -> None:
    skip = {".git", ".pytest_cache", "__pycache__"}
    bad_files = []
    for path in REPO_ROOT.rglob("*"):
        if any(part in skip for part in path.parts):
            continue
        rel = str(path.relative_to(REPO_ROOT))
        if ":" in rel or rel.endswith(".cdslck"):
            bad_files.append(rel)
    assert bad_files == [], f"Found unsafe/lock files: {bad_files}"
