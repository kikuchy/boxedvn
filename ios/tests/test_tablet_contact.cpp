// BoxedVN - Pencil begin, movement and forced release, independent of UIKit. GPLv2.
#include "boxedvn_test.h"
#include "BVNTabletContact.h"

#include <vector>

namespace {
struct Sample {
    BoxedPen packet;
    int x, y, phase;
    std::uint32_t estimate;
};

std::vector<Sample> samples;
void send(const BoxedPen& packet, int x, int y, int phase, std::uint32_t estimate) {
    samples.push_back({packet, x, y, phase, estimate});
}
using Contact = BVNTabletContact<send>;
}

BOXEDVN_TEST(tablet_contact_cancellation_balances_both_streams_at_last_point) {
    samples.clear();
    Contact contact;
    contact.sample(1, {0, 100, 300, 400, 1000, 0, 1, 450, 900}, 10, 20, 1, 5);
    contact.sample(1, {0, 120, 500, 600, 2000, 0, 1, 405, 905}, 30, 40, 0, 6);
    contact.finish(130);  // overlay replaced, no touchesCancelled callback
    contact.finish(140);
    CHECK_EQ(samples.size(), 3u);
    CHECK(samples.at(0).phase == 1 && samples.at(0).packet.contact == 1 && samples.at(0).estimate == 5);
    CHECK(samples.at(1).phase == 0 && samples.at(1).packet.pressure == 2000 && samples.at(1).estimate == 6);
    const auto& up = samples.at(2);
    CHECK(up.x == 30 && up.y == 40 && up.phase == 2 && up.estimate == 0);
    CHECK(up.packet.contact == 0 && up.packet.pressure == 0 && up.packet.ms == 130);
    CHECK(up.packet.x == 500 && up.packet.y == 600 && up.packet.altitude == 405);
    CHECK(!contact.active());
}

BOXEDVN_TEST(tablet_contact_late_notifications_cannot_release_a_different_touch) {
    samples.clear();
    Contact contact;
    contact.sample(1, {}, 10, 20, 1, 0);
    contact.finish(100);
    contact.sample(2, {}, 30, 40, 1, 0);
    contact.sample(1, {}, 90, 20, 0, 0);
    contact.sample(1, {}, 90, 20, 2, 0);
    contact.finish(1, 125); // late geometry-less cancellation
    CHECK_EQ(samples.size(), 3u);
    CHECK(contact.owns(2));
    contact.sample(2, {0, 140, 700, 800, 900, 0, 1, 500, 0}, 41, 55, 2, 5);
    CHECK_EQ(samples.size(), 4u);
    CHECK(samples.at(3).x == 41 && samples.at(3).y == 55 && samples.at(3).phase == 2);
    CHECK(samples.at(3).packet.x == 700 && samples.at(3).packet.pressure == 0 && samples.at(3).estimate == 0);
    CHECK(!contact.active());
}

BOXEDVN_TEST(tablet_contact_ignores_events_without_a_delivered_begin) {
    samples.clear();
    Contact contact;
    contact.sample(1, {}, 10, 20, 0, 0);
    contact.sample(1, {}, 90, 20, 2, 0);
    contact.finish(1, 100);
    CHECK(samples.empty());
    CHECK(!contact.active());
}

BOXEDVN_TEST(tablet_contact_with_no_guest_geometry_releases_only_the_owner) {
    samples.clear();
    Contact contact;
    contact.sample(9, {0, 52, 200, 300, 500, 0, 1, 500, 0}, 13, 29, 1, 10);
    contact.finish(8, 75);
    CHECK(contact.owns(9));
    contact.finish(9, 83);
    CHECK_EQ(samples.size(), 2u);
    const auto& up = samples.at(1);
    CHECK(up.phase == 2 && up.x == 13 && up.y == 29);
    CHECK(up.packet.ms == 83 && up.packet.contact == 0 && up.packet.pressure == 0);
    CHECK(!contact.active());
}
