%% RUN_M0_PREDICTIONS  Segment every scan once and save the result.
% Skips scans already saved, so it is safe to stop and re-run.
% Expect a few minutes per scan on CPU. Start it and leave it running.
%
% Output per scan: results/predictions/<scan>.mat with
%   predMask     logical H x W x D, true = tumor (from the model, not ground truth)
%   secondsTaken inference time on this laptop (report this honestly)

cfg = setup_paths();

for i = 1:numel(cfg.scanNames)
    scan = cfg.scanNames(i);
    outFile = fullfile(cfg.predDir, scan + ".mat");
    if exist(outFile, "file")
        fprintf("[%d/%d] %s already done, skipping\n", i, numel(cfg.scanNames), scan);
        continue
    end

    d = load(fullfile(cfg.imageDir, scan + ".mat"));
    fprintf("[%d/%d] %s: segmenting %s ...\n", i, numel(cfg.scanNames), scan, ...
        mat2str(size(d.cropVol)));

    t = tic;
    predLabels = segmentScan(d.cropVol, cfg.net);
    secondsTaken = toc(t);

    predMask = predLabels == "tumor";
    save(outFile, "predMask", "secondsTaken");

    % FIX from minor project: volume comes from the PREDICTION, not the labels
    v = nnz(predMask);
    fprintf("      done in %.0f s | predicted tumor: %d voxels (%.1f cm3 if 1 mm voxels)\n", ...
        secondsTaken, v, v * prod(cfg.voxelSizeMM) / 1000);
end
fprintf("\nAll predictions saved in %s\n", cfg.predDir);
