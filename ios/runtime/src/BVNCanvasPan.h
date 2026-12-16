// BoxedVN - balanced Space + left drag for drawing gestures. GPLv2.
#pragma once

#include <cstdint>

// UIKit can cancel a recognized pan, or the Pencil can take over the same
// guest pointer before UIKit delivers its terminal callback. Never release
// a button for a gesture that did not actually send the corresponding down.
template<void (*sendKey)(std::uint32_t, bool), void (*sendPointer)(int, int, int)>
class BVNCanvasPan {
public:
    bool active() const { return space != 0; }

    void begin(std::uint32_t scancode, int x, int y) {
        if (active() || !scancode) return;
        space = scancode;
        lastX = x;
        lastY = y;
        sendKey(space, true);
        sendPointer(x, y, 1);
    }

    void move(int x, int y) {
        if (!active()) return;
        lastX = x;
        lastY = y;
        sendPointer(x, y, 0);
    }

    void finish() {
        if (!active()) return;
        const auto scancode = space;
        space = 0;
        // Keep Space held through pointer-up; otherwise a painting app may
        // interpret the release as the first mark of a new stroke.
        sendPointer(lastX, lastY, 2);
        sendKey(scancode, false);
    }

private:
    std::uint32_t space = 0;
    int lastX = 0;
    int lastY = 0;
};
