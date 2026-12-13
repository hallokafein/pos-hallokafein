"""Susun ulang ERD per kelompok: kotak berjarak lega, garis siku di lorong kosong.

Setiap halaman disusun berlapis mengikuti arah kunci asing: induk di atas, anak
di bawah. Garis hanya berjalan di celah antarbaris dan di tepi halaman, tidak
menempel sisi kotak dan tidak menembus kotak.

Keluaran:
  erd-hallo-kafein-rapi.drawio          (7 halaman, dapat disunting)
  export-hd/erd-1..7-*.png              (dipakai laporan)

Usage: python _erd_rapi.py
"""

from __future__ import annotations

import copy
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from _drawio import ekspor

BASE = Path(__file__).resolve().parent
SOURCE = BASE / "erd-hallo-kafein-lengkap.drawio"
OUT = BASE / "export-hd"
TARGET = BASE / "erd-hallo-kafein-rapi.drawio"
SKEMA = BASE.parent / "apps" / "api" / "prisma" / "schema.prisma"
SCALE = 3
BORDER = 15
KANAL = 18
JARAK_X = 80
JARAK_Y = 140
TEPI_KIRI = 150
TEPI_KANAN = 110
TEPI_ATAS = 40

NAMA = {
    "e1": "tenant-pengguna",
    "e2": "menu-tambahan",
    "e3": "resep-harga",
    "e4": "transaksi-pembayaran",
    "e5": "inventaris-pembelian",
    "e6": "opname-bulanan",
    "e7": "perencanaan-biaya",
}


def relasi_skema():
    """Kembalikan pasangan (anak, induk) dari field relasi schema.prisma."""
    teks = SKEMA.read_text(encoding="utf-8")
    model = {
        m.group(1): m.group(2)
        for m in re.finditer(r"^model\s+(\w+)\s*\{(.*?)^\}", teks, re.S | re.M)
    }
    nama = set(model)
    hasil = set()
    for anak, isi in model.items():
        for baris in isi.splitlines():
            m = re.match(r"\s*(\w+)\s+([A-Z]\w*)(\?|\[\])?", baris)
            if not m:
                continue
            jenis = m.group(2)
            if jenis in nama and m.group(3) != "[]":
                hasil.add((anak, jenis))
    return hasil


def panah(s, t, gaya_lama, relasi):
    """Tentukan ujung panah: N di sisi yang memegang kunci asing."""
    ke = (s, t) in relasi
    dari = (t, s) in relasi
    if ke and not dari:
        return "ERmany", "ERone"
    if dari and not ke:
        return "ERone", "ERmany"
    awal = "ERmany" if "startArrow=ERmany" in gaya_lama else "ERone"
    akhir = "ERmany" if "endArrow=ERmany" in gaya_lama else "ERone"
    return awal, akhir


def geo(cell):
    return cell.find("mxGeometry")


def ukuran(cell):
    g = geo(cell)
    return float(g.get("width", 0)), float(g.get("height", 0))


def susun_lapis(entitas, relasi_halaman):
    """Bagi entitas per lapis dan urutkan tiap lapis agar garis pendek."""
    anak_ke = {n: [] for n in entitas}
    masuk = {n: [] for n in entitas}
    for a, i in relasi_halaman:
        anak_ke[a].append(i)
        masuk[i].append(a)

    lapis = {}

    def dalam(n, jejak=()):
        if n in lapis:
            return lapis[n]
        if n in jejak:
            return 0
        turunan = [dalam(x, jejak + (n,)) for x in anak_ke[n]]
        lapis[n] = 0 if not turunan else 1 + max(turunan)
        return lapis[n]

    for n in entitas:
        dalam(n)

    kelompok = {}
    for n in entitas:
        kelompok.setdefault(lapis[n], []).append(n)
    urut = [sorted(kelompok[l]) for l in sorted(kelompok)]
    # Menyeimbangkan urutan antarlapis dengan metode titik berat.
    for _ in range(4):
        posisi = {n: i for baris in urut for i, n in enumerate(baris)}
        for l in range(1, len(urut)):
            urut[l].sort(
                key=lambda n: (
                    sum(posisi[x] for x in anak_ke[n]) / len(anak_ke[n])
                    if anak_ke[n]
                    else posisi[n]
                )
            )
        for l in range(len(urut) - 2, -1, -1):
            urut[l].sort(
                key=lambda n: (
                    sum(posisi[x] for x in masuk[n]) / len(masuk[n])
                    if masuk[n]
                    else posisi[n]
                )
            )
    return urut


