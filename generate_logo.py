import argparse
from pathlib import Path

from PIL import Image, ImageOps


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("image", type=Path)
    args = parser.parse_args()

    image = Image.open(args.image).convert("RGBA")
    background = Image.new("RGBA", image.size, (0, 0, 0, 255))
    background.alpha_composite(image)
    image = background.convert("RGB")
    def canvas_for(size):
        resized = ImageOps.contain(image, (size, size), Image.Resampling.LANCZOS)
        canvas = Image.new("RGB", (size, size))
        canvas.paste(resized, ((size - resized.width) // 2,
                               (size - resized.height) // 2))
        return canvas

    center = canvas_for(600).quantize(
        colors=64, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE
    )
    corner = canvas_for(150).quantize(palette=center, dither=Image.Dither.NONE)
    palette = center.getpalette()
    palette.extend([0] * max(0, 192 - len(palette)))

    rows = []
    runs = []
    for indexed, size in ((center, 600), (corner, 150)):
        pixels = list(indexed.get_flattened_data())
        for y in range(size):
            rows.append(750 + len(runs))
            line = pixels[y * size:(y + 1) * size]
            start = 0
            while start < size:
                end = start + 1
                while end < size and line[end] == line[start]:
                    end += 1
                runs.append(((end - start) << 6) | line[start])
                start = end
    words = rows + runs
    if len(words) > 65536:
        raise ValueError("Logo contains too many runs for 16-bit addresses")

    root = Path(__file__).resolve().parent
    (root / "logo.mem").write_text(
        "".join(f"{word:04x}\n" for word in words),
        encoding="ascii"
    )
    (root / "logo_size.vh").write_text(
        f"localparam integer LOGO_ROM_WORDS = {len(words)};\n",
        encoding="ascii"
    )
    (root / "palette.mem").write_text(
        "".join(
            f"{palette[i]:02x}{palette[i + 1]:02x}{palette[i + 2]:02x}\n"
            for i in range(0, 192, 3)
        ),
        encoding="ascii",
    )


if __name__ == "__main__":
    main()
