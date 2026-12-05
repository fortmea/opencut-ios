# RIFE IFNet, version 4.6 (Practical-RIFE "IFNet_HDv3" architecture), adapted for Core ML conversion.
#
# Original model: Practical-RIFE, https://github.com/hzwer/Practical-RIFE
#   MIT License, Copyright (c) 2021 hzwer (see LICENSE-Practical-RIFE.txt)
# This file follows the packaging of that model in vs-rife, https://github.com/HolyWu/vs-rife
#   (vsrife/IFNet_HDv3_v4_6.py and vsrife/warplayer.py, MIT License, Copyright (c) 2021 HolyWu,
#   see LICENSE-vs-rife.txt)
#
# Changes for OpenCut (MIT, like the originals):
# - the backward-warp grid and its normaliser are computed from the input size inside the graph, so a single
#   traced model accepts any H and W (multiples of 32) instead of taking them as extra inputs;
# - no dtype round trips in `warp` (Core ML picks the precision);
# - the ensemble option is kept (off by default, as in upstream inference).
# The layer names are unchanged, so upstream `flownet.pkl` weights load as is.

import torch
import torch.nn as nn
import torch.nn.functional as F


def warp(image, flow):
    """Backward warp of `image` [N, C, H, W] by `flow` [N, 2, H, W] in pixels (x, y)."""
    # Pixel indices 0...W-1 and 0...H-1 built from float tensors only (cumulative sums of ones), so the traced
    # graph has no integer shape arithmetic: Core ML converts it with flexible H and W.
    plane = flow[:, 0:1] * 0.0 + 1.0  # [N, 1, H, W] of ones
    xs = torch.cumsum(plane, 3) - 1.0
    ys = torch.cumsum(plane, 2) - 1.0
    last_x = xs[:, :, :1, -1:]  # W - 1
    last_y = ys[:, :, -1:, :1]  # H - 1
    grid_x = (xs + flow[:, 0:1]) * (2.0 / last_x) - 1.0
    grid_y = (ys + flow[:, 1:2]) * (2.0 / last_y) - 1.0
    g = torch.cat([grid_x, grid_y], 1).permute(0, 2, 3, 1)
    return F.grid_sample(input=image, grid=g, mode="bilinear", padding_mode="border", align_corners=True)


def conv(in_planes, out_planes, kernel_size=3, stride=1, padding=1, dilation=1):
    return nn.Sequential(
        nn.Conv2d(
            in_planes, out_planes, kernel_size=kernel_size, stride=stride, padding=padding, dilation=dilation, bias=True
        ),
        nn.LeakyReLU(0.2, True),
    )


class ResConv(nn.Module):
    def __init__(self, c, dilation=1):
        super(ResConv, self).__init__()
        self.conv = nn.Conv2d(c, c, 3, 1, dilation, dilation=dilation, groups=1)
        self.beta = nn.Parameter(torch.ones((1, c, 1, 1)), requires_grad=True)
        self.relu = nn.LeakyReLU(0.2, True)

    def forward(self, x):
        return self.relu(self.conv(x) * self.beta + x)


class IFBlock(nn.Module):
    def __init__(self, in_planes, c=64):
        super(IFBlock, self).__init__()
        self.conv0 = nn.Sequential(
            conv(in_planes, c // 2, 3, 2, 1),
            conv(c // 2, c, 3, 2, 1),
        )
        self.convblock = nn.Sequential(
            ResConv(c),
            ResConv(c),
            ResConv(c),
            ResConv(c),
            ResConv(c),
            ResConv(c),
            ResConv(c),
            ResConv(c),
        )
        self.lastconv = nn.Sequential(nn.ConvTranspose2d(c, 4 * 6, 4, 2, 1), nn.PixelShuffle(2))

    def forward(self, x, flow=None, scale=1):
        if scale != 1:
            x = F.interpolate(x, scale_factor=1.0 / scale, mode="bilinear", recompute_scale_factor=True)
        if flow is not None:
            if scale != 1:
                flow = F.interpolate(flow, scale_factor=1.0 / scale, mode="bilinear", recompute_scale_factor=True) / scale
            x = torch.cat((x, flow), 1)
        feat = self.conv0(x)
        feat = self.convblock(feat)
        tmp = self.lastconv(feat)
        if scale != 1:
            tmp = F.interpolate(tmp, scale_factor=scale, mode="bilinear", recompute_scale_factor=True)
        flow = tmp[:, :4] * scale
        mask = tmp[:, 4:5]
        return flow, mask


class IFNet(nn.Module):
    def __init__(self, scale=1, ensemble=False):
        super(IFNet, self).__init__()
        self.block0 = IFBlock(7, c=192)
        self.block1 = IFBlock(8 + 4, c=128)
        self.block2 = IFBlock(8 + 4, c=96)
        self.block3 = IFBlock(8 + 4, c=64)
        self.scale_list = [8 / scale, 4 / scale, 2 / scale, 1 / scale]
        self.ensemble = ensemble

    def forward(self, img0, img1, timestep):
        """img0, img1: [N, 3, H, W] in 0...1; timestep: [N, 1, H, W]. H and W multiples of 32."""
        img0 = img0.clamp(0.0, 1.0)
        img1 = img1.clamp(0.0, 1.0)
        warped_img0 = img0
        warped_img1 = img1
        flow = None
        mask = None
        block = [self.block0, self.block1, self.block2, self.block3]
        for i in range(4):
            if flow is None:
                flow, mask = block[i](torch.cat((img0, img1, timestep), 1), None, scale=self.scale_list[i])
                if self.ensemble:
                    f1, m1 = block[i](torch.cat((img1, img0, 1 - timestep), 1), None, scale=self.scale_list[i])
                    flow = (flow + torch.cat((f1[:, 2:4], f1[:, :2]), 1)) / 2
                    mask = (mask + (-m1)) / 2
            else:
                f0, m0 = block[i](
                    torch.cat((warped_img0, warped_img1, timestep, mask), 1), flow, scale=self.scale_list[i]
                )
                if self.ensemble:
                    f1, m1 = block[i](
                        torch.cat((warped_img1, warped_img0, 1 - timestep, -mask), 1),
                        torch.cat((flow[:, 2:4], flow[:, :2]), 1),
                        scale=self.scale_list[i],
                    )
                    f0 = (f0 + torch.cat((f1[:, 2:4], f1[:, :2]), 1)) / 2
                    m0 = (m0 + (-m1)) / 2
                flow = flow + f0
                mask = mask + m0
            warped_img0 = warp(img0, flow[:, :2])
            warped_img1 = warp(img1, flow[:, 2:4])
        mask = torch.sigmoid(mask)
        return warped_img0 * mask + warped_img1 * (1 - mask)