def teks_kardinal(cid, x, y, teks):
    return (
        '<mxCell id="%s" value="%s" style="text;html=1;align=center;verticalAlign=middle;'
        'fontSize=12;fontStyle=1;fontFamily=Helvetica;fontColor=#000000;fillColor=#FFFFFF;'
        'strokeColor=none;" vertex="1" parent="1"><mxGeometry x="%.1f" y="%.1f" width="18" '
        'height="18" as="geometry"/></mxCell>' % (cid, teks, x, y)
    )


def main():
    akar = ET.parse(SOURCE).getroot()
    model = akar.find("diagram").find("mxGraphModel")
    atribut = dict(model.attrib)
    cells = list(model.iter("mxCell"))
    relasi = relasi_skema()

    baru = ET.Element("mxfile", {"host": "python", "pages": "7"})
    gagal = 0
    for grup, nama in NAMA.items():
        sub = [c for c in cells if (c.get("id") or "").startswith(grup + "-")]
        entitas = {
            c.get("id").split("-", 1)[1]: c
            for c in sub
            if c.get("vertex") == "1" and c.get("parent") == "1"
            and c.get("id").split("-", 1)[1] not in ("title", "note")
        }
        if not entitas:
            print("GAGAL %s: entitas kosong" % grup)
            gagal += 1
            continue

        relasi_halaman = []
        for c in sub:
            if c.get("edge") != "1":
                continue
            s = (c.get("source") or "").split("-", 1)[-1]
            t = (c.get("target") or "").split("-", 1)[-1]
            if s in entitas and t in entitas:
                relasi_halaman.append((s, t))

        urut = susun_lapis(entitas, relasi_halaman)

        lebar_kotak = max(ukuran(c)[0] for c in entitas.values())
        tinggi_baris = [max(ukuran(entitas[n])[1] for n in baris) for baris in urut]
        lebar_baris = [len(baris) * lebar_kotak + (len(baris) - 1) * JARAK_X for baris in urut]
        lebar_isi = max(lebar_baris)

        kotak = {}
        y = TEPI_ATAS
        for i, baris in enumerate(urut):
            x = TEPI_KIRI + (lebar_isi - lebar_baris[i]) / 2
            for n in baris:
                w, h = ukuran(entitas[n])
                kotak[n] = (x, y, x + w, y + h)
                x += w + JARAK_X
            y += tinggi_baris[i] + JARAK_Y

        dasar = max(k[3] for k in kotak.values())
        tinggi_halaman = dasar + 60
        lebar_halaman = TEPI_KIRI + lebar_isi + TEPI_KANAN

        diagram = ET.SubElement(baru, "diagram", {"id": grup, "name": "%s %s" % (grup, nama)})
        model_baru = ET.SubElement(diagram, "mxGraphModel", atribut)
        isi = ET.SubElement(model_baru, "root")
        for c in cells:
            if c.get("id") in ("0", "1"):
                isi.append(copy.deepcopy(c))
        for c in sub:
            cid = c.get("id") or ""
            ent = cid.split("-", 1)[-1]
            if ent in ("title", "note") or c.get("edge") == "1":
                continue
            salin = copy.deepcopy(c)
            if c.get("parent") == "1" and ent in kotak:
                g = geo(salin)
                g.set("x", "%.1f" % kotak[ent][0])
                g.set("y", "%.1f" % kotak[ent][1])
            isi.append(salin)

        lapis_n = {}
        for i, baris in enumerate(urut):
            for n in baris:
                lapis_n[n] = i
        celah = []
        for i in range(len(urut) - 1):
            bawah = max(kotak[n][3] for n in urut[i])
            atas = min(kotak[n][1] for n in urut[i + 1])
            celah.append((bawah, atas))
        # Tiap sisi kotak hanya menerima satu garis pada satu titik. Bila satu
        # sisi dipakai beberapa garis, titik sambungnya dibagi rata.
        jenis_tepi = []
        for s, t in relasi_halaman:
            jenis_tepi.append("atas" if lapis_n[t] == lapis_n[s] - 1 else "samping")
        pakai = {}
        for (s, t), jenis in zip(relasi_halaman, jenis_tepi):
            if jenis == "atas":
                pakai.setdefault((s, "atas"), []).append((s, t))
                pakai.setdefault((t, "bawah"), []).append((s, t))
            else:
                pakai.setdefault((s, "bawah"), []).append((s, t))
                pakai.setdefault((t, "kiri"), []).append((s, t))
        posisi_tepi = {}
        for kunci, daftar in pakai.items():
            daftar = sorted(set(daftar))
            for i, pasangan in enumerate(daftar):
                posisi_tepi[(kunci, pasangan)] = (i + 1) / (len(daftar) + 1)

        jalur_samping = 0
        lajur_celah = [0] * max(len(celah), 1)
        lajur_bawah = 0
        dinding = dasar + 50

        for nomor, ((s, t), jenis) in enumerate(zip(relasi_halaman, jenis_tepi)):
            ax1, ay1, ax2, ay2 = kotak[s]
            bx1, by1, bx2, by2 = kotak[t]
            if jenis == "atas":
                fs = posisi_tepi[((s, "atas"), (s, t))]
                ft = posisi_tepi[((t, "bawah"), (s, t))]
                px, qx = ax1 + (ax2 - ax1) * fs, bx1 + (bx2 - bx1) * ft
                bawah, atas = celah[lapis_n[t]]
                titik = []
                if abs(px - qx) > 1:
                    i = lapis_n[t]
                    n = lajur_celah[i]
                    lajur_celah[i] = n + 1
                    ytengah = bawah + min(30 + 24 * n, atas - bawah - 20)
                    titik = [(px, ytengah), (qx, ytengah)]
                p1, k1, p2, k2 = (px, ay1), ("%g" % fs, "0"), (qx, by2), ("%g" % ft, "1")
            else:
                # Beda lebih dari satu baris: turun ke lorong bawah halaman,
                # berjalan ke tepi kiri, lalu naik ke sisi kiri induk.
                fs = posisi_tepi[((s, "bawah"), (s, t))]
                ft = posisi_tepi[((t, "kiri"), (s, t))]
                px = ax1 + (ax2 - ax1) * fs
                qy = by1 + (by2 - by1) * ft
                xl = TEPI_KIRI - 70 - jalur_samping * KANAL
                jalur_samping += 1
                yb = dinding + lajur_bawah * KANAL
                lajur_bawah += 1
                tinggi_halaman = max(tinggi_halaman, yb + 40)
                p1, k1, p2, k2 = (px, ay2), ("%g" % fs, "1"), (bx1, qy), ("0", "%g" % ft)
                titik = [(px, yb), (xl, yb), (xl, qy)]

            gaya_lama = entitas[s].get("style") or ""
            for c in sub:
                if c.get("edge") == "1" and (c.get("source") or "").endswith("-" + s) and (c.get("target") or "").endswith("-" + t):
                    gaya_lama = c.get("style") or ""
                    break
            awal, akhir = panah(s, t, gaya_lama, relasi)
            gaya = (
                "edgeStyle=orthogonalEdgeStyle;rounded=0;html=1;strokeColor=#000000;"
                "strokeWidth=1;endArrow=%s;endFill=0;startArrow=%s;startFill=0;"
                "endSize=8;startSize=8;exitX=%s;exitY=%s;entryX=%s;entryY=%s;"
                "fontFamily=Helvetica;fontSize=10;"
                % (akhir, awal, k1[0], k1[1], k2[0], k2[1])
            )
            sel = ET.SubElement(
                isi,
                "mxCell",
                {
                    "id": "rel%d" % nomor,
                    "style": gaya,
                    "edge": "1",
                    "parent": "1",
                    "source": "%s-%s" % (grup, s),
                    "target": "%s-%s" % (grup, t),
                },
            )
            g = ET.SubElement(sel, "mxGeometry", {"relative": "1"})
            g.set("as", "geometry")
            larik = ET.SubElement(g, "Array", {"as": "points"})
            for x, yy in titik:
                ET.SubElement(larik, "mxPoint", {"x": "%.1f" % x, "y": "%.1f" % yy})

            # Kardinalitas: N di sisi kunci asing, satu di sisi kunci utama.
            for cid, p, arah, teks in (
                ("k%d-a" % nomor, p1, k1, "N" if awal == "ERmany" else "1"),
                ("k%d-b" % nomor, p2, k2, "N" if akhir == "ERmany" else "1"),
            ):
                if arah[0] == "0":
                    tx, ty = p[0] - 28, p[1] - 9
                elif arah[1] == "0":
                    tx, ty = p[0] + 8, p[1] - 24
                else:
                    tx, ty = p[0] + 8, p[1] + 6
                isi.append(ET.fromstring(teks_kardinal(cid, tx, ty, teks)))

        model_baru.set("pageWidth", "%.0f" % lebar_halaman)
        model_baru.set("pageHeight", "%.0f" % tinggi_halaman)

        satu = ET.Element("mxfile", {"host": "python", "pages": "1"})
        satu.append(copy.deepcopy(diagram))
        tujuan = OUT / ("erd-%s-%s.png" % (grup[1:], nama))
        if not ekspor(satu, tujuan, SCALE, BORDER):
            gagal += 1

    ET.ElementTree(baru).write(TARGET, encoding="utf-8", xml_declaration=True)
    print("Tulis:", TARGET.name)
    return 1 if gagal else 0


if __name__ == "__main__":
    sys.exit(main())
