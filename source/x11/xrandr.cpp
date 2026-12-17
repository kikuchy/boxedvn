/*
 *  Copyright (C) 2012-2025  The BoxedWine Team
 *
 *  This program is free software; you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation; either version 2 of the License, or
 *  (at your option) any later version.
 *
 *  This program is distributed in the hope that it will be useful,
 *  but WITHOUT ANY WARRANTY; without even the implied warranty of
 *  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *  GNU General Public License for more details.
 *
 *  You should have received a copy of the GNU General Public License
 *  along with this program; if not, write to the Free Software
 *  Foundation, Inc., 59 Temple Place - Suite 330, Boston, MA 02111-1307, USA.
 */

#include "boxedwine.h"
#include "x11.h"
#include "knativesystem.h"

U32 XrrConfigCurrentRate() {
    return KNativeSystem::getScreen()->screenRate();
}

// The sizes a full-screen program expects to find when it enumerates display
// modes. A list with one entry -- which is what winex11's `nores` handler
// reports, and what the XRandR 1.1 path below narrows to at a small desktop
// -- makes such a program refuse to start or pick the only thing it is
// offered. These are the modes any Windows driver would report.
static const U32 kStandardModeSizes[][2] = {
    { 640, 480 },
    { 800, 600 },
    { 1024, 768 },
    { 1280, 720 },
    { 1280, 800 },
    { 1366, 768 },
    { 1600, 900 },
    { 1920, 1080 },
};

U32 XrrStandardModeList(U32 desktopCx, U32 desktopCy, U32 currentRate, XrrModeEntry* out, U32 maxOut) {
    if (!out || !maxOut) {
        return 0;
    }
    const U32 maxSizes = (U32)(sizeof(kStandardModeSizes) / sizeof(kStandardModeSizes[0])) + 1;
    U32 sizes[(sizeof(kStandardModeSizes) / sizeof(kStandardModeSizes[0])) + 1][2];
    U32 sizeCount = 0;

    // The desktop size first, so it survives a full list; the rest follow and
    // duplicates of it are dropped.
    if (desktopCx && desktopCy) {
        sizes[sizeCount][0] = desktopCx;
        sizes[sizeCount][1] = desktopCy;
        sizeCount++;
    }
    for (U32 i = 0; i < sizeof(kStandardModeSizes) / sizeof(kStandardModeSizes[0]); i++) {
        const U32 cx = kStandardModeSizes[i][0];
        const U32 cy = kStandardModeSizes[i][1];
        bool duplicate = false;
        for (U32 j = 0; j < sizeCount; j++) {
            if (sizes[j][0] == cx && sizes[j][1] == cy) {
                duplicate = true;
                break;
            }
        }
        if (!duplicate && sizeCount < maxSizes) {
            sizes[sizeCount][0] = cx;
            sizes[sizeCount][1] = cy;
            sizeCount++;
        }
    }

    U32 rates[3];
    U32 rateCount = 0;
    rates[rateCount++] = XRR_MODE_RATE_PRIMARY;
    rates[rateCount++] = XRR_MODE_RATE_HIGH;
    if (currentRate && currentRate != XRR_MODE_RATE_PRIMARY && currentRate != XRR_MODE_RATE_HIGH) {
        rates[rateCount++] = currentRate;
    }

    // Ascending by width, then height: a caller that takes the first match
    // for a size gets the same answer every time, and the list reads the way
    // an EnumDisplaySettings caller expects.
    for (U32 i = 0; i + 1 < sizeCount; i++) {
        for (U32 j = 0; j + 1 < sizeCount - i; j++) {
            if (sizes[j][0] > sizes[j + 1][0] ||
                (sizes[j][0] == sizes[j + 1][0] && sizes[j][1] > sizes[j + 1][1])) {
                const U32 cx = sizes[j][0];
                const U32 cy = sizes[j][1];
                sizes[j][0] = sizes[j + 1][0];
                sizes[j][1] = sizes[j + 1][1];
                sizes[j + 1][0] = cx;
                sizes[j + 1][1] = cy;
            }
        }
    }
    for (U32 i = 0; i + 1 < rateCount; i++) {
        for (U32 j = 0; j + 1 < rateCount - i; j++) {
            if (rates[j] > rates[j + 1]) {
                const U32 rate = rates[j];
                rates[j] = rates[j + 1];
                rates[j + 1] = rate;
            }
        }
    }

    U32 count = 0;
    for (U32 i = 0; i < sizeCount; i++) {
        for (U32 j = 0; j < rateCount; j++) {
            if (count >= maxOut) {
                return count;
            }
            out[count].width = sizes[i][0];
            out[count].height = sizes[i][1];
            out[count].rate = rates[j];
            count++;
        }
    }
    return count;
}

