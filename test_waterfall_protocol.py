import struct
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent / "tools"))
from spectrum_test import ascii_crc8, crc16_ccitt_false
from waterfall_test import overlay_frame, scale_frame, waterfall_line


def decode_cobs(data):
    output = bytearray()
    offset = 0
    while offset < len(data):
        code = data[offset]
        if not code or offset + code > len(data) + 1:
            raise ValueError("invalid COBS")
        offset += 1
        output.extend(data[offset:offset + code - 1])
        offset += code - 1
        if code != 255 and offset < len(data):
            output.append(0)
    return bytes(output)


class WaterfallProtocolTest(unittest.TestCase):
    def test_complete_line_roundtrip(self):
        samples = bytes(i & 255 for i in range(1152))
        frame = waterfall_line(0x1234, 0x12345678, samples)
        self.assertEqual(frame[0], 0)
        self.assertEqual(frame[-1], 0)
        self.assertLessEqual(len(frame), 1173)
        packet = decode_cobs(frame[1:-1])
        self.assertEqual(struct.unpack_from("<BBHHIH", packet),
                         (1, 0x11, 1158, 0x1234, 0x12345678, 1152))
        self.assertEqual(packet[12:-2], samples)
        self.assertEqual(struct.unpack_from("<H", packet, len(packet) - 2)[0],
                         crc16_ccitt_false(packet[:-2]))
        with self.assertRaises(ValueError):
            waterfall_line(0, 0, bytes(1151))

    def test_control_vectors(self):
        self.assertEqual(overlay_frame(.5, -.25, 1.25, 80).hex(),
                         "a501110e0f500080000000c0ffff0040010043")
        frame = scale_frame(1, ("14.100 MHz", "14.200 MHz", "14.300 MHz"))
        self.assertEqual(len(frame), 60)
        self.assertEqual(frame[-1], ascii_crc8(frame[1:-1]))
        with self.assertRaises(ValueError):
            scale_frame(1, ("x" * 17, "", ""))


if __name__ == "__main__":
    unittest.main()
