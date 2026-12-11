"""Ekspor diagram aktivitas dan diagram urutan tanpa judul dan tanpa catatan.

Halaman draw.io memuat kotak judul di atas diagram, legenda, dan catatan di
bawah diagram. Laporan hanya memakai gambarnya: judul ada pada caption, dan
penjelasan ditulis sebagai teks di dokumen. Skrip ini membuang sel ber-id
*-title dan *-note* lalu mengekspor setiap halaman ke export-hd/aktivitas-NN.png
dan export-hd/urutan-NN.png.

Usage: python _ekspor_diagram_bersih.py
"""

from __future__ import annotations

import copy
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

BASE = Path(__file__).resolve().parent
OUT = BASE / "export-hd"
DRAWIO = r"C:\Program Files\draw.io\draw.io.exe"
SCALE = 3

BERKAS = [
    ("activity-hallo-kafein.drawio", "aktivitas"),
    ("sequence-hallo-kafein.drawio", "urutan"),
]


def buang_judul_catatan(cell) -> bool:
    """True bila sel adalah kotak judul, legenda, atau catatan."""
    cid = cell.get("id") or ""
    if "-" not in cid:
        return False
    bagian = cid.split("-", 1)[1]
    return bagian.startswith("title") or bagian.startswith("note")


def main() -> int:
    gagal = 0
    for nama_berkas, awalan in BERKAS:
        sumber = BASE / nama_berkas
        root = ET.parse(sumber).getroot()
        halaman = root.findall("diagram")
        print("%s: %d halaman" % (nama_berkas, len(halaman)))
        for nomor, diagram in enumerate(halaman, start=1):
            model = diagram.find("mxGraphModel")
            sel = [c for c in model.iter("mxCell") if not buang_judul_catatan(c)]
            if not sel:
                continue

            baru_root = ET.Element("mxfile", {"host": "python", "pages": "1"})
            baru_diagram = ET.SubElement(
                baru_root, "diagram", {"id": "p%d" % nomor, "name": diagram.get("name", "")}
            )
            baru_model = ET.SubElement(baru_diagram, "mxGraphModel", dict(model.attrib))
            akar = ET.SubElement(baru_model, "root")
            for cell in sel:
                akar.append(copy.deepcopy(cell))

            tujuan = OUT / ("%s-%02d.png" % (awalan, nomor))
            with tempfile.TemporaryDirectory() as tmp:
                berkas_tmp = Path(tmp) / ("p%d.drawio" % nomor)
                ET.ElementTree(baru_root).write(
                    berkas_tmp, encoding="utf-8", xml_declaration=True
                )
                subprocess.run(
                    [
                        DRAWIO,
                        "--export",
                        "--format",
                        "png",
                        "--scale",
                        str(SCALE),
                        "--border",
                        "10",
                        "--output",
                        str(tujuan),
                        str(berkas_tmp),
                    ],
                    capture_output=True,
                    text=True,
                )
            ukuran = ""
            try:
                from PIL import Image

                with Image.open(tujuan) as im:
                    ukuran = "%d x %d px" % im.size
            except Exception:
                pass
            status = "OK   " if tujuan.exists() else "GAGAL"
            if status != "OK   ":
                gagal += 1
            print("  %s %s  %s" % (status, tujuan.name, ukuran))
    return 1 if gagal else 0


if __name__ == "__main__":
    sys.exit(main())
