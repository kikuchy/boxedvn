// BoxedVN - X11 redraw policy. GPLv2.
#pragma once
#include <cstdint>

namespace boxedvn {

constexpr bool shouldDrawX11(bool dirty, bool immediate,
                            std::uint32_t elapsedMs, std::uint32_t idleRefreshMs) {
    if (dirty) return immediate || elapsedMs >= 16;
    return idleRefreshMs != 0 && elapsedMs >= idleRefreshMs;
}

} // namespace boxedvn
