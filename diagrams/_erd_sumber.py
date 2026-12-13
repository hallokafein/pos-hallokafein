"""Perbaiki tipe panah pada ERD sumber agar kardinalitasnya benar.

Sisi N dipasang pada entitas yang memegang kunci asing, sesuai schema.prisma.
Gaya lain pada setiap garis tidak diubah.

Keluaran:
  erd-hallo-kafein-lengkap.drawio   (ditimpa di tempat)

Usage: python _erd_sumber.py
"""

from __future__ import annotations

import re
import sys

from _erd_rapi import SOURCE, panah, relasi_skema


def main():
    teks = SOURCE.read_text(encoding="utf-8")
    relasi = relasi_skema()
    ubah = 0
    total = 0

    def ganti(m):
        nonlocal ubah, total
        tag = m.group(0)
        sid = re.search(r'\bsource="([^"]+)"', tag)
        tid = re.search(r'\btarget="([^"]+)"', tag)
        if not sid or not tid:
            return tag
        total += 1
        s = sid.group(1).split("-", 1)[-1]
        t = tid.group(1).split("-", 1)[-1]
        awal, akhir = panah(s, t, tag, relasi)
        baru = re.sub(r"startArrow=[^;\"]*", "startArrow=%s" % awal, tag)
        baru = re.sub(r"endArrow=[^;\"]*", "endArrow=%s" % akhir, baru)
        if baru != tag:
            ubah += 1
        return baru

    hasil = re.sub(r'<mxCell\b[^>]*\bedge="1"[^>]*>', ganti, teks)
    if ubah:
        SOURCE.write_text(hasil, encoding="utf-8")
    print("Garis diperiksa: %d, diubah: %d" % (total, ubah))
    print("Berkas:", SOURCE.name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
