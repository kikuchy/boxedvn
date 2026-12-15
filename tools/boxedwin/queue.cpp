#include "patterns.h"
#include <cassert>
int main() {
    BoxedPen p;
    for (unsigned i=0; i<1024; ++i) boxedPen.push(pattern(i%512));
    for (unsigned i=0; i<512; ++i) {
        assert(boxedPen.pop(p));
        auto e = pattern(i);
        assert(p.serial==513+i && p.x==e.x && p.pressure==e.pressure &&
               p.ms==e.ms && p.contact==e.contact && p.azimuth==1800);
    }
    assert(!boxedPen.pop(p));
}
