function R = loadScanResults(cfg, scan, variant)
%LOADSCANRESULTS  Everything saved for one scan, in one struct.
%   Used by the app (TumorAssistant) and the PDF report (m6_report).
%   Missing module outputs come back empty, so the caller can show
%   "not computed yet" instead of crashing.
%   variant = "noFLAIR" loads the saved run with the FLAIR sequence removed
%   (from e5_review_flag.m; only BraTS446 and BraTS447) to show a failure.

    if nargin < 3, variant = ""; end
    variant = string(variant);

    scan = string(scan);
    R.scan = scan;
    d = load(fullfile(cfg.imageDir, scan + ".mat"));   R.vol = d.cropVol;
    l = load(fullfile(cfg.labelDir, scan + ".mat"));   R.G = l.cropLabel == 1;
    p = load(fullfile(cfg.predDir, scan + ".mat"));    R.P = p.predMask;
    R.seconds = p.secondsTaken;
    R.variant = variant;
    degFile = fullfile(cfg.resultsDir, "uncertainty_degraded", string(scan) + "_noFLAIR.mat");
    if variant == "noFLAIR"
        if ~exist(degFile, "file")
            error("loadScanResults:noVariant", "No saved FLAIR-missing run for %s (only BraTS446 and BraTS447).", scan);
        end
        dg = load(degFile); R.P = dg.votes >= 3;          % majority of the 4 flipped runs
    end
    R.chNames = ["FLAIR", "T1", "T1c", "T2"];
    vox = prod(cfg.voxelSizeMM) / 1000;
    R.predCm3 = nnz(R.P) * vox;
    R.gtCm3 = nnz(R.G) * vox;

    % ---- M1 ----
    R.metrics = [];
    f = fullfile(cfg.resultsDir, "metrics.mat");
    if variant == "noFLAIR"
        tp = nnz(R.P & R.G); fp = nnz(R.P & ~R.G); fn = nnz(~R.P & R.G);
        R.metrics = table(2*tp/(2*tp+fp+fn), tp/(tp+fp+fn), tp/max(tp+fn,1), tp/max(tp+fp,1), NaN, ...
            VariableNames=["Dice", "IoU", "Sensitivity", "Precision", "HD95_mm"]);
    elseif exist(f, "file")
        s = load(f); row = s.T(s.T.Scan == scan, :);
        if ~isempty(row), R.metrics = row; end
    end

    % ---- M2 ----
    R.H = []; R.votes = []; R.unsurePct = NaN; R.auroc = NaN;
    f = fullfile(cfg.resultsDir, "uncertainty", scan + ".mat");
    if variant == "noFLAIR", f = degFile; end
    if exist(f, "file")
        u = load(f); R.votes = u.votes;
        pv = single(u.votes) / 4;
        R.H = -(pv .* log2(pv + eps) + (1 - pv) .* log2(1 - pv + eps));
        R.H(R.H < 1e-6) = 0;
        anyT = u.votes > 0;                 % voxels ANY of the 4 runs called tumor
        R.unsurePct = 100 * nnz(R.H(anyT) > 0) / max(nnz(anyT), 1);
    end
    f = fullfile(cfg.resultsDir, "confidence.mat");
    if exist(f, "file") && variant ~= "noFLAIR"
        s = load(f); row = s.T(s.T.Scan == scan, :);
        if ~isempty(row), R.auroc = row.AUROC; end
    end

    % ---- M2b: Shannon entropy of the network's own probability ----
    R.Hsoft = []; R.softAUROC = NaN; R.softFlaggedPct = NaN;
    f = fullfile(cfg.resultsDir, "softmax", scan + ".mat");
    if exist(f, "file") && variant ~= "noFLAIR"
        s = load(f); p = min(max(double(s.prob16) / 65535, 1e-12), 1 - 1e-12);
        R.Hsoft = single(-(p .* log2(p) + (1 - p) .* log2(1 - p)));
    end
    f = fullfile(cfg.resultsDir, "softmax_entropy.csv");
    if exist(f, "file") && variant ~= "noFLAIR"
        t = readtable(f, TextType="string"); row = t(t.scan == scan, :);
        if ~isempty(row), R.softAUROC = row.AUROC_brain; R.softFlaggedPct = row.flagged_pct; end
    end

    % ---- review flag (threshold chosen in e5_review_flag.m) ----
    R.threshold = NaN; R.flag = "not computed";
    f = fullfile(cfg.resultsDir, "review_threshold.mat");
    if exist(f, "file") && ~isnan(R.unsurePct)
        s = load(f); R.threshold = s.threshold;
        if R.unsurePct > R.threshold
            R.flag = "NEEDS EXPERT REVIEW";
        else
            R.flag = "Confident";
        end
    end

    % ---- M3 ----
    R.diceMissing = []; R.diceFull = NaN;
    f = fullfile(cfg.resultsDir, "missing_scan.mat");
    if exist(f, "file")
        s = load(f); k = find(cfg.scanNames == scan);
        R.diceMissing = s.diceMissing(k, :); R.diceFull = s.diceFull(k);
    end

    % ---- M4 ----
    R.zoneMap = []; R.zoneCm3 = nan(1, 3);
    R.zoneNames = ["Enhancing-like", "Core-like", "Swelling-like"];
    f = fullfile(cfg.resultsDir, "zones", scan + ".mat");
    if exist(f, "file") && variant ~= "noFLAIR"
        z = load(f); R.zoneMap = z.zoneMap;
        R.zoneCm3 = accumarray(double(R.zoneMap(R.P)), 1, [3 1])' * vox;
    end

    % ---- scan summary (shown in the app) ----
    brain = any(R.vol ~= 0, 4);
    R.tumorVoxels = nnz(R.P);
    R.tumorFractionPct = 100 * nnz(R.P) / max(nnz(brain), 1);   % share of the brain
    R.meanConfPct = NaN; R.uncertainBrainPct = NaN; R.uncertainBoundaryPct = NaN;
    if ~isempty(R.votes)
        pv = single(R.votes) / 4;
        % agreement of the 4 flipped runs, averaged over the tumor voxels
        R.meanConfPct = 100 * mean(max(pv(R.P), 1 - pv(R.P)));
        % brain voxels on which the 4 runs disagree
        R.uncertainBrainPct = 100 * nnz(R.H > 0 & brain) / max(nnz(brain), 1);
        % surface voxels of the tumor on which the 4 runs disagree
        edgeVox = R.P & ~imerode(R.P, strel("cube", 3));
        R.uncertainBoundaryPct = 100 * nnz(R.H(edgeVox) > 0) / max(nnz(edgeVox), 1);
    end
    % where the tumor centre lies in the brain's bounding box (thirds per axis)
    R.location = "-";
    if any(R.P(:))
        [cx, cy, cz] = ind2sub(size(R.P), find(R.P));
        [bx, by, bz] = ind2sub(size(brain), find(brain));
        lo = [min(bx) min(by) min(bz)]; hi = [max(bx) max(by) max(bz)];
        rel = ([mean(cx) mean(cy) mean(cz)] - lo) ./ max(hi - lo, 1);
        lev = ["low", "mid", "high"];
        R.location = strjoin(["X", "Y", "Z"] + "-" + lev(min(floor(rel * 3) + 1, 3)), "  ");
    end
    % largest of the three intensity-based zones
    R.dominantZone = "-";
    if ~any(isnan(R.zoneCm3))
        [mx, k] = max(R.zoneCm3);
        R.dominantZone = sprintf("%s (%.0f%%)", R.zoneNames(k), 100 * mx / sum(R.zoneCm3));
    end

    % slice with the most tumor (default view)
    [~, R.bestSlice] = max(squeeze(sum(sum(R.P | R.G, 1), 2)));
end
