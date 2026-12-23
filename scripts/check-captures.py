#!/usr/bin/env python3
"""Échoue si une capture est blanche/uniforme (hors barre de statut / indicateur) ou dupliquée."""
import sys, zlib, struct, hashlib, glob

def analyser(path):
    data = open(path, "rb").read()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", "pas un PNG"
    i, idat, w, h, ct = 8, b"", 0, 0, 6
    while i < len(data):
        ln, typ = struct.unpack(">I4s", data[i:i+8]); chunk = data[i+8:i+8+ln]
        if typ == b"IHDR":
            w, h, bd, ct = struct.unpack(">IIBB", chunk[:10])
        elif typ == b"IDAT":
            idat += chunk
        i += 12 + ln
    raw = zlib.decompress(idat)
    bpp = {2: 3, 6: 4}.get(ct, 4)
    stride = w * bpp + 1
    prev = bytearray(w * bpp)
    y_min, y_max = int(h * 0.08), int(h * 0.96)
    vals = []
    white_px = 0
    total_px = 0
    step_x = max(1, w // 80)
    step_y = max(1, h // 160)
    for y in range(h):
        f = raw[y * stride]
        line = bytearray(raw[y * stride + 1:(y + 1) * stride])
        for x in range(len(line)):
            a = line[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if f == 1:
                line[x] = (line[x] + a) & 255
            elif f == 2:
                line[x] = (line[x] + b) & 255
            elif f == 3:
                line[x] = (line[x] + (a + b) // 2) & 255
            elif f == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        prev = line
        if y % step_y == 0 and y_min <= y <= y_max:
            for x in range(0, w * bpp, bpp * step_x):
                r, g, bl = line[x], line[x + 1], line[x + 2]
                vals.extend((r, g, bl))
                total_px += 1
                if r >= 245 and g >= 245 and bl >= 245:
                    white_px += 1
    m = sum(vals) / len(vals)
    var = sum((x - m) ** 2 for x in vals) / len(vals)
    pct_blanc = (100.0 * white_px / total_px) if total_px else 100.0
    return m, var, pct_blanc

fichiers = sorted(glob.glob(sys.argv[1] + "/*.png"))
ko = 0
vus = {}
if not fichiers:
    print("::error::aucune capture")
    sys.exit(1)
for f in fichiers:
    m, var, pct_blanc = analyser(f)
    hsh = hashlib.sha1(open(f, "rb").read()).hexdigest()
    print(f"{f}: moyenne={m:.1f} variance={var:.1f} blanc={pct_blanc:.1f}%")
    if var < 60 or pct_blanc > 95.0:
        print(f"::error::{f} semble blanche/uniforme (variance={var:.1f}, blanc={pct_blanc:.1f}%)")
        ko = 1
    if hsh in vus:
        print(f"::error::{f} est identique à {vus[hsh]}")
        ko = 1
    vus[hsh] = f
sys.exit(ko)
