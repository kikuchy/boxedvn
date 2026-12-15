#pragma once
#include <stdint.h>

// Private IA-32 int 80h call. EBX points to a guest record, ECX is its size.
#define BOXED_PEN_READ 0x42575001u
typedef struct {
    uint32_t serial, ms, x, y, pressure, contact, tool;
    int32_t altitude, azimuth; // tenths of a degree
} BoxedPen;
#ifdef __cplusplus
static_assert(sizeof(BoxedPen) == 36);
#include <mutex>

// Single active tablet per session. Never block UIKit waiting for a reader.
class PenQueue {
    std::mutex lock;
    BoxedPen records[512]{};
    uint32_t estimates[512]{};
    uint32_t next = 0, pending = 0;
public:
    void push(BoxedPen p, uint32_t estimate = 0) {
        std::lock_guard guard(lock);
        p.serial = next + 1;
        estimates[next % 512] = estimate;
        records[next++ % 512] = p;
        if (pending < 512) ++pending;
    }
    // Refine only samples still waiting for the guest. Never replay a stroke.
    void correct(uint32_t estimate, uint32_t pressure) {
        if (!estimate) return;
        std::lock_guard guard(lock);
        for (uint32_t i = 1; i <= pending; ++i) {
            uint32_t slot = (next - i) % 512;
            if (estimates[slot] == estimate && records[slot].contact) {
                records[slot].pressure = pressure;
                estimates[slot] = 0;
                break;
            }
        }
    }
    bool pop(BoxedPen& p) {
        std::lock_guard guard(lock);
        if (!pending) return false;
        p = records[(next - pending--) % 512];
        return true;
    }
    void reset() {
        std::lock_guard guard(lock);
        pending = next = 0;
    }
};
inline PenQueue boxedPen;
#endif
