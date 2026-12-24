// BoxedVN - matched software-draw phase samples. GPLv2.
#include "boxedvn_test.h"
#include "softwaredrawphases.h"

BOXEDVN_TEST(software_draw_phase_cohort_excludes_unrelated_frames) {
    boxedvn::SoftwareFlushPhases phases;
    // A cached redraw and a periodic dirty render arrive between flush draws.
    // Neither may provide timing for the flush-driven frame.
    phases.record({true, 2000}, 0, 20000, 16000, 9000);
    phases.record({false, 0}, 4096, 20000, 16000, 9000);
    phases.record({true, 3000}, 4096, 11000, 7000, 6000, 1, 5400);
    phases.record({true, 17000}, 128, 3000, 1000, 750, 2, 700);
    CHECK_EQ(phases.count, 2u);
    CHECK_EQ(phases.queueMicros, 20000u);
    CHECK_EQ(phases.beforePresentMicros, 6000u);
    CHECK_EQ(phases.presentMicros, 8000u);
    CHECK_EQ(phases.batchFlushMicros, 6750u);
    CHECK_EQ(phases.drawableCalls, 3u);
    CHECK_EQ(phases.drawableMicros, 6100u);
    CHECK_EQ(phases.presentMicros - phases.batchFlushMicros, 1250u);
}

BOXEDVN_TEST(software_draw_phases_accept_zero_and_reject_invalid_intervals) {
    boxedvn::SoftwareFlushPhases phases;
    phases.record({true, 0}, 128, 10, 20, 1);
    phases.record({true, 0}, 128, 20, 10, 11);
    CHECK_EQ(phases.count, 0u);
    phases.record({true, 0}, 128, 0, 0, 0, 1, 10);
    CHECK_EQ(phases.count, 1u);
    CHECK_EQ(phases.queueMicros, 0u);
    CHECK_EQ(phases.beforePresentMicros, 0u);
    CHECK_EQ(phases.presentMicros, 0u);
    CHECK_EQ(phases.drawableCalls, 0u);
}
