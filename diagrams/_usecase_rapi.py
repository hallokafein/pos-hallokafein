"""Rapikan diagram use case: garis lurus dari tepi elips ke tepi elips.

Garis putus-putus ke Login tidak lagi menumpuk di satu titik, dan garis aktor
tidak berkelok di luar kotak sistem.

Keluaran: export-hd/4.4-use-case.png dan use-case-hallo-kafein-rapi.drawio
Usage: python _usecase_rapi.py
"""

from __future__ import annotations

import copy
import math
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from _drawio import ekspor

BASE = Path(__file__).resolve().parent
SOURCE = BASE / "use-case-hallo-kafein.drawio"
TARGET = BASE / "use-case-hallo-kafein-rapi.drawio"
OUT = BASE / "export-hd" / "4.4-use-case.png"


def kotak(cell):
    g = cell.find("mxGeometry")
    return (
        float(g.get("x", 0)),
        float(g.get("y", 0)),
        float(g.get("x", 0)) + float(g.get("width", 0)),
        float(g.get("y", 0)) + float(g.get("height", 0)),
    )


def tepi_elips(kotak_asal, kotak_tujuan):
    """Titik pada tepi elips asal yang mengarah ke pusat elips tujuan."""
    x1, y1, x2, y2 = kotak_asal
    a, b = (x2 - x1) / 2, (y2 - y1) / 2
    cx, cy = (x1 + x2) / 2, (y1 + y2) / 2
    tx, ty = (kotak_tujuan[0] + kotak_tujuan[2]) / 2, (kotak_tujuan[1] + kotak_tujuan[3]) / 2
    dx, dy = tx - cx, ty - cy
    if dx == 0 and dy == 0:
        return (cx, cy), ("0.5", "0.5")
    t = 1 / math.sqrt((dx / a) ** 2 + (dy / b) ** 2)
    px, py = cx + dx * t, cy + dy * t
    return (px, py), ("%.3f" % ((px - x1) / (2 * a)), "%.3f" % ((py - y1) / (2 * b)))


def main():
    akar = ET.parse(SOURCE).getroot()
    model = akar.find("diagram").find("mxGraphModel")
    cells = list(model.iter("mxCell"))
    peta = {c.get("id"): c for c in cells if c.get("vertex") == "1"}
    kotak_peta = {k: kotak(v) for k, v in peta.items()}

    login = kotak_peta["uc-login"]
    lcx = (login[0] + login[2]) / 2
    kiri = [c for c in cells if c.get("edge") == "1" and c.get("target") == "uc-login"
            and kotak_peta[c.get("source")][0] < lcx]
    kanan = [c for c in cells if c.get("edge") == "1" and c.get("target") == "uc-login"
             and kotak_peta[c.get("source")][0] >= lcx]
    # Dua batang tegak di lorong kosong kiri dan kanan Login, agar tiga belas
    # garis putus-putus tidak menumpuk di satu titik dan tidak menembus elips.
    jalur_kiri = max(kotak_peta[c.get("source")][2] for c in kiri) + 12
    jalur_kanan = min(kotak_peta[c.get("source")][0] for c in kanan) - 12
    puncak = login[1] + (login[3] - login[1]) / 2

    for c in cells:
        if c.get("edge") != "1":
            continue
        sumber, tujuan = kotak_peta[c.get("source")], kotak_peta[c.get("target")]
        _, keluar = tepi_elips(sumber, tujuan)
        _, masuk = tepi_elips(tujuan, sumber)
        gaya_lama = c.get("style") or ""
        gaya = (
            "html=1;strokeColor=#000000;rounded=0;endArrow=open;endSize=6;"
            "exitX=%s;exitY=%s;entryX=%s;entryY=%s;" % (keluar[0], keluar[1], masuk[0], masuk[1])
        )
        if "dashed=1" in gaya_lama:
            gaya += "dashed=1;"
        c.set("style", gaya)
        g = c.find("mxGeometry")
        for p in list(g):
            g.remove(p)
        if c.get("target") == "uc-login":
            tengah = (sumber[1] + sumber[3]) / 2
            if sumber[0] < lcx:
                titik = [(sumber[2], tengah), (jalur_kiri, tengah), (jalur_kiri, puncak)]
                c.set("style", gaya.replace("exitX=%s" % keluar[0], "exitX=1")
                       .replace("entryX=%s;entryY=%s" % masuk, "entryX=0;entryY=0.5"))
            else:
                titik = [(sumber[0], tengah), (jalur_kanan, tengah), (jalur_kanan, puncak)]
                c.set("style", gaya.replace("exitX=%s" % keluar[0], "exitX=0")
                       .replace("entryX=%s;entryY=%s" % masuk, "entryX=1;entryY=0.5"))
            larik = ET.SubElement(g, "Array", {"as": "points"})
            for x, y in titik:
                ET.SubElement(larik, "mxPoint", {"x": "%.1f" % x, "y": "%.1f" % y})

    ekspor(akar, OUT, 3, 12)
    ET.ElementTree(akar).write(TARGET, encoding="utf-8", xml_declaration=True)
    print("Tulis:", TARGET.name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
