function OODDetection(scan)
%OODDETECTION  Out-of-distribution (OOD) detection: is an MRI from another
%   dataset familiar to the model?
%   The 3D U-Net was trained on BraTS scans. If it is given an MRI that is
%   very different (another scanner, noise, wrong sequence order, a scan
%   from outside BraTS) it still draws an outline, which can look
%   convincing but should not be trusted.
%
%   Method (all measured, nothing assumed):
%   1. Fingerprint: 8 blocks of 132^3 voxels are taken from the brain. For
%      each block the average output of every channel of three encoder
%      layers is recorded (64 + 128 + 256 = 448 numbers).
%   2. Reference: fingerprints of our 5 BraTS scans (40 blocks).
%   3. Distance: for each block, the mean distance to its 5 nearest
%      reference blocks (after standardising every number). The scan's
%      distance is the median over its 8 blocks.
%   4. Threshold: each BraTS scan is scored against the OTHER four
%      (leave-one-out); the threshold is the largest of these five scores,
%      i.e. "less familiar than any real BraTS scan we have" = flagged.
%   Variants made from a BraTS scan are scored without that scan in the
%   reference, so the check cannot simply recognise the original.
%   Limitation: only 5 reference scans, so the threshold is a rough one.

    cfg = setup_paths(); net = cfg.net;
    if nargin < 1 || isempty(scan), scan = cfg.scanNames(1); end
    scan = string(scan);
    chNames = ["FLAIR", "T1", "T1c", "T2"];

    C.bg = [0.059 0.067 0.082]; C.surface = [0.090 0.102 0.129]; C.raised = [0.125 0.137 0.169];
    C.line = [0.180 0.196 0.235]; C.text = [0.902 0.910 0.925]; C.muted = [0.545 0.576 0.631];
    C.accent = [0.310 0.549 1.000]; C.ok = [0.133 0.773 0.369]; C.warn = [0.961 0.620 0.043];
    C.bad = [0.937 0.267 0.267]; C.magenta = [0.925 0.282 0.600];
    if ismac, font = "Helvetica Neue"; elseif ispc, font = "Segoe UI"; else, font = "Arial"; end

    REF = oodReference(cfg, net);           % cached in results/ood_reference.mat
    hist = table('Size', [0 3], 'VariableTypes', ["string", "string", "string"], ...
        'VariableNames', ["Input", "Distance / threshold", "Verdict"]);
    cur = [];                               % current test result

    % ---------------- window ----------------
    fig = uifigure(Name="OOD detection — MRI from another dataset", Position=[80 40 1480 880], Color=C.bg);
    root = uigridlayout(fig, [3 1], RowHeight={58, "1x", 22}, Padding=[18 10 18 8], RowSpacing=10, BackgroundColor=C.bg);
    hdr = uigridlayout(root, [1 1], Padding=[0 6 0 6], BackgroundColor=C.bg);
    tg = uigridlayout(hdr, [2 1], RowHeight={28, 18}, Padding=[0 0 0 0], RowSpacing=2, BackgroundColor=C.bg);
    uilabel(tg, Text="OOD detection  ·  is this MRI from familiar territory?", FontName=font, FontSize=21, FontWeight="bold", FontColor=C.text);
    uilabel(tg, Text="Out-of-distribution check: the network's own fingerprint of an MRI from another dataset, compared with the BraTS scans it was built for", ...
        FontName=font, FontSize=12, FontColor=C.muted);
    body = uigridlayout(root, [1 3], ColumnWidth={270, "1x", 440}, Padding=[0 0 0 0], ColumnSpacing=14, BackgroundColor=C.bg);

    % ----- left -----
    lp = uipanel(body, BackgroundColor=C.surface, BorderType="none");
    lg = uigridlayout(lp, [20 1], RowHeight={16, 30, 34, 8, 16, 36, 36, 36, 36, 36, 8, 16, 28, 28, 28, 28, 8, "1x", 0, 0}, ...
        Padding=[16 14 16 14], RowSpacing=6, BackgroundColor=C.surface);
    cap(lg, "BraTS  (the data the model was built for)");
    ddScan = uidropdown(lg, Items=cfg.scanNames, Value=scan, FontName=font, FontSize=14, BackgroundColor=C.raised, FontColor=C.text);
    btn("BraTS scan  (reference)", "normal", 13, C.raised);
    uilabel(lg, Text="");
    cap(lg, "MRI FROM OTHER DATASETS  (real scans)");
    btn("UK Biobank · 3D FLAIR  ★", "ukb", 13, [0.16 0.24 0.40]);
    btn("NiiVue · T1 + T2 head scan", "chris", 13, [0.16 0.24 0.40]);
    btn("NiiVue · contrast T1 (MR_Gd)", "gd", 13, [0.16 0.24 0.40]);
    btn("MATLAB sample head MRI", "matlab", 13, [0.16 0.24 0.40]);
    uibutton(lg, Text="Load your own MRI file …", FontName=font, FontSize=13, FontWeight="bold", BackgroundColor=C.accent, ...
        FontColor=[1 1 1], ButtonPushedFcn=@(~,~) loadFile());
    uilabel(lg, Text="");
    cap(lg, "SIMULATED SCANNER CHANGES");
    btn("40 % brighter", "bright", 12, C.raised);
    btn("Noisy", "noise", 12, C.raised);
    btn("Blurred (1/3 resolution)", "blur", 12, C.raised);
    btn("FLAIR and T1 swapped", "swap", 12, C.raised);
    uilabel(lg, Text="");
    uilabel(lg, Text="Outside scans are resampled to 1 mm and scaled 0–1 like BraTS, but not skull-stripped or " + ...
        "registered. A scan with only some sequences is copied into the missing channels.", ...
        FontName=font, FontSize=11, FontColor=C.muted, WordWrap="on", VerticalAlignment="top");

    % ----- centre -----
    cp = uipanel(body, BackgroundColor=C.surface, BorderType="none");
    cg = uigridlayout(cp, [4 1], RowHeight={16, 170, "1x", 120}, Padding=[16 12 16 12], RowSpacing=8, BackgroundColor=C.surface);
    lblIn = uilabel(cg, Text="INPUT GIVEN TO THE MODEL", FontName=font, FontSize=11, FontWeight="bold", FontColor=C.muted);
    ig = uigridlayout(cg, [1 4], Padding=[0 0 0 0], ColumnSpacing=10, BackgroundColor=C.surface);
    axIn = gobjects(1, 4); for k = 1:4, axIn(k) = mkAx(ig); end
    axSeg = mkAx(cg);
    tbl = uitable(cg, Data=hist, FontName=font, FontSize=12, BackgroundColor=[C.raised; C.surface], ...
        ForegroundColor=C.text, RowName={}, ColumnWidth={300, "auto", "auto"});

    % ----- right -----
    rp = uipanel(body, BackgroundColor=C.surface, BorderType="none");
    rg = uigridlayout(rp, [6 1], RowHeight={16, 34, 20, 70, 16, "1x"}, Padding=[16 12 16 12], RowSpacing=8, BackgroundColor=C.surface);
    cap(rg, "INPUT COMPATIBILITY");
    lblVerdict = uilabel(rg, Text="—", FontName=font, FontSize=22, FontWeight="bold", FontColor=C.text);
    lblScore = uilabel(rg, Text="", FontName=font, FontSize=12, FontColor=C.muted);
    axG = uiaxes(rg, Color=C.surface, XColor=C.muted, YColor="none", FontName=font, FontSize=10);
    disableDefaultInteractivity(axG); axG.Toolbar.Visible = "off";
    cap(rg, "WHERE THIS SCAN LANDS  (network fingerprint, 2D view)");
    axP = uiaxes(rg, Color=C.surface, XColor=C.muted, YColor=C.muted, FontName=font, FontSize=10);
    disableDefaultInteractivity(axP); axP.Toolbar.Visible = "off";

    uilabel(root, Text="Measured distances · reference = 5 BraTS scans, so the threshold is rough · " + ...
        "a familiar input does not guarantee a correct outline, and an unfamiliar one should always be reviewed.", ...
        FontName=font, FontSize=11, FontColor=C.muted);

    test("normal");

    % ======================= actions =======================
    function loadFile()
        [f, p] = uigetfile({"*.nii;*.nii.gz;*.dcm;*.mat", "MRI (NIfTI, DICOM, MAT)"}, "Choose an MRI from another dataset");
        figure(fig);
        if isequal(f, 0), return, end
        test("file", fullfile(p, f));
    end

    function test(kind, filePath)
        if nargin < 2, filePath = ""; end
        dlg = uiprogressdlg(fig, Title="OOD detection", Message="Preparing input ...", Indeterminate="on");
        base = string(ddScan.Value);
        try
            [V, label, exclude] = makeInput(cfg, base, kind, filePath);
        catch ME
            close(dlg); uialert(fig, ME.message, "Could not read this MRI"); return
        end
        dlg.Message = "Reading the network's fingerprint of 8 blocks ...";
        E = oodEmbed(net, V);
        [score, blockScores] = oodScore(REF, E, exclude);
        ratio = score / REF.threshold;
        dlg.Message = "Letting the model draw its outline ...";
        [segImg, nT] = centreSegmentation(net, V);
        close(dlg);
        cur = struct("V", V, "label", label, "E", E, "ratio", ratio, "score", score, "blockScores", blockScores);
        % verdict
        if ratio <= 1
            v = "Familiar input"; col = C.ok;
        elseif ratio <= 1.5
            v = "Unusual input — review"; col = C.warn;
        else
            v = "Unfamiliar input — do not trust"; col = C.bad;
        end
        lblVerdict.Text = v; lblVerdict.FontColor = col;
        lblScore.Text = sprintf("distance %.2f  ·  threshold %.2f  ·  %.2f × threshold", score, REF.threshold, ratio);
        drawGauge(ratio, col);
        drawMap(E);
        showInput(V, label);
        imshow(segImg, Parent=axSeg);
        title(axSeg, sprintf("Model's tumor outline: %s tumor voxels in the centre block (red, inside the blue box)", commas(nT)), ...
            Color=C.text, FontName=font, FontSize=12);
        row = table(string(label), string(sprintf("%.2f", ratio)), v, VariableNames=hist.Properties.VariableNames);
        hist = [hist; row]; tbl.Data = hist(end:-1:1, :);
    end

    % ======================= drawing =======================
    function showInput(V, label)
        lblIn.Text = "INPUT GIVEN TO THE MODEL:  " + upper(label);
        z = round(size(V, 3) / 2);
        for k2 = 1:4
            imshow(rot90(V(:,:,z,k2)), [0 1], Parent=axIn(k2));
            title(axIn(k2), chNames(k2), Color=C.text, FontName=font, FontSize=11);
        end
    end
    function drawGauge(ratio, col)
        cla(axG); hold(axG, "on");
        top = max(3, ceil(ratio * 1.15));
        patch(axG, [0 1 1 0], [0 0 1 1], C.ok, EdgeColor="none", FaceAlpha=0.35);
        patch(axG, [1 1.5 1.5 1], [0 0 1 1], C.warn, EdgeColor="none", FaceAlpha=0.35);
        patch(axG, [1.5 top top 1.5], [0 0 1 1], C.bad, EdgeColor="none", FaceAlpha=0.35);
        plot(axG, [ratio ratio], [-0.25 1.25], Color=col, LineWidth=4);
        text(axG, 0.5, 0.5, "familiar", HorizontalAlignment="center", Color=C.text, FontName=font);
        text(axG, 1.25, 0.5, "unusual", HorizontalAlignment="center", Color=C.text, FontName=font);
        text(axG, (1.5 + top) / 2, 0.5, "unfamiliar", HorizontalAlignment="center", Color=C.text, FontName=font);
        hold(axG, "off"); xlim(axG, [0 top]); ylim(axG, [-0.3 1.3]);
        axG.XTick = 0:0.5:top; xlabel(axG, "distance ÷ threshold (1 = least familiar real BraTS scan)", Color=C.muted);
        axG.Color = C.surface; axG.XColor = C.muted; axG.YColor = "none"; axG.Box = "off";
    end
    function drawMap(E)
        cla(axP); hold(axP, "on");
        Zr = (REF.E - REF.mu) ./ REF.sd; Zt = (E - REF.mu) ./ REF.sd;
        m0 = mean(Zr, 1); [~, ~, Vv] = svd(Zr - m0, "econ");
        pr = (Zr - m0) * Vv(:, 1:2); pt = (Zt - m0) * Vv(:, 1:2);
        cols = lines(numel(REF.scans));
        for s2 = 1:numel(REF.scans)
            ii = REF.scanIdx == s2;
            scatter(axP, pr(ii, 1), pr(ii, 2), 36, cols(s2, :), "filled", MarkerFaceAlpha=0.8, DisplayName=REF.scans(s2));
        end
        scatter(axP, pt(:, 1), pt(:, 2), 90, C.bad, "x", LineWidth=2.5, DisplayName="this input");
        hold(axP, "off");
        lg2 = legend(axP, Location="best", TextColor=C.text, Color=C.raised, EdgeColor=C.line, FontSize=9);
        lg2.Box = "on";
        axP.Color = C.surface; axP.XColor = C.muted; axP.YColor = C.muted; axP.Box = "off";
        xlabel(axP, "fingerprint direction 1"); ylabel(axP, "fingerprint direction 2");
        axP.XGrid = "on"; axP.YGrid = "on"; axP.GridColor = C.line; axP.GridAlpha = 1;
    end

    % ======================= helpers =======================
    function btn(txt, kind, fs, bgc)
        uibutton(lg, Text=txt, FontName=font, FontSize=fs, BackgroundColor=bgc, FontColor=C.text, ...
            HorizontalAlignment="left", ButtonPushedFcn=@(~,~) test(kind));
    end
    function cap(parent, txt)
        uilabel(parent, Text=txt, FontName=font, FontSize=11, FontWeight="bold", FontColor=C.muted);
    end
    function ax = mkAx(parent)
        ax = uiaxes(parent, Color=C.bg, XColor="none", YColor="none");
        disableDefaultInteractivity(ax); ax.Toolbar.Visible = "off"; ax.XTick = []; ax.YTick = [];
    end