bool XrrGetSize(KThread* thread, const DisplayDataPtr& displayData, U32 sizeIndex, U32& cx, U32& cy) {
    KMemory* memory = thread->memory;
    XrrData* data = displayData->xrrData;

    if (!data || !data->sizesAddress) {
        XrrGetSizes(thread, displayData, 0, 0);
        data = displayData->xrrData;
    }
    if (sizeIndex >= data->sizesCount) {
        return false;
    }

    cx = memory->readd(data->sizesAddress + sizeIndex * 16);
    cy = memory->readd(data->sizesAddress + sizeIndex * 16 + 4);
    return true;
}

U32 XrrRates(KThread* thread, const DisplayDataPtr& displayData, U32 screen, U32 sizeIndex, U32 rateCountAddress) {
    KMemory* memory = thread->memory;
    XrrData* data = displayData->xrrData;

    memory->writed(rateCountAddress, 1);
    if (data->ratesAddress) {
        return data->ratesAddress;
    }
    data->ratesAddress = thread->process->alloc(thread, 2);
    memory->writew(data->ratesAddress, XrrConfigCurrentRate());
    return data->ratesAddress;
}

U32 XrrConfigCurrentConfiguration(KThread* thread, const DisplayDataPtr& displayData, U32 rotationAddress) {
    KMemory* memory = thread->memory;
    XrrData* data = displayData->xrrData;

    if (!data || !data->sizesAddress) {
        XrrGetSizes(thread, displayData, 0, 0);
        data = displayData->xrrData;
    }
    KNativeScreenPtr screen = KNativeSystem::getScreen();
    U32 cx = screen->screenWidth();
    U32 cy = screen->screenHeight();

    memory->writed(rotationAddress, 0);
    for (U32 i = 0; i < data->sizesCount; i++) {
        if (memory->readd(data->sizesAddress + i * 16) == cx && memory->readd(data->sizesAddress + i * 16 + 4) == cy) {
            return i;
        }
    }
    return 0;
}

U32 XrrGetSizes(KThread* thread, const DisplayDataPtr& data, U32 screen, U32 countAddress) {
    KMemory* memory = thread->memory;

    if (!data->xrrData) {
        data->xrrData = new XrrData();
    }
    if (data->xrrData->sizesAddress) {
        if (countAddress) {
            memory->writed(countAddress, data->xrrData->sizesCount);
        }
        return data->xrrData->sizesAddress;
    }
    U32 desktopCx = 0;
    U32 desktopCy = 0;
    KNativeSystem::getScreenDimensions(&desktopCx, &desktopCy);
    KNativeScreenPtr screenSizes = KNativeSystem::getScreen();
    const U32 activeCx = screenSizes->screenWidth();
    const U32 activeCy = screenSizes->screenHeight();

    // Wine 32-bit uses the RandR 1.1 dimensions for its Windows monitor.
    // Keep the active guest mode in the list: when arbitrary sizes (including
    // portrait iPads) were missing, XrrConfigCurrentConfiguration returned
    // index zero and Wine maximized windows to that unrelated desktop.
    U32 modes[7][2] = {};
    U32 count = 0;
    const auto add = [&](U32 width, U32 height) {
        if (!width || !height) return;
        for (U32 i = 0; i < count; ++i) {
            if (modes[i][0] == width && modes[i][1] == height) return;
        }
        modes[count][0] = width;
        modes[count++][1] = height;
    };
    add(activeCx, activeCy);
    if (desktopCx > 1600) add(desktopCx, desktopCy);
    if (desktopCx > 1600 && desktopCy > 1200) add(1600, 1200);
    if (desktopCx > 1280 && desktopCy > 1024) add(1280, 1024);
    add(1024, 768);
    add(800, 600);
    add(640, 480);

    U32 sizes = thread->process->alloc(thread, sizeof(XRRScreenSize) * count);
    data->xrrData->sizesAddress = sizes;
    data->xrrData->sizesCount = count;
    for (U32 i = 0; i < count; ++i) {
        memory->writed(sizes, modes[i][0]); sizes += 4;
        memory->writed(sizes, modes[i][1]); sizes += 4;
        memory->writed(sizes, 0); sizes += 4;
        memory->writed(sizes, 0); sizes += 4;
    }
    if (countAddress) {
        memory->writed(countAddress, data->xrrData->sizesCount);
    }
    return data->xrrData->sizesAddress;
}

