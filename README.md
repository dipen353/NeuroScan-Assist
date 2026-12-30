# NeuroScan Assist: Reliability-Aware 3D Brain Tumor Analysis

A MATLAB system built around a pretrained 3D U-Net that outlines brain tumors in MRI. The model gives a tumor mask; this project asks **whether that mask can be trusted**. It measures accuracy, maps **where the model is unsure** (two ways), raises a **"needs expert review"** flag, tests what happens when an **MRI sequence is missing**, detects **MRI from other datasets (OOD)**, splits the tumor into **zones**, and opens up the network to show what its **hidden layers** do. Everything is presented in a **3D app** with a live lab and one-click PDF reports.

JNTUH · ECE (IDDMP) · Major project · MATLAB R2026b
C. Dipen Reddy · M. Sathwik · N. Yashonandan · T. Lasya Chowdary · Guide: Dr. Makkena Madhavi Latha

![App: softmax-entropy overlay](figures/app_entropy_slices.png)

## Results (5 BraTS test scans)

| What | Result |
|---|---|
| Segmentation accuracy (Dice) | **0.957 ± 0.007** (IoU 0.918, HD95 2.3 mm, volume error −2.2 %) |
| Worked example, BraTS446 | TP 167,178 · FP 3,266 · FN 8,124 → Dice 0.967 |
| Confidence, flip-and-vote (M2) | entropy 0.226 on wrong vs 0.008 on correct voxels · AUROC 0.62 |
| Confidence, softmax entropy (M2b) | **AUROC 0.987** · 3.3 % of the brain flagged catches **87.9 %** of all wrong voxels |
| Dice with FLAIR missing | **0.197** (the network depends on FLAIR) |
| Review flag (threshold 15.2 %) | catches 2/2 degraded scans, 0/5 false alarms |
| OOD check | healthy brain from another dataset: **4.12 × threshold** (the model still marks 2,425 tumor voxels) |
| Inside the network | bottleneck output **100 % zeros**; 99.5 % of the 19.1 M weights are near zero; removing them leaves the mask identical |

Numbers only: [`RESULTS.md`](RESULTS.md). Slides: [`docs/NeuroScan_Assist_Presentation.pptx`](docs/NeuroScan_Assist_Presentation.pptx). Explanations: [`docs/What_We_Did_and_Observed.pdf`](docs/What_We_Did_and_Observed.pdf), [`docs/Project_Overview.pdf`](docs/Project_Overview.pdf).

## Run it on a new computer

**Requirements:** MATLAB **R2024a or newer** (tested on R2026b) with
- Deep Learning Toolbox
- Computer Vision Toolbox
- Image Processing Toolbox
- Medical Imaging Toolbox (only for the UK Biobank DICOM scan in the OOD window)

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

**Main window (`TumorAssistant`)**
- **3D / Slices:** rotatable 3D view (drag to rotate, scroll to zoom) or 2D slices with a slider.
- **Overlays:**
  - **Model vs expert:** red = model extra, blue = model missed.
  - **Confidence:** flip-and-vote, 4 runs (3 of 4 or 2-2 splits are unsure).
  - **Entropy (softmax):** Shannon entropy of the network's own probability; pink = flagged (H > 0.5 bit).
  - **Tumor zones**
  - **MRI only**
- **Simulate: FLAIR missing:** loads the saved run without FLAIR (BraTS446/447). Dice drops to 0.08 and the review flag turns red.
- **Export PDF:** a one-page report for the selected patient.
- **Run model live:** re-segments the scan in about 2 minutes and checks the result matches the saved one.

**Inside the model (live lab)** (`NetworkLab`)
- Switch MRI channels on and off, then run the network on a region around the tumor (about 5 s).
- Shows Dice, tumor voxels and the share of unsure voxels. It also lets you pick any hidden layer and see its size, number of values, % zeros and its most active channels.

**OOD detection (other datasets)** (`OODDetection`)
- Compares the network's own hidden-layer fingerprint of any MRI with the 5 BraTS scans. Verdicts: *Familiar*, *Unusual (review)*, *Unfamiliar (do not trust)*.
- Built-in outside scans: UK Biobank 3D FLAIR, NiiVue T1 + T2, NiiVue contrast T1 and the MATLAB sample head MRI. Each is downloaded once into `data/external/` the first time you click it.
- Simulated scanner changes: brighter, noisy, blurred, FLAIR and T1 swapped.
- **Load your own MRI file:** NIfTI, DICOM folder or .mat.

## Project structure

```
code/
  check_setup.m          run first on a new computer
  TumorAssistant.m       the app (M5)
  NetworkLab.m           live hidden-layer lab, opened from the app
  OODDetection.m         OOD check with MRI from other datasets, opened from the app
  setup_paths.m          paths, requirement checks, one-time downloads
  segmentScan.m          runs the 3D U-Net on a whole scan, block by block (M0)
  softmaxScan.m          same, but keeps the tumor probability (for M2b)
  loadScanResults.m      loads every saved result for one scan
  check_channels.m       shows the 4 MRI channels (channel order check)
  run_m0_predictions.m   M0   segment all scans
  m1_metrics.m           M1   Dice, IoU, sensitivity, precision, HD95, volume
  m2_confidence.m        M2   flip-and-vote uncertainty, AUROC
  m2b_softmax_entropy.m  M2b  Shannon entropy of the softmax probability, AUROC, error capture
  m3_missing_scan.m      M3   accuracy with each MRI sequence removed
  e5_review_flag.m       E5   "needs expert review" threshold
  m4_zones.m             M4   k-means tumor zones
  m6_report.m            M6   one-page PDF per patient
  m7_inside_network.m    M7   hidden layers, zeros, weights, pruning test
  run_all.m              recompute everything from scratch (~2 h 15 min)
results/                 saved outputs of every module (CSV + MAT), PDF reports
figures/                 figures and app screenshots
docs/                    presentation and explanation PDFs
data/                    downloaded automatically, not stored in git
```

## Recompute everything

```matlab
run_all          % about 2 h 15 min on a laptop CPU, resumes if stopped
```

Do not click inside MATLAB windows while it runs. Each long step saves after every model run, so stopping and restarting is safe. `segmentScan` and `softmaxScan` count every processed block and reject incomplete runs. The OOD reference (`results/ood_reference.mat`) is rebuilt automatically if deleted (about 1 minute).

## Limitations

- The 3D U-Net is pretrained by MathWorks; we did not train it. These 5 sample scans may overlap its training data, which would explain the high Dice.
- n = 5 scans: all statistics are indicative.
- Tumor zones are an intensity-based estimate, not validated against expert sub-region labels.
- The review threshold and the OOD threshold were set on the same few cases they are checked on.
- The OOD check does not catch added noise or blur (0.80 and 0.84 × threshold).
- Research and learning project. Not a medical device, not for diagnosis.

## Data and model

- Pretrained 3D U-Net and the 5-scan sample test set: MathWorks, from the *3-D Brain Tumor Segmentation Using Deep Learning* example. Both are downloaded at run time and not redistributed here.
- Scans come from the BraTS (Brain Tumor Segmentation) challenge dataset.
- OOD test scans are downloaded at run time from their sources: [NiiVue demo images](https://github.com/niivue/niivue-demo-images) (chris_t1, chris_t2, MR_Gd) and the [UK Biobank example T2-FLAIR](https://biobank.ndph.ox.ac.uk/showcase/ukb/examples/eg_brain_t2flair.zip).