end

% =================================================================
function REF = oodReference(cfg, net)
    f = fullfile(cfg.resultsDir, "ood_reference.mat");
    if exist(f, "file"), REF = load(f); return, end
    dlg = []; try, dlg = waitbar(0, "Building the reference fingerprints (first time only, ~1 min) ..."); catch, end
    E = []; scanIdx = [];
    for s = 1:numel(cfg.scanNames)
        d = load(fullfile(cfg.imageDir, cfg.scanNames(s) + ".mat"));
        e = oodEmbed(net, d.cropVol);
        E = [E; e]; scanIdx = [scanIdx; s * ones(size(e, 1), 1)]; %#ok<AGROW>
        if ~isempty(dlg), waitbar(s / numel(cfg.scanNames), dlg); end
    end
    if ~isempty(dlg), close(dlg); end
    REF.E = E; REF.scanIdx = scanIdx; REF.scans = cfg.scanNames;
    REF.mu = mean(E, 1);
    sdv = std(E, 0, 1);                       % channels that never fire in BraTS have sd = 0:
    REF.sd = max(sdv, 0.1 * median(sdv(sdv > 0)));   % floor so one such channel cannot dominate
    loo = zeros(1, numel(REF.scans));
    for s = 1:numel(REF.scans)
        loo(s) = oodScore(REF, E(scanIdx == s, :), s);
    end
    REF.looScores = loo;
    REF.threshold = max(loo);
    REF.method = "median over 8 blocks of mean distance to 5 nearest reference blocks; threshold = max leave-one-scan-out score";
    save(f, "-struct", "REF");
    fprintf("OOD reference: leave-one-out scores %s, threshold %.3f\n", mat2str(loo, 3), REF.threshold);
