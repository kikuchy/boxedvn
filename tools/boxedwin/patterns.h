#pragma once
#include "boxedpen.h"
#include <cmath>
inline BoxedPen pattern(unsigned i) {
    unsigned t = i % 64, group = i / 64;
    unsigned force = 2048;
    if (group == 1) force = t * 65;
    if (group == 2) force = 4095 - t * 65;
    if (group == 3) force = unsigned(2047 * (1 + sin(t * .1)));
    bool down = group != 5 || t % 8 != 0;
    return {0, i * 5 + (group == 6 ? t % 4 : 0), i * 128, 32768,
            down ? force : 0, down, 1, 450, 1800};
}
