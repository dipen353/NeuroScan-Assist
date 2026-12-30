%% M2_CONFIDENCE  Where is the model unsure, and is that where it is wrong?
% Flip-and-vote (test-time augmentation): predict on the scan as-is (saved
% by M0) and on 3 flipped copies, flip each answer back, count votes.
%   p = share of the 4 versions that said "tumor"
%   H = entropy of p: 0 = all agree, 1 = split 2-2
% Proof step: is H higher on voxels the model got wrong? -> AUROC
% 15 runs x ~2 min. Saved per scan, so it can be stopped and re-run.
% Output: results/uncertainty/<scan>.mat, results/confidence.csv,
%         figures/fig2_uncertainty_<scan>.png
% Needs no Statistics Toolbox (AUROC computed directly).

cfg = setup_paths();
uDir = fullfile(cfg.resultsDir, "uncertainty");
if ~exist(uDir, "dir"), mkdir(uDir); end
flips = {1, 2, [1 2]};                     % left-right, front-back, both
nS = numel(cfg.scanNames);

for i = 1:nS
    scan = cfg.scanNames(i);
    uFile = fullfile(uDir, scan + ".mat");
    if exist(uFile, "file"), continue, end
    d = load(fullfile(cfg.imageDir, scan + ".mat"));
    p0 = load(fullfile(cfg.predDir, scan + ".mat"));
    l = load(fullfile(cfg.labelDir, scan + ".mat"));
    G = l.cropLabel == 1;

    votes = uint8(p0.predMask);
    flipDice = zeros(1, numel(flips));
    for f = 1:numel(flips)
        v = d.cropVol;
        for dim = flips{f}, v = flip(v, dim); end
        P = segmentScan(v, cfg.net) == "tumor";
        for dim = flips{f}, P = flip(P, dim); end
        votes = votes + uint8(P);
        flipDice(f) = 2*nnz(P & G) / (nnz(P) + nnz(G));
        fprintf("%s flip %s: Dice %.3f\n", scan, mat2str(flips{f}), flipDice(f));
    end
    save(uFile, "votes", "flipDice");      % uint8 0..4, small on disk
end

%% ---------- analysis (fast, no model calls) ----------
nV = numel(flips) + 1;
[auroc, hRight, hWrong, diceVote, diceConfident, unsureShare, diceSingle] = deal(nan(nS, 1));
for i = 1:nS
    scan = cfg.scanNames(i);
    u = load(fullfile(uDir, scan + ".mat"));
    l = load(fullfile(cfg.labelDir, scan + ".mat"));
    p0 = load(fullfile(cfg.predDir, scan + ".mat"));
    G = l.cropLabel == 1;
    p = single(u.votes) / nV;
    H = -(p .* log2(p + eps) + (1 - p) .* log2(1 - p + eps));
    H(H < 1e-6) = 0;
    P = p > 0.5;                            % majority vote (2-2 tie -> background)

    % Only judge voxels near the tumor; the empty background would make any
    % score look perfect.
    roi = imdilate(P | G, strel("cube", 11));
    err = xor(P, G);
    auroc(i) = aucDirect(H(roi), err(roi));
    hRight(i) = mean(H(roi & ~err));
    hWrong(i) = mean(H(roi & err));

    diceSingle(i) = 2*nnz(p0.predMask & G) / (nnz(p0.predMask) + nnz(G));
    diceVote(i) = 2*nnz(P & G) / (nnz(P) + nnz(G));
    conf = H == 0;                          % all four versions agree
    diceConfident(i) = 2*nnz(P & G & conf) / (nnz(P & conf) + nnz(G & conf));
    anyT = u.votes > 0;                     % voxels ANY of the 4 runs called tumor
    unsureShare(i) = 100 * nnz(H(anyT) > 0) / nnz(anyT);  % % of them where runs disagree

    if i == 1 || i == nS                    % example figures
        [~, z] = max(squeeze(sum(sum(G, 1), 2)));
        d = load(fullfile(cfg.imageDir, scan + ".mat"));
        mri = mat2gray(rot90(d.cropVol(:,:,z,1)));
        Gz = rot90(G(:,:,z)); Ez = rot90(err(:,:,z)); Vz = rot90(u.votes(:,:,z));
        % zoom: tumor bounding box + 15 voxel margin
        [r, c] = find(Gz | rot90(P(:,:,z)));
        rr = max(min(r)-15, 1):min(max(r)+15, size(mri, 1));
        cc = max(min(c)-15, 1):min(max(c)+15, size(mri, 2));
        crop = @(x) x(rr, cc, :);
        fig = figure("Visible", "off", "Position", [100 100 1200 430]);
        tl = tiledlayout(1, 3, TileSpacing="compact", Padding="compact");
        nexttile; imshow(crop(paint(mri, {Gz}, [0 0.8 0], 0.45))); title("Expert outline (FLAIR)");
        nexttile; imshow(crop(paint(mri, {Ez}, [0.95 0.1 0.1], 0.9))); title("Model mistakes (red)");
        nexttile; imshow(crop(paint(0.6*mri, {Vz == 1 | Vz == 3, Vz == 2}, [1 0.55 0; 1 0 1], 1)));
        title(sprintf("Uncertain voxels (AUROC %.2f)", auroc(i)));
        title(tl, sprintf("%s, slice %d (zoomed). Orange: 3 of 4 runs agree. Magenta: 2-2 split", scan, z));
        exportgraphics(fig, fullfile(cfg.figDir, "fig2_uncertainty_" + scan + ".png"), Resolution=200);
        close(fig);
    end
