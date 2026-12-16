#include <boxedpen.h>
#include <cassert>
#include <vector>
namespace {
BoxedPen sample(uint32_t sequence, bool contact) {
    return {0, sequence, sequence, 32768, contact ? 2048u : 0u, contact, 1, 450, 1800};
}
void noOverflow() {
    PenQueue queue;
    for (uint32_t i=1; i<=512; ++i) queue.push(sample(i, i%4!=0));
    BoxedPen p;
    for (uint32_t i=1; i<=512; ++i) {
        assert(queue.pop(p));
        assert(p.serial==i && p.ms==i && p.x==i && p.contact==(i%4!=0) && p.azimuth==1800);
    }
    assert(!queue.pop(p));
    queue.reset();
    queue.push(sample(1,true));
    assert(queue.pop(p) && p.serial==1);
}
void preferSkippingMotionToMergingStrokes() {
    PenQueue queue;
    // A guest that has already seen pen-down stalls while UIKit delivers
    // one more sample, pen-up, and a new stroke with many motion samples.
    queue.push(sample(1,true));
    BoxedPen p;
    assert(queue.pop(p) && p.contact);
    queue.push(sample(2,true));
    queue.push(sample(3,false));
    queue.push(sample(4,true));
    for (uint32_t i=5; i<605; ++i) queue.push(sample(i,true), i);
    queue.correct(604,1234);
    queue.push(sample(605,false));
    std::vector<uint32_t> edges;
    bool down=true;
    uint32_t sequence=1,count=0;
    while (queue.pop(p)) {
        assert(p.serial>sequence);
        sequence=p.serial;
        ++count;
        if (p.contact!=down) {
            down=p.contact;
            edges.push_back(p.serial);
        }
        if (p.serial==604) assert(p.pressure==1234);
    }
    assert(count==512 && sequence==605);
    const std::vector<uint32_t> expected{3,4,605};
    assert(edges==expected);
}
void manyEdgesFallback() {
    PenQueue queue;
    // With nothing but edges an overloaded bounded queue cannot retain
    // every sample. Keep the newest records instead of losing final up.
    for (uint32_t i=1; i<=1024; ++i) queue.push(sample(i,i%2==1));
    BoxedPen p;
    for (uint32_t i=513; i<=1024; ++i) {
        assert(queue.pop(p) && p.serial==i && p.contact==(i%2==1));
    }
    assert(!queue.pop(p));
}
}
int main() {
    noOverflow();
    preferSkippingMotionToMergingStrokes();
    manyEdgesFallback();
}
