"""Deterministic negative controls: packets alone do not prove mouse delivery."""
import unittest

from sai_order import DOWN, UP, correlate, trace_totals


def packet(tag, seq, serial, xy, contact, when):
    return dict(tag=tag, seq=seq, a=serial, b=round(xy[0] * 65535 / 1023),
                c=round(xy[1] * 65535 / 767), d=contact, e=0, f=0, when=when)


def mouse(seq, message, xy, when):
    return dict(tag="m", seq=seq, a=message, b=xy[0], c=xy[1],
                d=when, e=xy[0], f=xy[1], when=when)


class SaiOrder(unittest.TestCase):
    def test_full_win_tab_stream_does_not_fill_missing_mouse_messages(self):
        cells = [{"cell": "r1c1", "x": 457, "y": 186, "problems": []},
                 {"cell": "r1c2", "x": 482, "y": 186, "problems": ["blank"]}]
        events = [
            mouse(0, DOWN, (457, 186), 10),
            packet("p", 1, 3, (457, 186), True, 11),
            packet("g", 2, 3, (457, 186), True, 12),
            mouse(3, UP, (471, 186), 30),
            packet("p", 4, 11, (471, 186), False, 32),
            packet("g", 5, 11, (471, 186), False, 34),
            packet("p", 6, 15, (482, 186), True, 42),
            packet("g", 7, 15, (482, 186), True, 43),
            packet("p", 8, 23, (496, 186), False, 61),
            packet("g", 9, 23, (496, 186), False, 62),
            mouse(10, UP, (496, 186), 63),
        ]
        drawn, failed = correlate(cells, events)
        self.assertEqual(trace_totals(events), {"p": 4, "t": 0, "g": 4})
        self.assertEqual(drawn["read_serials"], [3, 11])
        self.assertEqual(drawn["mouse_messages"], [DOWN, UP])
        self.assertEqual(drawn["read_minus_mouse_ms"], [2, 4])
        self.assertEqual(failed["image_problems"], ["blank"])
        self.assertEqual(failed["tablet_serials"], [15, 23])
        self.assertEqual(failed["read_serials"], [15, 23])
        self.assertEqual(failed["mouse_messages"], [None, UP])
        self.assertEqual(failed["read_minus_mouse_ms"], [None, -1])

    def test_late_pen_read_is_reported_with_tick_wrap(self):
        cell = {"cell": "r1c1", "x": 457, "y": 186, "problems": ["partial", "border"]}
        events = [mouse(0, DOWN, (457, 186), 0xfffffff0),
                  mouse(1, UP, (471, 186), 2),
                  packet("g", 2, 3, (457, 186), True, 10)]
        row, = correlate([cell], events)
        self.assertEqual(row["read_minus_mouse_ms"], [26, None])
        self.assertTrue(row["pen_down_read_after_mouse_up"])


if __name__ == "__main__":
    unittest.main()
