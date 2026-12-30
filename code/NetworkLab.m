function NetworkLab(scan)
%NETWORKLAB  Live look inside the 3D U-Net. Type NetworkLab or press
%   "Inside the model" in TumorAssistant.
%   - Switch MRI channels off and re-run the model on the tumor region
%     (4 blocks, a few seconds): watch the tumor outline and Dice change.
%   - Pick any hidden layer: see its size, how many values are zero and
%     what its channels "see".
%   - Move the threshold: the tumor grows / shrinks live.
%   Works on a 88 x 88 x 44 region around the tumor (2 x 2 output blocks),
%   not the whole scan, so that it is fast enough to use in front of people.

    cfg = setup_paths(); net = cfg.net;
    if nargin < 1 || isempty(scan), scan = cfg.scanNames(1); end
    scan = string(scan);
    chNames = ["FLAIR", "T1", "T1c", "T2"];

    % ---------- design tokens (same as TumorAssistant) ----------
    C.bg = [0.059 0.067 0.082]; C.surface = [0.090 0.102 0.129]; C.raised = [0.125 0.137 0.169];
    C.line = [0.180 0.196 0.235]; C.text = [0.902 0.910 0.925]; C.muted = [0.545 0.576 0.631];
    C.accent = [0.310 0.549 1.000]; C.ok = [0.133 0.773 0.369]; C.warn = [0.961 0.620 0.043];
    C.bad = [0.937 0.267 0.267]; C.magenta = [0.925 0.282 0.600];
    ovAgree = [0.98 0.80 0.08]; ovExtra = C.bad; ovMissed = [0.23 0.51 0.96];
    if ismac, font = "Helvetica Neue"; elseif ispc, font = "Segoe UI"; else, font = "Arial"; end

    % ---------- layers we can look at ----------
    Ls = net.Layers; lnames = string({Ls.Name});
    ltypes = string(arrayfun(@class, Ls, UniformOutput=false));
    reluNames = lnames(endsWith(ltypes, "ReLULayer"));
    outName = lnames(end);
    probeNames = [reluNames, outName];
    items = ["Input  (4 MRI channels)", arrayfun(@pretty, reluNames), "Output  (softmax: background / tumor)"];
    short = ["In", arrayfun(@abbrev, reluNames), "Out"];

    % ---------- state ----------
    S = []; Pr = []; Gr = []; Fr = []; layers = []; chOn = true(1, 4); lastSecs = NaN;
    hist = table('Size', [0 4], 'VariableTypes', ["string", "string", "string", "string"], ...
        'VariableNames', ["MRI given", "Dice", "Tumor voxels", "Unsure"]);

    % ---------- window ----------
    fig = uifigure(Name="Inside the Model — live lab", Position=[60 40 1480 880], Color=C.bg);
    root = uigridlayout(fig, [3 1], RowHeight={58, "1x", 22}, Padding=[18 10 18 8], RowSpacing=10, BackgroundColor=C.bg);
    hdr = uigridlayout(root, [1 4], ColumnWidth={"1x", 70, 180, 300}, Padding=[0 6 0 6], ColumnSpacing=10, BackgroundColor=C.bg);
    tg = uigridlayout(hdr, [2 1], RowHeight={28, 18}, Padding=[0 0 0 0], RowSpacing=2, BackgroundColor=C.bg);
    uilabel(tg, Text="Inside the Model  ·  live lab", FontName=font, FontSize=21, FontWeight="bold", FontColor=C.text);
    uilabel(tg, Text="Pretrained 3D U-Net running live on the tumor region (2 × 2 blocks of 44³ voxels)", ...
        FontName=font, FontSize=12, FontColor=C.muted);
    uilabel(hdr, Text="PATIENT", FontName=font, FontSize=11, FontWeight="bold", FontColor=C.muted, HorizontalAlignment="right");
    ddScan = uidropdown(hdr, Items=cfg.scanNames, Value=scan, FontName=font, FontSize=14, ...
        BackgroundColor=C.raised, FontColor=C.text, ValueChangedFcn=@(~,~) loadPatient());
    lblStatus = uilabel(hdr, Text="", FontName=font, FontSize=13, FontWeight="bold", FontColor=C.muted, HorizontalAlignment="right");

    body = uigridlayout(root, [1 3], ColumnWidth={250, "1x", 430}, Padding=[0 0 0 0], ColumnSpacing=14, BackgroundColor=C.bg);

    % ----- left: controls -----
    lp = uipanel(body, BackgroundColor=C.surface, BorderType="none");
    lg = uigridlayout(lp, [20 1], RowHeight={16, 26, 26, 26, 26, 12, 16, 32, 32, 32, 32, 12, 46, 14, 16, 30, 18, 16, 30, "1x"}, ...
        Padding=[16 16 16 16], RowSpacing=6, BackgroundColor=C.surface);
    cap(lg, "MRI CHANNELS GIVEN TO THE MODEL");
    cb = gobjects(1, 4);
    for k = 1:4
        cb(k) = uicheckbox(lg, Text=chNames(k), Value=true, FontName=font, FontSize=14, FontColor=C.text, ...
            ValueChangedFcn=@(~,~) channelsChanged());
    end
    uilabel(lg, Text="");
    cap(lg, "QUICK TESTS (run immediately)");
    presetBtn(lg, "All four channels", [1 1 1 1]);
    presetBtn(lg, "Remove FLAIR", [0 1 1 1]);
    presetBtn(lg, "Remove T1c", [1 1 0 1]);
    presetBtn(lg, "Only FLAIR", [1 0 0 0]);
    uilabel(lg, Text="");
    btnRun = uibutton(lg, Text="Run the model  ▶", FontName=font, FontSize=15, FontWeight="bold", ...
        BackgroundColor=C.accent, FontColor=[1 1 1], ButtonPushedFcn=@(~,~) runModel());
    uilabel(lg, Text="");
    cap(lg, "TUMOR THRESHOLD");
    sldThr = uislider(lg, Limits=[0.05 0.95], Value=0.5, MajorTicks=[0.05 0.5 0.95], MinorTicks=[], ...
        FontColor=C.muted, ValueChangingFcn=@(~,e) refreshResult(e.Value, []), ValueChangedFcn=@(~,~) refreshResult());
    lblThr = uilabel(lg, Text="threshold 0.50", FontName=font, FontSize=11, FontColor=C.muted);
    cap(lg, "SLICE");
    sldZ = uislider(lg, Limits=[1 44], Value=22, MajorTicks=[], MinorTicks=[], ...
        ValueChangingFcn=@(~,e) refreshResult([], round(e.Value)), ValueChangedFcn=@(~,~) refreshResult());
    uilabel(lg, Text="Switch a channel off: it is replaced by its average brain value, so the model " + ...
        "can no longer see it. Then press Run.", FontName=font, FontSize=11, FontColor=C.muted, WordWrap="on", VerticalAlignment="top");

    % ----- centre: input, result, numbers, history -----
    cp = uipanel(body, BackgroundColor=C.surface, BorderType="none");
    cg = uigridlayout(cp, [5 1], RowHeight={16, 118, "1x", 64, 128}, Padding=[16 12 16 12], RowSpacing=8, BackgroundColor=C.surface);
    cap(cg, "WHAT THE MODEL RECEIVES  (centre slice of the 132³ input block)");
    ig = uigridlayout(cg, [1 4], Padding=[0 0 0 0], ColumnSpacing=10, BackgroundColor=C.surface);
    axIn = gobjects(1, 4);
    for k = 1:4, axIn(k) = mkAx(ig); end
    rg = uigridlayout(cg, [1 2], Padding=[0 0 0 0], ColumnSpacing=12, BackgroundColor=C.surface);
    axRes = mkAx(rg); axProb = mkAx(rg);
    kg = uigridlayout(cg, [1 4], Padding=[0 0 0 0], ColumnSpacing=10, BackgroundColor=C.surface);
    [kDice, kDiceS] = tile(kg, "DICE (THIS REGION)");
    [kVox, kVoxS] = tile(kg, "TUMOR VOXELS");
    [kUns, kUnsS] = tile(kg, "UNSURE VOXELS");
    [kTime, kTimeS] = tile(kg, "MODEL RUN TIME");
    tbl = uitable(cg, Data=hist, FontName=font, FontSize=12, BackgroundColor=[C.raised; C.surface], ...
        ForegroundColor=C.text, RowName={}, ColumnWidth={260, "auto", "auto", "auto"});

    % ----- right: hidden layers -----
    rp = uipanel(body, BackgroundColor=C.surface, BorderType="none");
    rgl = uigridlayout(rp, [5 1], RowHeight={16, 30, 44, "1x", 170}, Padding=[16 12 16 12], RowSpacing=8, BackgroundColor=C.surface);
    cap(rgl, "HIDDEN LAYER  (what the network computes inside)");
    ddLayer = uidropdown(rgl, Items=items, Value=items(3), FontName=font, FontSize=13, BackgroundColor=C.raised, ...
        FontColor=C.text, ValueChangedFcn=@(~,~) showLayer());
    lblLayer = uilabel(rgl, Text="", FontName=font, FontSize=12, FontColor=C.text, WordWrap="on");
    fg = uigridlayout(rgl, [3 3], Padding=[0 0 0 0], RowSpacing=6, ColumnSpacing=6, BackgroundColor=C.surface);
    axF = gobjects(1, 9);
    for k = 1:9, axF(k) = mkAx(fg); end
    axSz = uiaxes(rgl, Color=C.surface, XColor=C.muted, YColor=C.muted, FontName=font, FontSize=10);
    disableDefaultInteractivity(axSz); axSz.Toolbar.Visible = "off";

    uilabel(root, Text="Research prototype · pretrained MathWorks 3D U-Net (not trained by us) · numbers here are for the " + ...
        "88 × 88 × 44 region around the tumor, not the whole scan.", FontName=font, FontSize=11, FontColor=C.muted);

    loadPatient();

    % ======================= data =======================
    function loadPatient()
        dlg = uiprogressdlg(fig, Title="Loading", Message="Loading " + ddScan.Value + " ...", Indeterminate="on");
        d = load(fullfile(cfg.imageDir, ddScan.Value + ".mat")); l = load(fullfile(cfg.labelDir, ddScan.Value + ".mat"));
        S.vol = d.cropVol; S.G = l.cropLabel == 1;
        S.brain = any(S.vol ~= S.vol(1,1,1,:), 4);
        for k2 = 1:4, ch = S.vol(:,:,:,k2); S.mean(k2) = mean(ch(S.brain)); end
        sz = size(S.G);
        [r, c, s] = ind2sub(sz, find(S.G));
        ctr = round([mean(r) mean(c) mean(s)]);
        % output region 88 x 88 x 44 around the tumor centre; its input
        % blocks (44 voxels of context on each side) must stay inside the scan
        S.oLo = min(max(ctr - [44 44 22], 45), sz - [88 88 44] - 44 + 1);
        S.ox = S.oLo(1):S.oLo(1)+87; S.oy = S.oLo(2):S.oLo(2)+87; S.oz = S.oLo(3):S.oLo(3)+43;
        Gr = S.G(S.ox, S.oy, S.oz);
        Fr = S.vol(S.ox, S.oy, S.oz, 1);
        % centred 132^3 cube for the hidden-layer view
        S.cLo = min(max(ctr - 66, 1), sz - 131);
        [~, zBest] = max(squeeze(sum(sum(Gr, 1), 2))); sldZ.Value = zBest;
        hist = hist([], :); tbl.Data = hist;
        close(dlg);
        setChannels([1 1 1 1]); runModel();
    end

    function V = modifiedVolume()
        V = S.vol;
        for k2 = find(~chOn)
            ch = V(:,:,:,k2); ch(S.brain) = S.mean(k2); V(:,:,:,k2) = ch;
        end
    end

    function runModel()
        if ~any(chOn)
            uialert(fig, "Give the model at least one MRI channel.", "No input"); return
        end
        dlg = uiprogressdlg(fig, Title="Running the 3D U-Net", Message="Preparing input ...", Value=0);
        V = modifiedVolume();
        t = tic;
        Pr = zeros(88, 88, 44, "single");
        b = 0;
        for bx = 0:1
            for by = 0:1
                b = b + 1; dlg.Value = 0.18 * b; dlg.Message = sprintf("Block %d of 4  (132³ voxels in → 44³ out) ...", b);
                ib = S.oLo + [bx*44 by*44 0] - 44;
                X = V(ib(1):ib(1)+131, ib(2):ib(2)+131, ib(3):ib(3)+131, :);
                Y = extractdata(predict(net, dlarray(X, "SSSCB")));
                Pr(bx*44+(1:44), by*44+(1:44), :) = Y(:,:,:,2);
            end
        end
        dlg.Value = 0.8; dlg.Message = "Recording every hidden layer ...";
        Xc = V(S.cLo(1):S.cLo(1)+131, S.cLo(2):S.cLo(2)+131, S.cLo(3):S.cLo(3)+131, :);
        outs = cell(1, numel(probeNames));
        [outs{:}] = predict(net, dlarray(Xc, "SSSCB"), Outputs=probeNames);
        layers = struct("sz", {}, "mid", {}, "zero", {});
        layers(1).sz = size(Xc); layers(1).mid = squeeze(Xc(:,:,66,:)); layers(1).zero = 100 * mean(Xc(:) == 0);
        for k2 = 1:numel(outs)
            A = extractdata(outs{k2}); sz = size(A, 1:4);
            layers(k2+1).sz = sz;
            layers(k2+1).mid = reshape(A(:,:,round(sz(3)/2),:), sz(1), sz(2), sz(4));
            layers(k2+1).zero = 100 * mean(A(:) == 0);
        end
        outs = []; %#ok<NASGU>
        lastSecs = toc(t);
        close(dlg);
        % log the run
        M = Pr > sldThr.Value;
        dc = 2*nnz(M & Gr) / max(nnz(M) + nnz(Gr), 1);
        uns = 100 * mean(Pr(:) > 0.110028 & Pr(:) < 0.889972);
        row = table(strjoin(chNames(chOn), " + "), string(sprintf("%.3f", dc)), commas(nnz(M)), ...
            string(sprintf("%.2f%%", uns)), VariableNames=hist.Properties.VariableNames);
        hist = [hist; row];
        tbl.Data = hist(end:-1:1, :);
        showInputs(V); refreshResult(); showLayer();
        if dc < 0.5
            lblStatus.Text = "●  Model fails without this input"; lblStatus.FontColor = C.bad;
        else
            lblStatus.Text = sprintf("●  Model run in %.1f s", lastSecs); lblStatus.FontColor = C.ok;
        end
        btnRun.BackgroundColor = C.accent; btnRun.Text = "Run the model  ▶";
    end

    % ======================= views =======================
    function showInputs(V)
        z = S.cLo(3) + 65;
        for k2 = 1:4
            im = rot90(V(S.cLo(1):S.cLo(1)+131, S.cLo(2):S.cLo(2)+131, z, k2));
            imshow(im, [0 1], Parent=axIn(k2));
            if chOn(k2)
                title(axIn(k2), chNames(k2), Color=C.text, FontName=font, FontSize=12);
            else
                title(axIn(k2), chNames(k2) + "  — OFF", Color=C.bad, FontName=font, FontSize=12);
            end
        end
    end

    function refreshResult(thr, z)
        if isempty(Pr), return, end
        if nargin < 1 || isempty(thr), thr = sldThr.Value; end
        if nargin < 2 || isempty(z), z = round(sldZ.Value); end
        lblThr.Text = sprintf("threshold %.2f", thr);
        M = Pr > thr;
        % slice view: FLAIR with model vs expert
        base = mat2gray(rot90(Fr(:,:,z)), [0 1]);
        rgb = repmat(base, 1, 1, 3);
        Mz = rot90(M(:,:,z)); Gz = rot90(Gr(:,:,z));
        rgb = blend(rgb, Mz & Gz, ovAgree, 0.55);
        rgb = blend(rgb, Mz & ~Gz, ovExtra, 0.8);
        rgb = blend(rgb, ~Mz & Gz, ovMissed, 0.8);
        imshow(imresize(rgb, 4, "nearest"), Parent=axRes);
        title(axRes, "Model vs expert:  yellow agree · red extra · blue missed", Color=C.text, FontName=font, FontSize=12);
        % probability map
        imshow(imresize(rot90(Pr(:,:,z)), 4, "nearest"), [0 1], Parent=axProb);
        colormap(axProb, hot(256));
        title(axProb, "Tumor probability p  (black 0  →  white 1)", Color=C.text, FontName=font, FontSize=12);
        % numbers
        dc = 2*nnz(M & Gr) / max(nnz(M) + nnz(Gr), 1);
        kDice.Text = sprintf("%.3f", dc); kDice.FontColor = ternary(dc < 0.5, C.bad, C.text);
        kDiceS.Text = "overlap with the expert";
        kVox.Text = sprintf("%s", commas(nnz(M))); kVoxS.Text = "expert: " + commas(nnz(Gr));
        uns = 100 * mean(Pr(:) > 0.110028 & Pr(:) < 0.889972);
        kUns.Text = sprintf("%.2f%%", uns); kUnsS.Text = "0.11 < p < 0.89";
        kTime.Text = sprintf("%.1f s", lastSecs); kTimeS.Text = "4 blocks + all layers";
    end

    function showLayer()
        if isempty(layers), return, end
        k = find(items == ddLayer.Value);
        Lr = layers(k); sz = Lr.sz;
        if numel(sz) < 4, sz(4) = 1; end
        nNum = prod(sz);
        lblLayer.Text = sprintf("Size  %d × %d × %d × %d channels   ·   %s numbers   ·   %.0f%% of them are exactly 0", ...
            sz(1), sz(2), sz(3), sz(4), bigNum(nNum), Lr.zero);
        Mid = Lr.mid; nC = size(Mid, 3);
        if k == 1
            show = 1:4; ttl = chNames;
        elseif k == numel(items)
            show = 1:2; ttl = ["background p", "tumor p"];
        else
            sd = squeeze(std(reshape(Mid, [], nC), 0, 1));
            [~, ord] = sort(sd, "descend"); show = ord(1:min(9, nC)); ttl = "channel " + string(show);
        end
        for j = 1:9
            cla(axF(j)); axF(j).Title.String = "";
            if j <= numel(show)
                im = rot90(Mid(:,:,show(j)));
                if max(im(:)) == min(im(:))
                    imshow(zeros(size(im)), [0 1], Parent=axF(j));
                    title(axF(j), ttl(j) + "  (all " + sprintf("%g", im(1)) + ")", Color=C.bad, FontName=font, FontSize=10);
                else
                    imshow(im, [], Parent=axF(j)); colormap(axF(j), turbo(256));
                    title(axF(j), ttl(j), Color=C.muted, FontName=font, FontSize=10);
                end
            else
                axis(axF(j), "off");
            end
        end
        % size journey
        cla(axSz);
        side = arrayfun(@(q) q.sz(1), layers);
        b = bar(axSz, side, 0.7, FaceColor="flat", EdgeColor="none");
        cd = repmat([0.30 0.36 0.46], numel(side), 1); cd(k, :) = C.magenta; b.CData = cd;
        axSz.XTick = 1:numel(side); axSz.XTickLabel = short; axSz.XTickLabelRotation = 90;
        axSz.YTick = [0 44 88 132]; ylim(axSz, [0 150]); axSz.Box = "off";
        axSz.YGrid = "on"; axSz.GridColor = C.line; axSz.GridAlpha = 1;
        text(axSz, k, side(k) + 10, string(side(k)), HorizontalAlignment="center", Color=C.text, FontName=font, FontWeight="bold");
        title(axSz, "Side length of the data at each layer (voxels)", Color=C.muted, FontName=font, FontSize=10, FontWeight="normal");
        axSz.Color = C.surface; axSz.XColor = C.muted; axSz.YColor = C.muted;
    end

    % ======================= controls =======================
    function channelsChanged()
        chOn = arrayfun(@(h) h.Value, cb);
        btnRun.BackgroundColor = C.warn; btnRun.Text = "Input changed — Run  ▶";
    end
    function setChannels(v)
        for k2 = 1:4, cb(k2).Value = logical(v(k2)); end
        chOn = logical(v);
    end
    function presetBtn(parent, txt, v)
        uibutton(parent, Text=txt, FontName=font, FontSize=13, BackgroundColor=C.raised, FontColor=C.text, ...
            HorizontalAlignment="left", ButtonPushedFcn=@(~,~) preset(v));
    end
    function preset(v)
        setChannels(v); runModel();
    end

    % ======================= small helpers =======================
    function cap(parent, txt)
        uilabel(parent, Text=txt, FontName=font, FontSize=11, FontWeight="bold", FontColor=C.muted);
    end
    function ax = mkAx(parent)
        ax = uiaxes(parent, Color=C.bg, XColor="none", YColor="none");
        disableDefaultInteractivity(ax); ax.Toolbar.Visible = "off";
        ax.XTick = []; ax.YTick = [];
    end
    function [v, s] = tile(parent, ttl)
        p = uipanel(parent, BackgroundColor=C.raised, BorderType="none");
        g = uigridlayout(p, [3 1], RowHeight={14, 26, 14}, Padding=[10 4 10 4], RowSpacing=1, BackgroundColor=C.raised);
        uilabel(g, Text=ttl, FontName=font, FontSize=10, FontWeight="bold", FontColor=C.muted);
        v = uilabel(g, Text="—", FontName=font, FontSize=22, FontWeight="bold", FontColor=C.text);
        s = uilabel(g, Text="", FontName=font, FontSize=10, FontColor=C.muted);
    end
end

function out = blend(rgb, mask, col, alpha)
    out = rgb;
    for c = 1:3
        layer = out(:,:,c); layer(mask) = (1 - alpha) * layer(mask) + alpha * col(c); out(:,:,c) = layer;
    end
end
function s = pretty(nm)
    s = replace(nm, ["Encoder-Stage-", "Decoder-Stage-", "LatentNetwork-Bridge"], ["Encoder ", "Decoder ", "Bottleneck"]);
    s = replace(s, ["-UpReLU", "-ReLU-"], [" · up-ReLU", " · ReLU "]);
    s = replace(s, "-", " ");
end
function s = abbrev(nm)
    s = pretty(nm);
    s = replace(s, ["Encoder ", "Decoder ", "Bottleneck", " · ReLU "], ["E", "D", "B", "."]);
    s = regexprep(s, '\s*·\s*up[- ]?ReLU', '.up');
end
function s = commas(n)
    s = string(regexprep(sprintf("%d", round(n)), "(\d)(?=(\d{3})+$)", "$1,"));
end
function s = bigNum(n)
    if n >= 1e6, s = sprintf("%.1f million", n / 1e6); else, s = commas(n); end
end
function v = ternary(c, a, b)
    if c, v = a; else, v = b; end
end
