function TumorAssistant()
%TUMORASSISTANT  M5: project app (v2). Type TumorAssistant in MATLAB.
%   Opens in an interactive 3D view of the brain and tumor. Switch to
%   Slices for 2D inspection. Overlays: AI vs expert, confidence, tumor
%   zones. Right side: review status, key metrics, zone breakdown and
%   missing-scan robustness. Export a PDF report or run the AI live.
%   Only DISPLAYS saved results (fast). Run the m*_ scripts first.

    cfg = setup_paths();
    R = [];                 % current scan results
    mode = "3D";            % "3D" | "Slices"
    overlay = "AI vs expert";
    vol3 = [];              % volshow object
    spin = [];              % auto-rotate timer

    % ---------------- design tokens ----------------
    C.bg      = [0.059 0.067 0.082];   % #0F1115
    C.surface = [0.090 0.102 0.129];   % #171A21
    C.raised  = [0.125 0.137 0.169];   % #20232B
    C.line    = [0.180 0.196 0.235];
    C.text    = [0.902 0.910 0.925];
    C.muted   = [0.545 0.576 0.631];
    C.accent  = [0.310 0.549 1.000];   % #4F8CFF
    C.ok      = [0.133 0.773 0.369];   % #22C55E
    C.warn    = [0.961 0.620 0.043];   % #F59E0B
    C.bad     = [0.937 0.267 0.267];   % #EF4444
    C.magenta = [0.925 0.282 0.600];
    ov.agree  = [0.98 0.80 0.08]; ov.extra = C.bad; ov.missed = [0.23 0.51 0.96];
    zoneCols  = [0.94 0.33 0.31; 0.98 0.80 0.08; 0.23 0.62 0.98];
    if ismac, font = "Helvetica Neue"; elseif ispc, font = "Segoe UI"; else, font = "Arial"; end

    % ---------------- window ----------------
    fig = uifigure(Name="Brain Tumor Analysis Assistant", Position=[30 40 1480 880], ...
        Color=C.bg, CloseRequestFcn=@(~,~) onClose());
    root = uigridlayout(fig, [3 1], RowHeight={66, "1x", 24}, Padding=[18 12 18 8], ...
        RowSpacing=12, BackgroundColor=C.bg);

    % ---------------- header ----------------
    hdr = uigridlayout(root, [1 2], ColumnWidth={"1x", 620}, Padding=[0 0 0 0], ...
        ColumnSpacing=12, BackgroundColor=C.bg);
    tb = uigridlayout(hdr, [2 1], RowHeight={30, 20}, Padding=[0 6 0 0], RowSpacing=2, BackgroundColor=C.bg);
    uilabel(tb, Text="NeuroScan Assist", FontName=font, FontSize=22, FontWeight="bold", FontColor=C.text);
    uilabel(tb, Text="Reliability-aware 3D brain tumor analysis  ·  pretrained 3D U-Net  ·  JNTUH ECE major project", ...
        FontName=font, FontSize=12, FontColor=C.muted);
    ctl = uigridlayout(hdr, [1 4], ColumnWidth={190, 64, 210, 130}, Padding=[0 14 0 14], ...
        ColumnSpacing=10, BackgroundColor=C.bg);
    pill = uilabel(ctl, Text="  ●  —  ", FontName=font, FontSize=13, FontWeight="bold", ...
        FontColor=C.text, BackgroundColor=C.raised, HorizontalAlignment="center");
    uilabel(ctl, Text="PATIENT", FontName=font, FontSize=11, FontWeight="bold", FontColor=C.muted, ...
        HorizontalAlignment="right");
    ddScan = uidropdown(ctl, Items=cfg.scanNames, FontName=font, FontSize=14, ...
        BackgroundColor=C.raised, FontColor=C.text, ValueChangedFcn=@(~,~) loadScan());
    uibutton(ctl, Text="Export PDF", FontName=font, FontSize=13, FontWeight="bold", ...
        BackgroundColor=C.accent, FontColor=[1 1 1], ButtonPushedFcn=@(~,~) exportPdf());

    % ---------------- body ----------------
    body = uigridlayout(root, [1 3], ColumnWidth={236, "1x", 340}, Padding=[0 0 0 0], ...
        ColumnSpacing=14, BackgroundColor=C.bg);

    % ----- left rail -----
    leftP = uipanel(body, BackgroundColor=C.surface, BorderType="none");
    lg = uigridlayout(leftP, [16 1], RowHeight={16, 36, 14, 16, 36, 36, 36, 36, 14, 16, 32, 14, 16, 24, 24, "1x"}, ...
        Padding=[16 16 16 16], RowSpacing=6, BackgroundColor=C.surface);
    caption(lg, "VIEW");
    seg = uigridlayout(lg, [1 2], ColumnSpacing=0, Padding=[0 0 0 0], BackgroundColor=C.surface);
    btn3D = uibutton(seg, Text="3D", ButtonPushedFcn=@(~,~) setMode("3D"));
    btn2D = uibutton(seg, Text="Slices", ButtonPushedFcn=@(~,~) setMode("Slices"));
    gap(lg);
    caption(lg, "OVERLAY");
    ovNames = ["AI vs expert", "Confidence", "Tumor zones", "MRI only"];
    ovBtns = gobjects(1, 4);
    for k = 1:4
        nm = ovNames(k);
        ovBtns(k) = uibutton(lg, Text=nm, HorizontalAlignment="left", ButtonPushedFcn=@(~,~) setOverlay(nm));
    end
    gap(lg);
    caption(lg, "MRI CHANNEL");
    ddCh = uidropdown(lg, Items=["FLAIR", "T1", "T1c", "T2"], FontName=font, FontSize=13, ...
        BackgroundColor=C.raised, FontColor=C.text, ValueChangedFcn=@(~,~) refresh());
    gap(lg);
    caption(lg, "3D OPTIONS");
    cbBrain = uicheckbox(lg, Text="Show brain shell", Value=true, FontName=font, FontColor=C.text, ...
        ValueChangedFcn=@(~,~) build3D());
    cbSpin = uicheckbox(lg, Text="Auto-rotate", Value=false, FontName=font, FontColor=C.text, ...
        ValueChangedFcn=@(~,~) toggleSpin());
    leftBottom = uigridlayout(lg, [3 1], RowHeight={"1x", 36, 16}, Padding=[0 0 0 0], RowSpacing=6, BackgroundColor=C.surface);
    uilabel(leftBottom, Text="");
    uibutton(leftBottom, Text="Run AI live  (~2 min)", FontName=font, FontSize=12, BackgroundColor=C.raised, ...
        FontColor=C.text, ButtonPushedFcn=@(~,~) runLive());
    uilabel(leftBottom, Text="Drag to rotate · scroll to zoom", FontName=font, FontSize=11, FontColor=C.muted, ...
        HorizontalAlignment="center");

    % ----- centre stage -----
    stage = uipanel(body, BackgroundColor=C.surface, BorderType="none");
    sg = uigridlayout(stage, [4 1], RowHeight={30, "1x", 34, 30}, Padding=[16 12 16 10], RowSpacing=8, BackgroundColor=C.surface);
    stageTitle = uilabel(sg, Text="", FontName=font, FontSize=14, FontWeight="bold", FontColor=C.text);
    viewHost = uigridlayout(sg, [1 1], Padding=[0 0 0 0], BackgroundColor=C.surface);
    p3 = uipanel(viewHost, BackgroundColor=C.bg, BorderType="none");
    p3.Layout.Row = 1; p3.Layout.Column = 1;
    p2 = uipanel(viewHost, BackgroundColor=[0 0 0], BorderType="none", Visible="off");
    p2.Layout.Row = 1; p2.Layout.Column = 1;
    viewer = viewer3d(p3, BackgroundColor=C.bg, BackgroundGradient="off");
    g2 = uigridlayout(p2, [1 1], Padding=[0 0 0 0], BackgroundColor=[0 0 0]);
    ax = uiaxes(g2, Color=[0 0 0], XColor="none", YColor="none");
    disableDefaultInteractivity(ax); ax.Toolbar.Visible = "off";
    legendGrid = uigridlayout(sg, [1 1], Padding=[0 4 0 4], ColumnSpacing=8, BackgroundColor=C.surface);
    sliceRow = uigridlayout(sg, [1 2], ColumnWidth={110, "1x"}, Padding=[0 0 0 0], BackgroundColor=C.surface);
    lblSlice = uilabel(sliceRow, Text="", FontName=font, FontSize=12, FontColor=C.muted);
    sld = uislider(sliceRow, Limits=[1 2], Value=1, MajorTicks=[], MinorTicks=[], ...
        ValueChangingFcn=@(~,e) render2D(round(e.Value)), ValueChangedFcn=@(~,~) render2D());
    sliceRow.Visible = "off";

    % ----- right column -----
    rightG = uigridlayout(body, [4 1], RowHeight={92, 196, 150, "1x"}, Padding=[0 0 0 0], RowSpacing=12, BackgroundColor=C.bg);

    revCard = card(rightG, "REVIEW STATUS");
    rv = uigridlayout(revCard, [2 1], RowHeight={26, 18}, Padding=[0 0 0 0], RowSpacing=2, BackgroundColor=C.surface);
    lblRev = uilabel(rv, Text="—", FontName=font, FontSize=19, FontWeight="bold", FontColor=C.text);
    lblRevSub = uilabel(rv, Text="", FontName=font, FontSize=12, FontColor=C.muted);

    kpiG = uigridlayout(rightG, [2 2], Padding=[0 0 0 0], RowSpacing=12, ColumnSpacing=12, BackgroundColor=C.bg);
    [kDice, kDiceSub] = kpi(kpiG, "DICE");
    [kHd, kHdSub] = kpi(kpiG, "HD95");
    [kVol, kVolSub] = kpi(kpiG, "TUMOR VOLUME");
    [kUns, kUnsSub] = kpi(kpiG, "UNCERTAIN");

    zCard = card(rightG, "TUMOR ZONES  (intensity-based)");
    zg = uigridlayout(zCard, [3 4], ColumnWidth={12, "1x", "fit", 44}, RowHeight={22, 22, 22}, ...
        Padding=[0 2 0 0], RowSpacing=8, ColumnSpacing=8, BackgroundColor=C.surface);
    zNames = ["Enhancing-like", "Core-like", "Swelling-like"];
    zVal = gobjects(1, 3); zPct = gobjects(1, 3);
    for k = 1:3
        uilabel(zg, Text="", BackgroundColor=zoneCols(k, :));
        uilabel(zg, Text=zNames(k), FontName=font, FontSize=13, FontColor=C.text);
        zVal(k) = uilabel(zg, Text="—", FontName=font, FontSize=13, FontWeight="bold", FontColor=C.text, HorizontalAlignment="right");
        zPct(k) = uilabel(zg, Text="", FontName=font, FontSize=12, FontColor=C.muted, HorizontalAlignment="right");
    end

    mCard = card(rightG, "DICE WITH ONE MRI TYPE MISSING");
    mg = uigridlayout(mCard, [1 1], Padding=[0 0 0 0], BackgroundColor=C.surface);
    axBar = uiaxes(mg, Color=C.surface, XColor=C.muted, YColor=C.muted, FontName=font, FontSize=11);
    disableDefaultInteractivity(axBar); axBar.Toolbar.Visible = "off";

    % ---------------- footer ----------------
    uilabel(root, Text="Research prototype for an academic project. Not a medical device. Not for diagnosis.   " + ...
        "Model: MathWorks pretrained 3D U-Net (not trained by us)  ·  Test set: 5 BraTS scans  ·  n = 5", ...
        FontName=font, FontSize=11, FontColor=C.muted);

    styleSegmented();
    styleOverlayButtons();
    loadScan();

    % =================== helpers: building blocks ===================
    function caption(parent, txt)
        uilabel(parent, Text=txt, FontName=font, FontSize=11, FontWeight="bold", FontColor=C.muted);
    end
    function gap(parent)
        uilabel(parent, Text="");
    end
    function inner = card(parent, title)
        p = uipanel(parent, BackgroundColor=C.surface, BorderType="none");
        pg = uigridlayout(p, [2 1], RowHeight={16, "1x"}, Padding=[16 12 16 12], RowSpacing=8, BackgroundColor=C.surface);
        caption(pg, title);
        inner = uipanel(pg, BackgroundColor=C.surface, BorderType="none");
    end
    function [val, sub] = kpi(parent, title)
        p = uipanel(parent, BackgroundColor=C.surface, BorderType="none");
        pg = uigridlayout(p, [3 1], RowHeight={16, 36, 18}, Padding=[16 12 16 10], RowSpacing=2, BackgroundColor=C.surface);
        caption(pg, title);
        val = uilabel(pg, Text="—", FontName=font, FontSize=28, FontWeight="bold", FontColor=C.text);
        sub = uilabel(pg, Text="", FontName=font, FontSize=11, FontColor=C.muted);
    end
    function styleSegmented()
        for b = [btn3D btn2D]
            b.FontName = font; b.FontSize = 13; b.FontWeight = "bold";
            b.BackgroundColor = C.raised; b.FontColor = C.muted;
        end
        if mode == "3D", on = btn3D; else, on = btn2D; end
        on.BackgroundColor = C.accent; on.FontColor = [1 1 1];
    end
    function styleOverlayButtons()
        for k = 1:4
            b = ovBtns(k);
            b.FontName = font; b.FontSize = 13;
            if ovNames(k) == overlay
                b.BackgroundColor = [0.16 0.24 0.40]; b.FontColor = [1 1 1]; b.FontWeight = "bold";
            else
                b.BackgroundColor = C.raised; b.FontColor = C.text; b.FontWeight = "normal";
            end
        end
    end
    function setLegend(items, cols)
        delete(legendGrid.Children);
        n = numel(items);
        w = repmat({12, "fit"}, 1, n);
        legendGrid.ColumnWidth = [w, {"1x"}];
        legendGrid.RowHeight = {22};
        for k = 1:n
            uilabel(legendGrid, Text="", BackgroundColor=cols(k, :));
            uilabel(legendGrid, Text=items(k) + "    ", FontName=font, FontSize=12, FontColor=C.text);
        end
        uilabel(legendGrid, Text="");
    end

    % =================== state changes ===================
    function loadScan()
        dlg = uiprogressdlg(fig, Title="Loading", Message="Loading " + ddScan.Value + " ...", Indeterminate="on");
        R = loadScanResults(cfg, ddScan.Value);
        D = size(R.vol, 3);
        sld.Limits = [1 D]; sld.Value = R.bestSlice;
        updatePanels();
        build3D();
        try, viewer.CameraZoom = 1.6; catch, end   % fill the stage
        render2D();
        close(dlg);
    end

    function setMode(m)
        mode = m;
        styleSegmented();
        is3 = mode == "3D";
        p3.Visible = is3; p2.Visible = ~is3;
        sliceRow.Visible = ~is3;
        cbBrain.Enable = is3; cbSpin.Enable = is3;
        if ~is3 && cbSpin.Value, cbSpin.Value = false; toggleSpin(); end
        refresh();
    end

    function setOverlay(name)
        overlay = name;
        styleOverlayButtons();
        refresh();
    end

    function refresh()
        if mode == "3D", build3D(); else, render2D(); end
    end

    % =================== overlays ===================
    function [L, cmap, items, icols] = overlayLabels()
        L = zeros(size(R.P), "uint8");
        switch overlay
            case "AI vs expert"
                L(R.P & R.G) = 1; L(R.P & ~R.G) = 2; L(~R.P & R.G) = 3;
                cmap = [0 0 0; ov.agree; ov.extra; ov.missed];
                items = ["Agree", "AI extra", "AI missed"]; icols = cmap(2:4, :);
            case "Confidence"
                cmap = [0 0 0; C.ok; C.warn; C.magenta];
                if isempty(R.votes)
                    L(R.P) = 1; items = "Confidence not computed (run m2_confidence)"; icols = C.muted;
                else
                    V = R.votes;
                    L(V == 4) = 1; L(V == 1 | V == 3) = 2; L(V == 2) = 3;
                    items = ["Confident (4 of 4)", "Slightly unsure (3 of 4)", "Very unsure (2-2)"]; icols = cmap(2:4, :);
                end
            case "Tumor zones"
                cmap = [0 0 0; zoneCols];
                if isempty(R.zoneMap)
                    L(R.P) = 1; items = "Zones not computed (run m4_zones)"; icols = C.muted;
                else
                    L = R.zoneMap;
                    items = ["Enhancing-like", "Core-like", "Swelling-like"]; icols = zoneCols;
                end
            otherwise
                cmap = zeros(4, 3);
                items = "MRI only"; icols = C.muted;
        end
    end

    % =================== 3D ===================
    function build3D()
        if isempty(R) || mode ~= "3D", return, end
        [L, cmap, items, icols] = overlayLabels();
        setLegend(items, icols);
        ch = find(["FLAIR", "T1", "T1c", "T2"] == ddCh.Value);
        if overlay == "MRI only"
            am = [zeros(1, 30) linspace(0, 0.08, 226)]';
        elseif cbBrain.Value
            am = [zeros(1, 30) linspace(0, 0.012, 226)]';
        else
            am = zeros(256, 1);
        end
        % per-label opacity: the bulk of the tumor see-through, the part
        % that matters solid (errors, uncertain voxels, enhancing core)
        switch overlay
            case "AI vs expert", oam = [0 0.08 1 1];
            case "Confidence",   oam = [0 0.06 1 1];
            case "Tumor zones",  oam = [0 1 0.10 0.06];
            otherwise,           oam = [0 0 0 0];
        end
        if ~isempty(vol3) && isvalid(vol3), delete(vol3); end
        vol3 = volshow(R.vol(:,:,:,ch), Parent=viewer, Alphamap=am, ...
            OverlayData=L, OverlayColormap=cmap);
        try, vol3.OverlayAlphamap = oam; catch, vol3.OverlayAlpha = 0.6; end
        stageTitle.Text = sprintf("%s   ·   3D   ·   %s   ·   %s channel", R.scan, overlay, ddCh.Value);
    end

    function toggleSpin()
        if cbSpin.Value
            stopSpin();
            spin = timer(ExecutionMode="fixedSpacing", Period=0.05, TimerFcn=@(~,~) spinStep());
            start(spin);
        else
            stopSpin();
        end
    end
    function spinStep()
        try
            t = viewer.CameraTarget; p = viewer.CameraPosition - t;
            a = deg2rad(1.2);
            Rz = [cos(a) -sin(a) 0; sin(a) cos(a) 0; 0 0 1];
            viewer.CameraPosition = t + (Rz * p(:))';
        catch
            stopSpin();
        end
    end
    function stopSpin()
        if ~isempty(spin) && isvalid(spin), stop(spin); delete(spin); end
        spin = [];
    end

    % =================== 2D ===================
    function render2D(z)
        if isempty(R) || mode ~= "Slices", return, end
        if nargin < 1, z = round(sld.Value); end
        D = size(R.vol, 3); z = min(max(z, 1), D);
        lblSlice.Text = sprintf("Slice %d / %d", z, D);
        ch = find(["FLAIR", "T1", "T1c", "T2"] == ddCh.Value);
        rgb = repmat(mat2gray(rot90(R.vol(:,:,z,ch))), 1, 1, 3);
        [L, cmap, items, icols] = overlayLabels();
        setLegend(items, icols);
        Lz = rot90(L(:,:,z));
        switch overlay
            case "Confidence", rgb = 0.6 * rgb; alphas = [0.35 1 1];
            case "Tumor zones", alphas = [0.55 0.55 0.55];
            otherwise, alphas = [0.5 0.85 0.85];
        end
        if overlay ~= "MRI only"
            for k = 1:3, rgb = blend(rgb, Lz == k, cmap(k + 1, :), alphas(k)); end
        end
        imshow(rgb, Parent=ax);
        stageTitle.Text = sprintf("%s   ·   Slices   ·   %s   ·   %s channel", R.scan, overlay, ddCh.Value);
    end
    function out = blend(rgb, mask, col, alpha)
        out = rgb;
        for c = 1:3
            layer = out(:,:,c);
            layer(mask) = (1 - alpha) * layer(mask) + alpha * col(c);
            out(:,:,c) = layer;
        end
    end

    % =================== right column ===================
    function updatePanels()
        switch R.flag
            case "NEEDS EXPERT REVIEW"
                pill.Text = "  ●  Needs expert review  "; pill.FontColor = C.bad;
                lblRev.Text = "Needs expert review"; lblRev.FontColor = C.bad;
            case "Confident"
                pill.Text = "  ●  Confident  "; pill.FontColor = C.ok;
                lblRev.Text = "Confident"; lblRev.FontColor = C.ok;
            otherwise
                pill.Text = "  ●  Not computed  "; pill.FontColor = C.muted;
                lblRev.Text = "Not computed"; lblRev.FontColor = C.muted;
        end
        if isnan(R.threshold)
            lblRevSub.Text = "Run m2_confidence and e5_review_flag";
        else
            lblRevSub.Text = sprintf("%.1f%% of tumor uncertain · flag above %.1f%%", R.unsurePct, R.threshold);
        end

        if isempty(R.metrics)
            kDice.Text = "—"; kHd.Text = "—"; kDiceSub.Text = ""; kHdSub.Text = "";
        else
            m = R.metrics;
            kDice.Text = sprintf("%.3f", m.Dice);
            kDiceSub.Text = sprintf("IoU %.3f", m.IoU);
            kHd.Text = sprintf("%.1f mm", m.HD95_mm);
            kHdSub.Text = "boundary error";
        end
        kVol.Text = sprintf("%.0f cm³", R.predCm3);
        kVolSub.Text = sprintf("expert %.0f cm³ (%+.1f%%)", R.gtCm3, 100 * (R.predCm3 - R.gtCm3) / R.gtCm3);
        if isnan(R.unsurePct)
            kUns.Text = "—"; kUnsSub.Text = "";
        else
            kUns.Text = sprintf("%.1f%%", R.unsurePct);
            kUnsSub.Text = sprintf("AUROC %.2f", R.auroc);
        end

        tot = sum(R.zoneCm3);
        for k = 1:3
            if isnan(R.zoneCm3(k))
                zVal(k).Text = "—"; zPct(k).Text = "";
            else
                zVal(k).Text = sprintf("%.1f cm³", R.zoneCm3(k));
                zPct(k).Text = sprintf("%.0f%%", 100 * R.zoneCm3(k) / tot);
            end
        end

        cla(axBar);
        if isempty(R.diceMissing) || all(isnan(R.diceMissing))
            title(axBar, "Run m3_missing_scan", Color=C.muted, FontWeight="normal");
        else
            names = ["All", "−FLAIR", "−T1", "−T1c", "−T2"];
            x = reordercats(categorical(names), names);
            vals = [R.diceFull R.diceMissing];
            b = bar(axBar, x, vals, 0.6, FaceColor="flat", EdgeColor="none");
            cd = repmat(C.accent, 5, 1); cd(1, :) = C.ok;
            low = vals(:) < 0.8; cd(low, :) = repmat(C.bad, nnz(low), 1);
            b.CData = cd;
            text(axBar, x, vals + 0.07, compose("%.2f", vals), HorizontalAlignment="center", ...
                Color=C.text, FontName=font, FontSize=11, FontWeight="bold");
            ylim(axBar, [0 1.15]); axBar.YTick = 0:0.5:1;
            axBar.YGrid = "on"; axBar.GridColor = C.line; axBar.GridAlpha = 1;
            axBar.Box = "off"; title(axBar, "");
        end
    end

    % =================== actions ===================
    function exportPdf()
        dlg = uiprogressdlg(fig, Title="PDF report", Message="Building report ...", Indeterminate="on");
        try
            f = m6_report(R.scan, cfg);
            close(dlg);
            if ismac, system("open """ + f + """");
            elseif ispc, winopen(f);
            else, uialert(fig, "Saved: " + f, "PDF report", Icon="success"); end
        catch ME
            close(dlg); uialert(fig, ME.message, "Report failed");
        end
    end

    function runLive()
        sel = uiconfirm(fig, "Run the 3D U-Net on " + R.scan + " now? About 2 minutes. " + ...
            "Saved results are not changed.", "Run AI live", Options=["Run", "Cancel"], DefaultOption=1);
        if sel ~= "Run", return, end
        dlg = uiprogressdlg(fig, Title="Running 3D U-Net", Message="Segmenting " + R.scan + ...
            " block by block ...", Indeterminate="on");
        try
            t = tic; P = segmentScan(R.vol, cfg.net) == "tumor"; s = toc(t);
            close(dlg);
            d = 2 * nnz(P & R.G) / (nnz(P) + nnz(R.G));
            uialert(fig, sprintf("Done in %.0f s.\nDice vs expert: %.3f\nIdentical to saved result: %s", ...
                s, d, string(isequal(P, R.P))), "Live run finished", Icon="success");
        catch ME
            close(dlg); uialert(fig, ME.message, "Live run failed");
        end
    end

    function onClose()
        stopSpin();
        delete(fig);
    end
end
