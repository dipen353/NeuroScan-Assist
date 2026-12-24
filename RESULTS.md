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
| Tumor volume (AI) | 136.6 ± 28.9 cm³ (expert 140.1 ± 31.4) |
| Tumor share of brain | 9.6 ± 1.8 % |
| Inference time (M-series Mac, CPU) | 121 ± 11 s per scan |

Best: BraTS446 (Dice 0.967). Worst: BraTS447 (0.950).
**Corrects the minor project:** the volume now comes from the AI's prediction (it used the expert labels before), it is reported as a % of the brain rather than of the whole image box, and a Dice score is finally computed. The old metrics code crashed before it could print one.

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

## E5 · Review flag (`results/review_flag.csv`)
| Case | Dice | Uncertain % | Flagged |
|---|---|---|---|
| 5 normal scans | 0.950–0.967 | 3.7–4.4 % | none |
| BraTS446, no FLAIR | 0.08 | 72.8 % | ✅ |
| BraTS447, no FLAIR | 0.37 | 26.0 % | ✅ |

Threshold **15.2 %**, the midpoint between the most uncertain good case and the least uncertain bad case. Both bad cases are caught and no good case is flagged. *Calibrated and checked on the same 7 cases, so this is indicative, not an independent test.*

## M4 · Tumor zones (`results/zones.csv`, Fig 4)
Mean share across 5 scans: enhancing-like 20 %, core-like 39 %, swelling-like 41 %. These are intensity-based k-means zones, not a trained sub-region model.

## M5 / M6 · App and reports
- `TumorAssistant`: 4 views (AI vs expert, confidence, zones, MRI), any MRI type, slice slider, accuracy/volume/confidence panels, review lamp, missing-scan chart, 3D view, PDF export, live AI run. Screenshots: `figures/app_*.png`.
- `results/reports/report_<scan>.pdf`: one-page report per patient.
- Reliability fix: `segmentScan` counts processed blocks and rejects incomplete runs.

## Say these first in the viva
1. Pretrained network (MathWorks), not trained by us. These 5 scans may overlap its training data, which would explain Dice ≈ 0.96.
2. n = 5, so every statistic is indicative.
3. Zones and the review threshold are not externally validated.
