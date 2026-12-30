# Results summary (for report and slides)
All numbers from files in `results/`. Test set: 5 BraTS scans (BraTS446, 447, 455, 461, 463). MATLAB R2026b.

## M1 · Accuracy (Table 1 → `results/metrics.csv`, Fig 1, Fig 1b)
| Metric | Mean ± SD (n = 5) |
|---|---|
| Dice | **0.957 ± 0.007** |
| IoU | 0.918 ± 0.013 |
| Sensitivity | 0.947 ± 0.014 |
| Precision | 0.968 ± 0.013 |
| HD95 | 2.3 ± 1.1 mm |
| Volume error | −2.2 ± 2.3 % |
| Tumor volume (model) | 136.6 ± 28.9 cm³ (expert 140.1 ± 31.4) |
| Tumor share of brain | 9.6 ± 1.8 % |
| Inference time (M-series Mac, CPU) | 121 ± 11 s per scan |

Best: BraTS446 (Dice 0.967). Worst: BraTS447 (0.950).
**Corrects the minor project:** the volume now comes from the model's prediction (it used the expert labels before), it is reported as a % of the brain rather than of the whole image box, and a Dice score is finally computed. The old metrics code crashed before it could print one.

## M3 · Missing-scan robustness (`results/missing_scan.csv`, Fig 3)
| Input | Dice (mean ± SD, n = 5) | Drop |
|---|---|---|
| All four | 0.957 | – |
| No FLAIR | **0.197 ± 0.201** | **−0.761** |
| No T1 | 0.954 ± 0.010 | −0.004 |
| No T1c | 0.956 ± 0.007 | −0.002 |
| No T2 | 0.933 ± 0.028 | −0.025 |

**Conclusion:** the network depends almost entirely on FLAIR. Without it, accuracy collapses on all 5 scans (0.00–0.43). T1 and T1c can be missing with almost no loss.
Method note: the missing channel is filled with that channel's mean brain intensity, not zeros, because the data is scaled 0–1 with background = 0.

## M2 · Confidence map (`results/confidence.csv`, Fig 2)
- Flip-and-vote: the original plus 3 flipped predictions. Each flipped run alone scores Dice 0.949–0.967.
- Mean uncertainty: **0.226 on wrong voxels vs 0.008 on correct voxels** (≈27× higher).
- AUROC for spotting mistakes: **0.62 ± 0.03** (0.5 = chance). Modest, because the flipped runs mostly agree. Uncertainty sits on the tumor boundary, which is exactly where the mistakes are (see Fig 2).
- Dice on confident voxels only: 0.967 (vs 0.957 overall).

## M2b · Softmax entropy (`results/softmax_entropy.csv`, Fig 2b)
H = −p·log₂p − (1−p)·log₂(1−p) on the network's tumor probability p. Flag = H > 0.5 bit (0.11 < p < 0.89). One run per scan; p ≥ 0.5 gives exactly the M0 mask (checked on all 5).

| Scan | AUROC (brain) | AUROC (near tumor) | Brain flagged | Errors caught | Flagged that are wrong |
|---|---|---|---|---|---|
| BraTS446 | 0.990 | 0.957 | 3.04 % | 89.3 % | 21.4 % |
| BraTS447 | 0.979 | 0.894 | 2.81 % | 79.6 % | 21.5 % |
| BraTS455 | 0.984 | 0.943 | 4.63 % | 90.6 % | 20.7 % |
| BraTS461 | 0.989 | 0.950 | 2.77 % | 84.4 % | 29.2 % |
| BraTS463 | 0.993 | 0.960 | 3.14 % | 95.6 % | 18.1 % |
| **Mean** | **0.987** | **0.941** | **3.28 %** | **87.9 %** | 22.2 % |

Worked example: p = 0.9 → H = 0.9·0.152 + 0.1·3.322 = 0.469 bit (not flagged). On the same near-tumor region, flip-and-vote reaches AUROC 0.62, softmax entropy 0.94.

## E5 · Review flag (`results/review_flag.csv`)
| Case | Dice | Uncertain % | Flagged |
|---|---|---|---|
| 5 normal scans | 0.950–0.967 | 3.7–4.4 % | none |
| BraTS446, no FLAIR | 0.08 | 72.8 % | ✅ |
| BraTS447, no FLAIR | 0.37 | 26.0 % | ✅ |

Threshold **15.2 %**, the midpoint between the most uncertain good case and the least uncertain bad case. Both bad cases are caught and no good case is flagged. *Calibrated and checked on the same 7 cases, so this is indicative, not an independent test.*

## M4 · Tumor zones (`results/zones.csv`, Fig 4)
Mean share across 5 scans: enhancing-like 20 %, core-like 39 %, swelling-like 41 %. These are intensity-based k-means zones, not a trained sub-region model.


## OOD · MRI from other datasets (`OODDetection.m`, `results/ood_reference.mat`)
Fingerprint = log(1 + channel means) of encoder stages 1–3 (448 values) for 8 blocks per scan, z-scored against the 5 BraTS scans. Score = median over blocks of the mean distance to the 5 nearest reference blocks. Threshold = the largest leave-one-scan-out BraTS score (0.303). Verdict: ≤ 1 × threshold familiar, ≤ 1.5 × unusual (review), above that unfamiliar (do not trust).

| Input | Distance ÷ threshold | Verdict |
|---|---|---|
| BraTS446 (normal) | 0.78 | Familiar |
| UK Biobank 3D FLAIR | 2.91 | Unfamiliar |
| NiiVue T1 + T2, healthy brain (model still marks 2,425 tumor voxels) | 4.12 | Unfamiliar |
| NiiVue contrast T1 | 2.44 | Unfamiliar |
| MATLAB sample head MRI | 1.16 | Unusual |
| BraTS446, 40 % brighter | 15.96 | Unfamiliar |
| BraTS446, FLAIR and T1 swapped | 1.12 | Unusual |
| BraTS446, noisy / blurred | 0.80 / 0.84 | Familiar (not caught: limitation) |

## M7 · Inside the network (`results/inside_network.csv`)
Share of zeros after the last ReLU of each stage (BraTS446, tumor-centred 132³ block): encoder 53.9 / 80.4 / 94.2 %, **bottleneck 100 %**, decoder 89.8 / 78.7 / 80.4 %. Bridge and first up-convolution weights ≈ 7.7 × 10⁻⁴¹. Zeroing every weight below 10⁻⁶ leaves 93,902 of 19.1 M (0.49 %) and an identical mask (Dice 0.967).

## M5 / M6 · App and reports
- `TumorAssistant`: 5 overlays (model vs expert, flip-and-vote confidence, softmax entropy, zones, MRI), FLAIR-missing simulation, live lab (`NetworkLab`), OOD window (`OODDetection`), any MRI type, slice slider, accuracy/volume/confidence panels, review lamp, missing-scan chart, 3D view, PDF export, live model run. Screenshots: `figures/app_*.png`.
- `results/reports/report_<scan>.pdf`: one-page report per patient.
- Reliability fix: `segmentScan` counts processed blocks and rejects incomplete runs.

## Say these first in the viva
1. Pretrained network (MathWorks), not trained by us. These 5 scans may overlap its training data, which would explain Dice ≈ 0.96.
2. n = 5, so every statistic is indicative.
3. Zones, the review threshold and the OOD threshold are not externally validated.
