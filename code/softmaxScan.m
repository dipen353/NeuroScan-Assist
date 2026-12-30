function prob = softmaxScan(vol, net)
%SOFTMAXSCAN  Tumor probability (softmax output) for every voxel of a scan.
%   prob = softmaxScan(vol, net) returns a single-precision H x W x D volume
%   with the network's tumor probability (0..1). Same block-by-block method
%   and the same completeness check as segmentScan, but it keeps the
%   probability instead of the hard tumor/background label.

    inSize     = net.Layers(1).InputSize;               % [132 132 132 4]
    outSize    = size(predict(net, dlarray(rand(inSize, "single"), "SSSCB")));
    blockSize  = [outSize(1:3) inSize(end)];
    borderSize = (inSize(1:3) - blockSize(1:3)) / 2;

    counter = containers.Map("n", 0);
    res = apply(blockedImage(vol), @(b) probBlock(b, net, counter), ...
        BlockSize=blockSize, BorderSize=borderSize, PadPartialBlocks=true, ...
        BatchSize=1, DisplayWaitbar=false);
    prob = gather(res);

    sz = size(vol);
    expected = prod(ceil(sz(1:3) ./ blockSize(1:3)));
    if counter("n") < expected || ~isequal(size(prob, 1:3), sz(1:3))
        error("softmaxScan:incomplete", ...
            "Only %d of %d blocks were processed. Result rejected.", counter("n"), expected);
    end
end

function out = probBlock(b, net, counter)
    Y = extractdata(predict(net, dlarray(single(b.Data), "SSSCB")));
    out = Y(:,:,:,2);                 % channel 2 = "tumor" (channel 1 = "background")
    counter("n") = counter("n") + 1;
end
