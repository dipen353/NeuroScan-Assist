function cfg = setup_paths()
%SETUP_PATHS  Project folders, requirement checks and one-time downloads.
%   cfg = setup_paths() returns a struct with every path the project uses
%   and the pretrained 3D U-Net in cfg.net. Every script calls this first.
%   Works from any current folder: paths are built from this file's location.
%
%   First run on a new computer downloads (about 110 MB, one time):
%     - pretrained 3D U-Net (MathWorks)          -> data/brainTumorSegmentation3DUnet_v2.mat
%     - 5-scan BraTS sample test set (MathWorks) -> data/sampleBraTSTestSetValid/

    persistent netCache netFileCache

    % ---------- folders ----------
    cfg.codeDir    = fileparts(mfilename("fullpath"));
    cfg.root       = fileparts(cfg.codeDir);
    cfg.dataDir    = fullfile(cfg.root, "data");
    cfg.resultsDir = fullfile(cfg.root, "results");
    cfg.predDir    = fullfile(cfg.resultsDir, "predictions");
    cfg.figDir     = fullfile(cfg.root, "figures");
    for f = [cfg.dataDir, cfg.resultsDir, cfg.predDir, cfg.figDir]
        if ~exist(f, "dir"), mkdir(f); end
    end
    addpath(cfg.codeDir);

    % ---------- requirements ----------
    if isMATLABReleaseOlderThan("R2024a")
        error("setup:version", "This project needs MATLAB R2024a or newer (built and tested on R2026b). You have %s.", version("-release"));
    end
    v = ver; have = string({v.Name});
    need = ["Deep Learning Toolbox", "Computer Vision Toolbox", "Image Processing Toolbox"];
    missing = need(~ismember(need, have));
    if ~isempty(missing)
        error("setup:toolbox", "Missing toolbox(es): %s. Install via Home > Add-Ons > Get Add-Ons.", strjoin(missing, ", "));
    end

    % Report figures on a white background even if MATLAB is in dark mode.
    try
        st = settings;
        st.matlab.appearance.figure.GraphicsTheme.TemporaryValue = "light";
    catch
    end

    % BraTS voxels are 1 mm isotropic (1000 voxels = 1 cm^3).
    cfg.voxelSizeMM = [1 1 1];

    % ---------- pretrained network ----------
    netFile = fullfile(cfg.dataDir, "brainTumorSegmentation3DUnet_v2.mat");
    if ~exist(netFile, "file")
        fprintf("Downloading pretrained 3D U-Net (47 MB, one time)...\n");
        zipFile = fullfile(cfg.dataDir, "net.zip");
        try
            websave(zipFile, "https://www.mathworks.com/supportfiles/vision/data/brainTumorSegmentation3DUnet_v2.zip");
            unzip(zipFile, cfg.dataDir);
        catch ME
            if exist(zipFile, "file"), delete(zipFile); end
            error("setup:download", "Could not download the network (%s).\nCheck the internet connection and run again, or download\n" + ...
                "https://www.mathworks.com/supportfiles/vision/data/brainTumorSegmentation3DUnet_v2.zip\nand unzip it into %s", ME.message, cfg.dataDir);
        end
        delete(zipFile);
    end
    if isempty(netCache) || ~strcmp(netFileCache, netFile)
        s = load(netFile);
        if ~isa(s.trainedNet, "dlnetwork")
            error("setup:net", "The network loaded as '%s' instead of dlnetwork. Deep Learning Toolbox is missing or too old.", class(s.trainedNet));
        end
        netCache = s.trainedNet; netFileCache = netFile;
    end
    cfg.net = netCache;

    % ---------- sample BraTS test set ----------
    cfg.testDir  = fullfile(cfg.dataDir, "sampleBraTSTestSetValid");
    cfg.imageDir = fullfile(cfg.testDir, "imagesTest");
    cfg.labelDir = fullfile(cfg.testDir, "labelsTest");
    if numel(listScans(cfg.imageDir)) < 5 || numel(listScans(cfg.labelDir)) < 5
        fprintf("Downloading BraTS sample test set (63 MB, one time)...\n");
        try
            untar("https://www.mathworks.com/supportfiles/vision/data/sampleBraTSTestSetValid.tar.gz", cfg.dataDir);
        catch ME
            error("setup:download", "Could not download the BraTS sample data (%s).\nCheck the internet connection and run again, or download\n" + ...
                "https://www.mathworks.com/supportfiles/vision/data/sampleBraTSTestSetValid.tar.gz\nand extract it into %s", ME.message, cfg.dataDir);
        end
    end

    cfg.scanNames = listScans(cfg.imageDir);
    fprintf("Setup OK. MATLAB %s | network: %s | %d scans: %s\n", version("-release"), ...
        class(cfg.net), numel(cfg.scanNames), strjoin(cfg.scanNames, ", "));
end

function names = listScans(folder)
% Scan files are named BraTSnnn.mat. Ignores hidden/system files (e.g. ._BraTS446.mat).
    names = strings(1, 0);
    if ~exist(folder, "dir"), return, end
    f = dir(fullfile(folder, "BraTS*.mat"));
    names = sort(erase(string({f.name}), ".mat"));
end
