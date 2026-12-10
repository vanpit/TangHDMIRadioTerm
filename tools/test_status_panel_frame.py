import sys
import unittest
from unittest import mock

from tools.status_panel_test import config_a, config_b, config_c, main, status_panel_frame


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

    def test_callsign_is_sent_before_each_test_configuration(self):
        examples = {
            "A": [status_panel_frame(config_a())],
            "B": [status_panel_frame(config_b())],
            "C": [status_panel_frame(config_c())],
            "D": [status_panel_frame([], False)],
            "E": [status_panel_frame(config_a()), status_panel_frame(config_b(), sequence=1)],
        }
        for test, frames in examples.items():
            with self.subTest(test=test):
                serial = mock.MagicMock()
                port = serial.Serial.return_value.__enter__.return_value
                port.write.side_effect = len
                args = ["status_panel_test.py", "COM1", "--test", test, "--duration", "1"]
                with mock.patch.dict(sys.modules, {"serial": serial}), \
                     mock.patch.object(sys, "argv", args), \
                     mock.patch("tools.status_panel_test.time.monotonic", side_effect=[0, 0, 2]), \
                     mock.patch("tools.status_panel_test.time.sleep"):
                    main()
                self.assertEqual(
                    [call.args[0] for call in port.write.call_args_list],
                    [bytes.fromhex("a5 01 01 04 54 45 53 54 03")] + frames,
                )


if __name__ == "__main__":
    unittest.main()