namespace {
struct LiveOutputInfo32 {
    U32 timestamp, crtc, name;
    S32 nameLen;
    U32 mmWidth, mmHeight;
    U16 connection, subpixelOrder;
    S32 ncrtc;
    U32 crtcs;
    S32 nclone;
    U32 clones;
    S32 nmode, npreferred;
    U32 modes;
};
struct LiveCrtcInfo32 {
    U32 timestamp;
    S32 x, y;
    U32 width, height, mode;
    U16 rotation, pad1;
    S32 noutput;
    U32 outputs;
    U16 rotations, pad2;
    S32 npossible;
    U32 possible;
};
static_assert(sizeof(XRRModeInfo) == 56 && sizeof(XRRScreenResources) == 32);
static_assert(sizeof(LiveOutputInfo32) == 56 && sizeof(LiveCrtcInfo32) == 48);

struct LiveModes {
    U32 mode[10] = {};
    U32 count = 0;
    void add(U32 id) {
        if (!XrrValidLiveSize(id >> 16, id & 0xffff) || count >= 10) return;
        for (U32 i = 0; i < count; ++i) if (mode[i] == id) return;
        mode[count++] = id;
    }
};

LiveModes liveModes(XServer* server) {
    LiveModes modes;
    // Prefer the live mode, while preserving the launch and standard modes.
    // IDs encode dimensions rather than list indices and never get recycled.
    modes.add(server->liveWineMonitorMode());
    modes.add(server->launchWineMonitorMode());
    for (const auto& size : kStandardModeSizes) {
        modes.add(XrrLiveModeID(size[0], size[1]));
    }
    return modes;
}
} // namespace

U32 XrrLiveResources(KThread* thread, XServer* server) {
    const LiveModes modes = liveModes(server);
    if (!modes.count) return 0;
    constexpr U32 nameBytes = 16;
    const U32 size = sizeof(XRRScreenResources) + 2 * sizeof(U32)
                   + modes.count * (sizeof(XRRModeInfo) + nameBytes);
    const U32 addr = thread->process->alloc(thread, size);
    if (!addr) return 0;
    const U32 crtcs = addr + sizeof(XRRScreenResources);
    const U32 outputs = crtcs + sizeof(U32);
    const U32 entries = outputs + sizeof(U32);
    const U32 names = entries + modes.count * sizeof(XRRModeInfo);
    XRRScreenResources res = { server->getEventTime(), server->wineMonitorGeneration(),
                              1, crtcs, 1, outputs, (S32)modes.count, entries };
    KMemory* mem = thread->memory;
    mem->memcpy(addr, &res, sizeof(res));
    mem->writed(crtcs, XrrLiveCrtc);
    mem->writed(outputs, XrrLiveOutput);
    for (U32 i = 0; i < modes.count; ++i) {
        const U32 width = modes.mode[i] >> 16;
        const U32 height = modes.mode[i] & 0xffff;
        char name[nameBytes] = {};
        const int len = snprintf(name, sizeof(name), "%ux%u", width, height);
        XRRModeInfo info = {};
        info.id = modes.mode[i];
        info.width = info.hTotal = width;
        info.height = info.vTotal = height;
        info.dotClock = width * height * XRR_MODE_RATE_PRIMARY;
        info.name = names + i * nameBytes;
        info.nameLength = len;
        mem->memcpy(info.name, name, sizeof(name));
        mem->memcpy(entries + i * sizeof(info), &info, sizeof(info));
    }
    return addr;
}

