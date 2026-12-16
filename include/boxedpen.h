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

// Single active tablet per session. UIKit only takes a short queue lock;
// it never waits for the guest to consume a record.
class PenQueue {
    static constexpr uint32_t capacity = 512;
    struct Sample {
        BoxedPen p;
        uint32_t estimate;
    };
    std::mutex lock;
    Sample records[capacity]{};
    uint32_t head = 0, pending = 0, serial = 0;
    bool deliveredContact = false;

    Sample& at(uint32_t i) { return records[(head + i) % capacity]; }

    void drop(uint32_t i) {
        // Shift the shorter side of the ring. The sample's estimate stays
        // with its coordinates and serial while it is moved.
        if (i < pending / 2) {
            for (; i; --i) at(i) = at(i - 1);
            head = (head + 1) % capacity;
        } else {
            for (; i + 1 < pending; ++i) at(i) = at(i + 1);
        }
        --pending;
    }

    void makeRoom(bool incomingContact) {
        // Drop the oldest redundant motion before dropping a transition.
        // Look on both sides of a sample so the last point of a stroke and
        // both pen-up/down events survive a burst of coalesced motion.
        bool previous = deliveredContact;
        for (uint32_t i = 0; i < pending; ++i) {
            const bool contact = at(i).p.contact;
            const bool following = i + 1 < pending ? at(i + 1).p.contact != 0 : incomingContact;
            if (previous == contact && contact == following) {
                drop(i);
                return;
            }
            previous = contact;
        }
        // If every record is a boundary, a finite queue must still discard
        // something. Keep the newest input, including any final release.
        drop(0);
    }
public:
    void push(BoxedPen p, uint32_t estimate = 0) {
        std::lock_guard guard(lock);
        if (pending == capacity) makeRoom(p.contact);
        p.serial = ++serial;
        at(pending++) = {p, estimate};
    }
    // Refine only samples still waiting for the guest. Never replay a stroke.
    void correct(uint32_t estimate, uint32_t pressure) {
        if (!estimate) return;
        std::lock_guard guard(lock);
        for (uint32_t i = pending; i; --i) {
            auto& sample = at(i - 1);
            if (sample.estimate == estimate && sample.p.contact) {
                sample.p.pressure = pressure;
                sample.estimate = 0;
                break;
            }
        }
    }
    bool pop(BoxedPen& p) {
        std::lock_guard guard(lock);
        if (!pending) return false;
        p = at(0).p;
        deliveredContact = p.contact;
        head = (head + 1) % capacity;
        --pending;
        return true;
    }
    void reset() {
        std::lock_guard guard(lock);
        head = pending = serial = 0;
        deliveredContact = false;
    }
};
inline PenQueue boxedPen;
#endif
