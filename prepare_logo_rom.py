import re
from pathlib import Path


def prepare(root):
    root = Path(root)
    size_text = (root / "logo_size.vh").read_text(encoding="ascii")
    match = re.fullmatch(
        r"\s*localparam\s+integer\s+LOGO_ROM_WORDS\s*=\s*(\d+)\s*;\s*",
        size_text,
    )
    if not match:
        raise ValueError("Invalid logo_size.vh")
    count = int(match.group(1))
    lines = (root / "logo.mem").read_text(encoding="ascii").splitlines()
    if not 1 <= count <= 65536 or len(lines) != count:
        raise ValueError("logo.mem length does not match logo_size.vh")
    if any(not re.fullmatch(r"[0-9a-fA-F]{1,4}", line) for line in lines):
        raise ValueError("logo.mem must contain one 16-bit hexadecimal word per line")
    words = [int(line, 16) for line in lines]
    if count > 36864:
        return

    output = root / "build"
    output.mkdir(exist_ok=True)
    main = words[:32768] + [0] * max(0, 32768 - count)
    tail = words[32768:] + [0] * (36864 - max(32768, count))
    (output / "logo_main.mem").write_bytes(
        "".join(f"{word:04x}\n" for word in main).encode("ascii")
    )
    for nibble in range(4):
        (output / f"logo_tail{nibble}.mem").write_bytes(
            "".join(f"{(word >> (4 * nibble)) & 15:x}\n" for word in tail).encode("ascii")
        )


if __name__ == "__main__":
    prepare(Path(__file__).resolve().parent)
