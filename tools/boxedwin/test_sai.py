"""Negative controls for the SAI image checks; no SAI or Wine required."""
import unittest

from PIL import Image, ImageDraw

from sai import PRESSURE, cell, grid_count, grid_missing, grid_results, pressure_pass, pressure_widths


class SaiImages(unittest.TestCase):
    def test_pressure(self):
        im = Image.new("RGB", (1024, 768), "white")
        draw = ImageDraw.Draw(im)
        self.assertFalse(pressure_pass(pressure_widths(im)))
        for key, y in PRESSURE:
            draw.line((485, y, 666, y), fill="black", width=25)
        self.assertFalse(pressure_pass(pressure_widths(im)))  # mouse fallback
        for key, y in PRESSURE:
            if key == "F6":
                draw.rectangle((475, y - 15, 680, y + 15), fill="white")
                draw.line((485, y, 666, y), fill=(179, 179, 179), width=14)
        self.assertTrue(pressure_pass(pressure_widths(im)))
        draw.line((580, 200, 580, 230), fill="white")
        self.assertFalse(pressure_pass(pressure_widths(im)))  # gap

    def test_separate_strokes(self):
        im = Image.new("RGB", (1024, 768), "white")
        draw = ImageDraw.Draw(im)
        for i in range(99):
            x, y = cell(i)
            draw.line((x, y, x + 14, y), fill="black", width=5)
        x, y = cell(99)
        draw.ellipse((x - 2, y - 2, x + 2, y + 2), fill="black")
        self.assertEqual(grid_missing(im, 100), [99])  # dot
        draw.line((x, y, x + 14, y), fill="black", width=5)
        self.assertEqual(grid_count(im, 100), 100)
        draw.line((x - 15, y, x, y), fill="black", width=3)
        self.assertEqual(grid_missing(im, 100), [98, 99])  # missing lift between two marks

    def test_reports_distinct_cell_failure_causes(self):
        im = Image.new("RGB", (1024, 768), "white")
        draw = ImageDraw.Draw(im)
        x, y = cell(1)
        draw.ellipse((x - 1, y - 1, x + 1, y + 1), fill="black")
        x, y = cell(2)
        draw.line((x, y, x + 14, y), fill="black", width=11)
        x, y = cell(3)
        draw.line((x - 4, y, x + 14, y), fill="black", width=3)
        x, y = cell(4)
        draw.line((x, y, x + 14, y), fill=(179, 179, 179), width=3)

        rows = list(grid_results(im, 5))
        self.assertEqual([row["problems"] for row in rows],
                         [["blank"], ["partial"], ["wide"], ["border"], []])
        self.assertEqual(rows[4]["widths"], [3] * 7)
        self.assertEqual([row["cell"] for row in rows], [f"r1c{i}" for i in range(1, 6)])


if __name__ == "__main__":
    unittest.main()
