%% M7_INSIDE_NETWORK  What actually happens inside the 3D U-Net?
% Feeds ONE 132x132x132x4 cube (centred on the tumor of BraTS446) through
% the network and records the output of every ReLU / BatchNorm layer:
%   - size and number of channels (feature maps)
%   - % of values that are exactly 0 (why variables look "full of zeros")
%   - which channels fire on tumor vs healthy tissue (selectivity)
% Plus: first-layer weights per MRI type, softmax confidence, parameter
% counts and receptive field. Minor project probed a corner cube with no
% tumor; this one is centred on the tumor.
% Output: results/inside_network.mat / .csv, figures/fig5a..fig5f
% Runtime: about 1 minute (one forward pass per probed layer).

cfg = setup_paths(); net = cfg.net; L = net.Layers;
scan = "BraTS446";
d = load(fullfile(cfg.imageDir, scan + ".mat")); l = load(fullfile(cfg.labelDir, scan + ".mat"));
vol = d.cropVol; G = l.cropLabel == 1;
chNames = ["FLAIR", "T1", "T1c", "T2"];

% ---- tumor-centred input cube ----
inSz = L(1).InputSize(1:3);                         % 132 132 132
[r, c, s] = ind2sub(size(G), find(G));
ctr = round([mean(r) mean(c) mean(s)]);
lo = min(max(ctr - inSz/2, 1), size(G) - inSz + 1);
idx = arrayfun(@(k) lo(k):lo(k)+inSz(k)-1, 1:3, UniformOutput=false);
X = vol(idx{1}, idx{2}, idx{3}, :);
Gx = G(idx{1}, idx{2}, idx{3});
fprintf("Input cube: %s from %s, start %s, tumor = %.1f%% of cube\n", mat2str(size(X)), scan, ...
    mat2str(lo), 100*mean(Gx(:)));

% ---- layers to probe (spatial scale relative to input) ----
names = string({L.Name}); types = string(arrayfun(@class, L, UniformOutput=false));
isReLU = endsWith(types, "ReLULayer"); isBN = endsWith(types, "BatchNormalizationLayer");
probe = find(isReLU | isBN);
scaleOf = @(nm) scaleForName(nm);

rows = [];
fmaps = struct();                                   % feature maps saved for figures
showLayers = ["Encoder-Stage-1-ReLU-2", "Encoder-Stage-3-ReLU-2", "LatentNetwork-Bridge-ReLU-2", "Decoder-Stage-3-ReLU-2"];
for k = probe(:)'
    nm = names(k);
    A = predict(net, X, Outputs=nm);                % H x W x D x C
    A = gather(extractdata_safe(A));
    sz = size(A); C = sz(4);
    f = scaleOf(nm);
    % tumor mask at this layer's resolution and coverage (valid convolutions
    % shrink the map, so it covers the centre of the input cube)
    cover = min(sz(1) * f, inSz(1));
    off = floor((inSz(1) - cover) / 2);
    Gc = Gx(off+1:off+cover, off+1:off+cover, off+1:off+cover);
    Gl = imresize3(single(Gc), sz(1:3), "nearest") > 0.5;
    Af = reshape(A, [], C);
    muT = mean(Af(Gl(:), :), 1); muB = mean(Af(~Gl(:), :), 1);
    ratio = (muT + 1e-6) ./ (muB + 1e-6);
    row.layer = nm; row.type = erase(types(k), ["nnet.cnn.layer.", "Layer"]);
    row.size = sprintf("%dx%dx%d", sz(1:3)); row.channels = C; row.scale = f;
    row.values = numel(A);
    row.pctZero = 100 * mean(A(:) == 0);
    row.pctNegative = 100 * mean(A(:) < 0);
    row.mean = mean(A(:)); row.max = max(A(:));
    row.deadChannels = nnz(all(Af == 0, 1));
    row.tumorChannels = nnz(ratio > 2 & isReLU(k));
    row.healthyChannels = nnz(ratio < 0.5 & isReLU(k));
    row.tumorPct = 100 * mean(Gl(:));
    rows = [rows; row]; %#ok<AGROW>
    if any(nm == showLayers)
        [~, tI] = max(ratio); [~, hI] = min(ratio);
        z = round(sz(3) / 2);
        key = matlab.lang.makeValidName(nm);
        fmaps.(key) = struct("tumorMap", A(:,:,z,tI), "healthyMap", A(:,:,z,hI), "tI", tI, "hI", hI, ...
            "tRatio", ratio(tI), "hRatio", ratio(hI), "size", sz, "mask", Gl(:,:,z));
    end
    if nm == "Encoder-Stage-1-BN-2", bnVals = A(1:7:end); end
    if nm == "Encoder-Stage-1-ReLU-2", reluVals = A(1:7:end); end
    fprintf("%-30s %-10s %-11s ch %4d  zeros %5.1f%%  neg %5.1f%%  tumor-ch %3d  healthy-ch %3d\n", ...
        nm, row.type, row.size, C, row.pctZero, row.pctNegative, row.tumorChannels, row.healthyChannels);
