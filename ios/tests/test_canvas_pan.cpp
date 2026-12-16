// BoxedVN - drawing gesture transitions, independent of UIKit. GPLv2.
#include "boxedvn_test.h"
#include "BVNCanvasPan.h"

#include <array>
#include <vector>

namespace {
using Trace = std::vector<std::array<int, 3>>;
Trace events;
void key(std::uint32_t code, bool down) {
    events.push_back({-1, static_cast<int>(code), down ? 1 : 0});
}
void pointer(int x, int y, int phase) {
    events.push_back({x, y, phase});
}
using Pan = BVNCanvasPan<key, pointer>;
}

BOXEDVN_TEST(canvas_pan_releases_at_last_position_before_space) {
    events.clear();
    Pan pan;
    pan.begin(44, 8, 17);
    pan.move(16, 25);
    pan.finish();
    const Trace expected{{-1,44,1}, {8,17,1}, {16,25,0}, {16,25,2}, {-1,44,0}};
    CHECK(events == expected);
    CHECK(!pan.active());
}

BOXEDVN_TEST(canvas_pan_interruption_cannot_release_the_next_pencil_stroke) {
    events.clear();
    Pan pan;
    pan.begin(44, 12, 34);
    pan.finish();  // Pencil takeover, menu opening, or overlay teardown
    pointer(3, 4, 1);
    pan.move(20, 40);
    pan.finish();  // UIKit cancellation arrives late
    const Trace expected{{-1,44,1}, {12,34,1}, {12,34,2}, {-1,44,0}, {3,4,1}};
    CHECK(events == expected);
    pointer(3, 4, 2);
    pan.begin(44, 8, 9);
    CHECK(pan.active());
    pan.finish();
}

BOXEDVN_TEST(canvas_pan_ignores_unowned_drag_and_unresolved_space) {
    events.clear();
    Pan pan;
    pan.begin(0, 8, 9);
    pan.move(9, 10);
    pan.finish();
    CHECK(events.empty());
}
