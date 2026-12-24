// Host stages of one software-backend frame submission. GPLv2.
#pragma once
#include <cstdint>

namespace boxedvn {

// The draw request and its UI callback carry this by value; a cached redraw
// and an unrelated XFlush can never be paired by a global "last" timestamp.
struct SoftwareDrawTiming {
    bool fromFlush = false;
    std::uint64_t queueMicros = 0;
};

struct SoftwareFlushPhases {
    std::uint64_t count = 0;
    std::uint64_t queueMicros = 0;
    std::uint64_t beforePresentMicros = 0;
    std::uint64_t presentMicros = 0;
    std::uint64_t batchFlushMicros = 0;
    std::uint64_t drawableCalls = 0;
    std::uint64_t drawableMicros = 0;

    void record(SoftwareDrawTiming timing, std::uint64_t uploadBytes,
                std::uint64_t render, std::uint64_t present,
                std::uint64_t batchFlush, std::uint64_t drawableCount = 0,
                std::uint64_t drawable = 0) {
        if (!timing.fromFlush || !uploadBytes || present > render || batchFlush > present) return;
        ++count;
        queueMicros += timing.queueMicros;
        beforePresentMicros += render - present;
        presentMicros += present;
        batchFlushMicros += batchFlush;
        if (drawableCount && drawable <= present) {
            drawableCalls += drawableCount;
            drawableMicros += drawable;
        }
    }
};

} // namespace boxedvn