end
T = struct2table(rows);

% ---- softmax output ----
Pout = gather(extractdata_safe(predict(net, X)));   % 44x44x44x2
pT = Pout(:,:,:,2);
offO = (inSz(1) - size(pT, 1)) / 2;
Go = Gx(offO+1:offO+size(pT,1), offO+1:offO+size(pT,1), offO+1:offO+size(pT,1));
soft.pctSure = 100 * mean(pT(:) < 0.01 | pT(:) > 0.99);
soft.pctUnsure = 100 * mean(pT(:) > 0.1 & pT(:) < 0.9);
soft.diceCube = 2*nnz((pT > 0.5) & Go) / (nnz(pT > 0.5) + nnz(Go));
fprintf("\nSoftmax: %.1f%% of voxels decided with >99%% certainty, %.2f%% between 0.1 and 0.9. Cube Dice %.3f\n", ...
    soft.pctSure, soft.pctUnsure, soft.diceCube);

% ---- first-layer weights: how much does layer 1 listen to each MRI type? ----
W = L(2).Weights;                                   % 3x3x3x4x32
wIn = squeeze(sum(abs(W), [1 2 3 5]));              % total |weight| per input channel
wShare = 100 * wIn / sum(wIn);
fprintf("First-layer |weight| share: %s\n", strjoin(compose("%s %.1f%%", chNames(:), wShare(:)), ", "));

% ---- parameters per stage ----
lr = net.Learnables; nPar = cellfun(@numel, lr.Value);
stage = regexprep(string(lr.Layer), "-(Conv|BN|UpConv)-?\d*$|-UpConv$", "");
stage = regexprep(stage, "LatentNetworkBridge", "LatentNetwork-Bridge");
[ust, ~, gi] = unique(stage, "stable"); parStage = accumarray(gi, nPar);
P = table(ust, parStage, VariableNames=["Block", "Parameters"]);
fprintf("Total learnable parameters: %d\n", sum(nPar)); disp(P)

% ---- receptive field (analytic): 3x3x3 valid convs, 2x2x2 pools ----
rf = 1; jump = 1;
for k = 2:numel(L)
    if endsWith(types(k), "Convolution3DLayer") && names(k) ~= "encoderDecoderFinalConvLayer" && startsWith(names(k), ["Encoder", "Latent"])
        rf = rf + (L(k).FilterSize(1) - 1) * jump;
    elseif endsWith(types(k), "MaxPooling3DLayer")
        rf = rf + (L(k).PoolSize(1) - 1) * jump; jump = jump * L(k).Stride(1);
    end
end
rfOut = inSz(1) - size(pT, 1) + 1;
fprintf("Bottleneck neuron sees %d^3 voxels (%.1f cm); each output voxel depends on %d^3 input voxels\n", rf, rf/10, rfOut);

% ---- weight size per conv layer (where did learning put its weight?) ----
isConv = endsWith(types, "Convolution3DLayer");
convNames = names(isConv); wMean = zeros(nnz(isConv), 1); wMax = wMean;
ci = find(isConv);
for j = 1:numel(ci)
    w = abs(L(ci(j)).Weights(:)); wMean(j) = mean(w); wMax(j) = max(w);
end
Wt = table(convNames(:), wMean, wMax, VariableNames=["Layer", "MeanAbsWeight", "MaxAbsWeight"]);
disp(Wt)

