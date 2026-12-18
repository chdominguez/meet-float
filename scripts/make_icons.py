"""Generate simple PNG icons (stdlib only): rounded green square with a white PiP glyph."""
import struct, sys, zlib, pathlib

def png(size, path, bg=(0x1e, 0x8e, 0x3e, 255), fg=(255, 255, 255, 255), transparent_bg=False, margin=0.0):
    # margin: fraction of the canvas left empty around the rounded square (macOS app icon grid ~10%)
    m = size * margin
    inner = size - 2 * m
    r = inner * 0.22
    rows = []
    for y in range(size):
        row = bytearray([0])
        for x in range(size):
            # rounded-rect mask
            px_, py_ = x + .5 - m, y + .5 - m
            cx = min(max(px_, r), inner - r); cy = min(max(py_, r), inner - r)
            inside = 0 <= px_ <= inner and 0 <= py_ <= inner and (px_ - cx) ** 2 + (py_ - cy) ** 2 <= r * r
            px = (0, 0, 0, 0)
            if inside and not transparent_bg:
                px = bg
            u, v = (x + .5 - m) / inner, (y + .5 - m) / inner
            outer = .18 <= u <= .82 and .26 <= v <= .74
            hole = .24 <= u <= .76 and .33 <= v <= .67
            pip = .50 <= u <= .74 and .48 <= v <= .66
            if (outer and not hole) or pip:
                px = fg if not transparent_bg else (0, 0, 0, 255)
            row += bytes(px)
        rows.append(bytes(row))
    raw = b"".join(rows)
    def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)) \
        + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    pathlib.Path(path).write_bytes(data)

import json

out = pathlib.Path(sys.argv[1])            # extension Resources dir
for s in (48, 96, 128, 256, 512):
    png(s, out / f"icon-{s}.png")
for s in (16, 32):
    png(s, out / f"toolbar-{s}.png", transparent_bg=True)

if len(sys.argv) > 2:                       # app AppIcon.appiconset dir
    iconset = pathlib.Path(sys.argv[2]); iconset.mkdir(parents=True, exist_ok=True)
    images = []
    for pt in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            px = pt * scale
            name = f"icon_{pt}x{pt}{'@2x' if scale == 2 else ''}.png"
            png(px, iconset / name, margin=0.1)
            images.append({"idiom": "mac", "size": f"{pt}x{pt}", "scale": f"{scale}x", "filename": name})
    (iconset / "Contents.json").write_text(json.dumps({"images": images, "info": {"version": 1, "author": "xcode"}}, indent=2))
