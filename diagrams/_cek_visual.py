"""Periksa geometri diagram aktivitas dan urutan untuk mencari tabrakan garis.

Aturan yang diperiksa:
  - garis menembus kotak/aksi yang bukan ujungnya;
  - dua garis berpotongan atau menumpuk;
  - garis tegak berjalan dekat (<= 6 satuan) garis batas lajur;
  - label bertumpuk dengan garis lain atau dengan kotak.

Usage: python _cek_visual.py
"""

from __future__ import annotations

import sys

import _gabung_usecase as g

TOL = 2.0
DEKAT = 6.0


def kotak_vertex(c):
    geo = c.find("mxGeometry")
    x, y = float(geo.get("x", 0)), float(geo.get("y", 0))
    w, h = float(geo.get("width", 0)), float(geo.get("height", 0))
    return (x, y, x + w, y + h)


def baca_halaman(root):
    cells = list(root.iter("mxCell"))
    vertex = {}
    for c in cells:
        if c.get("vertex") == "1" and c.get("parent") == "1" and c.get("id") not in ("0", "1"):
            vertex[c.get("id")] = (c, kotak_vertex(c))
    edges = []
    for c in cells:
        if c.get("edge") != "1":
            continue
        gaya = c.get("style") or ""
        s, t = c.get("source"), c.get("target")
        if s not in vertex or t not in vertex:
            continue
        ex = _angka(gaya, "exitX", 0.5)
        ey = _angka(gaya, "exitY", 0.5)
        nx = _angka(gaya, "entryX", 0.5)
        ny = _angka(gaya, "entryY", 0.5)
        sx1, sy1, sx2, sy2 = vertex[s][1]
        tx1, ty1, tx2, ty2 = vertex[t][1]
        titik = [(sx1 + (sx2 - sx1) * ex, sy1 + (sy2 - sy1) * ey)]
        geo = c.find("mxGeometry")
        if geo is not None:
            for p in geo.iter("mxPoint"):
                titik.append((float(p.get("x")), float(p.get("y"))))
        titik.append((tx1 + (tx2 - tx1) * nx, ty1 + (ty2 - ty1) * ny))
        edges.append((c.get("id"), s, t, titik))
    return vertex, edges


def _angka(gaya, nama, bawaan):
    for bagian in gaya.split(";"):
        if bagian.startswith(nama + "="):
            try:
                return float(bagian.split("=", 1)[1])
            except ValueError:
                return bawaan
    return bawaan


def segmen(titik):
    return list(zip(titik, titik[1:]))


def _tegak(s):
    return abs(s[0][0] - s[1][0]) < 0.01


def _potong(a, b):
    """Titik potong dua segmen ortogonal, atau None."""
    ah, bh = not _tegak(a), not _tegak(b)
    if ah and bh:
        if abs(a[0][1] - b[0][1]) > TOL:
            return None
        lo = max(min(a[0][0], a[1][0]), min(b[0][0], b[1][0]))
        hi = min(max(a[0][0], a[1][0]), max(b[0][0], b[1][0]))
        return (lo, a[0][1]) if hi - lo > TOL else None
    if not ah and not bh:
        if abs(a[0][0] - b[0][0]) > TOL:
            return None
        lo = max(min(a[0][1], a[1][1]), min(b[0][1], b[1][1]))
        hi = min(max(a[0][1], a[1][1]), max(b[0][1], b[1][1]))
        return (a[0][0], lo) if hi - lo > TOL else None
    if ah:
        a, b = b, a
    # a tegak, b mendatar
    if (min(b[0][0], b[1][0]) < a[0][0] < max(b[0][0], b[1][0])
            and min(a[0][1], a[1][1]) < b[0][1] < max(a[0][1], a[1][1])):
        return (a[0][0], b[0][1])
    return None


def _masuk(seg, kotak, margin=TOL):
    x1, y1, x2, y2 = kotak
    (ax, ay), (bx, by) = seg
    if _tegak(seg):
        if not (x1 + margin < ax < x2 - margin):
            return False
        lo, hi = sorted((ay, by))
        return lo < y2 - margin and hi > y1 + margin
    if not (y1 + margin < ay < y2 - margin):
        return False
    lo, hi = sorted((ax, bx))
    return lo < x2 - margin and hi > x1 + margin


def periksa(root, judul):
    vertex, edges = baca_halaman(root)
    node = {}
    for cid, (c, k) in vertex.items():
        if cid.startswith("n"):
            node[cid] = k
    masalah = []
    semua = [(e[0], s) for e in edges if not e[0].startswith("l") for s in segmen(e[3])]

    for eid, s, t, titik in edges:
        for seg in segmen(titik):
            for nid, kb in node.items():
                if nid in (s, t):
                    continue
                if _masuk(seg, kb):
                    masalah.append("garis %s menembus kotak %s" % (eid, nid))
        # Garis mendatar menempel sisi atas/bawah kotak.
        for seg in segmen(titik):
            if _tegak(seg):
                continue
            if abs(seg[0][0] - seg[1][0]) <= 20:
                continue
            for nid, kb in node.items():
                for yb in (kb[1], kb[3]):
                    if abs(seg[0][1] - yb) <= 3:
                        lo = max(min(seg[0][0], seg[1][0]), kb[0])
                        hi = min(max(seg[0][0], seg[1][0]), kb[2])
                        if hi - lo > 20:
                            masalah.append(
                                "garis %s menempel sisi kotak %s (y=%.1f)" % (eid, nid, yb)
                            )

        # Garis dekat batas lajur.
        for seg in segmen(titik):
            if not _tegak(seg):
                continue
            if abs(seg[0][1] - seg[1][1]) <= 20:
                continue
            for cid, (c, kb) in vertex.items():
                if not cid.startswith("lane"):
                    continue
                for xb in (kb[0], kb[2]):
                    if abs(seg[0][0] - xb) <= DEKAT:
                        masalah.append(
                            "garis %s sejajar batas lajur %s (x=%.1f)" % (eid, cid, xb)
                        )

    # Potongan antar garis.
    for i in range(len(semua)):
        for j in range(i + 1, len(semua)):
            id1, s1 = semua[i]
            id2, s2 = semua[j]
            if id1 == id2:
                continue
            titik = _potong(s1, s2)
            if titik is not None:
                jenis = "menumpuk" if _tegak(s1) == _tegak(s2) else "bersilang"
                masalah.append(
                    "garis %s dan %s %s di (%.0f, %.0f)"
                    % (id1, id2, jenis, titik[0], titik[1])
                )

    # Label bertumpuk dengan garis lain.
    for cid, (c, kb) in vertex.items():
        if not cid.startswith("el"):
            continue
        untuk = "e" + cid[2:]
        for eid, seg in semua:
            if eid == untuk:
                continue
            if _masuk(seg, kb, 0):
                masalah.append("label %s tertutup garis %s" % (cid, eid))

    hasil = sorted(set(masalah))
    if hasil:
        print("MASALAH %s" % judul)
        for m in hasil:
            print("   ", m)
    return hasil


def main():
    total = 0
    for nomor, (nama, nodes, edges) in enumerate(g.ACTIVITY, start=1):
        total += len(periksa(g.activity_page(nama, nodes, edges), "aktivitas %02d %s" % (nomor, nama)))
    for nomor, (nama, lifelines, messages) in enumerate(g.SEQUENCE, start=1):
        total += len(periksa(g.sequence_page(nama, lifelines, messages), "urutan %02d %s" % (nomor, nama)))
    print("Total temuan:", total)
    return 0


if __name__ == "__main__":
    sys.exit(main())
