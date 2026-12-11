"""Buat tiga berkas draw.io Bab IV: Gambar 4.1, 4.3, dan 4.14.

Jalankan dari folder Apps/diagrams: python _buat_gambar_bab4.py
Keluaran: gambar-bab4/4-1-flowchart.drawio, 4-3-gambaran-umum.drawio, 4-14-gantt.drawio
"""

from pathlib import Path
from xml.sax.saxutils import escape

HERE = Path(__file__).resolve().parent
OUT = HERE / "gambar-bab4"

RECT = (
    "rounded=0;whiteSpace=wrap;html=1;fillColor=#FFFFFF;strokeColor=#000000;"
    "fontFamily=Helvetica;fontSize=11;fontColor=#000000;"
)
TERM = (
    "rounded=1;arcSize=50;whiteSpace=wrap;html=1;fillColor=#FFFFFF;strokeColor=#000000;"
    "fontFamily=Helvetica;fontSize=11;fontColor=#000000;"
)
DEC = (
    "rhombus;whiteSpace=wrap;html=1;fillColor=#FFFFFF;strokeColor=#000000;"
    "fontFamily=Helvetica;fontSize=11;fontColor=#000000;"
)
GROUP = (
    "rounded=0;whiteSpace=wrap;html=1;fillColor=none;strokeColor=#000000;"
    "verticalAlign=top;fontFamily=Helvetica;fontSize=12;fontStyle=1;fontColor=#000000;"
)
EDGE = (
    "edgeStyle=orthogonalEdgeStyle;rounded=0;html=1;strokeColor=#000000;"
    "endArrow=classic;endSize=7;labelBackgroundColor=#FFFFFF;"
    "fontFamily=Helvetica;fontSize=10;fontColor=#000000;"
)


class Diagram:
    def __init__(self, width, height):
        self.width = width
        self.height = height
        self.cells = []

    def node(self, cid, value, x, y, w, h, style=RECT):
        self.cells.append(
            f'        <mxCell id="{cid}" value="{escape(value)}" style="{style}" vertex="1" parent="1">\n'
            f'          <mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry" />\n'
            f"        </mxCell>"
        )

    def edge(self, cid, source, target, value="", exit_=None, entry=None, points=None, style=EDGE,
             offset=None):
        s = style
        if exit_:
            s += f"exitX={exit_[0]};exitY={exit_[1]};"
        if entry:
            s += f"entryX={entry[0]};entryY={entry[1]};"
        inner = ""
        if points:
            inner += '            <Array as="points">\n'
            for px, py in points:
                inner += f'              <mxPoint x="{px}" y="{py}" />\n'
            inner += "            </Array>\n"
        if offset:
            inner += f'            <mxPoint x="{offset[0]}" y="{offset[1]}" as="offset" />\n'
        if inner:
            geo = '<mxGeometry relative="1" as="geometry">\n' + inner + "          </mxGeometry>"
        else:
            geo = '<mxGeometry relative="1" as="geometry" />'
        self.cells.append(
            f'        <mxCell id="{cid}" value="{escape(value)}" style="{s}" edge="1" parent="1" '
            f'source="{source}" target="{target}">\n          {geo}\n        </mxCell>'
        )

    def line(self, cid, x1, y1, x2, y2, dashed=False, color="#B3B3B3"):
        style = f"endArrow=none;html=1;strokeColor={color};"
        if dashed:
            style += "dashed=1;dashPattern=2 3;"
        self.cells.append(
            f'        <mxCell id="{cid}" value="" style="{style}" edge="1" parent="1">\n'
            f'          <mxGeometry relative="1" as="geometry">\n'
            f'            <mxPoint x="{x1}" y="{y1}" as="sourcePoint" />\n'
            f'            <mxPoint x="{x2}" y="{y2}" as="targetPoint" />\n'
            f"          </mxGeometry>\n        </mxCell>"
        )

    def save(self, path):
        body = "\n".join(self.cells)
        xml = (
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<mxfile host="Electron" agent="draw.io" pages="1">\n'
            '  <diagram id="d" name="Diagram">\n'
            f'    <mxGraphModel grid="1" page="1" gridSize="10" guides="1" tooltips="1" connect="1" '
            f'arrows="1" fold="1" pageScale="1" pageWidth="{self.width}" pageHeight="{self.height}" '
            'background="#FFFFFF" math="0" shadow="0">\n'
            "      <root>\n"
            '        <mxCell id="0" />\n'
            '        <mxCell id="1" parent="0" />\n'
            f"{body}\n"
            "      </root>\n"
            "    </mxGraphModel>\n"
            "  </diagram>\n"
            "</mxfile>\n"
        )
        path.write_text(xml, encoding="utf-8")
        print("Tulis:", path)


