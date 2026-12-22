#!/usr/bin/env python3
"""Échoue si une capture est blanche/uniforme ou dupliquée (PNG décodé sans dépendance)."""
import sys, zlib, struct, hashlib, glob
def pixels(path):
    data = open(path, "rb").read()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", "pas un PNG"
    i, idat, w = 8, b"", 0
    while i < len(data):
        ln, typ = struct.unpack(">I4s", data[i:i+8]); chunk = data[i+8:i+8+ln]
        if typ == b"IHDR": w, h, bd, ct = struct.unpack(">IIBB", chunk[:10])
        if typ == b"IDAT": idat += chunk
        i += 12 + ln
    raw = zlib.decompress(idat)
    bpp = {2: 3, 6: 4}.get(ct, 4)
    stride = w * bpp + 1
    vals, prev = [], bytearray(w * bpp)
    for y in range(h):
        f = raw[y*stride]; line = bytearray(raw[y*stride+1:(y+1)*stride])
        for x in range(len(line)):
            a = line[x-bpp] if x >= bpp else 0; b = prev[x]; c = prev[x-bpp] if x >= bpp else 0
            if f == 1: line[x] = (line[x] + a) & 255
            elif f == 2: line[x] = (line[x] + b) & 255
            elif f == 3: line[x] = (line[x] + (a + b) // 2) & 255
            elif f == 4:
                p = a + b - c; pa, pb, pc = abs(p-a), abs(p-b), abs(p-c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        prev = line
        if y % 16 == 0: vals += [line[x] for x in range(0, len(line), bpp*16)]
    return vals
fichiers = sorted(glob.glob(sys.argv[1] + "/*.png")); ko = 0; vus = {}
if not fichiers: print("::error::aucune capture"); sys.exit(1)
for f in fichiers:
    v = pixels(f); m = sum(v)/len(v); var = sum((x-m)**2 for x in v)/len(v)
    hsh = hashlib.sha1(open(f, "rb").read()).hexdigest()
    print(f"{f}: moyenne={m:.1f} variance={var:.1f}")
    if var < 60 or (m > 245 and var < 400): print(f"::error::{f} semble blanche/uniforme"); ko = 1
    if hsh in vus: print(f"::error::{f} est identique à {vus[hsh]}"); ko = 1
    vus[hsh] = f
sys.exit(ko)
