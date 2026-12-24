# NeuroScan Assist: Reliability-Aware 3D Brain Tumor Analysis

A MATLAB system around a pretrained 3D U-Net that outlines brain tumors in MRI. It measures how accurate the outline is, shows **where the AI is unsure**, tests what happens when an **MRI type is missing**, raises a **"needs expert review"** flag, splits the tumor into **zones**, and presents everything in a **3D app** with one-click PDF reports. It also opens up the network to study what its **hidden layers** actually do.

JNTUH · ECE (IDDMP) · Major project · MATLAB R2026b

![App, 3D view](figures/app_v2_3d.png)

## Results (5 BraTS test scans)

| What | Result |
|---|---|
| Segmentation accuracy (Dice) | **0.957 ± 0.007** |
| Boundary error (HD95) | 2.3 ± 1.1 mm |
| Dice with FLAIR missing | **0.197** (the network depends on FLAIR) |
| Uncertainty on wrong vs correct voxels | 0.226 vs 0.008 (≈27×) |
| Review flag | catches 2/2 degraded scans, 0/5 false alarms |
| Weights that are effectively zero | **99.5 %** of 19.1 M. Setting them to 0 leaves the output identical |

Full details: [`docs/What_We_Did_and_Observed.pdf`](docs/What_We_Did_and_Observed.pdf). Plain-language overview with Q&A: [`docs/Project_Overview.pdf`](docs/Project_Overview.pdf). Numbers only: [`RESULTS.md`](RESULTS.md).

## Run it on a new computer

**Requirements:** MATLAB **R2024a or newer** (tested on R2026b) with
- Deep Learning Toolbox
- Computer Vision Toolbox
- Image Processing Toolbox

Plus an internet connection for the first run.

1. Clone or download this repository.
2. Open MATLAB and go to the `code` folder:
   ```matlab
   cd path/to/NeuroScan-Assist/code
   ```
3. Run the setup check. The first time, it downloads the pretrained network and the 5 BraTS scans from MathWorks (about 110 MB) into `data/`:
   ```matlab
   check_setup
   ```
   It should end with `ALL CHECKS PASSED`.
4. Open the app:
   ```matlab
   TumorAssistant
   ```

All results are already saved in `results/`, so the app opens in seconds. Nothing needs to be recomputed.

## Using the app

- **3D / Slices:** switch between the rotatable 3D view (drag to rotate, scroll to zoom) and 2D slices with a slider.
- **Overlays:**
  - **AI vs expert:** red = AI extra, blue = AI missed.
  - **Confidence:** orange / magenta = the AI is unsure.
  - **Tumor zones**
  - **MRI only**
- **Export PDF:** a one-page report for the selected patient.
- **Run AI live:** re-segments the scan in about 2 minutes and checks the result matches the saved one.

## Project structure

```
code/
  check_setup.m          run first on a new computer
  TumorAssistant.m       the app (M5)
  setup_paths.m          paths, requirement checks, one-time downloads
  segmentScan.m          runs the 3D U-Net on a whole scan, block by block (M0)
  loadScanResults.m      loads every saved result for one scan
  check_channels.m       shows the 4 MRI channels (channel order check)
  run_m0_predictions.m   M0  segment all scans
  m1_metrics.m           M1  Dice, IoU, sensitivity, precision, HD95, volume
  m2_confidence.m        M2  flip-and-vote uncertainty, AUROC
  m3_missing_scan.m      M3  accuracy with each MRI type removed
  e5_review_flag.m       E5  "needs expert review" threshold
  m4_zones.m             M4  k-means tumor zones
  m6_report.m            M6  one-page PDF per patient
  m7_inside_network.m    M7  hidden layers, zeros, weights, pruning test
  run_all.m              recompute everything from scratch (~2 h)
results/                 saved outputs of every module (CSV + MAT), PDF reports
figures/                 all figures and app screenshots
docs/                    the two explanation PDFs
data/                    downloaded automatically, not stored in git
```

## Recompute everything

```matlab
run_all          % about 2 hours on a laptop CPU, resumes if stopped
```

Do not click inside MATLAB windows while it runs. Each long step saves after every AI run, so stopping and restarting is safe. `segmentScan` counts every processed block and rejects incomplete runs.

## Limitations

- The 3D U-Net is pretrained by MathWorks; we did not train it. These 5 sample scans may overlap its training data, which would explain the high Dice.
- n = 5 scans: all statistics are indicative.
- Tumor zones are an intensity-based estimate, not validated against expert sub-region labels.
- The review threshold is calibrated on the same 7 cases it is checked on.
- Research and learning project. Not a medical device, not for diagnosis.

## Data and model

- Pretrained 3D U-Net and the 5-scan sample test set: MathWorks, from the *3-D Brain Tumor Segmentation Using Deep Learning* example. Both are downloaded at run time and not redistributed here.
- Scans come from the BraTS (Brain Tumor Segmentation) challenge dataset.
