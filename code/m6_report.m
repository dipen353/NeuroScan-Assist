function pdfFile = m6_report(scan, cfg)
%M6_REPORT  One-page PDF patient report for one scan.
%   m6_report("BraTS446")          -> results/reports/report_BraTS446.pdf
%   m6_report("all")               -> one PDF per scan
%   Shows: MRI, model mask vs ground truth, confidence map, tumor zones,
%   volumes, accuracy, review flag. Every number comes from saved results.

    if nargin < 2, cfg = setup_paths(); end
    if string(scan) == "all"
        for s = cfg.scanNames, m6_report(s, cfg); end
        pdfFile = ""; return
    end
    R = loadScanResults(cfg, scan);
    outDir = fullfile(cfg.resultsDir, "reports");
    if ~exist(outDir, "dir"), mkdir(outDir); end
    pdfFile = fullfile(outDir, "report_" + R.scan + ".pdf");

    z = R.bestSlice;
    flair = mat2gray(rot90(R.vol(:,:,z,1)));
    t1c = mat2gray(rot90(R.vol(:,:,z,3)));
    Pz = rot90(R.P(:,:,z)); Gz = rot90(R.G(:,:,z));

    fig = figure("Visible", "off", "Units", "pixels", "Position", [0 0 1240 1754], "Color", "w");
    tl = tiledlayout(fig, 4, 2, TileSpacing="compact", Padding="compact");

    % ---- header ----
    ax = nexttile(tl, [1 2]); axis(ax, "off");
    text(ax, 0, 0.92, "Brain Tumor Analysis Report", FontSize=26, FontWeight="bold");
    text(ax, 0, 0.72, sprintf("Scan: %s     Slice shown: %d     Generated: %s", R.scan, z, ...
        string(datetime("now", Format="dd MMM yyyy HH:mm"))), FontSize=13);
    if R.flag == "NEEDS EXPERT REVIEW", fc = [0.8 0.1 0.1]; else, fc = [0.1 0.55 0.2]; end
    text(ax, 0, 0.50, "Status: " + R.flag, FontSize=18, FontWeight="bold", Color=fc);
    lines = [
        string(sprintf("Tumor volume (model): %.1f cm^3    Expert outline: %.1f cm^3", R.predCm3, R.gtCm3))
        string(accuracyLine(R))
        string(sprintf("Uncertain share of tumor: %s    Review threshold: %s", fmtPct(R.unsurePct), fmtPct(R.threshold)))
        string(zoneLine(R))];
    for k = 1:numel(lines)
        text(ax, 0, 0.36 - 0.11*(k-1), lines(k), FontSize=12.5);
    end

    % ---- images ----
    ax = nexttile(tl); imshow(flair, Parent=ax); title(ax, "FLAIR MRI");
    ax = nexttile(tl);
    cmp = zeros(size(Gz)); cmp(Gz & Pz) = 1; cmp(~Gz & Pz) = 2; cmp(Gz & ~Pz) = 3;
    imshow(labeloverlay(flair, categorical(cmp, 1:3), Colormap=[1 0.85 0; 0.9 0.1 0.1; 0.1 0.4 1], ...
        Transparency=0.4), Parent=ax);
    title(ax, "Model vs expert: yellow agree, red extra, blue missed");

    ax = nexttile(tl);
    if isempty(R.H)
        axis(ax, "off"); text(ax, 0.5, 0.5, "Confidence map not computed", HorizontalAlignment="center");
    else
        V = rot90(R.votes(:,:,z));
        rgb = repmat(0.6 * flair, 1, 1, 3);
        cols = [0.2 0.8 0.35; 1 0.55 0; 1 0 1]; masks = {V == 4, V == 1 | V == 3, V == 2}; al = [0.35 1 1];
        for m = 1:3
            for ch = 1:3
                L = rgb(:,:,ch); L(masks{m}) = (1 - al(m)) * L(masks{m}) + al(m) * cols(m, ch); rgb(:,:,ch) = L;
            end
        end
        imshow(rgb, Parent=ax); title(ax, "Confidence: green sure, orange 3-of-4, magenta 2-2 split");
    end

    ax = nexttile(tl);
    if isempty(R.zoneMap)
        axis(ax, "off"); text(ax, 0.5, 0.5, "Zones not computed", HorizontalAlignment="center");
    else
        zm = rot90(R.zoneMap(:,:,z));
        imshow(labeloverlay(t1c, categorical(zm, 1:3), Colormap=[1 0.2 0.2; 1 0.85 0.1; 0.2 0.6 1], ...
            Transparency=0.35), Parent=ax);
        title(ax, "Zones on T1c: red enhancing, yellow core, blue swelling");
    end

    % ---- footer ----
    ax = nexttile(tl, [1 2]); axis(ax, "off");
    ftxt = ["Method: pretrained 3D U-Net (MathWorks), not trained by us. Confidence = agreement of 4 flipped predictions.", ...
            "Zones are an intensity-based estimate (k-means), not a trained sub-region model.", ...
            "Research prototype for an academic project. Not a medical device. Not for diagnosis."];
    for k = 1:numel(ftxt)
        text(ax, 0, 0.8 - 0.22*(k-1), ftxt(k), FontSize=11, Color=[0.35 0.35 0.35]);
    end

    exportgraphics(fig, pdfFile, ContentType="image", Resolution=150);
    close(fig);
    fprintf("Saved %s\n", pdfFile);
end

function s = accuracyLine(R)
    if isempty(R.metrics)
        s = "Accuracy vs expert outline: not computed";
    else
        m = R.metrics;
        s = sprintf("Dice %.3f   IoU %.3f   Sensitivity %.3f   Precision %.3f   HD95 %.1f mm", ...
            m.Dice, m.IoU, m.Sensitivity, m.Precision, m.HD95_mm);
    end
end

function s = zoneLine(R)
    if any(isnan(R.zoneCm3))
        s = "Zones: not computed";
    else
        s = sprintf("Zones: enhancing-like %.1f cm^3, core-like %.1f cm^3, swelling-like %.1f cm^3", R.zoneCm3);
    end
end

function s = fmtPct(x)
    if isnan(x), s = "n/a"; else, s = sprintf("%.1f%%", x); end
end
