"""Packs PNG files into one .ico. Usage: ico.py out.ico a.png b.png ... Each PNG must be square, 256 px at most."""
import struct, sys

out, pngs = sys.argv[1], sys.argv[2:]
images = [open(p, "rb").read() for p in pngs]
# A PNG's width sits at bytes 16-20 of its IHDR chunk.
sizes = [struct.unpack(">I", data[16:20])[0] for data in images]
header = struct.pack("<HHH", 0, 1, len(images))
offset = 6 + 16 * len(images)
entries = b""
for size, data in zip(sizes, images):
    entries += struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(data), offset)
    offset += len(data)
open(out, "wb").write(header + entries + b"".join(images))
