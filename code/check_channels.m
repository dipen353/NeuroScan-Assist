%% CHECK_CHANNELS  Day 1 checks before any analysis. Takes ~10 seconds.
% 1) Which channel is which MRI type?  (M3 and M4 depend on this)
% 2) What value is the background?     (M3 blanks a channel to this value)
% 3) Are labels numeric 0/1?           (all metrics depend on this)
% Write the answers in the team doc and in the report.

cfg = setup_paths();
scan = cfg.scanNames(1);
d = load(fullfile(cfg.imageDir, scan + ".mat"));
l = load(fullfile(cfg.labelDir, scan + ".mat"));
vol = d.cropVol;
lab = l.cropLabel;

fprintf("\nScan %s | volume %s (%s) | labels %s (%s)\n", scan, ...
    mat2str(size(vol)), class(vol), mat2str(size(lab)), class(lab));
fprintf("Label values present: %s\n", mat2str(unique(lab(:))'));

% ---- Pick the slice with the most tumor so differences are visible ----
tumorPerSlice = squeeze(sum(sum(lab == 1, 1), 2));
[~, z] = max(tumorPerSlice);

figure("Name", "Which channel is which?", "Position", [50 50 1300 380]);
tiledlayout(1, 5, TileSpacing="compact");
for k = 1:4
    nexttile; imshow(rot90(vol(:,:,z,k)), []);
    title(sprintf("Channel %d", k));
end
nexttile; imshow(rot90(lab(:,:,z)), []); title("Ground truth");
sgtitle(sprintf("%s, slice %d. FLAIR: bright swelling. T1c: bright rim + vessels. " + ...
    "T2: bright fluid. T1: plain anatomy", scan, z));

% ---- Value ranges per channel ----
bgVal = squeeze(vol(1,1,1,:));                       % corner = outside head
brain = any(vol ~= reshape(bgVal, 1, 1, 1, []), 4);  % not background in any channel
fprintf("\n%-8s %10s %10s %10s %12s %12s\n", "Channel", "corner", "min", "max", ...
    "brain mean", "brain std");
for k = 1:4
    ch = vol(:,:,:,k);
    fprintf("%-8d %10.3f %10.3f %10.3f %12.3f %12.3f\n", k, bgVal(k), ...
        min(ch(:)), max(ch(:)), mean(ch(brain)), std(ch(brain)));
end
fprintf("Brain voxels: %d of %d (%.1f%% of the box)\n", nnz(brain), numel(brain), ...
    100 * nnz(brain) / numel(brain));

fprintf("\nExpected (confirmed for this project): channel order FLAIR, T1, T1c, T2;\n");
fprintf("values scaled 0-1 with background = 0; labels logical (true = tumor); 1 mm voxels.\n");
