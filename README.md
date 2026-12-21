# Super-Vth Standard Cells with Improved EDP (HPSC, GPDK 45 nm)

[![CI](https://github.com/hitmanguy/DCMOS-hpsc-super-vth-standard-cells/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/hitmanguy/DCMOS-hpsc-super-vth-standard-cells/actions/workflows/ci.yml)
![Cadence](https://img.shields.io/badge/Cadence-Virtuoso_IC23.1_|_Spectre-B91C1C)
![Process](https://img.shields.io/badge/PDK-GPDK_45nm-0F766E)
![Automation](https://img.shields.io/badge/SKILL-autosim.il_%26_autoro-1D4ED8)

Transistor-level **Cadence Virtuoso / Spectre** implementation and automated characterization suite reproducing the **Hybrid Pass-Transistor logic with Static CMOS output (HPSC)** standard-cell library from:

> S. Yadav, M. Oude Alink, and A. Kokkeler, *"Super-Vth Standard Cells with Improved EDP,"* **IEEE Transactions on Computer-Aided Design of Integrated Circuits and Systems (TCAD)**, vol. 45, no. 3, Mar. 2026.

Includes all **8 target standard cells** (`XOR2`, `XNR2`, `XOR3`, `XNR3`, `HA`, `FA`, `MAC1`, `MAC2`) plus supporting sub-blocks in **GPDK 45 nm**, a zero-testbench **Cadence SKILL** verification and ring-oscillator framework (`scripts/autosim.il`), cell-level and multi-bit structural MAC benchmarks against stock `gsclib045` cells, and the complete [13-slide presentation deck](docs/HPSC_Standard_Cells_DCMOS.pptx).

---

## Motivation & Core Architecture

Wearable and edge IoT nodes run XOR-heavy cryptography (AES) and MAC-heavy audio/ML inference on tiny batteries. Standard foundry CMOS cells optimize general power-performance-area (PPA), not minimum **energy-delay product (EDP = E x t_d)** in the super-threshold regime.

- **Sub-Vth (`VDD < Vth`):** Minimizes energy but suffers **`125x` delay spread over PVT**, slow frequency, weak noise immunity, and complex body-biasing margins.
- **Super-Vth (`VDD approx. 1.0 V`, `Vth approx. 0.6 V` in paper):** Delivers **`1.4x` delay spread over PVT**, high noise immunity, and strong logic levels suited for burst-then-sleep edge computing.

### Five Toolchain-Compatibility Rules
Alternative logic styles (PTL/CPL, GDI, dynamic) improve cell-level speed/EDP, yet commercial EDA tools reject them. This library follows **HPSC** so every cell behaves as a drop-in standard cell:

1. No weak logic levels (transmission gates pass full-swing `0` and `1`).
2. No floating internal or output nodes.
3. Static CMOS restoring inverter at every output.
4. Standard cell layout height and pin interface.
5. **Deterministic input capacitance** (independent of output load; commercial `XOR2` pin A exhibits a **`+409%` swing**, `1.20` to `6.11 fF`, when unprotected).

| Logic Family | Meets All 5 EDA Rules? |
| :--- | :---: |
| Static CMOS | Yes |
| **HPSC (This Work)** | **Yes** |
| PTL / CPL | No |
| GDI | No |
| Dynamic | No |

```mermaid
flowchart LR
    IN["Inputs (A, B, Cin, Sin)"] --> CORE["Pass-Transistor Core<br/>(Shorter stacks, internal B' generation)"]
    CORE --> TG["Transmission Gates (TG)<br/>(Full-swing logic, no weak '1'/'0')"]
    TG --> INV["Restoring Static CMOS Inverter<br/>(Drives load, isolates Cin from Cout)"]
    INV --> OUT["Outputs (Cout, Sout / Z)"]
```

---

## The Eight HPSC Standard Cells

Implemented as OpenAccess schematics and symbols under `hpsc_cells/` (alongside sub-blocks `AND2`, `ANDNAND*`, `NAND`, `INV*`, and `XOR2XNR2*`).

| Cell | Transistors | Logic Function / Decomposition | Notes |
| :--- | :---: | :--- | :--- |
| `XOR2` | 10T | `A ^ B` | Internal `B'` generation + green restoring output inverter |
| `XNR2` | 10T | `~(A ^ B)` | Dual of `XOR2` |
| `XOR3` | 18T | `A ^ B ^ C` | Divide-and-conquer from HPSC blocks |
| `XNR3` | 18T | `~(A ^ B ^ C)` | Dual of `XOR3` |
| `HA` | 16T | `Sout = A ^ B`, `Cout = A & B` | Half adder |
| `FA` | 30T | `Sout = A ^ B ^ Cin`, `Cout = Maj(A, B, Cin)` | Double-height in paper |
| `MAC1` | **19T** (vs. 22T) | `Sout = (A & B) ^ Sin`, `Cout = (A & B) & Sin` | Fused `AND + HA` (saves 3T vs. `6T + 16T`) |
| `MAC2` | **30T** (vs. 36T) | `Sout = (A & B) ^ Sin ^ Cin`, `Cout = Sin&Cin + (A&B)&(Sin^Cin)` | Fused `AND + FA` (saves 6T vs. `6T + 30T`) |

---

## Implementation Showcase (`MAC1`)

Every cell was verified functionally through `autosim()` transient voltage waveforms and transistor-level schematics in Cadence Virtuoso IC23.1.

| `MAC1` Transient Waveform (`autosim`) | `MAC1` Virtuoso Schematic (GPDK 45 nm HVT) |
| :---: | :---: |
| ![MAC1 Transient Waveform](docs/figures/mac1_transient_waveform.png) | ![MAC1 Cadence Virtuoso Schematic](docs/figures/mac1_schematic.png) |

---

## Quantitative Benchmarks

### 1. Cell-Level Pre-Layout Results (GPDK 45 nm HVT, TT, 1.0 V, 25 C)

Compared against stock `gsclib045` HVT X1 cells (`MAC1`/`MAC2` compared against `AND2 + ADDH` / `ADDF`). Positive frequency `%` = faster; negative power/energy/EDP/delay `%` = better.

| Cell | Freq Delta | Power Delta | Energy / Cycle | EDP Delta | Mean Delay | Worst Delay | Paper (65 nm TT): Freq / EDP |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **XOR2** | **`+13.7%`** | `+7.5%` | **`-4.0%`** | **`-11.1%`** | **`-9.8%`** | **`-12.9%`** | `+23.3% / -27.9%` |
| **XNR2** | **`+14.2%`** | `+8.7%` | **`-4.0%`** | **`-12.4%`** | **`-9.6%`** | **`-14.0%`** | `+21.2% / -24.3%` |
| **XOR3** | **`+6.5%`** | **`-7.0%`** | **`-12.6%`** | **`-16.7%`** | **`-2.4%`** | **`-9.8%`** | `+6.2% / -21.6%` |
| **XNR3** | **`+6.6%`** | **`-7.1%`** | **`-12.8%`** | **`-17.0%`** | **`-2.4%`** | **`-10.1%`** | `-1.1% / -13.0%` |
| **HA** | **`+6.4%`** | `+2.4%` | **`-3.1%`** | **`-5.5%`** | **`-5.0%`** | **`-12.6%`** | `+4.9% / -14.9%` |
| **FA** | **`+15.6%`** | `+42.0%` | `+26.3%` | `+18.9%` | **`-7.9%`** | `+2.8%` | `+40.0% / -40.6%` |
| **MAC1** | **`+13.6%`** | `+7.3%` | **`-5.4%`** | **`-16.1%`** | **`-12.5%`** | **`-10.0%`** | `+11.9% / -25.0%` |
| **MAC2** | `-6.1%` | `+15.0%` | `+29.6%` | `+54.7%` | `+2.6%` | **`-16.7%`** | `+13.7% / -37.1%` |

**Key takeaway:** **7 of 8 cells** are faster (`+6.4%` to `+15.6%`) and **6 of 8 cells** lower EDP (`-5.5%` to `-17.0%`) in pre-layout GPDK 45 nm HVT simulation, matching the directional trend of the IEEE TCAD 2026 silicon measurements (`-20.7%` to `-32.5%` EDP on 6 of 8 cells at 25 C).

![Cell-Level Frequency and EDP Comparison](docs/figures/cell_level_edp_comparison.png)

### 2. Multi-Bit Structural MAC Arrays (Schematic SVT, TT, 1.0 V, 25 C)

`P` = Proposed (HPSC), `C` = Commercial (`gsclib045`). Negative delta = proposed better.

| Config (`a x b / acc`) | Leakage `P / C` (nW) | Leakage Delta | Avg Delay `P / C` (ns) | Avg Delta | Max Delta | Energy / Cycle `P / C` (fJ) | Energy Delta |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `8x8 / 24` | `12.76 / 12.62` | `+1.1%` | `0.746 / 0.689` | `+8.2%` | `+2.6%` | `172.6 / 133.9` | `+28.9%` |
| `16x8 / 32` | `23.94 / 24.59` | **`-2.7%`** | `0.904 / 0.866` | `+4.4%` | `+11.9%` | `335.9 / 272.8` | `+23.1%` |
| `16x16 / 40` | `42.08 / 43.92` | **`-4.2%`** | `1.520 / 1.357` | `+12.0%` | `+2.6%` | `621.2 / 460.0` | `+35.0%` |
| `32x32 / 72` | `156.60 / 168.25` | **`-6.9%`** | `3.001 / 2.613` | `+14.9%` | `+16.8%` | `2662.5 / 1991.2` | `+33.7%` |

*Reference IEEE TCAD 2026 structural MACs (65 nm LP post-layout/silicon): leakage `-11.5%` to `-18.2%`, max delay `-3.2%` to `-29.4%`, dynamic power `-24.6%` to `-51.6%`.*

![Multi-Bit Structural MAC Array Scaling](docs/figures/mac_array_scaling.png)

**Root-cause observations:**
- Leakage drops monotonically from **`-2.7%`** (`16x8`) to **`-6.9%`** (`32x32`) as fused MAC cells cut total transistor count.
- Delay (`+4.4%` to `+14.9%`) and energy (`+23.1%` to `+35.0%`) lag in pre-layout schematic simulation because `MAC2`'s `Sin/Cin -> Cout` carry path is `20% / 32%` slower with unoptimized GPDK45 sizing and ideal drivers over fewer random vectors.

### 3. Deviations from the Reference Paper

| Aspect | IEEE TCAD 2026 Paper | This Reproduction |
| :--- | :--- | :--- |
| Technology | 65 nm LP, `Vth approx. 600 mV` | GPDK 45 nm HVT, `Vth = 0.51 V` (N) / `0.57 V` (P) |
| Supply / Corner | 1.2 V nominal, compared at 1.0 V | 1.0 V, TT, 25 C |
| Baseline | Foundry static CMOS cells | Stock `gsclib045` HVT X1 (`MAC`: `AND2 + ADDH/ADDF`) |
| Evaluation | Silicon test chip (`1 mm^2`) + post-layout sim | Pre-layout schematic simulation only |
| Sizing | 7-track height, `beta = 1.27` | Stock widths scaled with paper's Fig. 3 factors |
| Scope | Ring oscillators + 16 multi-bit MACs | Ring oscillators & delay arcs (HVT); 4 structural MACs (SVT) |

---

## Repository Structure

```text
DCMOS-hpsc-super-vth-standard-cells/
├── .github/workflows/ci.yml              # Python syntax, unit tests & library integrity CI
├── docs/
│   ├── HPSC_Standard_Cells_DCMOS.pptx    # Full 13-slide project presentation
│   └── figures/
│       ├── mac1_schematic.png            # Extracted Virtuoso MAC1 schematic
│       ├── mac1_transient_waveform.png   # Extracted autosim MAC1 transient waveform
│       ├── cell_level_edp_comparison.png # Reproducible 8-cell freq & EDP comparison
│       └── mac_array_scaling.png         # Reproducible 4-width MAC array scaling chart
├── hpsc_cells/                           # Cadence Virtuoso GPDK 45 nm OpenAccess library
│   ├── XOR2/, XNR2/, XOR3/, XNR3/
│   ├── HA/, FA/, MAC1/, MAC2/
│   ├── AND2/, ANDNAND*/, NAND/, INV*/, XOR2XNR2*/
│   └── TB_XOR2/, TT_XOR2/                # Schematic testbenches (transient caches excluded)
├── scripts/
│   ├── autosim.il                        # 634-line Cadence SKILL automation suite
│   ├── autoro_tools.py                   # Spectre PSF-ASCII ring-oscillator parser
│   ├── autosim_plot.py                   # Digital-style stacked waveform plotter
│   └── plot_benchmarks.py                # Reproducible benchmark figure generator
├── tests/
│   └── test_autoro_tools.py              # Offline unit & library integrity tests
└── requirements.txt                      # Python plotting/testing dependencies
```

---

## Running with Cadence Virtuoso & `autosim.il`

### Prerequisites
- **Cadence Virtuoso (IC23.1)** and **Spectre**
- **GPDK045** PDK (`models/spectre/gpdk045.scs`) and **gsclib045** (for `?ref` comparisons)
- Python 3 with `matplotlib` (for `autosim_plot.py` waveform PNGs)

### 1. Register Libraries in `cds.lib`
```text
DEFINE hpsc_cells  <repo>/hpsc_cells
DEFINE gpdk045     <path-to>/gpdk045_v_6_0/gpdk045
DEFINE gsclib045   <path-to>/gsclib045_svt_v4.8/gsclib045/oa22/gsclib045
DEFINE basic       <IC-install>/tools/dfII/etc/cdslib/basic
DEFINE analogLib   <IC-install>/tools/dfII/etc/cdslib/artist/analogLib
```

### 2. Load `autosim.il` in the Virtuoso CIW
```lisp
autosimRoot   = "/path/to/DCMOS-hpsc-super-vth-standard-cells"
autosimModel  = "/path/to/gpdk045_v_6_0/models/spectre/gpdk045.scs"
autosimPython = "env -u LD_PRELOAD -u LD_LIBRARY_PATH python3"
load(strcat(autosimRoot "/scripts/autosim.il"))
```

### 3. Functional, Delay & Truth-Table Verification (`autosim`)
```lisp
autosim("XOR2" ?expect (lambda (a b) list(mod(a+b 2))))
autosim("HA"   ?expect (lambda (a b) list(a*b mod(a+b 2))))
autosim("FA"   ?expect (lambda (a b cin) list(if(a+b+cin >= 2 1 0) mod(a+b+cin 2))))
autosim("MAC2" ?expect (lambda (a b cin sin) list(if(a*b+cin+sin >= 2 1 0) mod(a*b+cin+sin 2))))
autosim("XOR3" ?vdd 0.9 ?corner "ss" ?temp 100 ?T 2n)
```
Outputs truth table, `waves.txt`, PNG waveform, and `delay.csv` (50%-to-50% input-to-output arcs) into `results/autosim/<cell>/`.

### 4. Ring-Oscillator Comparison vs. Stock Cells (`autoro`)
```lisp
autoro("XOR2" ?ref "XOR2X1")
autoro("HA"   ?ref "ADDHX1")
autoro("XOR2" ?ref "XOR2X1" ?path "A" ?side '(0))
autoro("AND2" ?ref "AND2X1" ?vdd 0.9 ?corner "ss" ?temp 100 ?tstop 60n)
```
Builds NAND2-enabled rings with equal wiring and writes frequency, power, energy/cycle, and EDP comparisons to `results/autoro/<cell>/ro_summary.txt` and `ro.csv`.

*(Notes: `MAC1` has no explicit VDD pin and `MAC2` has no explicit VSS pin as drawn; `autosim.il` handles both automatically. Transient Maestro run caches with colon timestamps were excluded from git for cross-platform NTFS compatibility.)*

---

## Offline Verification (No Cadence License Needed)

```bash
pip install -r requirements.txt
python -m py_compile scripts/*.py
python -m pytest -v
python scripts/plot_benchmarks.py
```

---

## Team Members

1. **Sahil Chauhan**
2. **Gnan Ravi Gowda**
3. **Saarthak Singh**
4. **Tharanth T J**
5. **Akshat Kashyap**
6. **Anirudh R Rao**

## Usage & Attribution

No open-source license is applied to this repository. It is published for academic, educational, and portfolio reference.

- **Project artifacts:** The Cadence Virtuoso schematics, SKILL/Python automation scripts (`autosim.il`, `autoro_tools.py`, `autosim_plot.py`, `plot_benchmarks.py`), and simulation analysis are joint work of the six listed team members. Please contact the authors before redistributing or reusing the library outside personal study.
- **Third-party PDK & EDA tools:** No Cadence PDK (`gpdk045`) or foundry standard-cell (`gsclib045`) files are included in this repository; reproducing Spectre simulations requires separate licensed access to Cadence Virtuoso, Spectre, and the PDK.
- **Source paper content:** Reference figures and published benchmark tables cited inside `docs/HPSC_Standard_Cells_DCMOS.pptx` remain the copyright of IEEE and the original paper authors (Yadav, Oude Alink, and Kokkeler, IEEE TCAD, vol. 45, no. 3, Mar. 2026).
