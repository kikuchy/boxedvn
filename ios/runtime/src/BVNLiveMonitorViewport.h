// BoxedVN - coalesce UIKit layout changes before resizing Windows. GPLv2+
#pragma once

#include <cstdint>
#include <utility>

namespace boxedvn {
class LiveMonitorViewport {
public:
    using Size = std::pair<uint32_t, uint32_t>;

    // An invalid/hidden viewport breaks the stable interval. Do not queue
    // sizes: a resize Deferred by the renderer only retries the latest one.
    Size settled(Size observed, double seconds) {
        if (!observed.first || !observed.second) {
            candidate_ = {};
            return {};
        }
        if (candidate_ != observed || seconds < since_) {
            candidate_ = observed;
            since_ = seconds;
            return {};
        }
        if (candidate_ == applied_ || seconds - since_ < .20) return {};
        return candidate_;
    }

    void applied(Size size) { applied_ = size; }

private:
    Size candidate_ = {};
    Size applied_ = {};
    double since_ = 0;
};
} // namespace boxedvn
