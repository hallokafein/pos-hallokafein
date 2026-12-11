"""Pecah ERD gabungan menjadi satu PNG per kelompok entitas.

Setiap kelompok pada erd-hallo-kafein-lengkap.drawio diberi awalan id e1-e7.
Skrip ini menulis berkas .drawio sementara per kelompok, mengekspornya pada
skala 2, lalu menghapus berkas sementara.

Usage: python _pisah_erd.py
"""

from __future__ import annotations

import copy
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from _drawio import ekspor

BASE = Path(__file__).resolve().parent
SOURCE = BASE / "erd-hallo-kafein-lengkap.drawio"
OUT = BASE / "export-hd"
SCALE = 2
BORDER = 15

NAMA = {
    "e1": "tenant-pengguna",
    "e2": "menu-tambahan",
    "e3": "resep-harga",
    "e4": "transaksi-pembayaran",
    "e5": "inventaris-pembelian",
    "e6": "opname-bulanan",
    "e7": "perencanaan-biaya",
}


def geo(cell):
    g = cell.find("mxGeometry")
    if g is None:
        return None
    try:
        return tuple(float(g.get(k, 0)) for k in ("x", "y", "width", "height"))
    except (TypeError, ValueError):
        return None


def shift(cell, dx, dy):
    g = cell.find("mxGeometry")
    if g is None:
        return
    if g.get("x") is not None:
        g.set("x", "%.1f" % (float(g.get("x", 0)) + dx))
    if g.get("y") is not None:
        g.set("y", "%.1f" % (float(g.get("y", 0)) + dy))
    for point in g.iter("mxPoint"):
        if point.get("x") is not None:
            point.set("x", "%.1f" % (float(point.get("x", 0)) + dx))
        if point.get("y") is not None:
            point.set("y", "%.1f" % (float(point.get("y", 0)) + dy))


def potong(cells, akar, atribut, grup):
    """Buat satu halaman berisi sel kelompok grup.

    Kembalikan (root, lebar, tinggi, jumlah relasi yang dilepas).
    """
    sub = [c for c in cells if (c.get("id") or "").startswith(grup + "-")]
    if not sub:
        return None, 0, 0, 0
    # Judul dan catatan tidak ikut: judul sudah ada pada caption laporan,
    # dan keduanya lebar sehingga gambar menyisakan ruang kosong besar.
    buang = {grup + "-title", grup + "-note"}
    sub = [c for c in sub if c.get("id") not in buang]

    kotak = [geo(c) for c in sub if c.get("parent") == "1" and c.get("vertex") == "1"]
    kotak = [b for b in kotak if b]
    minx = min(b[0] for b in kotak)
    miny = min(b[1] for b in kotak)
    pad = 20
    lebar = max(b[0] + b[2] for b in kotak) - minx + 2 * pad
    tinggi = max(b[1] + b[3] for b in kotak) - miny + 2 * pad

    root = ET.Element("mxfile", {"host": "python", "pages": "1"})
    diagram = ET.SubElement(root, "diagram", {"id": grup, "name": grup})
    model = ET.SubElement(diagram, "mxGraphModel", dict(atribut))
    model.set("pageWidth", "%.0f" % lebar)
    model.set("pageHeight", "%.0f" % tinggi)
    isi = ET.SubElement(model, "root")
    for cell in akar:
        isi.append(copy.deepcopy(cell))

    relasi = 0
    for cell in sub:
        salin = copy.deepcopy(cell)
        if cell.get("parent") == "1":
            shift(salin, pad - minx, pad - miny)
        if cell.get("edge") == "1":
            source = salin.get("source") or ""
            target = salin.get("target") or ""
            # Relasi yang ujungnya di luar kelompok dilepas agar tidak menggantung.
            if not (source.startswith(grup + "-") and target.startswith(grup + "-")):
                relasi += 1
                continue
        isi.append(salin)
    return root, lebar, tinggi, relasi


def main():
    model = ET.parse(SOURCE).getroot().find("diagram").find("mxGraphModel")
    cells = list(model.iter("mxCell"))
    akar = [c for c in cells if c.get("id") in ("0", "1")]
    gagal = 0
    for grup, nama in NAMA.items():
        root, lebar, tinggi, relasi = potong(cells, akar, model.attrib, grup)
        if root is None:
            print("GAGAL %s: sel tidak ditemukan" % grup)
            gagal += 1
            continue
        tujuan = OUT / ("erd-%s-%s.png" % (grup[1:], nama))
        if not ekspor(root, tujuan, SCALE, BORDER):
            gagal += 1
            continue
        print("     rentang %.0f x %.0f pt, relasi luar dilepas: %d" % (lebar, tinggi, relasi))
    return 1 if gagal else 0


if __name__ == "__main__":
    sys.exit(main())
