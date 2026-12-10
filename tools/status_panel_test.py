#!/usr/bin/env python3
import argparse
import struct
import time

if __package__:
    from .spectrum_test import ascii_frame
else:
    from spectrum_test import ascii_frame


def crc16_ccitt_false(data):
    crc = 0xFFFF
    for value in data:
        crc ^= value << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) & 0xFFFF if crc & 0x8000 else (crc << 1) & 0xFFFF
    return crc


def cobs_encode(data):
    out = bytearray()
    code_index = 0
    out.append(0)
    code = 1
    for value in data:
        if value == 0:
            out[code_index] = code
            code_index = len(out)
            out.append(0)
            code = 1
        else:
            out.append(value)
            code += 1
            if code == 0xFF:
                out[code_index] = code
                code_index = len(out)
                out.append(0)
                code = 1
    out[code_index] = code
    return bytes(out)


def status_panel_frame(objects, visible=True, sequence=0):
    if len(objects) > 16:
        raise ValueError("status panel supports at most 16 objects")
    if not 0 <= sequence <= 0xFFFF:
        raise ValueError("sequence must be in 0..65535")
    payload = bytearray([1, 1 if visible else 0, len(objects), 0])
    ids = set()
    rectangles = []
    for object_id, x, y, scale, color, text in objects:
        if not 0 <= object_id < 16 or object_id in ids:
            raise ValueError("object IDs must be unique and in 0..15")
        ids.add(object_id)
        if not (0 <= x < 1280 and 0 <= y < 720):
            raise ValueError("status object coordinates are outside 1280x720")
        if scale not in (1, 2, 3, 4, 6, 8):
            raise ValueError("unsupported font scale")
        if len(color) != 3:
            raise ValueError("color must contain three RGB bytes")
        text_bytes = text.encode("ascii")
        if len(text_bytes) > 16:
            raise ValueError("status text exceeds 16 characters")
        if any(value < 0x20 or value > 0x7E for value in text_bytes):
            raise ValueError("status text must be printable ASCII")
        right, bottom = x + 6 * scale * len(text_bytes), y + 7 * scale
        if text_bytes:
            for other_x, other_y, other_right, other_bottom in rectangles:
                if x < other_right and other_x < right and y < other_bottom and other_y < bottom:
                    raise ValueError("visible status text rectangles overlap")
            rectangles.append((x, y, right, bottom))
        payload.append(object_id)
        payload.extend(struct.pack("<HH", x, y))
        payload.append(scale)
        payload.extend(color)
        payload.append(1)
        payload.append(len(text_bytes))
        payload.extend(text_bytes.ljust(16, b" "))
    packet = struct.pack("<BBHH", 1, 0x20, len(payload), sequence) + payload
    packet += struct.pack("<H", crc16_ccitt_false(packet))
    return b"\x00" + cobs_encode(packet) + b"\x00"


def config_a():
    return [
        (0, 16, 24, 2, bytes([200, 200, 200]), "TX POWER"),
        (1, 16, 74, 2, bytes([64, 128, 255]), "50 W"),
        (2, 196, 24, 2, bytes([200, 200, 200]), "MODE"),
        (3, 196, 74, 2, bytes([64, 128, 255]), "LSB"),
        (4, 330, 24, 2, bytes([200, 200, 200]), "DNR"),
        (5, 330, 74, 2, bytes([64, 128, 255]), "8"),
        (6, 430, 24, 2, bytes([200, 200, 200]), "PROC"),
        (7, 430, 74, 2, bytes([64, 128, 255]), "OFF"),
        (8, 530, 24, 2, bytes([200, 200, 200]), "MIC GAIN"),
        (9, 530, 74, 2, bytes([64, 128, 255]), "45"),
    ]


def config_b():
    names = ["TX POWER", "MODE", "DNR", "PROC", "MIC GAIN", "NB", "TEMP", "VDD"]
    values = ["100 W", "USB", "10", "25", "45", "OFF", "42 C", "13.8 V"]
    objects = []
    for i in range(8):
        x = 16 + i * 128
        objects.append((i * 2, x, 24, 1, bytes([200, 200, 200]), names[i]))
        objects.append((i * 2 + 1, x, 58, 2, bytes([64, 128, 255]), values[i]))
    return objects


def config_c():
    return [
        (0, 16, 24, 4, bytes([200, 200, 200]), "TX POWER"),
        (1, 16, 74, 4, bytes([64, 128, 255]), "25 W"),
        (2, 360, 24, 4, bytes([200, 200, 200]), "MODE"),
        (3, 360, 74, 4, bytes([64, 128, 255]), "USB"),
        (4, 700, 24, 4, bytes([200, 200, 200]), "DNR"),
        (5, 700, 74, 4, bytes([64, 128, 255]), "OFF"),
    ]


def send(port, frame):
    written = port.write(frame)
    if written != len(frame):
        raise OSError("short UART write: {} of {}".format(written, len(frame)))
    port.flush()


def main():
    parser = argparse.ArgumentParser(description="Send universal HDMI status-panel frames")
    parser.add_argument("port", help="UART COM port")
    parser.add_argument("--baud", type=int, default=3000000)
    parser.add_argument("--test", choices=["A", "B", "C", "D", "E"], default="A")
    parser.add_argument("--duration", type=float, default=10)
    args = parser.parse_args()
    try:
        import serial
    except ImportError:
        raise SystemExit("Install pyserial")

    with serial.Serial(args.port, args.baud, bytesize=8, parity="N", stopbits=1,
                       timeout=1, write_timeout=1) as port:
        send(port, ascii_frame(0x01, b"TEST"))
        sequence = 0
        if args.test == "A":
            send(port, status_panel_frame(config_a(), True, sequence))
        elif args.test == "B":
            send(port, status_panel_frame(config_b(), True, sequence))
        elif args.test == "C":
            send(port, status_panel_frame(config_c(), True, sequence))
        elif args.test == "D":
            send(port, status_panel_frame([], False, sequence))
        else:
            start = time.monotonic()
            while time.monotonic() - start < args.duration:
                send(port, status_panel_frame(config_a(), True, sequence))
                time.sleep(0.5)
                send(port, status_panel_frame(config_b(), True, sequence + 1))
                time.sleep(0.5)
                sequence = (sequence + 2) & 0xFFFF


if __name__ == "__main__":
    main()
