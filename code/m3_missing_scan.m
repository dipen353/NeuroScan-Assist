%% M3_MISSING_SCAN  How much does accuracy drop when one MRI type is missing?
% For each scan and each channel k, replace channel k INSIDE THE BRAIN with
% that channel's average brain intensity (data is scaled 0-1 with background
% 0, so plain zeros would look like "no brain"), re-run the model, compute Dice.
% 20 runs x ~2 min. Results are saved after every run, so it can be stopped
% and re-run: finished combinations are skipped.
% Output: results/missing_scan.mat, results/missing_scan.csv,
%         figures/fig3_missing_scan.png

cfg = setup_paths();
chNames = ["FLAIR", "T1", "T1c", "T2"];   % confirmed visually by check_channels.m
nS = numel(cfg.scanNames); nC = numel(chNames);
outFile = fullfile(cfg.resultsDir, "missing_scan.mat");

if exist(outFile, "file")
    load(outFile, "diceMissing", "diceFull");
else
    diceMissing = nan(nS, nC);
    diceFull = nan(nS, 1);
end

for i = 1:nS
    scan = cfg.scanNames(i);
    d = load(fullfile(cfg.imageDir, scan + ".mat"));
    l = load(fullfile(cfg.labelDir, scan + ".mat"));
    p = load(fullfile(cfg.predDir, scan + ".mat"));
    G = l.cropLabel == 1;
    vol = d.cropVol;
    brain = any(vol ~= vol(1,1,1,:), 4);
    diceFull(i) = 2*nnz(p.predMask & G) / (nnz(p.predMask) + nnz(G));

    for k = 1:nC
        if ~isnan(diceMissing(i, k)), continue, end
        v = vol;
        ch = v(:,:,:,k);
        ch(brain) = mean(ch(brain));      % channel carries no information
        v(:,:,:,k) = ch;
        t = tic;
        P = segmentScan(v, cfg.net) == "tumor";
        diceMissing(i, k) = 2*nnz(P & G) / (nnz(P) + nnz(G));
        save(outFile, "diceMissing", "diceFull", "chNames");
        fprintf("%s without %-5s Dice %.3f (full %.3f) [%.0f s]\n", scan, ...
            chNames(k), diceMissing(i, k), diceFull(i), toc(t));
    end
end

drop = diceFull - diceMissing;            % positive = worse without it
T = array2table([diceFull diceMissing], VariableNames=["AllFour", "No_" + chNames]);
T = addvars(T, cfg.scanNames(:), Before=1, NewVariableNames="Scan");
writetable(T, fullfile(cfg.resultsDir, "missing_scan.csv"));
disp(T)
fprintf("\nMean Dice with all four scans: %.3f\n", mean(diceFull));
for k = 1:nC
    fprintf("Without %-5s: Dice %.3f +/- %.3f (drop %.3f)\n", chNames(k), ...
        mean(diceMissing(:,k)), std(diceMissing(:,k)), mean(drop(:,k)));
end
[~, worstK] = max(mean(drop, 1));
fprintf("Most critical MRI type: %s\n", chNames(worstK));

% ---- Figure 3 ----
fig = figure("Name", "M3 missing scan", "Position", [100 100 720 450]);
x = categorical(["All four", "No " + chNames]);
x = reordercats(x, ["All four", "No " + chNames]);
bar(x, mean([diceFull diceMissing], 1), FaceColor=[0.25 0.5 0.8]); hold on
for i = 1:nS
    plot(x, [diceFull(i) diceMissing(i,:)], "o-", Color=[0.4 0.4 0.4], ...
        MarkerFaceColor="k", MarkerSize=4);
end
hold off; ylim([0 1]); ylabel("Dice"); grid on
title(sprintf("Accuracy when one MRI type is missing (n = %d scans)", nS));
exportgraphics(fig, fullfile(cfg.figDir, "fig3_missing_scan.png"), Resolution=200);
fprintf("Saved Figure 3.\n");
