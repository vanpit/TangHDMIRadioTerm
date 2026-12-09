#!/usr/bin/env python3
import argparse
import math
import struct
import time

from spectrum_test import ascii_frame, cobs_encode, crc16_ccitt_false

SAMPLES = 1152


def waterfall_line(sequence, range_id, samples):
    samples = bytes(samples)
    if len(samples) != SAMPLES:
        raise ValueError("waterfall requires exactly 1152 samples")
    payload = struct.pack("<IH", range_id, len(samples)) + samples
    packet = struct.pack("<BBHH", 1, 0x11, len(payload), sequence & 0xFFFF) + payload
    packet += struct.pack("<H", crc16_ccitt_false(packet))
    return b"\x00" + cobs_encode(packet) + b"\x00"


def scale_frame(range_id, labels):
    if len(labels) != 3:
        raise ValueError("three RF scale labels are required")
    payload = bytearray(struct.pack("<I", range_id))
    for label in labels:
        text = label.encode("ascii")
        if len(text) > 16:
            raise ValueError("RF scale label exceeds 16 characters")
        payload.append(len(text))
        payload.extend(text.ljust(16, b" "))
    return ascii_frame(0x12, bytes(payload))


def overlay_frame(center, left, right, intensity=80, flags=0x0F):
    def normalized(value):
        return int(round(value * 65536))

    return ascii_frame(0x11, struct.pack(
        "<BBiii", flags, intensity, normalized(center), normalized(left), normalized(right)
    ))


def synthetic_line(sequence):
    samples = bytearray(SAMPLES)
    for x in range(SAMPLES):
        floor = 12 + int(8 * (1 + math.sin(x * 0.07 + sequence * 0.2)))
        peak1 = max(0, 205 - abs(x - (320 + 110 * math.sin(sequence * 0.05))) * 3)
        peak2 = max(0, 165 - abs(x - (800 + 70 * math.sin(sequence * 0.035))) * 4)
        samples[x] = min(255, int(floor + peak1 + peak2))
    return samples


def main():
    parser = argparse.ArgumentParser(description="Send synthetic SDR waterfall data at 3 Mbaud.")
    parser.add_argument("port", help="UART port, e.g. COM12")
    parser.add_argument("--fps", type=int, default=20, choices=range(10, 31),
                        help="line rate from 10 to 30 per second")
    parser.add_argument("--duration", type=float, default=15, help="duration in seconds")
    args = parser.parse_args()
    if args.duration <= 0:
        parser.error("--duration must be positive")
    try:
        import serial
    except ImportError as exc:
        raise SystemExit("Install pyserial to use the UART test: python -m pip install pyserial") from exc

    with serial.Serial(args.port, 3000000, bytesize=8, parity="N", stopbits=1,
                       timeout=1, write_timeout=1) as port:
        def send(frame):
            written = port.write(frame)
            if written != len(frame):
                raise OSError("short UART write: {} of {} bytes".format(written, len(frame)))
            port.flush()

        send(ascii_frame(0x01, b"TEST"))
        send(ascii_frame(0x02, b"14.200 MHz"))
        send(scale_frame(1, ("14.100 MHz", "14.200 MHz", "14.300 MHz")))
        time.sleep(0.1)
        send(ascii_frame(0x10, b"\x01"))
        time.sleep(0.1)
        start = time.monotonic()
        sequence = 0
        while time.monotonic() - start < args.duration:
            target = start + sequence / args.fps
            time.sleep(max(0, target - time.monotonic()))
            center = 0.5 + 0.38 * math.sin(sequence * 0.035)
            half_width = 0.04 + 0.03 * (1 + math.sin(sequence * 0.05))
            send(overlay_frame(center, center - half_width, center + half_width))
            send(waterfall_line(sequence, 1, synthetic_line(sequence)))
            sequence += 1
        print("Sent {} lines at requested {:.0f} lines/s".format(sequence, args.fps))


if __name__ == "__main__":
    main()
