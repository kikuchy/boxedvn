#include "BVNRuntime.h"

// Keep the frontend's capability query available without linking a JIT probe.
BVNJITReport BVNJITProbeStatus(void) {
    return {BVNJITStatusUnavailable, false, false, false,
            "IA-32 Normal CPU interpreter. No debugger required."};
}

BVNJITReport BVNJITProbeExecute(void) {
    return BVNJITProbeStatus();
}
