import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image, ImageDraw


class GenerateLogoTest(unittest.TestCase):
    def test_separate_sizes_share_palette_and_preserve_aspect(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            script = root / "generate_logo.py"
            script.write_bytes(Path(__file__).with_name("generate_logo.py").read_bytes())

            source = Image.new("RGBA", (600, 300))
            draw = ImageDraw.Draw(source)
            draw.rectangle((0, 0, 299, 299), fill=(255, 0, 0, 255))
            draw.rectangle((300, 0, 599, 299), fill=(0, 0, 255, 255))
            image_path = root / "source.png"
            source.save(image_path)
            subprocess.run([sys.executable, str(script), str(image_path)], check=True)

            words = [int(value, 16) for value in (root / "logo.mem").read_text().splitlines()]
            palette = [int(value, 16) for value in (root / "palette.mem").read_text().splitlines()]
            self.assertEqual(len(palette), 64)
            self.assertEqual(
                (root / "logo_size.vh").read_text(),
                f"localparam integer LOGO_ROM_WORDS = {len(words)};\n",
            )
            self.assertEqual(words[0], 750)
            self.assertLessEqual(len(words), 65536)

            def decode(row_offset, size):
                pixels = []
                for y in range(size):
                    start = words[row_offset + y]
                    end = words[row_offset + y + 1] if row_offset + y < 749 else len(words)
                    line = []
                    for run in words[start:end]:
                        length, index = divmod(run, 64)
                        self.assertGreater(length, 0)
                        self.assertLess(index, len(palette))
                        line.extend([palette[index]] * length)
                    self.assertEqual(len(line), size)
                    pixels.extend(line)
                return pixels

            for row_offset, size in ((0, 600), (600, 150)):
                pixels = decode(row_offset, size)
                self.assertEqual(pixels[0], 0x000000)
                red = pixels[(size // 2) * size + size // 4]
                blue = pixels[(size // 2) * size + size * 3 // 4]
                self.assertGreater((red >> 16) & 0xff, 250)
                self.assertLess(red & 0xffff, 0x0404)
                self.assertGreater(blue & 0xff, 250)
                self.assertLess(blue >> 8, 0x0404)

    def test_center_retains_single_pixel_detail(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            script = root / "generate_logo.py"
            script.write_bytes(Path(__file__).with_name("generate_logo.py").read_bytes())
            source = Image.new("RGB", (600, 600), "black")
            source.putpixel((101, 100), (255, 255, 255))
            image_path = root / "source.png"
            source.save(image_path)
            subprocess.run([sys.executable, str(script), str(image_path)], check=True)

            words = [int(value, 16) for value in (root / "logo.mem").read_text().splitlines()]
            palette = [int(value, 16) for value in (root / "palette.mem").read_text().splitlines()]
            row = []
            for run in words[words[100]:words[101]]:
                row.extend([palette[run & 63]] * (run >> 6))
            self.assertEqual(len(row), 600)
            self.assertEqual(row[100], 0)
            self.assertEqual(row[101], 0xffffff)
            self.assertEqual(row[102], 0)

    def test_rejects_images_with_too_many_runs(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            script = root / "generate_logo.py"
            script.write_bytes(Path(__file__).with_name("generate_logo.py").read_bytes())
            pixels = bytes(
                channel
                for y in range(600)
                for x in range(600)
                for channel in (255 if (x + y) % 2 else 0,) * 3
            )
            image_path = root / "source.png"
            Image.frombytes("RGB", (600, 600), pixels).save(image_path)
            result = subprocess.run(
                [sys.executable, str(script), str(image_path)],
                capture_output=True, text=True,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("too many runs for 16-bit addresses", result.stderr)
            self.assertFalse((root / "logo.mem").exists())


if __name__ == "__main__":
    unittest.main()