U32 XrrLiveOutputInfo(KThread* thread, XServer* server, U32 output) {
    const LiveModes modes = liveModes(server);
    if (output != XrrLiveOutput || !modes.count) return 0;
    const char name[] = "BoxedVN";
    const U32 addr = thread->process->alloc(thread, sizeof(LiveOutputInfo32) +
        sizeof(U32) + modes.count * sizeof(U32) + sizeof(name));
    if (!addr) return 0;
    const U32 crtc = addr + sizeof(LiveOutputInfo32);
    const U32 entries = crtc + sizeof(U32);
    LiveOutputInfo32 info = {};
    info.timestamp = server->getEventTime();
    info.crtc = XrrLiveCrtc;
    info.name = entries + modes.count * sizeof(U32);
    info.nameLen = sizeof(name) - 1;
    info.mmWidth = (modes.mode[0] >> 16) * 2646 / 10000;
    info.mmHeight = (modes.mode[0] & 0xffff) * 2646 / 10000;
    info.ncrtc = 1;
    info.crtcs = crtc;
    info.nmode = modes.count;
    info.npreferred = 1;
    info.modes = entries;
    KMemory* mem = thread->memory;
    mem->memcpy(addr, &info, sizeof(info));
    mem->writed(crtc, XrrLiveCrtc);
    mem->memcpy(entries, modes.mode, modes.count * sizeof(U32));
    mem->memcpy(info.name, name, sizeof(name));
    return addr;
}

U32 XrrLiveCrtcInfo(KThread* thread, XServer* server, U32 resources, U32 crtc) {
    if (crtc != XrrLiveCrtc) return 0;
    KMemory* mem = thread->memory;
    U32 mode = server->liveWineMonitorMode();
    // Honor the supplied snapshot if a host resize raced the resource and
    // CRTC calls. Wine will query the latest list on the next notification.
    if (resources && mem->canRead(resources, sizeof(XRRScreenResources))) {
        const U32 modes = mem->readd(resources + offsetof(XRRScreenResources, modes));
        if (modes && mem->canRead(modes, sizeof(XRRModeInfo))) {
            const U32 first = mem->readd(modes);
            if (XrrValidLiveSize(first >> 16, first & 0xffff)) mode = first;
        }
    }
    const U32 addr = thread->process->alloc(thread, sizeof(LiveCrtcInfo32) + sizeof(U32));
    if (!addr) return 0;
    LiveCrtcInfo32 info = {};
    info.timestamp = server->getEventTime();
    info.mode = mode;
    info.width = mode >> 16;
    info.height = mode & 0xffff;
    info.rotation = info.rotations = RR_Rotate_0;
    info.noutput = info.npossible = 1;
    info.outputs = info.possible = addr + sizeof(info);
    mem->memcpy(addr, &info, sizeof(info));
    mem->writed(info.outputs, XrrLiveOutput);
    return addr;
}

U32 XrrLiveProviders(KThread* thread, XServer* server) {
    // Wine's standard RandR fallback handles a server with zero GPU
    // providers and reads the single adapter from its screen resources.
    const U32 addr = thread->process->alloc(thread, 3 * sizeof(U32));
    if (addr) {
        U32 providers[] = { server->getEventTime(), 0, 0 };
        thread->memory->memcpy(addr, providers, sizeof(providers));
    }
    return addr;
}

U32 XrrSetLiveMode(XServer* server, U32 crtc, U32 mode, U32 rotation) {
    if (crtc != XrrLiveCrtc || rotation != RR_Rotate_0) return RRSetConfigFailed;
    // Wine temporarily disables, resizes the framebuffer, then re-enables
    // the only output. The device panel remains attached throughout.
    if (!mode) return RRSetConfigSuccess;
    const LiveModes modes = liveModes(server);
    for (U32 i = 0; i < modes.count; ++i) {
        if (modes.mode[i] != mode) continue;
        bool resized = false;
        KNativeSystem::getCurrentInput()->runOnUiThread([&] {
            resized = server->resizeLiveWineMonitor(mode >> 16, mode & 0xffff);
        });
        return resized ? RRSetConfigSuccess : RRSetConfigFailed;
    }
    return RRSetConfigFailed;
}