def gambar_4_1():
    d = Diagram(760, 850)
    d.node("n_start", "Mulai", 170, 10, 120, 50, TERM)
    d.node("n_p1", "Pelanggan memesan", 90, 90, 280, 50)
    d.node("n_p2", "Kasir mencatat pesanan pada buku", 90, 170, 280, 50)
    d.node("n_d1", "Bahan mencukupi?", 100, 250, 260, 100, DEC)
    d.node("n_p3", "Barista menyiapkan minuman", 90, 380, 280, 50)
    d.node("n_p4", "Kasir menerima pembayaran", 90, 460, 280, 50)
    d.node("n_p5", "Mencatat pembayaran pada buku", 90, 540, 280, 50)
    d.node("n_p6", "Rekap penjualan harian", 90, 620, 280, 50)
    d.node("n_p7", "Memeriksa stok secara manual", 90, 700, 280, 50)
    d.node("n_end", "Selesai", 170, 780, 120, 50, TERM)
    d.node("n_p8", "Membeli bahan mendadak", 450, 270, 220, 60)

    d.edge("e1", "n_start", "n_p1", exit_=(0.5, 1), entry=(0.5, 0))
    d.edge("e2", "n_p1", "n_p2", exit_=(0.5, 1), entry=(0.5, 0))
    d.edge("e3", "n_p2", "n_d1", exit_=(0.5, 1), entry=(0.5, 0))
    d.edge("e4", "n_d1", "n_p3", "Ya", exit_=(0.5, 1), entry=(0.5, 0), offset=(8, 0))
    d.edge("e5", "n_d1", "n_p8", "Tidak", exit_=(1, 0.5), entry=(0, 0.5), offset=(0, -10))
    d.edge("e6", "n_p8", "n_p3", "", exit_=(0.5, 1), entry=(1, 0.5), points=[(560, 405)])
    d.edge("e7", "n_p3", "n_p4", exit_=(0.5, 1), entry=(0.5, 0))
    d.edge("e8", "n_p4", "n_p5", exit_=(0.5, 1), entry=(0.5, 0))
    d.edge("e9", "n_p5", "n_p6", exit_=(0.5, 1), entry=(0.5, 0))
    d.edge("e10", "n_p6", "n_p7", exit_=(0.5, 1), entry=(0.5, 0))
    d.edge("e11", "n_p7", "n_end", exit_=(0.5, 1), entry=(0.5, 0))
    d.save(OUT / "4-1-flowchart.drawio")


def gambar_4_3():
    d = Diagram(1010, 620)
    d.node("g_app", "Aplikasi kasir Flutter (Android)", 30, 240, 200, 110)
    d.node("g_api", "API NestJS (REST)", 330, 240, 200, 110)
    d.node("g_pred", "Layanan prediksi Python (Random Forest)", 330, 470, 200, 100)
    d.node("g_db", "PostgreSQL", 620, 110, 350, 350, GROUP)
    d.node("g_ops", "Skema operasional", 650, 165, 290, 60)
    d.node("g_etl", "Penjadwal ETL", 725, 275, 140, 50)
    d.node("g_anl", "Skema analitik", 650, 375, 290, 60)

    d.edge("a1", "g_app", "g_api", "HTTP/JSON", exit_=(1, 0.5), entry=(0, 0.5), offset=(0, -10))
    d.edge("a2", "g_api", "g_pred", "HTTP internal", exit_=(0.5, 1), entry=(0.5, 0),
           offset=(-10, 0))
    d.edge("a3", "g_api", "g_ops", "SQL (Prisma)", exit_=(1, 0.2), entry=(0, 0.5),
           offset=(0, -12))
    d.edge("a4", "g_api", "g_anl", "Baca agregat", exit_=(1, 0.55), entry=(0, 0.5),
           points=[(570, 300), (570, 405)], offset=(0, -12))
    d.edge("a5", "g_ops", "g_etl", "tiap 30 menit", exit_=(0.5, 1), entry=(0.5, 0),
           offset=(0, -14))
    d.edge("a6", "g_etl", "g_anl", "", exit_=(0.5, 1), entry=(0.5, 0))
    d.save(OUT / "4-3-gambaran-umum.drawio")


def gambar_4_14():
    tahap = [
        ("Penyiapan lingkungan dan basis data", 1, 2),
        ("Pembangunan API autentikasi dan katalog", 2, 3),
        ("Pembangunan modul transaksi dan inventaris", 4, 3),
        ("Pembangunan gudang data dan ETL", 6, 2),
        ("Pembangunan aplikasi kasir", 7, 3),
        ("Pembangunan layanan prediksi", 9, 2),
        ("Pengujian dan penyebaran", 10, 3),
    ]
    minggu = 12
    kolom_x, kolom_w = 20, 250
    x0, sel = 270, 50
    d = Diagram(kolom_x + kolom_w + 20 + minggu * sel, 420)
    HEAD = (
        "rounded=0;whiteSpace=wrap;html=1;fillColor=#F2F2F2;strokeColor=#B3B3B3;"
        "fontFamily=Helvetica;fontSize=11;fontColor=#000000;"
    )
    TASK = (
        "rounded=0;whiteSpace=wrap;html=1;fillColor=#FFFFFF;strokeColor=#B3B3B3;align=left;"
        "spacingLeft=6;fontFamily=Helvetica;fontSize=11;fontColor=#000000;"
    )
    BAR = (
        "rounded=0;whiteSpace=wrap;html=1;fillColor=#E6E6E6;strokeColor=#000000;"
        "fontFamily=Helvetica;fontSize=9;fontColor=#000000;"
    )

    d.node("h_tahap", "Tahap", kolom_x, 40, kolom_w, 34, HEAD)
    for i in range(1, minggu + 1):
        d.node(f"h_m{i}", f"M{i}", x0 + (i - 1) * sel, 40, sel, 34, HEAD)

    for i, (nama, mulai, lama) in enumerate(tahap):
        y = 80 + i * 42
        d.node(f"t{i}", nama, kolom_x, y, kolom_w, 42, TASK)
        d.node(f"b{i}", "", x0 + (mulai - 1) * sel, y + 8, lama * sel, 26, BAR)
        d.line(f"l{i}", kolom_x, y + 42, x0 + minggu * sel, y + 42)

    for i in range(minggu + 1):
        d.line(f"v{i}", x0 + i * sel, 40, x0 + i * sel, 80 + len(tahap) * 42, dashed=True)
    d.save(OUT / "4-14-gantt.drawio")


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    gambar_4_1()
    gambar_4_3()
    gambar_4_14()


if __name__ == "__main__":
    main()
