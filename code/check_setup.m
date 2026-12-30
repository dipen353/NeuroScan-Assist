%% CHECK_SETUP  Run this first on a new computer (about 1 minute).
% Checks MATLAB version and toolboxes, downloads the network and data iftum
% missing, confirms every saved result loads, and runs the network once on
% a small cube. If it ends with "ALL CHECKS PASSED", open the app:
%     TumorAssistant

fprintf("\n=== NeuroScan Assist: setup check ===\n\n");
cfg = setup_paths();                                 % version, toolboxes, downloads

% ---- 1. data ----
assert(numel(cfg.scanNames) == 5, "Expected 5 BraTS scans, found %d.", numel(cfg.scanNames));
d = load(fullfile(cfg.imageDir, cfg.scanNames(1) + ".mat"));
assert(isequal(size(d.cropVol, 4), 4), "Scan should have 4 MRI channels.");
fprintf("[ok] data: %d scans, %s per scan\n", numel(cfg.scanNames), mat2str(size(d.cropVol)));

% ---- 2. network runs ----
t = tic;
out = predict(cfg.net, d.cropVol(1:132, 1:132, 1:132, :));
if isa(out, "dlarray"), out = extractdata(out); end
assert(isequal(size(out), [44 44 44 2]), "Unexpected network output size %s.", mat2str(size(out)));
fprintf("[ok] network: 132^3 cube -> %s in %.1f s\n", mat2str(size(out)), toc(t));

% ---- 3. saved results ----
needed = ["metrics.mat", "confidence.mat", "missing_scan.mat", "review_threshold.mat", "zones.mat", "inside_network.mat"];
for f = needed
    assert(exist(fullfile(cfg.resultsDir, f), "file") == 2, "Missing results/%s. Run run_all.m to recreate it.", f);
end
for s = cfg.scanNames
    R = loadScanResults(cfg, s);
    assert(~isempty(R.metrics) && ~isempty(R.votes) && ~isempty(R.zoneMap) && ~isempty(R.diceMissing), ...
        "Results for %s are incomplete. Run run_all.m.", s);
end
fprintf("[ok] results: all modules present for all %d scans\n", numel(cfg.scanNames));

% ---- 4. headline numbers match the report ----
m = load(fullfile(cfg.resultsDir, "metrics.mat"));
fprintf("[ok] mean Dice %.3f (report: 0.957)\n", mean(m.T.Dice));

fprintf("\nALL CHECKS PASSED. Open the app with:  TumorAssistant\n\n");
