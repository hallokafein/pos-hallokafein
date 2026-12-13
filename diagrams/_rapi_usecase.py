"""Susun ulang activity-hallo-kafein.drawio dan sequence-hallo-kafein.drawio.

Isi halaman diambil dari data yang sama dengan gambar lampiran laporan
(_gabung_usecase.py), jadi setiap tab sama persis dengan gambar di laporan.
Berkas lama yang berisi 26 tab dipindah ke folder arsip, tidak dihapus.

Keluaran:
  activity-hallo-kafein.drawio   14 tab, nama "L.n Judul (aktivitas)"
  sequence-hallo-kafein.drawio   14 tab, nama "L.n Judul (urutan)"

Usage: python _rapi_usecase.py
"""

from __future__ import annotations

import shutil
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

import _gabung_usecase as g

BASE = Path(__file__).resolve().parent
ARSIP = BASE / "backup-asli-sebelum-perbaikan" / "26-tab"


def nomor_aktivitas(n: int) -> int:
    """Nomor gambar lampiran untuk aktivitas: L.1-L.11 lalu L.23-L.25."""
    return n if n <= 11 else n + 11


def nomor_urutan(n: int) -> int:
    """Nomor gambar lampiran untuk urutan: L.12-L.22 lalu L.26-L.28."""
    return n + 11 if n <= 11 else n + 14


def nama_tab(nomor: int, judul: str, jenis: str) -> str:
    return "L.%d %s (%s)" % (nomor, judul, jenis)


def gabung(halaman: list[ET.Element], nama: list[str]) -> ET.Element:
    """Satukan beberapa mxfile satu-halaman menjadi satu mxfile banyak halaman."""
    root = ET.Element("mxfile", {"host": "python", "pages": str(len(halaman))})
    for i, (berkas, judul) in enumerate(zip(halaman, nama), start=1):
        diagram = berkas.find("diagram")
        diagram.set("id", "p%d" % i)
        diagram.set("name", judul)
        root.append(diagram)
    return root


def arsipkan(path: Path) -> Path:
    ARSIP.mkdir(parents=True, exist_ok=True)
    tujuan = ARSIP / path.name
    if tujuan.exists():
        tujuan = ARSIP / (path.stem + "-lama" + path.suffix)
    shutil.move(str(path), str(tujuan))
    return tujuan


def main() -> int:
    aktivitas = [g.activity_page(nama, sel, sisi) for nama, sel, sisi in g.ACTIVITY]
    urutan = [g.sequence_page(nama, hidup, pesan) for nama, hidup, pesan in g.SEQUENCE]

    judul_a = [
        nama_tab(nomor_aktivitas(i), g.ACTIVITY[i - 1][0], "aktivitas")
        for i in range(1, len(aktivitas) + 1)
    ]
    judul_u = [
        nama_tab(nomor_urutan(i), g.SEQUENCE[i - 1][0], "urutan")
        for i in range(1, len(urutan) + 1)
    ]

    for nama_berkas, isi, judul in [
        ("activity-hallo-kafein.drawio", aktivitas, judul_a),
        ("sequence-hallo-kafein.drawio", urutan, judul_u),
    ]:
        path = BASE / nama_berkas
        if path.exists():
            print("Arsip:", arsipkan(path).relative_to(BASE))
        root = gabung(isi, judul)
        ET.ElementTree(root).write(path, encoding="utf-8", xml_declaration=True)
        print("Tulis: %s  (%d tab)" % (nama_berkas, len(judul)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