% ---- bottleneck check: is the deepest path switched off? ----
noise = rand([inSz 4], "single");
bT = gather(extractdata_safe(predict(net, X, Outputs="LatentNetwork-Bridge-ReLU-1")));
bN = gather(extractdata_safe(predict(net, noise, Outputs="LatentNetwork-Bridge-ReLU-1")));
bridge.sameForNoise = max(abs(bT(:) - bN(:))) < 1e-5;
bridge.conv1MaxW = wMax(convNames == "LatentNetwork-Bridge-Conv-1");
bridge.conv2MaxW = wMax(convNames == "LatentNetwork-Bridge-Conv-2");
fprintf("Bottleneck output identical for tumor cube and random noise: %d | bridge conv max |w|: %.2g, %.2g\n", ...
    bridge.sameForNoise, bridge.conv1MaxW, bridge.conv2MaxW);

save(fullfile(cfg.resultsDir, "inside_network.mat"), "T", "soft", "wShare", "P", "rf", "rfOut", "lo", "scan", "Wt", "bridge");
writetable(Wt, fullfile(cfg.resultsDir, "layer_weights.csv"));
writetable(T, fullfile(cfg.resultsDir, "inside_network.csv"));

%% ---------------- figures ----------------
% 5a: zeros per ReLU layer
relu = T(contains(T.type, "ReLU"), :);
fig = figure("Position", [100 100 1100 420]);
b = bar(categorical(relu.layer, relu.layer), relu.pctZero, FaceColor=[0.25 0.5 0.85]);
ylabel("% of values exactly 0"); ylim([0 110]); grid on
xtips = b.XEndPoints; text(xtips, relu.pctZero + 2, compose("%.0f", relu.pctZero), HorizontalAlignment="center", FontSize=8);
title("After every ReLU, most numbers are zero: only features that are present stay positive");
ax = gca; ax.TickLabelInterpreter = "none"; ax.FontSize = 8;
exportgraphics(fig, fullfile(cfg.figDir, "fig5a_relu_zeros.png"), Resolution=200); close(fig);

% 5b: values before vs after ReLU
fig = figure("Position", [100 100 1000 360]);
tiledlayout(1, 2, TileSpacing="compact");
nexttile; histogram(bnVals, 120, FaceColor=[0.4 0.4 0.4], EdgeColor="none"); set(gca, YScale="log"); xline(0, "r", LineWidth=1.5);
title(sprintf("Before ReLU (BatchNorm output): %.0f%% negative", 100*mean(bnVals < 0))); xlabel("value"); ylabel("count (log scale)")
nexttile; histogram(reluVals, 120, FaceColor=[0.25 0.5 0.85], EdgeColor="none"); set(gca, YScale="log"); xline(0, "r", LineWidth=1.5);
title(sprintf("After ReLU: %.0f%% exactly zero", 100*mean(reluVals == 0))); xlabel("value")
sgtitle("Encoder stage 1: ReLU = max(0, x) turns every negative value into 0");
exportgraphics(fig, fullfile(cfg.figDir, "fig5b_before_after_relu.png"), Resolution=200); close(fig);

% 5c: feature maps at 4 depths
fig = figure("Position", [100 100 1250 700]);
tl = tiledlayout(3, 4, TileSpacing="compact", Padding="compact");
for j = 1:4
    key = matlab.lang.makeValidName(showLayers(j)); m = fmaps.(key);
    nexttile(tl, j); imagesc(rot90(m.mask)); axis image off; colormap(gca, gray);
    title(sprintf("%s\n%dx%dx%d, %d channels", strrep(showLayers(j), "-", " "), m.size), FontSize=8);
    nexttile(tl, j + 4); imagesc(rot90(m.tumorMap)); axis image off; colormap(gca, hot);
    title(sprintf("Channel %d: tumor x%.1f", m.tI, m.tRatio), FontSize=8);
    nexttile(tl, j + 8); imagesc(rot90(m.healthyMap)); axis image off; colormap(gca, hot);
    title(sprintf("Channel %d: healthy (x%.2f)", m.hI, m.hRatio), FontSize=8);
end
title(tl, "Row 1: tumor at this layer's resolution. Row 2: channel firing most on tumor. Row 3: channel firing most on healthy tissue");
exportgraphics(fig, fullfile(cfg.figDir, "fig5c_feature_maps.png"), Resolution=200); close(fig);

