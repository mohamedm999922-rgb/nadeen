#!/usr/bin/env python3
"""Generate real PNG PWA icons for the maliya app using only the stdlib.

The GitHub connector used to upload files is text-only, so this script is
run inside GitHub Actions to create genuine binary PNG files in the repo.
It can also be run locally to preview the icons.
"""
import math
import struct
import zlib
from pathlib import Path

NAVY = (27, 58, 110)
TEAL = (13, 122, 110)
LIGHT_TEAL = (53, 181, 164)
GOLD = (242, 183, 5)
WHITE = (255, 255, 255)


def lerp(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def rounded_rect(x, y, x0, y0, x1, y1, r):
    cx = min(max(x, x0 + r), x1 - r)
    cy = min(max(y, y0 + r), y1 - r)
    return (x - cx) ** 2 + (y - cy) ** 2 <= r * r if (x < x0 + r or x > x1 - r or y < y0 + r or y > y1 - r) else (x0 <= x <= x1 and y0 <= y <= y1)


def dist_to_segment(px, py, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)))
    return math.hypot(px - (ax + t * dx), py - (ay + t * dy))


def pixel(u, v, maskable):
    """u, v in [0, 1]. Returns an RGB tuple."""
    color = lerp(NAVY, TEAL, (u + v) / 2)
    # White card; smaller (inside the safe zone) for the maskable icon.
    pad = 0.24 if maskable else 0.16
    if rounded_rect(u, v, pad, pad, 1 - pad, 1 - pad, 0.11):
        color = WHITE
    # Ascending bars.
    base = 0.72 if not maskable else 0.68
    bars = [(0.30, 0.57, NAVY), (0.45, 0.48, TEAL), (0.60, 0.39, LIGHT_TEAL)]
    if maskable:
        bars = [(0.36, 0.56, NAVY), (0.47, 0.49, TEAL), (0.58, 0.42, LIGHT_TEAL)]
    width = 0.10 if not maskable else 0.075
    for x0, top, bar_color in bars:
        if rounded_rect(u, v, x0, top, x0 + width, base, 0.02):
            color = bar_color
    # Gold trend line + end dot.
    if maskable:
        pts = [(0.34, 0.52), (0.48, 0.45), (0.58, 0.40), (0.67, 0.34)]
        dot = (0.67, 0.34, 0.032)
    else:
        pts = [(0.27, 0.51), (0.45, 0.41), (0.60, 0.34), (0.73, 0.26)]
        dot = (0.73, 0.26, 0.042)
    for (ax, ay), (bx, by) in zip(pts, pts[1:]):
        if dist_to_segment(u, v, ax, ay, bx, by) <= 0.021:
            color = GOLD
    if math.hypot(u - dot[0], v - dot[1]) <= dot[2]:
        color = GOLD
    return color


def write_png(path, size, maskable=False):
    raw = bytearray()
    for y in range(size):
        raw.append(0)  # filter: none
        v = (y + 0.5) / size
        for x in range(size):
            raw.extend(pixel((x + 0.5) / size, v, maskable))

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    png += chunk(b"IEND", b"")
    Path(path).write_bytes(png)
    print(path, size, len(png))


if __name__ == "__main__":
    here = Path(__file__).resolve().parent
    write_png(here / "dareeba-icon-192.png", 192)
    write_png(here / "dareeba-icon-512.png", 512)
    write_png(here / "dareeba-icon-maskable-512.png", 512, maskable=True)
