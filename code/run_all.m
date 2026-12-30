%% RUN_ALL  Recreate every result from scratch, in the right order.
% You do NOT need this to use the app: results/ already holds everything.
% Use it to prove the numbers are reproducible. Total about 2 h 15 min on a
% laptop CPU. Every long step saves after each model run and skips finished
% work, so you can stop (Ctrl+C) and run again to continue.
%
% fresh = true  deletes saved results first (full re-run).
% fresh = false keeps finished work (continue / fill gaps).
% Do not click inside MATLAB while it runs.

fresh = false;

cfg = setup_paths();
if fresh
    sel = input("Delete all saved results and recompute everything (~2 h)? Type yes: ", "s");
    if ~strcmpi(strtrim(sel), "yes"), disp("Cancelled."); return, end
    for d = ["predictions", "uncertainty", "uncertainty_degraded", "softmax", "zones", "reports"]
        p = fullfile(cfg.resultsDir, d); if exist(p, "dir"), rmdir(p, "s"); end
    end
    delete(fullfile(cfg.resultsDir, "*.mat")); delete(fullfile(cfg.resultsDir, "*.csv"));
    setup_paths();
end

% (loop variables end in RA so the scripts run inside the loop cannot overwrite them)
stepsRA = ["run_m0_predictions", "M0 segment all scans (~10 min)"
         "m1_metrics",         "M1 accuracy (seconds)"
         "m3_missing_scan",    "M3 missing-scan test (~40 min)"
         "m2_confidence",      "M2 confidence map (~30 min)"
         "m2b_softmax_entropy","M2b softmax entropy (~10 min)"
         "e5_review_flag",     "E5 review flag (~16 min)"
         "m4_zones",           "M4 tumor zones (seconds)"
         "m7_inside_network",  "M7 inside the network (~3 min)"];
t0RA = tic;
for kRA = 1:size(stepsRA, 1)
    fprintf("\n========== %s ==========\n", stepsRA(kRA, 2));
    tRA = tic; run(stepsRA(kRA, 1) + ".m"); fprintf("---- done in %.1f min\n", toc(tRA) / 60);
    close all force
end
m6_report("all");
fprintf("\nEverything recomputed in %.0f min. Open the app: TumorAssistant\n", toc(t0RA) / 60);
