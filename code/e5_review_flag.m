%% E5_REVIEW_FLAG  Choose and test the "needs expert review" threshold.
% The brief says: pick the threshold from M2 results, do not invent it.
% Problem: all 5 normal scans score Dice ~0.95, so there are no bad cases to
% separate. So we CREATE known-bad cases: the same scans with the FLAIR scan
% removed (M3 showed this wrecks accuracy) and run flip-and-vote on them.
%   score = share of the model's tumor voxels where the 4 flipped runs disagree
%   threshold = midpoint between the most uncertain GOOD case and the least
%   uncertain BAD case (if they separate). Otherwise report the overlap.
% Needs m2_confidence.m done. Extra model runs: 4 per degraded scan (~8 min each).
% Output: results/review_threshold.mat, results/review_flag.csv

cfg = setup_paths();
degradedScans = ["BraTS446", "BraTS447"];   % FLAIR removal gave Dice 0.11 and 0.40 in M3
flips = {[], 1, 2, [1 2]};
dDir = fullfile(cfg.resultsDir, "uncertainty_degraded");
if ~exist(dDir, "dir"), mkdir(dDir); end

% ---------- degraded runs (saved, skipped if done) ----------
for scan = degradedScans
    f = fullfile(dDir, scan + "_noFLAIR.mat");
    if exist(f, "file"), continue, end
    d = load(fullfile(cfg.imageDir, scan + ".mat"));
    vol = d.cropVol;
    brain = any(vol ~= vol(1,1,1,:), 4);
    ch = vol(:,:,:,1); ch(brain) = mean(ch(brain)); vol(:,:,:,1) = ch;   % same as M3
    votes = zeros(size(brain), "uint8");
    for k = 1:numel(flips)
        v = vol;
        for dim = flips{k}, v = flip(v, dim); end
        P = segmentScan(v, cfg.net) == "tumor";
        for dim = flips{k}, P = flip(P, dim); end
        votes = votes + uint8(P);
        fprintf("%s no-FLAIR, flip %s done\n", scan, mat2str(flips{k}));
    end
    save(f, "votes");
end

% ---------- score every case ----------
caseName = strings(0); isBad = false(0); score = []; dice = [];
for scan = cfg.scanNames                                   % good cases
    R = loadScanResults(cfg, scan);
    caseName(end+1) = scan; isBad(end+1) = false;
    score(end+1) = R.unsurePct;
    dice(end+1) = R.metrics.Dice;
end
for scan = degradedScans                                   % bad cases
    s = load(fullfile(dDir, scan + "_noFLAIR.mat"));
    l = load(fullfile(cfg.labelDir, scan + ".mat")); G = l.cropLabel == 1;
    P = s.votes >= 3;                                      % majority (>2 of 4)
    unsure = s.votes > 0 & s.votes < 4;
    caseName(end+1) = scan + " (no FLAIR)"; isBad(end+1) = true;
    score(end+1) = 100 * nnz(unsure & (s.votes > 0)) / max(nnz(s.votes > 0), 1);
    dice(end+1) = 2*nnz(P & G) / (nnz(P) + nnz(G));
end
% Same score definition for good and bad cases (also used by M2, the app and
% the PDF): % of voxels that ANY of the 4 runs called tumor where the runs
% disagree. Works even when the majority mask is nearly empty.

good = score(~isBad); bad = score(isBad);
if max(good) < min(bad)
    threshold = (max(good) + min(bad)) / 2;
    method = sprintf("midpoint between most uncertain good case (%.1f%%) and least uncertain bad case (%.1f%%)", ...
        max(good), min(bad));
else
    threshold = max(good);
    method = sprintf("good and bad cases OVERLAP; threshold set to the most uncertain good case (%.1f%%)", max(good));
end
flagged = score > threshold;

T = table(caseName(:), isBad(:), dice(:), score(:), flagged(:), VariableNames= ...
    ["Case", "KnownBad", "Dice", "UncertainPct", "Flagged"]);
disp(T)
fprintf("Threshold: %.2f%%  (%s)\n", threshold, method);
fprintf("Bad cases caught: %d of %d | good cases wrongly flagged: %d of %d\n", ...
    nnz(flagged & isBad), nnz(isBad), nnz(flagged & ~isBad), nnz(~isBad));
fprintf("Indicative only: %d good and %d bad cases. The threshold is chosen AND\n", nnz(~isBad), nnz(isBad));
fprintf("checked on these same cases (calibration, not an independent test). Say so.\n");
save(fullfile(cfg.resultsDir, "review_threshold.mat"), "threshold", "method", "T");
writetable(T, fullfile(cfg.resultsDir, "review_flag.csv"));
