#!/usr/bin/env python3
"""Generate placeholder PNG artwork (launcher icons, TV banner, web icons).

The PNG files are intentionally not committed to the repository; CI and
local builds regenerate them with this script (Python standard library
only, no Pillow needed):

    python3 tool/generate_placeholder_images.py
"""

import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

DARK = (24, 24, 32)
LIGHT_SQUARE = (240, 217, 181)
DARK_SQUARE = (181, 136, 99)
GOLD = (212, 175, 55)


def write_png(path: Path, width: int, height: int, pixel) -> None:
    raw = bytearray()
    for y in range(height):
        raw.append(0)  # filter type: none
        for x in range(width):
            raw.extend(pixel(x, y, width, height))

    def chunk(tag: bytes, data: bytes) -> bytes:
        return (
            struct.pack(">I", len(data))
            + tag
            + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(bytes(raw), 9))
        + chunk(b"IEND", b"")
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(png)
    print(f"wrote {path.relative_to(ROOT)} ({width}x{height})")


def board_pixel(x: int, y: int, width: int, height: int):
    """Dark background, centered 8x8 checkerboard, gold frame."""
    size = min(width, height)
    board = int(size * 0.72)
    left = (width - board) // 2
    top = (height - board) // 2
    frame = max(2, size // 64)
    if left - frame <= x < left + board + frame and top - frame <= y < top + board + frame:
        if left <= x < left + board and top <= y < top + board:
            square = board / 8
            col = int((x - left) / square)
            row = int((y - top) / square)
            return LIGHT_SQUARE if (col + row) % 2 == 0 else DARK_SQUARE
        return GOLD
    return DARK


IMAGES = [
    ("android/app/src/main/res/drawable-xhdpi/banner.png", 320, 180),
    ("android/app/src/main/res/mipmap-mdpi/ic_launcher.png", 48, 48),
    ("android/app/src/main/res/mipmap-hdpi/ic_launcher.png", 72, 72),
    ("android/app/src/main/res/mipmap-xhdpi/ic_launcher.png", 96, 96),
    ("android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png", 144, 144),
    ("android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png", 192, 192),
    ("assets/banner_1280x720.png", 1280, 720),
    ("assets/icon_512.png", 512, 512),
    ("web/favicon.png", 16, 16),
    ("web/icons/Icon-192.png", 192, 192),
    ("web/icons/Icon-512.png", 512, 512),
    ("web/icons/Icon-maskable-192.png", 192, 192),
    ("web/icons/Icon-maskable-512.png", 512, 512),
]


def main() -> None:
    for relative, width, height in IMAGES:
        write_png(ROOT / relative, width, height, board_pixel)


if __name__ == "__main__":
    main()
