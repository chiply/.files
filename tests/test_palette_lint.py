"""Reading colours out of SGR, for files/.local/bin/palette-lint.

    python3 -m unittest tests/test_palette_lint.py
"""

import importlib.machinery
import importlib.util
import os
import unittest

PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "files", ".local", "bin", "palette-lint")
_loader = importlib.machinery.SourceFileLoader("palette_lint", PATH)
_spec = importlib.util.spec_from_loader("palette_lint", _loader)
lint = importlib.util.module_from_spec(_spec)
_loader.exec_module(lint)


class Colours(unittest.TestCase):
    def kinds(self, params):
        return list(lint.colours(params))

    def test_slots(self):
        self.assertEqual(self.kinds("31"), [("slot", 1)])
        self.assertEqual(self.kinds("1;97"), [("slot", 15)])
        self.assertEqual(self.kinds("44"), [("slot", 4)])
        self.assertEqual(self.kinds("38;5;8"), [("slot", 8)])

    def test_cube_and_rgb(self):
        self.assertEqual(self.kinds("38;5;214"), [("cube", 214)])
        self.assertEqual(self.kinds("48;2;255;0;16"), [("rgb", "#ff0010")])
        self.assertEqual(self.kinds("38:2:1:2:3"), [("rgb", "#010203")])

    def test_defaults_and_attributes_set_nothing(self):
        self.assertEqual(self.kinds(""), [])
        self.assertEqual(self.kinds("0;1;4;39;49"), [])

    def test_a_cube_index_is_not_read_as_an_attribute(self):
        # 38;5;31: the 31 is the index, not slot 1.
        self.assertEqual(self.kinds("38;5;31;1"), [("cube", 31)])

    def test_census(self):
        c = lint.census("\x1b[31mred\x1b[0m \x1b[38;5;200mx\x1b[38;2;1;1;1my")
        self.assertEqual(c["slot"], {1: 1})
        self.assertEqual(c["cube"], {200: 1})
        self.assertEqual(c["rgb"], {"#010101": 1})


class Static(unittest.TestCase):
    def test_patterns(self):
        self.assertTrue(lint.HEX.search("fg:#4d4d4c,bg"))
        self.assertFalse(lint.HEX.search("issue #1234567"))  # 7 digits
        self.assertTrue(lint.CUBE.search("fg=colour214"))
        self.assertFalse(lint.CUBE.search("fg=colour8"))
        self.assertTrue(lint.CUBE.search('"ansi256(23)"'))
        self.assertTrue(lint.COMMENT.match("  # the old #555555"))


if __name__ == "__main__":
    unittest.main()
