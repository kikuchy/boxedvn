// BoxedVN - paired Pencil packets and compatibility pointer events. GPLv2.
#pragma once

#include "boxedpen.h"

#include <cstdint>

template<void (*send)(const BoxedPen&, int, int, int, std::uint32_t)>
class BVNTabletContact {
public:
    bool active() const { return touch != 0; }
    bool owns(std::uintptr_t id) const { return id && touch == id; }

    void sample(std::uintptr_t id, BoxedPen packet, int x, int y, int phase,
                std::uint32_t estimate) {
        if (phase == 1) {
            if (active() || !id) return;
            touch = id;
        } else if (!owns(id)) {
            // UIKit can send the tail of an interrupted touch after the
            // next Pencil begins. It must not move or release the new tip.
            return;
        }
        last = packet;
        lastX = x;
        lastY = y;
        if (phase == 2) {
            finish(packet.ms);
        } else {
            last.contact = 1;
            send(last, x, y, phase, estimate);
        }
    }

    void finish(std::uint32_t ms) {
        if (!active()) return;
        touch = 0;
        last.ms = ms;
        last.contact = 0;
        last.pressure = 0;
        send(last, lastX, lastY, 2, 0);
    }

    void finish(std::uintptr_t id, std::uint32_t ms) {
        if (owns(id)) finish(ms);
    }

private:
    std::uintptr_t touch = 0;
    BoxedPen last{};
    int lastX = 0;
    int lastY = 0;
};
