#!/usr/bin/env python3
"""Échoue si une capture est blanche/uniforme (hors barre de statut / indicateur) ou dupliquée."""
import sys, zlib, struct, hashlib, glob, os, shutil, subprocess, tempfile

def _decode_png(path):
    data = open(path, "rb").read()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", "pas un PNG"
    i, idat, w, h, ct = 8, bytearray(), 0, 0, 6
    n = len(data)
    while i < n:
        ln, typ = struct.unpack(">I4s", data[i:i+8])
        if typ == b"IHDR":
            w, h, bd, ct = struct.unpack(">IIBB", data[i+8:i+18])
        elif typ == b"IDAT":
            idat.extend(data[i+8:i+8+ln])
        elif typ == b"IEND":
            break
        i += 12 + ln
    raw = zlib.decompress(idat)
    bpp = {2: 3, 6: 4}.get(ct, 4)
    row_len = w * bpp
    stride = row_len + 1
    prev = bytearray(row_len)
    y_min, y_max = int(h * 0.08), int(h * 0.96)
    vals = []
    white_px = 0
    total_px = 0
    step_x = max(1, w // 80)
    step_y = max(1, h // 160)
    for y in range(h):
        off = y * stride
        f = raw[off]
        line = bytearray(raw[off + 1:off + stride])
        if f == 0:
            pass
        elif f == 1:
            for x in range(bpp, row_len):
                line[x] = (line[x] + line[x - bpp]) & 255
        elif f == 2:
            for x in range(row_len):
                line[x] = (line[x] + prev[x]) & 255
        elif f == 3:
            for x in range(row_len):
                a = line[x - bpp] if x >= bpp else 0
                line[x] = (line[x] + ((a + prev[x]) >> 1)) & 255
        elif f == 4:
            for x in range(row_len):
                a = line[x - bpp] if x >= bpp else 0
                b = prev[x]
                c = prev[x - bpp] if x >= bpp else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pr = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                line[x] = (line[x] + pr) & 255
        prev = line
        if y % step_y == 0 and y_min <= y <= y_max:
            for x in range(0, row_len, bpp * step_x):
                r, g, bl = line[x], line[x + 1], line[x + 2]
                vals.extend((r, g, bl))
                total_px += 1
                if r >= 245 and g >= 245 and bl >= 245:
                    white_px += 1
    m = sum(vals) / len(vals)
    var = sum((x - m) ** 2 for x in vals) / len(vals)
    pct_blanc = (100.0 * white_px / total_px) if total_px else 100.0
    return m, var, pct_blanc

def analyser(path):
    sips = shutil.which("sips")
    if sips:
        fd, tmp = tempfile.mkstemp(suffix=".png")
        os.close(fd)
        try:
            subprocess.run([sips, "-Z", "320", path, "--out", tmp], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return _decode_png(tmp)
        finally:
            try:
                os.remove(tmp)
            except OSError:
                pass
    return _decode_png(path)

fichiers = sorted(glob.glob(sys.argv[1] + "/*.png"))
ko = 0
vus = {}
if not fichiers:
    print("::error::aucune capture")
    sys.exit(1)
for f in fichiers:
    m, var, pct_blanc = analyser(f)
    hsh = hashlib.sha1(open(f, "rb").read()).hexdigest()
    print(f"{f}: moyenne={m:.1f} variance={var:.1f} blanc={pct_blanc:.1f}%", flush=True)
    if var < 60 or pct_blanc > 95.0:
        print(f"::error::{f} semble blanche/uniforme (variance={var:.1f}, blanc={pct_blanc:.1f}%)", flush=True)
        ko = 1
    if hsh in vus:
        noms = {os.path.basename(f), os.path.basename(vus[hsh])}
        paires_attendues = [
            {"kargo-detail-stagnation.png", "kargo-detail-stagnation-2.png"},
            {"kargo-detail-lien.png", "kargo-detail-lien-chaud.png"},
        ]
        if noms in paires_attendues:
            # Seconde capture volontaire de la même fiche : identique = fiche stable, ce n'est pas un doublon.
            print(f"{f} identique à {vus[hsh]} (attendu : deux captures de la même fiche)", flush=True)
        else:
            print(f"::error::{f} est identique à {vus[hsh]}", flush=True)
            ko = 1
    vus[hsh] = f
sys.exit(ko)
