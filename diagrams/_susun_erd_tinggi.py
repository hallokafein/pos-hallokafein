"""Susun ulang ERD kelompok menu, resep, dan transaksi menjadi dua kolom.

ERD kelompok e2, e3, dan e4 pada erd-hallo-kafein-lengkap.drawio tersusun
mendatar (3-4 kolom), sehingga teks kolom hanya terbaca 2 pt saat gambar
dilebarkan 14 cm di laporan. Skrip ini menata ulang kotak entitas menjadi dua
kolom, lalu mengekspor PNG baru dengan nama yang sama.

Usage: python _susun_erd_tinggi.py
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
SCALE = 3
BORDER = 15
PAD = 20
GAPX = 70
GAPY = 60

NAMA = {
    "e2": "menu-tambahan",
    "e3": "resep-harga",
    "e4": "transaksi-pembayaran",
}

# Urutan baris: pasangan kiri-kanan yang berelasi, agar garis tetap pendek.
URUTAN = {
    "e2": [
        ("MenuItem", "DiscountPreset"),
        ("MenuAvailabilityEvent", "DiscountPresetMenu"),
        ("MenuModifierGroup", "ModifierGroup"),
        ("MenuModifierGroupOption", "ModifierOption"),
    ],
    "e3": [
        ("MenuRecipeVersion", "RecipeLine"),
        ("MenuPriceHistory", "MenuRecipeVersionComponent"),
        ("RecipeComponent", "RecipeSizeVariant"),
        ("InventoryRecipe", "RecipeSizeVariantLine"),
    ],
    "e4": [
        ("Order", "InventoryReservation"),
        ("OrderLine", "OrderFinancialEvent"),
        ("OrderStatusEvent", "TransactionItemComponent"),
    ],
}


def geo(cell):
    g = cell.find("mxGeometry")
    return g if g is not None else None


def main():
    model = ET.parse(SOURCE).getroot().find("diagram").find("mxGraphModel")
    atribut = dict(model.attrib)
    cells = list(model.iter("mxCell"))
    akar = [c for c in cells if c.get("id") in ("0", "1")]
    gagal = 0

    for grup, nama in NAMA.items():
        baris = URUTAN[grup]
        sub = [c for c in cells if (c.get("id") or "").startswith(grup + "-")]
        sub = [c for c in sub if c.get("id") not in (grup + "-title", grup + "-note")]
        entitas = {c.get("id").split("-", 1)[1]: c for c in sub if c.get("vertex") == "1"}

        # Periksa kelengkapan nama pada daftar urutan.
        hilang = [n for pasangan in baris for n in pasangan if n not in entitas]
        if hilang:
            print("GAGAL %s: entitas tidak ditemukan: %s" % (grup, ", ".join(hilang)))
            gagal += 1
            continue

        tinggi_baris = []
        for kiri, kanan in baris:
            h = max(float(geo(entitas[kiri]).get("height")),
                    float(geo(entitas[kanan]).get("height")))
            tinggi_baris.append(h)

        lebar = 2 * 250 + GAPX
        y = 0.0
        posisi = {}
        for i, (kiri, kanan) in enumerate(baris):
            posisi[kiri] = (0.0, y)
            posisi[kanan] = (250.0 + GAPX, y)
            y += tinggi_baris[i] + GAPY
        tinggi = y - GAPY

        root = ET.Element("mxfile", {"host": "python", "pages": "1"})
        diagram = ET.SubElement(root, "diagram", {"id": grup, "name": grup})
        model_baru = ET.SubElement(diagram, "mxGraphModel", dict(atribut))
        model_baru.set("pageWidth", "%.0f" % (lebar + 2 * PAD))
        model_baru.set("pageHeight", "%.0f" % (tinggi + 2 * PAD))
        isi = ET.SubElement(model_baru, "root")
        for cell in akar:
            isi.append(copy.deepcopy(cell))

        for cell in sub:
            salin = copy.deepcopy(cell)
            g = geo(salin)
            if cell.get("parent") == "1" and cell.get("vertex") == "1":
                nama_entitas = cell.get("id").split("-", 1)[1]
                x, y2 = posisi[nama_entitas]
                g.set("x", "%.1f" % (x + PAD))
                g.set("y", "%.1f" % (y2 + PAD))
            if cell.get("edge") == "1":
                source = (cell.get("source") or "").split("-", 1)[-1]
                target = (cell.get("target") or "").split("-", 1)[-1]
                if source not in posisi or target not in posisi:
                    continue
                # Buang titik belok lama dan ikatan sisi lama: rute dihitung
                # ulang dengan gaya relasi entitas (ortogonal, tanpa menembus
                # kotak) sesuai posisi baru.
                for point in list(g.iter("mxPoint")):
                    g.remove(point)
                kunci = ("edgeStyle", "exitX", "exitY", "entryX", "entryY")
                bagian = [
                    b for b in (salin.get("style") or "").split(";")
                    if b and b.split("=", 1)[0] not in kunci
                ]
                bagian.insert(0, "edgeStyle=entityRelationEdgeStyle")
                salin.set("style", ";".join(bagian) + ";")
            isi.append(salin)

        tujuan = OUT / ("erd-%s-%s.png" % (grup[1:], nama))
        if not ekspor(root, tujuan, SCALE, BORDER):
            gagal += 1
            continue
        print("     rentang %.0f x %.0f pt (2 kolom, %d baris)" % (lebar, tinggi, len(baris)))

    return 1 if gagal else 0


if __name__ == "__main__":
    sys.exit(main())
