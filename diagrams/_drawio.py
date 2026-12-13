"""Alat bersama: kerangka halaman draw.io, sel, dan ekspor PNG.

Dipakai oleh _gabung_usecase.py dan _pisah_erd.py agar kode penulisan berkas
sementara dan pemanggilan draw.io tidak ditulis dua kali.
"""

from __future__ import annotations

import subprocess
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

DRAWIO = r"C:\Program Files\draw.io\draw.io.exe"


def halaman(nama: str, id_diagram: str, lebar: float, tinggi: float):
    """Buat satu halaman kosong berukuran tetap. Kembalikan (root, cells)."""
    root = ET.Element("mxfile", {"host": "python", "pages": "1"})
    diagram = ET.SubElement(root, "diagram", {"id": id_diagram, "name": nama})
    model = ET.SubElement(
        diagram,
        "mxGraphModel",
        {
            "grid": "1",
            "page": "1",
            "pageScale": "1",
            "pageWidth": str(lebar),
            "pageHeight": str(tinggi),
            "background": "#FFFFFF",
            "math": "0",
            "shadow": "0",
        },
    )
    cells = ET.SubElement(model, "root")
    ET.SubElement(cells, "mxCell", {"id": "0"})
    ET.SubElement(cells, "mxCell", {"id": "1", "parent": "0"})
    return root, cells


def taruh(cells, cid, value, style, x, y, w, h):
    """Tambahkan satu kotak, belah ketupat, atau lingkaran."""
    c = ET.SubElement(
        cells,
        "mxCell",
        {"id": cid, "value": value, "style": style, "vertex": "1", "parent": "1"},
    )
    g = ET.SubElement(
        c, "mxGeometry", {"x": str(x), "y": str(y), "width": str(w), "height": str(h)}
    )
    g.set("as", "geometry")
    return c


def garis(cells, cid, value, style, source, target):
    """Tambahkan satu panah antar dua sel."""
    c = ET.SubElement(
        cells,
        "mxCell",
        {
            "id": cid,
            "value": value,
            "style": style,
            "edge": "1",
            "parent": "1",
            "source": source,
            "target": target,
        },
    )
    g = ET.SubElement(c, "mxGeometry", {"relative": "1"})
    g.set("as", "geometry")
    return c


def garis_rute(cells, cid, style, source, target, titik, keluar, masuk):
    """Tambahkan panah dengan titik keluar, titik masuk, dan titik belok tetap."""
    c = ET.SubElement(
        cells,
        "mxCell",
        {
            "id": cid,
            "value": "",
            "style": style,
            "edge": "1",
            "parent": "1",
            "source": source,
            "target": target,
        },
    )
    g = ET.SubElement(c, "mxGeometry", {"relative": "1"})
    g.set("as", "geometry")
    if titik:
        larik = ET.SubElement(g, "Array", {"as": "points"})
        for x, y in titik:
            ET.SubElement(larik, "mxPoint", {"x": str(x), "y": str(y)})
    return c


def ekspor(root, tujuan: Path, skala: int, border: int) -> bool:
    """Tulis pohon XML ke berkas sementara, ekspor ke PNG, lalu cetak ukuran."""
    with tempfile.TemporaryDirectory() as tmp:
        berkas = Path(tmp) / "d.drawio"
        ET.ElementTree(root).write(berkas, encoding="utf-8", xml_declaration=True)
        hasil = subprocess.run(
            [
                DRAWIO,
                "--export",
                "--format",
                "png",
                "--scale",
                str(skala),
                "--border",
                str(border),
                "--output",
                str(tujuan),
                str(berkas),
            ],
            capture_output=True,
            text=True,
        )
    berhasil = tujuan.exists()
    if not berhasil and hasil.stderr:
        print(hasil.stderr.strip()[:300])
    ukuran = ""
    try:
        from PIL import Image

        with Image.open(tujuan) as im:
            ukuran = "%d x %d px" % im.size
    except Exception:
        pass
    print("%s %-34s %s" % ("OK   " if berhasil else "GAGAL", tujuan.name, ukuran))
    return berhasil
