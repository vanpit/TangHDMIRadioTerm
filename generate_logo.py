import argparse
from pathlib import Path

from PIL import Image


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("image", type=Path)
    args = parser.parse_args()

    image = Image.open(args.image).convert("RGBA")
    background = Image.new("RGBA", image.size, (0, 0, 0, 255))
    background.alpha_composite(image)
    image = background.convert("RGB")
    image.thumbnail((240, 240), Image.Resampling.LANCZOS)
    canvas = Image.new("RGB", (240, 240))
    canvas.paste(image, ((240 - image.width) // 2, (240 - image.height) // 2))
    indexed = canvas.quantize(colors=64, method=Image.Quantize.MEDIANCUT,
                              dither=Image.Dither.NONE)
    palette = indexed.getpalette()
    root = Path(__file__).resolve().parent
    (root / "logo.mem").write_text(
        "".join(f"{pixel:02x}\n" for pixel in indexed.get_flattened_data()),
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
