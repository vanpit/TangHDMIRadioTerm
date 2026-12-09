import unittest

from tools.status_panel_test import config_a, config_b, config_c, status_panel_frame


class StatusPanelFrameTest(unittest.TestCase):
    def test_examples_are_valid(self):
        for objects in (config_a(), config_b(), config_c(), []):
            frame = status_panel_frame(objects)
            self.assertEqual(frame[0], 0)
            self.assertEqual(frame[-1], 0)

    def test_rejects_invalid_and_overlapping_objects(self):
        valid = (0, 20, 20, 1, bytes([1, 2, 3]), "AB")
        invalid = [
            [valid, valid],
            [valid, (1, 25, 20, 1, bytes([1, 2, 3]), "A")],
            [(16, 20, 20, 1, bytes([1, 2, 3]), "A")],
            [(0, 1280, 20, 1, bytes([1, 2, 3]), "A")],
            [(0, 20, 20, 5, bytes([1, 2, 3]), "A")],
            [(0, 20, 20, 1, bytes([1, 2, 3]), "\n")],
        ]
        for objects in invalid:
            with self.subTest(objects=objects), self.assertRaises(ValueError):
                status_panel_frame(objects)

    def test_same_x_different_y_is_valid(self):
        status_panel_frame([
            (0, 20, 20, 2, bytes([1, 2, 3]), "A"),
            (1, 20, 34, 2, bytes([4, 5, 6]), "B"),
        ])


if __name__ == "__main__":
    unittest.main()
