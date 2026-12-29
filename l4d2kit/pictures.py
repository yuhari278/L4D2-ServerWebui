"""Finds the pixels in the game's VTF pictures. The browser turns them into an image (web/js/pictures.js).

Nothing is copied out of the game: each picture is read from your own installed files when needed.
"""
import struct

# VTF format number -> (bytes, pixels per side of a block)
FORMATS = {0: (4, 1), 2: (3, 1), 3: (3, 1), 12: (4, 1), 13: (8, 4), 14: (16, 4), 15: (16, 4), 16: (4, 1)}


def _size(fmt, w, h):
    count, side = FORMATS[fmt]
    return max(1, (w + side - 1) // side) * max(1, (h + side - 1) // side) * count


def extract(vtf, max_width=1024):
    """The largest version up to max_width: 'L4DP', format, width, height, then the raw pixels."""
    if vtf[:4] != b"VTF\0":
        raise ValueError("not a VTF picture")
    minor, header = struct.unpack_from("<II", vtf, 8)
    width, height = struct.unpack_from("<HH", vtf, 16)
    frames = max(1, struct.unpack_from("<H", vtf, 24)[0])
    fmt, mips, low_fmt, low_w, low_h = struct.unpack_from("<iBiBB", vtf, 52)
    if fmt not in FORMATS or not width or not height:
        raise ValueError(f"unsupported picture format {fmt}")
    start = header + (_size(low_fmt, low_w, low_h) if low_fmt in FORMATS and low_w and low_h else 0)
    if minor >= 3:
        for n in range(min(struct.unpack_from("<I", vtf, 68)[0], 32)):
            tag, offset = struct.unpack_from("<4sI", vtf, 80 + n * 8)
            if tag[:3] == b"\x30\0\0":
                start = offset
    # Stored from the smallest version to the largest.
    for level in range(max(1, mips) - 1, -1, -1):
        w, h = max(1, width >> level), max(1, height >> level)
        bigger = max(1, width >> (level - 1)) if level else 0
        if not level or bigger > max_width:
            pixels = vtf[start:start + _size(fmt, w, h)]
            if len(pixels) != _size(fmt, w, h):
                raise ValueError("the picture is incomplete")
            return b"L4DP" + struct.pack("<HHH", fmt, w, h) + pixels
        start += _size(fmt, w, h) * frames
