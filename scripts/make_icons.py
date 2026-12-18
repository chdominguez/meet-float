"""Generate simple PNG icons (stdlib only): rounded green square with a white PiP glyph."""
import struct, sys, zlib, pathlib

def png(size, path, bg=(0x1e, 0x8e, 0x3e, 255), fg=(255, 255, 255, 255), transparent_bg=False):
    r = size * 0.22
    rows = []
    for y in range(size):
        row = bytearray([0])
        for x in range(size):
            # rounded-rect mask
            cx = min(max(x + .5, r), size - r); cy = min(max(y + .5, r), size - r)
            inside = (x + .5 - cx) ** 2 + (y + .5 - cy) ** 2 <= r * r
            px = (0, 0, 0, 0)
            if inside and not transparent_bg:
                px = bg
            u, v = (x + .5) / size, (y + .5) / size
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

out = pathlib.Path(sys.argv[1])
for s in (48, 96, 128, 256, 512):
    png(s, out / f"icon-{s}.png")
for s in (16, 32):
    png(s, out / f"toolbar-{s}.png", transparent_bg=True)
