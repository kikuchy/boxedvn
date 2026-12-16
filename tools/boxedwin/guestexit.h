#pragma once

#include <atomic>
#include <cstdint>

// One launch per Linux test host. Do not keep a KProcess alive just to
// inspect it after the SDL loop: exit_group can reap it before we return.
// Only record the original process, never a Wine helper or a worker thread.
namespace boxedwin_test {
inline std::uint32_t launchPid = 0;
inline std::atomic<int> exitStatus{-1};

inline void recordExit(std::uint32_t pid, std::uint32_t code) {
    if (pid == launchPid) {
        exitStatus.store(static_cast<int>(code & 0xffu));
    }
}
} // namespace boxedwin_test
