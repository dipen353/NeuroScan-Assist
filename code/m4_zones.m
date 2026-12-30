%% M4_ZONES  Split the predicted tumor into 3 intensity zones and measure them.
% Inside the model's tumor mask, every voxel gets a feature vector of its four
% MRI intensities (z-scored within the tumor). k-means (k = 3, 5 restarts,
% fixed seed) groups similar voxels. Clusters are named by rule:
%   highest T1c                    -> Enhancing-like (active tumor rim)
%   of the rest, highest FLAIR+T2  -> Swelling-like  (oedema)
%   remaining                      -> Core-like      (necrotic / non-enhancing)
% IMPORTANT: this is an intensity-based ZONE ANALYSIS, not a trained
% sub-region segmentation. Our network is binary. Say this in the report.
% Uses imsegkmeans (Image Processing Toolbox); no Statistics Toolbox needed.
% Fast (seconds). Output: results/zones/<scan>.mat, results/zones.csv,
%                         figures/fig4_zones_<scan>.png

cfg = setup_paths();
zDir = fullfile(cfg.resultsDir, "zones");
if ~exist(zDir, "dir"), mkdir(zDir); end
zoneNames = ["Enhancing-like", "Core-like", "Swelling-like"];
zoneColors = [1 0.2 0.2; 1 0.85 0.1; 0.2 0.6 1];   % red, yellow, blue
chT1c = 3; chFLAIR = 1; chT2 = 4;                    % from check_channels.m
nS = numel(cfg.scanNames);
volCm3 = nan(nS, 3);

for i = 1:nS
    scan = cfg.scanNames(i);
    d = load(fullfile(cfg.imageDir, scan + ".mat"));
    p = load(fullfile(cfg.predDir, scan + ".mat"));
    vol = d.cropVol;
    idx = find(p.predMask);

    X = zeros(numel(idx), 4, "single");
    for k = 1:4
        ch = vol(:,:,:,k);
        X(:, k) = ch(idx);
    end
    X = (X - mean(X, 1)) ./ (std(X, 0, 1) + eps);      % z-score per channel

    rng(0);                                              % reproducible
    [L, C] = imsegkmeans(reshape(X, [], 1, 4), 3, NumAttempts=5);
    L = double(L(:));

    % ---- name clusters by rule ----
    [~, enh] = max(C(:, chT1c));
    rest = setdiff(1:3, enh);
    [~, j] = max(C(rest, chFLAIR) + C(rest, chT2));
    swell = rest(j);
    core = setdiff(rest, swell);
    code = zeros(1, 3); code(enh) = 1; code(core) = 2; code(swell) = 3;

    zoneMap = zeros(size(p.predMask), "uint8");
    zoneMap(idx) = code(L);
    centers = C;                                          % z-units, rows = raw clusters
    save(fullfile(zDir, scan + ".mat"), "zoneMap", "centers", "code", "zoneNames");

    volCm3(i, :) = accumarray(double(zoneMap(idx)), 1, [3 1])' * prod(cfg.voxelSizeMM) / 1000;
    fprintf("%s  Enh %.1f  Core %.1f  Swell %.1f cm3\n", scan, volCm3(i, :));

    % ---- figure: 3 slices through the tumor ----
    tumorSlices = find(squeeze(any(any(p.predMask, 1), 2)));
    zs = round(prctile(tumorSlices, [30 50 70]));
    fig = figure("Visible", "off", "Position", [100 100 1100 400]);
    tl = tiledlayout(1, 3, TileSpacing="compact", Padding="compact");
    for z = zs(:)'
        mri = mat2gray(rot90(vol(:,:,z,chT1c)));
        zm = rot90(zoneMap(:,:,z));
        nexttile;
        imshow(labeloverlay(mri, categorical(zm, 1:3, zoneNames), ...
            Colormap=zoneColors, Transparency=0.35));
        title(sprintf("Slice %d", z));
    end
    title(tl, sprintf("%s zones on T1c: red enhancing-like, yellow core-like, blue swelling-like", scan));
    exportgraphics(fig, fullfile(cfg.figDir, "fig4_zones_" + scan + ".png"), Resolution=200);
    close(fig);
end

pct = 100 * volCm3 ./ sum(volCm3, 2);
T = table(cfg.scanNames(:), volCm3(:,1), volCm3(:,2), volCm3(:,3), sum(volCm3, 2), ...
    pct(:,1), pct(:,2), pct(:,3), VariableNames=["Scan", "Enhancing_cm3", "Core_cm3", ...
    "Swelling_cm3", "Total_cm3", "Enhancing_pct", "Core_pct", "Swelling_pct"]);
writetable(T, fullfile(cfg.resultsDir, "zones.csv"));
save(fullfile(cfg.resultsDir, "zones.mat"), "T");
disp(T)
fprintf("Mean share: enhancing %.0f%%, core %.0f%%, swelling %.0f%% (n = %d)\n", mean(pct, 1), nS);
fprintf("Reminder: intensity-based zone analysis, not validated against 3-label ground truth.\n");
