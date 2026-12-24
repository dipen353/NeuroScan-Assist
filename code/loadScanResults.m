function R = loadScanResults(cfg, scan)
%LOADSCANRESULTS  Everything saved for one scan, in one struct.
%   Used by the app (TumorAssistant) and the PDF report (m6_report).
%   Missing module outputs come back empty, so the caller can show
%   "not computed yet" instead of crashing.

    scan = string(scan);
    R.scan = scan;
    d = load(fullfile(cfg.imageDir, scan + ".mat"));   R.vol = d.cropVol;
    l = load(fullfile(cfg.labelDir, scan + ".mat"));   R.G = l.cropLabel == 1;
    p = load(fullfile(cfg.predDir, scan + ".mat"));    R.P = p.predMask;
    R.seconds = p.secondsTaken;
    R.chNames = ["FLAIR", "T1", "T1c", "T2"];
    vox = prod(cfg.voxelSizeMM) / 1000;
    R.predCm3 = nnz(R.P) * vox;
    R.gtCm3 = nnz(R.G) * vox;

    % ---- M1 ----
    R.metrics = [];
    f = fullfile(cfg.resultsDir, "metrics.mat");
    if exist(f, "file")
        s = load(f); row = s.T(s.T.Scan == scan, :);
        if ~isempty(row), R.metrics = row; end
    end

    % ---- M2 ----
    R.H = []; R.votes = []; R.unsurePct = NaN; R.auroc = NaN;
    f = fullfile(cfg.resultsDir, "uncertainty", scan + ".mat");
    if exist(f, "file")
        u = load(f); R.votes = u.votes;
        pv = single(u.votes) / 4;
        R.H = -(pv .* log2(pv + eps) + (1 - pv) .* log2(1 - pv + eps));
        R.H(R.H < 1e-6) = 0;
        anyT = u.votes > 0;                 % voxels ANY of the 4 runs called tumor
        R.unsurePct = 100 * nnz(R.H(anyT) > 0) / max(nnz(anyT), 1);
    end
    f = fullfile(cfg.resultsDir, "confidence.mat");
    if exist(f, "file")
        s = load(f); row = s.T(s.T.Scan == scan, :);
        if ~isempty(row), R.auroc = row.AUROC; end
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
    if exist(f, "file")
        z = load(f); R.zoneMap = z.zoneMap;
        R.zoneCm3 = accumarray(double(R.zoneMap(R.P)), 1, [3 1])' * vox;
    end

    % slice with the most tumor (default view)
    [~, R.bestSlice] = max(squeeze(sum(sum(R.P | R.G, 1), 2)));
end