% 5d: tumor-detector channels per layer
fig = figure("Position", [100 100 1100 420]);
bar(categorical(relu.layer, relu.layer), [relu.tumorChannels relu.healthyChannels relu.channels - relu.tumorChannels - relu.healthyChannels], "stacked");
legend(["Fires >2x more on tumor", "Fires >2x more on healthy tissue", "Mixed / neutral"], Location="northwest");
ylabel("number of channels"); grid on; ax = gca; ax.TickLabelInterpreter = "none"; ax.FontSize = 8;
title("How many feature channels specialise in tumor vs healthy tissue, layer by layer");
exportgraphics(fig, fullfile(cfg.figDir, "fig5d_channel_specialisation.png"), Resolution=200); close(fig);

% 5e: first-layer weights per MRI type
fig = figure("Position", [100 100 600 380]);
b = bar(categorical(chNames, chNames), wShare, FaceColor=[0.85 0.4 0.2]);
text(b.XEndPoints, wShare + 1, compose("%.1f%%", wShare), HorizontalAlignment="center");
ylabel("share of first-layer |weights|"); ylim([0 max(wShare) + 8]); grid on
title("How strongly layer 1 is wired to each MRI type");
exportgraphics(fig, fullfile(cfg.figDir, "fig5e_first_layer_weights.png"), Resolution=200); close(fig);

% 5f: softmax probabilities
fig = figure("Position", [100 100 700 380]);
histogram(pT(:), 0:0.02:1, FaceColor=[0.25 0.5 0.85], EdgeColor="none"); set(gca, YScale="log");
xlabel("tumor probability from softmax"); ylabel("number of voxels (log scale)"); grid on
title(sprintf("Output layer: %.1f%% of voxels decided with >99%% certainty", soft.pctSure));
exportgraphics(fig, fullfile(cfg.figDir, "fig5f_softmax.png"), Resolution=200); close(fig);
% 5g: mean |weight| per conv layer, log scale
fig = figure("Position", [100 100 1100 420]);
bar(categorical(Wt.Layer, Wt.Layer), Wt.MeanAbsWeight, FaceColor=[0.45 0.35 0.75]); set(gca, YScale="log");
ylabel("mean |weight| (log scale)"); grid on; ax = gca; ax.TickLabelInterpreter = "none"; ax.FontSize = 8;
title("Weights per layer: the bottleneck (LatentNetwork-Bridge) weights collapsed to ~1e-41, i.e. zero");
exportgraphics(fig, fullfile(cfg.figDir, "fig5g_layer_weights.png"), Resolution=200); close(fig);
fprintf("Saved fig5a-fig5g\n");

%% ---------------- pruning test (about 2 minutes) ----------------
% Set every weight with |w| < 1e-6 to exactly zero and re-segment the whole
% scan. If the mask is identical, those weights were doing nothing.
if ~exist("doPruneTest", "var"), doPruneTest = true; end
if doPruneTest
    pruned = net; v = pruned.Learnables.Value;
    for k = 1:numel(v), x = v{k}; x(abs(x) < 1e-6) = 0; v{k} = x; end
    pruned.Learnables.Value = v;
    nz = sum(cellfun(@(x) nnz(extractdata_safe(x)), v));
    P2 = segmentScan(vol, pruned) == "tumor";
    p0 = load(fullfile(cfg.predDir, scan + ".mat"));
    prune.nonzero = nz;
    prune.pctIdentical = 100 * mean(P2(:) == p0.predMask(:));
    prune.dicePruned = 2*nnz(P2 & G) / (nnz(P2) + nnz(G));
    fprintf("Pruned net keeps %d non-zero weights (%.2f%%). Mask identical on %.4f%% of voxels, Dice %.4f\n", ...
        nz, 100*nz/sum(nPar), prune.pctIdentical, prune.dicePruned);
    S = load(fullfile(cfg.resultsDir, "inside_network.mat")); S.prune = prune;
    save(fullfile(cfg.resultsDir, "inside_network.mat"), "-struct", "S");
end

%% ---------- local functions ----------
function f = scaleForName(nm)
% downsampling factor of a layer's output relative to the input
    if startsWith(nm, "Encoder-Stage-1"), f = 1;
    elseif startsWith(nm, "Encoder-Stage-2"), f = 2;
    elseif startsWith(nm, "Encoder-Stage-3"), f = 4;
    elseif startsWith(nm, ["LatentNetwork", "LatentNetworkBridge"]), f = 8;
    elseif startsWith(nm, "Decoder-Stage-1"), f = 4;
    elseif startsWith(nm, "Decoder-Stage-2"), f = 2;
    else, f = 1;
    end
end

function A = extractdata_safe(A)
    if isa(A, "dlarray"), A = extractdata(A); end
end
