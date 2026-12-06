#!/usr/bin/env python3
import argparse
import math
import struct
import sys
import time

try:
    import serial
except ImportError:
    serial = None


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


def crc16_ccitt_false(data):
    crc = 0xFFFF
    for value in data:
        crc ^= value << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) & 0xFFFF if crc & 0x8000 else (crc << 1) & 0xFFFF
    return crc


def spectrum_packet(amplitudes, sequence):
    if len(amplitudes) != 1024:
        raise ValueError("spectrum requires exactly 1024 amplitudes")
    packet = struct.pack("<BBH", 1, 1, 1024)
    packet += struct.pack("<H", sequence & 0xffff)
    packet += bytes(amplitudes)
    packet += struct.pack("<H", crc16_ccitt_false(packet))
    return b"\x00" + cobs_encode(packet) + b"\x00"


def ascii_crc8(data):
    crc = 0
    for value in data:
        crc ^= value
        for _ in range(8):
            crc = ((crc << 1) ^ 0x07) & 0xff if crc & 0x80 else (crc << 1) & 0xff
    return crc


def ascii_frame(command, payload=b""):
    body = bytes((1, command)) + bytes((len(payload),)) + payload
    return bytes((0xA5,)) + body + bytes((ascii_crc8(body),))


class TestSender:
    COMMANDS = {
        0x01: "set callsign",
        0x02: "set frequency",
        0x03: "clear entries / show logo",
        0x07: "set alert",
        0x0A: "spectrum visibility",
        0x0B: "frequency range",
        0x0C: "passband",
        0x0D: "notch",
        0x0E: "contour",
        0x0F: "filter text",
    }

    def __init__(self, port):
        self.port = port
        self.ascii_frames = 0
        self.binary_packets = 0
        self.errors = 0

    def _write(self, data, description, binary=False):
        try:
            written = self.port.write(data)
            if written != len(data):
                raise IOError("short UART write: {}/{} bytes".format(written, len(data)))
            self.port.flush()
        except Exception as exc:
            self.errors += 1
            print("UART transmission error ({}): {}".format(description, exc), file=sys.stderr)
            raise
        if binary:
            self.binary_packets += 1
            print("Binary packet {} sent ({} bytes)".format(self.binary_packets, len(data)))
        else:
            self.ascii_frames += 1
            print("ASCII {}: {}".format(description, data.hex(" ").upper()))

    def ascii(self, command, payload=b""):
        label = self.COMMANDS.get(command, "command 0x{:02X}".format(command))
        self._write(ascii_frame(command, payload), label)

    def spectrum(self, amplitudes, sequence):
        self._write(spectrum_packet(amplitudes, sequence),
                    "spectrum sequence {}".format(sequence), binary=True)

    def summary(self):
        print("Transmission summary: {} ASCII frames, {} binary packets, {} errors".format(
            self.ascii_frames, self.binary_packets, self.errors))


def send_normal_screen(sender, frequency=b"14.193.500", alert=b"TEST ALERT"):
    sender.ascii(0x01, b"TEST")
    sender.ascii(0x02, frequency)
    if alert:
        sender.ascii(0x07, alert)


def set_spectrum_visibility(sender, enabled):
    sender.ascii(0x0A, bytes((1 if enabled else 0,)))


def configure_filters(sender):
    sender.ascii(0x0B, struct.pack("<HH", 0, 4000))
    sender.ascii(0x0C, bytes((1,)) + struct.pack("<HH", 300, 700))
    sender.ascii(0x0D, bytes((1,)) + struct.pack("<HH", 512, 516))
    sender.ascii(0x0E, bytes((1,)) + struct.pack("<HH", 512, 64))
    texts = ("3.0 kHz", "0 Hz", "1950 Hz", "SOFT")
    payload = bytearray()
    for text in texts:
        raw = text.encode("ascii")[:16]
        payload.append(len(raw))
        payload.extend(raw.ljust(16, b" "))
    sender.ascii(0x0F, bytes(payload))


def keep_screen_ready(sender):
    send_normal_screen(sender)
    configure_filters(sender)
    set_spectrum_visibility(sender, True)


def run_test_a(sender):
    print("Test A: existing ASCII callsign, frequency and alert commands")
    send_normal_screen(sender)


def run_test_b(sender, duration):
    print("Test B: normal screen; alternate spectrum visibility without binary packets")
    send_normal_screen(sender, alert=b"")
    deadline = time.monotonic() + duration
    phase_duration = min(1.5, max(0.1, duration / 4))
    enabled = True
    while time.monotonic() < deadline:
        set_spectrum_visibility(sender, enabled)
        enabled = not enabled
        time.sleep(min(phase_duration, max(0, deadline - time.monotonic())))


def run_test_c(sender):
    print("Test C: ASCII-only passband, notch, contour and filter text")
    send_normal_screen(sender)
    configure_filters(sender)
    set_spectrum_visibility(sender, True)


def run_test_d(sender, mode):
    print("Test D: one valid binary spectrum packet")
    keep_screen_ready(sender)
    sender.spectrum(generate(mode, 0), 0)