end

T = table(cfg.scanNames(:), diceSingle, diceVote, diceConfident, auroc, hRight, hWrong, unsureShare, ...
    VariableNames=["Scan","Dice_single","Dice_vote","Dice_confidentOnly","AUROC", ...
    "MeanH_right","MeanH_wrong","UnsurePctOfTumor"]);
writetable(T, fullfile(cfg.resultsDir, "confidence.csv"));
save(fullfile(cfg.resultsDir, "confidence.mat"), "T");
disp(T)
fprintf("\nMean AUROC %.3f +/- %.3f (0.5 = useless, 1 = perfect), n = %d\n", ...
    mean(auroc), std(auroc), nS);
fprintf("Mean uncertainty: right voxels %.3f, wrong voxels %.3f\n", mean(hRight), mean(hWrong));
fprintf("Dice: single %.3f | vote %.3f | confident-only %.3f\n", ...
    mean(diceSingle), mean(diceVote), mean(diceConfident));
c = corrcoef(unsureShare, diceSingle);
fprintf("Correlation (uncertain %% of tumor vs Dice): %.2f (n = %d, indicative only)\n", c(1,2), nS);

%% ---------- local function ----------
function a = aucDirect(score, isPos)
% AUROC = P(score of a wrong voxel > score of a right voxel), ties count half.
% H takes few distinct values, so count per value instead of sorting millions.
    score = score(:); isPos = isPos(:);
    [vals, ~, idx] = unique(score);
    nPos = accumarray(idx, double(isPos), [numel(vals) 1]);
    nNeg = accumarray(idx, double(~isPos), [numel(vals) 1]);
    negBelow = [0; cumsum(nNeg(1:end-1))];
    a = sum(nPos .* (negBelow + 0.5 * nNeg)) / (sum(nPos) * sum(nNeg));
end

function rgb = paint(gray, masks, cols, alpha)
% Colour masks onto a grey image (no toolbox dependency on labeloverlay).
    rgb = repmat(gray, 1, 1, 3);
    for m = 1:numel(masks)
        for ch = 1:3
            layer = rgb(:,:,ch);
            layer(masks{m}) = (1 - alpha) * layer(masks{m}) + alpha * cols(m, ch);
            rgb(:,:,ch) = layer;
        end
    end
end
