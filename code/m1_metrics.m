%% M1_METRICS  Accuracy of the saved predictions on every scan.
% Needs run_m0_predictions.m to have finished. Runs in seconds (no model calls).
% Output: results/metrics.mat, results/metrics.csv (Table 1),
%         figures/fig1_metrics_boxplot.png (Figure 1)

cfg = setup_paths();
n = numel(cfg.scanNames);
vox = cfg.voxelSizeMM;

[dice, iou, sens, prec, volErrPct, hd95mm, predCm3, gtCm3, tumorPctBrain, secs] = ...
    deal(nan(n, 1));

for i = 1:n
    scan = cfg.scanNames(i);
    p = load(fullfile(cfg.predDir, scan + ".mat"));
    l = load(fullfile(cfg.labelDir, scan + ".mat"));
    d = load(fullfile(cfg.imageDir, scan + ".mat"));

    P = p.predMask;
    G = l.cropLabel == 1;

    tp = nnz(P & G); fp = nnz(P & ~G); fn = nnz(~P & G);
    dice(i) = 2*tp / (2*tp + fp + fn);
    iou(i)  = tp / (tp + fp + fn);
    sens(i) = tp / (tp + fn);              % share of real tumor found
    prec(i) = tp / (tp + fp);              % share of predicted tumor that is real
    volErrPct(i) = 100 * (nnz(P) - nnz(G)) / nnz(G);
    hd95mm(i) = hd95(P, G, vox);

    predCm3(i) = nnz(P) * prod(vox) / 1000;
    gtCm3(i)   = nnz(G) * prod(vox) / 1000;

    % Tumor as % of BRAIN voxels (minor project used the whole box)
    vol = d.cropVol;
    bgVal = vol(1,1,1,:);
    brain = any(vol ~= bgVal, 4);
    tumorPctBrain(i) = 100 * nnz(P) / nnz(brain);

    secs(i) = p.secondsTaken;
    fprintf("%s  Dice %.3f  IoU %.3f  Sens %.3f  Prec %.3f  HD95 %.1f mm\n", ...
        scan, dice(i), iou(i), sens(i), prec(i), hd95mm(i));
end

T = table(cfg.scanNames(:), dice, iou, sens, prec, volErrPct, hd95mm, ...
    predCm3, gtCm3, tumorPctBrain, secs, ...
    VariableNames=["Scan","Dice","IoU","Sensitivity","Precision", ...
    "VolumeErrorPct","HD95_mm","PredVolume_cm3","GTVolume_cm3", ...
    "TumorPctOfBrain","InferenceSeconds"]);

num = T{:, 2:end};
fprintf("\n%-18s %10s %10s\n", "Metric", "Mean", "Std");
names = T.Properties.VariableNames(2:end);
for k = 1:numel(names)
    fprintf("%-18s %10.3f %10.3f\n", names{k}, mean(num(:,k), "omitnan"), std(num(:,k), "omitnan"));
end
[~, best] = max(dice); [~, worst] = min(dice);
fprintf("\nBest scan: %s (Dice %.3f) | Worst scan: %s (Dice %.3f)\n", ...
    T.Scan(best), dice(best), T.Scan(worst), dice(worst));
fprintf("NOTE: n = %d scans. Say this number next to every mean in the report.\n", n);

save(fullfile(cfg.resultsDir, "metrics.mat"), "T");
writetable(T, fullfile(cfg.resultsDir, "metrics.csv"));

% ---- Figure 1: spread of each overlap score ----
fig = figure("Name", "M1 metrics", "Position", [100 100 700 450]);
scores = [dice iou sens prec];
labels = categorical(repelem(["Dice","IoU","Sensitivity","Precision"], n));
labels = reordercats(labels, ["Dice","IoU","Sensitivity","Precision"]);
boxchart(labels, scores(:)); hold on
swarmchart(labels, scores(:), 30, "filled", MarkerFaceAlpha=0.6); hold off
ylim([max(0, floor(min(scores(:))*20)/20 - 0.05) 1]); ylabel("Score (1 = perfect)"); grid on
title(sprintf("Segmentation accuracy across %d test scans", n));
exportgraphics(fig, fullfile(cfg.figDir, "fig1_metrics_boxplot.png"), Resolution=200);
fprintf("Saved Table 1 and Figure 1.\n");

% ---- Figure 1b: best and worst scan, slice with the most tumor ----
fig = figure("Name", "M1 best vs worst", "Position", [100 100 1100 720]);
tl = tiledlayout(2, 3, TileSpacing="compact", Padding="compact");
picks = [best worst]; tags = ["Best", "Worst"];
for r = 1:2
    scan = cfg.scanNames(picks(r));
    p = load(fullfile(cfg.predDir, scan + ".mat"));
    l = load(fullfile(cfg.labelDir, scan + ".mat"));
    d = load(fullfile(cfg.imageDir, scan + ".mat"));
    P = p.predMask; G = l.cropLabel == 1;
    [~, z] = max(squeeze(sum(sum(G, 1), 2)));
    mri = mat2gray(rot90(d.cropVol(:,:,z,1)));          % channel 1 = FLAIR
    Gz = rot90(G(:,:,z)); Pz = rot90(P(:,:,z));
    nexttile; imshow(labeloverlay(mri, Gz, Colormap=[0 0.8 0], Transparency=0.5));
    title(sprintf("%s: %s | ground truth", tags(r), scan));
    nexttile; imshow(labeloverlay(mri, Pz, Colormap=[0.9 0.1 0.1], Transparency=0.5));
    title(sprintf("Model prediction | Dice %.3f", dice(picks(r))));
    cmp = zeros(size(Gz)); cmp(Gz & Pz) = 1; cmp(~Gz & Pz) = 2; cmp(Gz & ~Pz) = 3;
    nexttile; imshow(labeloverlay(mri, categorical(cmp, 1:3, ["Agree","Extra","Missed"]), ...
        Colormap=[1 0.85 0; 0.9 0.1 0.1; 0.1 0.4 1], Transparency=0.4));
    title("Yellow agree | red extra | blue missed");
end
title(tl, sprintf("Best and worst scan (FLAIR, slice with most tumor), n = %d", n));
exportgraphics(fig, fullfile(cfg.figDir, "fig1b_best_worst.png"), Resolution=200);
fprintf("Saved Figure 1b (best vs worst).\n");

%% ---------- local function ----------
function d = hd95(P, G, vox)
% 95th-percentile symmetric surface distance, in mm.
    if ~any(P(:)) || ~any(G(:)), d = NaN; return; end
    se = true(3, 3, 3);
    Ps = P & ~imerode(P, se);              % surface voxels
    Gs = G & ~imerode(G, se);
    % bwdist works in voxel units; fine for isotropic voxels.
    % If voxels are not isotropic, replace with a scaled distance method.
    dToG = bwdist(Gs);
    dToP = bwdist(Ps);
    d = max(prctile(dToG(Ps), 95), prctile(dToP(Gs), 95)) * vox(1);
end