def run_test_e(sender, mode, duration, fps):
    print("Test E: animated spectrum at {} FPS with periodic screen updates".format(fps))
    keep_screen_ready(sender)
    frame_period = 1.0 / fps
    update_interval = max(1, int(round(fps)))
    start = time.monotonic()
    sequence = 0
    while time.monotonic() - start < duration:
        frame_start = time.monotonic()
        if sequence and sequence % update_interval == 0:
            frequency = "14.193.{:03d}".format((sequence // update_interval) % 1000).encode("ascii")
            alert = "TEST TX {}".format(sequence // update_interval).encode("ascii")
            sender.ascii(0x02, frequency)
            sender.ascii(0x07, alert)
        sender.spectrum(generate(mode, sequence), sequence)
        sequence += 1
        time.sleep(max(0, frame_period - (time.monotonic() - frame_start)))


def run_test_f(sender, duration):
    print("Test F: logo/normal modes with spectrum visibility on and off")
    phase_duration = max(0.2, duration / 6.0)
    send_normal_screen(sender, alert=b"")
    set_spectrum_visibility(sender, True)
    print("  normal screen, spectrum on")
    time.sleep(phase_duration)

    sender.ascii(0x03)
    print("  logo, spectrum on (section must remain hidden)")
    time.sleep(phase_duration)

    set_spectrum_visibility(sender, False)
    print("  logo, spectrum off")
    time.sleep(phase_duration)

    set_spectrum_visibility(sender, True)
    print("  logo, spectrum on again (section must remain hidden)")
    time.sleep(phase_duration)

    send_normal_screen(sender, alert=b"")
    set_spectrum_visibility(sender, False)
    print("  normal screen, spectrum off")
    time.sleep(phase_duration)

    set_spectrum_visibility(sender, True)
    print("  normal screen, spectrum on")
    time.sleep(phase_duration)


def generate(mode, frame_index, width=1024):
    values = [0] * width
    if mode == "single":
        pos = width // 2
        for i in range(width):
            values[i] = max(0, 255 - abs(i - pos) * 18)
    elif mode == "peaks":
        for pos, amp in ((150, 180), (420, 220), (650, 140), (900, 210)):
            for i in range(width):
                values[i] = max(values[i], max(0, amp - abs(i - pos) * 8))
    elif mode == "moving":
        pos = int((frame_index % 600) * (width - 1) / 599)
        for i in range(width):
            values[i] = max(0, 255 - abs(i - pos) * 10)
    elif mode == "ssb":
        for i in range(width):
            base = 20 + 35 * math.exp(-((i - 640) / 180) ** 2)
            voice = 120 * math.exp(-((i - (620 + (frame_index % 80))) / 35) ** 2)
            values[i] = min(255, int(base + voice))
    elif mode == "notch":
        pos = 512
        for i in range(width):
            values[i] = min(255, int(40 + 180 * math.exp(-((i - 300) / 170) ** 2)))
            if pos - 20 <= i <= pos + 20:
                values[i] = max(0, values[i] - 180)
    elif mode == "zero":
        pass
    elif mode in ("mixed", "continuous", "stop"):
        pos = width // 2
        for i in range(width):
            values[i] = max(0, 180 - abs(i - pos) * 5)
    return values


def main():
    parser = argparse.ArgumentParser(description="Send spectrum test frames to the Tang HDMI radio")
    parser.add_argument("port", help="COM port")
    parser.add_argument("--test", required=True, choices=list("ABCDEF"),
                        help="hardware test: A=legacy ASCII, B=visibility, C=filters, "
                             "D=one packet, E=continuous, F=logo visibility")
    parser.add_argument("--fps", type=float, default=30)
    parser.add_argument("--mode", choices=["single", "peaks", "moving", "ssb", "notch", "zero"],
                        default="single")
    parser.add_argument("--duration", type=float, default=10)
    args = parser.parse_args()
    if args.duration <= 0:
        parser.error("--duration must be greater than zero")
    if args.fps <= 0:
        parser.error("--fps must be greater than zero")
    if args.test == "E" and args.fps > 100:
        parser.error("--fps must not exceed 100")
    if serial is None:
        parser.error("pyserial is required: python -m pip install pyserial")
    port = None
    sender = None
    try:
        port = serial.Serial(
            args.port,
            3000000,
            bytesize=serial.EIGHTBITS,
            parity=serial.PARITY_NONE,
            stopbits=serial.STOPBITS_ONE,
            timeout=0.1,
            write_timeout=1,
            xonxoff=False,
            rtscts=False,
            dsrdtr=False,
        )
        print("Opened {} at 3000000 baud, 8N1, no flow control".format(args.port))
        sender = TestSender(port)
        if args.test == "A":
            run_test_a(sender)
        elif args.test == "B":
            run_test_b(sender, args.duration)
        elif args.test == "C":
            run_test_c(sender)
        elif args.test == "D":
            run_test_d(sender, args.mode)
        elif args.test == "E":
            run_test_e(sender, args.mode, args.duration, args.fps)
        else:
            run_test_f(sender, args.duration)
    finally:
        if port is not None:
            port.close()
        if sender is not None:
            sender.summary()


if __name__ == "__main__":
    main()
