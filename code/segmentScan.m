function predLabels = segmentScan(vol, net)
%SEGMENTSCAN  M0: run the pretrained 3D U-Net on one 4-channel MRI volume.
%   predLabels = segmentScan(vol, net) returns a categorical volume
%   (H x W x D) with classes "background" and "tumor".
%   Same cube-and-stitch method as the minor project (blockedImage + apply),
%   wrapped as a function so every module calls the same code.
%
%   RELIABILITY FIX: apply() normally shows a progress bar with a Cancel
%   button. Cancelling it does NOT raise an error - it returns a partly
%   processed, mostly empty result. Here the progress bar is off, every
%   processed block is counted, and the function errors unless ALL blocks
%   were segmented. A silently wrong mask can no longer be saved.

    classNames = ["background", "tumor"];

    % The network outputs a smaller centre block than its 132^3 input,
    % so each block gets a border of real context around it.
    inSize     = net.Layers(1).InputSize;             % [132 132 132 4]
    outSize    = size(predict(net, rand(inSize, "single")));
    blockSize  = [outSize(1:3) inSize(end)];
    borderSize = (inSize(1:3) - blockSize(1:3)) / 2;

    counter = containers.Map("n", 0);                 % handle object: survives each call
    segFun = @(b) countedSeg(b, net, classNames, counter);

    bim = blockedImage(vol);
    res = apply(bim, segFun, ...
        BlockSize=blockSize, ...
        BorderSize=borderSize, ...
        PadPartialBlocks=true, ...
        BatchSize=1, ...
        DisplayWaitbar=false);
    predLabels = gather(res);

    sz = size(vol);
    expected = prod(ceil(sz(1:3) ./ blockSize(1:3)));
    if counter("n") < expected || ~isequal(size(predLabels, 1:3), sz(1:3))
        error("segmentScan:incomplete", ...
            "Only %d of %d blocks were segmented. Result rejected.", counter("n"), expected);
    end
end

function out = countedSeg(b, net, classNames, counter)
    out = semanticseg(b.Data, net, Classes=classNames);
    counter("n") = counter("n") + 1;
end
