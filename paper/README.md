# IEEE paper: R3 Controller

**A Safety-Layered, Cross-Platform Bluetooth Low Energy Teleoperation Interface for a Low-Cost Inspection Robot**

| File | What it is |
|---|---|
| `r3_controller_ieee.tex` | Paper source. IEEE conference format, 27 references. |
| `fig_app.jpg` | App screenshot used in Fig. 2. |
| `r3_controller_ieee_preview.pdf` | Preview build, 5 pages. |

The preview PDF was built without the official `IEEEtran` class, so it uses a similar fallback layout. In that layout Fig. 2 is a drawn schematic instead of the screenshot. Build the final version as described below.

## Build the official IEEE version

### Overleaf (easiest)

1. Create a **New Project → Upload Project** and upload `r3_controller_ieee.tex` and `fig_app.jpg`.
2. Compile with **pdfLaTeX**. Overleaf includes `IEEEtran`, so the real IEEE layout and the screenshot figure are used automatically.

### Local TeX Live or MiKTeX

```powershell
pdflatex r3_controller_ieee.tex
pdflatex r3_controller_ieee.tex
```

Run it twice so the cross-references resolve.

## Before you submit

- Replace the placeholder authors, affiliations and e-mails. Search for `First Author`.
- Check the target conference's page limit and template version.
- For Fig. 2, a screenshot taken on a real phone would be stronger.
- The evaluation measures the **app side only**. If you can, add measurements with the physical robot:
  - end-to-end latency over BLE
  - stop time after the link is cut
  - a small user study
- Re-check the references against the publishers' pages. Some recent ones (2026) have no volume or page numbers yet.

## Reproduce the measurements

```powershell
flutter test benchmark/controller_bench_test.dart
```

Results are written to `benchmark/results.json`. The run reported in the paper is saved as `benchmark/results_paper.json`. Re-runs vary slightly. For example, the median input-to-command latency was 47 µs in the paper's run and 50 µs in a later run.
