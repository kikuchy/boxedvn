// BoxedVN - software X11 redraw pacing. GPLv2.
#include "boxedvn_test.h"
#include "x11drawpacing.h"

BOXEDVN_TEST(x11_pacing_does_not_delay_guest_flush_or_normal_dirty_frames) {
    using boxedvn::shouldDrawX11;
    CHECK(shouldDrawX11(true, true, 0, 100));
    CHECK(!shouldDrawX11(true, false, 15, 100));
    CHECK(shouldDrawX11(true, false, 16, 100));
    CHECK(!shouldDrawX11(false, true, 900, 0));
}

BOXEDVN_TEST(x11_pacing_keeps_idle_fallback_but_yields_to_continuous_guest_frames) {
    using boxedvn::shouldDrawX11;
    CHECK(!shouldDrawX11(false, false, 99, 100));
    CHECK(shouldDrawX11(false, false, 100, 100));
    unsigned submissions = 0;
    for (unsigned ms = 0, last = 0; ms < 1000; ++ms) {
        const bool flush = ms % 34 == 0;
        if (shouldDrawX11(flush, flush, ms - last, 100)) {
            ++submissions;
            last = ms;
        }
    }
    CHECK_EQ(submissions, 30u);
}