end

function E = oodEmbed(net, V)
%OODEMBED  448-number fingerprint for each of 8 blocks spread over the brain.
    layers = ["Encoder-Stage-1-ReLU-2", "Encoder-Stage-2-ReLU-2", "Encoder-Stage-3-ReLU-2"];
    V = single(V);
    sz = size(V, 1:3);
    if any(sz < 132)                                    % small scans: pad with background
        V = padarray(V, max(132 - [sz 0], 0), 0, "post"); sz = size(V, 1:3);
    end
    brain = any(V ~= 0, 4);
    [r, c, s] = ind2sub(sz, find(brain));
    lo = [min(r) min(c) min(s)]; hi = [max(r) max(c) max(s)];
    E = zeros(8, 448, "single"); b = 0;
    for fx = [1 2] / 3
        for fy = [1 2] / 3
            for fz = [1 2] / 3
                b = b + 1;
                ctr = round(lo + (hi - lo) .* [fx fy fz]);
                st = min(max(ctr - 66, 1), sz - 131);
                X = V(st(1):st(1)+131, st(2):st(2)+131, st(3):st(3)+131, :);
                o = cell(1, 3);
                [o{:}] = predict(net, dlarray(X, "SSSCB"), Outputs=layers);
                v = [];
                for k = 1:3
                    A = extractdata(o{k});
                    v = [v, squeeze(mean(A, [1 2 3]))']; %#ok<AGROW>
                end
                E(b, :) = log1p(v);
            end
        end
    end
end

function [score, blockScores] = oodScore(REF, E, excludeScan)
    keep = true(size(REF.scanIdx));
    if nargin > 2 && ~isempty(excludeScan) && excludeScan > 0, keep = REF.scanIdx ~= excludeScan; end
    Zr = (REF.E(keep, :) - REF.mu) ./ REF.sd;
    Zt = (E - REF.mu) ./ REF.sd;
    D = sqrt(max(sum(Zt.^2, 2) + sum(Zr.^2, 2)' - 2 * Zt * Zr', 0)) / sqrt(size(E, 2));
    Ds = sort(D, 2);
    blockScores = mean(Ds(:, 1:min(5, size(Ds, 2))), 2);
    score = median(blockScores);
end

function [V, label, exclude] = makeInput(cfg, base, kind, filePath)
    exclude = find(cfg.scanNames == base);
    d = load(fullfile(cfg.imageDir, base + ".mat")); V = single(d.cropVol);
    brain = any(V ~= 0, 4);
    switch kind
        case "normal"
            label = base + " (normal)";
        case "bright"
            V = V * 1.4; label = base + ", 40 % brighter";
        case "noise"
            rng(1); N = 0.08 * randn(size(V), "single");
            V = V + N .* brain; V(~repmat(brain, 1, 1, 1, 4)) = 0; V = max(V, 0); label = base + ", noisy";
        case "blur"
            for k = 1:4
                small = imresize3(V(:,:,:,k), 1/3, "linear");
                V(:,:,:,k) = imresize3(small, size(V, 1:3), "linear");
            end
            label = base + ", blurred (1/3 resolution)";
        case "swap"
            V = V(:,:,:,[2 1 3 4]); label = base + ", FLAIR and T1 swapped";
        case "matlab"
            s = load("mri.mat");                         % MATLAB sample: 128 x 128 x 27, ~ 1 x 1 x 2.5 mm
            V = prepExternal({single(squeeze(s.D))}, [1 1 2.5]);
            label = "MATLAB sample head MRI"; exclude = [];
        case "ukb"
            ext = getExternal(cfg, "ukb");
            col = dicomCollection(fullfile(ext, "ukb_flair")); mv = medicalVolume(col, 1);
            F = single(mv.Voxels);
            V = prepExternal({F, [], [], F}, mv.VoxelSpacing);   % FLAIR in FLAIR slot (and T2 slot)
            label = "UK Biobank 3D FLAIR (other dataset)"; exclude = [];
        case "chris"
            ext = getExternal(cfg, "chris");
            i1 = niftiinfo(fullfile(ext, "chris_t1.nii.gz")); i2 = niftiinfo(fullfile(ext, "chris_t2.nii.gz"));
            T1 = single(niftiread(i1)); T2 = single(niftiread(i2));
            V = prepExternal({T2, T1, T1, T2}, i1.PixelDimensions(1:3));   % no FLAIR: T2 used in its place
            label = "NiiVue T1 + T2 head scan (other dataset)"; exclude = [];
        case "gd"
            ext = getExternal(cfg, "gd");
            i1 = niftiinfo(fullfile(ext, "MR_Gd.nii.gz"));
            G = single(niftiread(i1));
            V = prepExternal({G, G, G, G}, i1.PixelDimensions(1:3));
            label = "NiiVue contrast T1 (other dataset)"; exclude = [];
        case "file"
            [vols, sp, nm] = readExternal(filePath);
            V = prepExternal(vols, sp);
            label = nm + " (your file)"; exclude = [];
    end
end

function ext = getExternal(cfg, kind)
%GETEXTERNAL  Outside MRI scans used for the OOD test, downloaded once into data/external.
%   NiiVue demo images (chris_t1, chris_t2, MR_Gd) and the UK Biobank example T2-FLAIR.
    ext = fullfile(cfg.dataDir, "external");
    if ~exist(ext, "dir"), mkdir(ext); end
    nv = "https://niivue.github.io/niivue-demo-images/";
    switch kind
        case "chris", need = ["chris_t1.nii.gz", "chris_t2.nii.gz"]; base = nv;
        case "gd",    need = "MR_Gd.nii.gz"; base = nv;
        case "ukb",   need = strings(0);
            if numel(dir(fullfile(ext, "ukb_flair", "*.dcm"))) < 300
                z = fullfile(ext, "eg_brain_t2flair.zip");
                if ~exist(z, "file")
                    fprintf("Downloading UK Biobank example T2-FLAIR (30 MB, one time)...\n");
                    websave(z, "https://biobank.ndph.ox.ac.uk/showcase/ukb/examples/eg_brain_t2flair.zip", weboptions(Timeout=120));
                end
                unzip(z, fullfile(ext, "ukb_flair"));
            end
    end
    for n = need
        f = fullfile(ext, n);
        if ~exist(f, "file")
            fprintf("Downloading %s (one time)...\n", n);
            websave(f, base + n, weboptions(Timeout=60));
        end
    end
end

function [vols, sp, nm] = readExternal(f)
%READEXTERNAL  Read a NIfTI, DICOM or MAT file into a cell of 3-D volumes.
    f = string(f); [p, nm, e] = fileparts(f);
    if endsWith(lower(f), [".nii", ".nii.gz"])
        info = niftiinfo(f); A = single(niftiread(info)); sp = info.PixelDimensions(1:3);
        nm = erase(nm, ".nii");
    elseif lower(e) == ".dcm"
        col = dicomCollection(p); [~, k] = max(col.Frames); mv = medicalVolume(col, k);
        A = single(mv.Voxels); sp = mv.VoxelSpacing;
    elseif lower(e) == ".mat"
        s = load(f); fn = fieldnames(s); A = [];
        for k = 1:numel(fn)
            v = s.(fn{k});
            if isnumeric(v) && ndims(v) >= 3, A = single(squeeze(v)); break, end
        end
        if isempty(A), error("No 3-D or 4-D image found in %s.", nm + e); end
        sp = [1 1 1];
    else
        error("Unsupported file type %s. Use NIfTI (.nii/.nii.gz), DICOM (.dcm) or .mat.", e);
    end
    if ndims(A) == 4
        vols = arrayfun(@(k) A(:,:,:,k), 1:min(4, size(A, 4)), UniformOutput=false);
    else
        vols = {A};
    end
end

function V = prepExternal(vols, sp)
%PREPEXTERNAL  Make an outside MRI look like the model's input: 1 mm voxels,
%   intensities scaled 0..1 with background 0, four channels
%   (FLAIR, T1, T1c, T2). Missing channels are filled with what is
%   available. No skull stripping or registration is done.
    have = find(~cellfun(@isempty, vols));
    for k = 1:4
        if k > numel(vols) || isempty(vols{k}), vols{k} = vols{have(1)}; end
    end
    sz = max(round(size(vols{1}, 1:3) .* double(sp(:)')), 132);
    V = zeros([sz 4], "single");
    for k = 1:4
        A = imresize3(single(vols{k}), sz, "linear");
        v = sort(A(A > 0)); hi = v(max(1, round(0.995 * numel(v))));   % 99.5th percentile
        A = min(A / hi, 1); A(A < 0.05) = 0;
        V(:,:,:,k) = A;
    end
end

function [img, nT] = centreSegmentation(net, V)
    sz = size(V, 1:3);
    brain = any(V ~= 0, 4);
    [r, c, s] = ind2sub(sz, find(brain));
    ctr = round([mean(r) mean(c) mean(s)]);
    st = min(max(ctr - 66, 1), sz - 131);
    X = single(V(st(1):st(1)+131, st(2):st(2)+131, st(3):st(3)+131, :));
    Y = extractdata(predict(net, dlarray(X, "SSSCB")));
    M = Y(:,:,:,2) > 0.5; nT = nnz(M);
    z = 22;                                          % centre slice of the 44^3 output, or
    if nT > 0, [~, z] = max(squeeze(sum(sum(M, 1), 2))); end   % the slice with most predicted tumor
    F = double(X(:, :, 44 + z, 1)); F = mat2gray(F, [0 max(1, max(F(:)))]);   % full 132 x 132 input slice
    Mf = false(132, 132); Mf(45:88, 45:88) = M(:,:,z);
    box = false(132, 132); box(45:88, [45 88]) = true; box([45 88], 45:88) = true;
    rgb = repmat(rot90(F), 1, 1, 3);
    m = rot90(Mf); bx = rot90(box);
    col = [0.94 0.27 0.27]; bcol = [0.31 0.55 1.0];
    for c2 = 1:3
        L = rgb(:,:,c2); L(m) = 0.25 * L(m) + 0.75 * col(c2); L(bx) = bcol(c2); rgb(:,:,c2) = L;
    end
    img = imresize(rgb, 4, "nearest");
end

function s = commas(n)
    s = string(regexprep(sprintf("%d", round(n)), "(\d)(?=(\d{3})+$)", "$1,"));
end
