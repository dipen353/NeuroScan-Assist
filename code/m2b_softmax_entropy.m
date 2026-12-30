%% M2B_SOFTMAX_ENTROPY  Confidence from the network's own probability.
% For every voxel the network outputs a tumor probability p (softmax).
% Shannon entropy in bits:   H = -p*log2(p) - (1-p)*log2(1-p)
%   p = 0.99 -> H = 0.08 (sure)      p = 0.5 -> H = 1 (completely unsure)
% A voxel is "flagged" when H > 0.5 bits (p between about 0.11 and 0.89).
% Proof step: are the wrong voxels the high-entropy ones?
%   AUROC (brain voxels): chance that a wrong voxel has higher H than a right one
%   capture   = share of all wrong voxels that are flagged
%   precision = share of flagged voxels that are wrong
% Same numbers on the "near tumor" region used by M2, for a fair comparison
% with flip-and-vote.
% 5 runs x ~2 min (saved per scan in results/softmax as 16-bit, skipped if present).
% Output: results/softmax_entropy.csv, figures/fig2b_softmax_entropy.png

cfg = setup_paths();
sDir = fullfile(cfg.resultsDir, "softmax");
if ~exist(sDir, "dir"), mkdir(sDir); end
thr = 0.5;                                  % bits
nS = numel(cfg.scanNames);

for i = 1:nS
    f = fullfile(sDir, cfg.scanNames(i) + ".mat");
    if exist(f, "file"), continue, end
    d = load(fullfile(cfg.imageDir, cfg.scanNames(i) + ".mat"));
    t = tic; prob = softmaxScan(d.cropVol, cfg.net); secs = toc(t);
    prob16 = uint16(round(prob * 65535));       % 0..1 stored in 16 bits (error < 1e-5), ~2 MB per scan
    save(f, "prob16", "secs");
    fprintf("%s softmax saved (%.0f s)\n", cfg.scanNames(i), secs);
end

[aurocBrain, aurocNear, flaggedPct, capturePct, precisionPct, hRight, hWrong, sameAsM0] = deal(nan(nS, 1));
for i = 1:nS
    scan = cfg.scanNames(i);
    S = load(fullfile(sDir, scan + ".mat"));
    d = load(fullfile(cfg.imageDir, scan + ".mat"));
    l = load(fullfile(cfg.labelDir, scan + ".mat"));
    p0 = load(fullfile(cfg.predDir, scan + ".mat"));
    p = double(S.prob16) / 65535;
    G = l.cropLabel == 1;
    P = p >= 0.5;
    sameAsM0(i) = isequal(P, p0.predMask);       % softmax and semanticseg agree
    H = entropyBits(p);
    err = xor(P, G);
    brain = any(d.cropVol ~= 0, 4);
    near  = imdilate(P | G, strel("cube", 11));  % same region as M2

    aurocBrain(i) = rankAUC(H(brain), err(brain));
    aurocNear(i)  = rankAUC(H(near), err(near));
    F = H > thr & brain;
    flaggedPct(i)   = 100 * nnz(F) / nnz(brain);
    capturePct(i)   = 100 * nnz(F & err) / nnz(err & brain);
    precisionPct(i) = 100 * nnz(F & err) / max(nnz(F), 1);
    hRight(i) = mean(H(brain & ~err));
    hWrong(i) = mean(H(brain & err));
    fprintf("%s  AUROC %.4f (near tumor %.3f)  flagged %.2f%%  capture %.1f%%  precision %.1f%%\n", ...
        scan, aurocBrain(i), aurocNear(i), flaggedPct(i), capturePct(i), precisionPct(i));
end

T = table(cfg.scanNames(:), aurocBrain, aurocNear, flaggedPct, capturePct, precisionPct, hRight, hWrong, logical(sameAsM0), ...
    VariableNames=["scan","AUROC_brain","AUROC_nearTumor","flagged_pct","errorCapture_pct","flaggedPrecision_pct","meanH_right","meanH_wrong","sameMaskAsM0"]);
writetable(T, fullfile(cfg.resultsDir, "softmax_entropy.csv"));
fprintf("\nMean: AUROC %.4f | near tumor %.3f | flagged %.2f%% | capture %.1f%% | precision %.1f%%\n", ...
    mean(aurocBrain), mean(aurocNear), mean(flaggedPct), mean(capturePct), mean(precisionPct));

%% figure: BraTS446, slice with most tumor
scan = cfg.scanNames(1);
S = load(fullfile(sDir, scan + ".mat")); d = load(fullfile(cfg.imageDir, scan + ".mat"));
l = load(fullfile(cfg.labelDir, scan + ".mat"));
p = double(S.prob16) / 65535; H = entropyBits(p); err = xor(p >= 0.5, l.cropLabel == 1);
[~, z] = max(squeeze(sum(sum(l.cropLabel == 1, 1), 2)));
fig = figure(Visible="off", Position=[100 100 1500 430], Color="w");
tiledlayout(1, 4, TileSpacing="compact");
nexttile; imshow(d.cropVol(:,:,z,1), []); title("FLAIR, slice " + z)
nexttile; imshow(p(:,:,z), [0 1]); colormap(gca, parula); colorbar; title("Tumor probability p")
nexttile; imshow(H(:,:,z), [0 1]); colormap(gca, hot); colorbar; title("Entropy H (bits)")
nexttile; imshow(err(:,:,z)); title("Wrong voxels (vs expert)")
exportgraphics(fig, fullfile(cfg.figDir, "fig2b_softmax_entropy.png"), Resolution=150);
close(fig);

function H = entropyBits(p)
    p = min(max(p, 1e-12), 1 - 1e-12);
    H = -(p .* log2(p) + (1 - p) .* log2(1 - p));
end

function a = rankAUC(score, isPos)
% AUROC by ranks (Mann-Whitney), ties get their average rank.
    score = score(:); isPos = isPos(:);
    r = tiedrank_(score);
    nP = nnz(isPos); nN = numel(isPos) - nP;
    a = (sum(r(isPos)) - nP * (nP + 1) / 2) / (nP * nN);
end

function r = tiedrank_(x)
    [xs, ord] = sort(x);
    [~, first] = unique(xs, "first"); [~, last] = unique(xs, "last");
    avg = (first + last) / 2;
    [~, ~, g] = unique(xs);
    r = zeros(numel(x), 1); r(ord) = avg(g);
end
