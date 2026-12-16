"""Negative controls for border diagnostics; no SAI or Wine required."""
import unittest

from PIL import Image, ImageDraw

from sai import cell
from sai_border import analyze_borders


class SaiBorder(unittest.TestCase):
    def setUp(self):
        self.im = Image.new("RGB", (1024, 768), "white")
        self.draw = ImageDraw.Draw(self.im)
        for n in range(2):
            x, y = cell(n)
            self.draw.line((x, y, x + 14, y), fill="black", width=3)

    def test_disconnected_border_dot_still_fails(self):
        x, y = cell(0)
        self.draw.point((x + 19, y + 2), fill=(229, 229, 229))
        scored = analyze_borders(self.im, 2)
        self.assertEqual(scored["strict_pass"], 1)
        self.assertEqual(scored["central_coverage"], 2)
        self.assertEqual(scored["bridges"], [])
        mark, = scored["border_failures"][0]["sides"]["right"]
        self.assertEqual(mark["max_rgb"], 229)
        self.assertEqual(mark["reaches"], [])

    def test_single_extended_stroke_is_not_a_bridge(self):
        x, y = cell(1)
        self.draw.line((x - 4, y, x, y), fill="black")
        scored = analyze_borders(self.im, 2)
        left, = scored["border_failures"][0]["sides"]["left"]
        self.assertEqual(left["reaches"], ["r1c2"])
        self.assertEqual(scored["bridges"], [])

    def test_diagonal_connection_crosses_the_whitespace_between_cells(self):
        x, y = cell(0)
        self.draw.line((x + 14, y, x + 18, y + 1), fill="black")
        self.draw.point((x + 19, y + 2), fill="black")
        self.draw.line((x + 20, y + 1, x + 25, y), fill="black")
        scored = analyze_borders(self.im, 2)
        self.assertEqual(scored["strict_pass"], 0)
        self.assertEqual(scored["bridges"], [("r1c1", "r1c2")])


if __name__ == "__main__":
    unittest.main()
