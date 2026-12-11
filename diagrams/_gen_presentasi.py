# -*- coding: utf-8 -*-
"""Membuat Apps/diagrams/presentasi-10menit.drawio (6 halaman ringkas)."""
import xml.sax.saxutils as su

OUT = "presentasi-10menit.drawio"

FONT = "fontFamily=Helvetica;fontColor=#000000;"
ST_TITLE = ("rounded=0;whiteSpace=wrap;html=1;fillColor=#EDEDED;strokeColor=#000000;"
            "fontStyle=1;fontSize=14;" + FONT)
ST_LANE = ("rounded=0;whiteSpace=wrap;html=1;fillColor=#FFFFFF;strokeColor=#000000;"
           "strokeWidth=1;")
ST_HEAD = ("rounded=0;whiteSpace=wrap;html=1;fillColor=#F0F0F0;strokeColor=#000000;"
           "fontStyle=1;fontSize=12;" + FONT)
ST_ACT = ("rounded=1;arcSize=16;whiteSpace=wrap;html=1;fillColor=#FFFFFF;strokeColor=#000000;"
          "strokeWidth=1;fontSize=11;" + FONT + "shadow=0;spacingLeft=8;spacingRight=8;")
ST_DEC = ("rhombus;whiteSpace=wrap;html=1;fillColor=#FFFFFF;strokeColor=#000000;"
          "strokeWidth=1;fontSize=10;" + FONT + "shadow=0;")
ST_START = ("ellipse;html=1;shape=startState;fillColor=#000000;strokeColor=#000000;strokeWidth=1;")
ST_END = ("ellipse;html=1;shape=endState;fillColor=#000000;strokeColor=#000000;strokeWidth=3;")
ST_NOTE = ("rounded=0;whiteSpace=wrap;html=1;fillColor=#F7F7F7;strokeColor=#000000;"
           "dashed=1;fontSize=10;" + FONT + "align=left;spacingLeft=8;verticalAlign=middle;")
ST_TEXT = ("text;html=1;whiteSpace=wrap;align=left;verticalAlign=top;fontSize=10;" + FONT)
ST_LIFE = "endArrow=none;dashed=1;html=1;strokeColor=#000000;strokeWidth=1;"
ST_ACTBAR = ("rounded=0;whiteSpace=wrap;html=1;fillColor=#FFFFFF;strokeColor=#000000;"
             "strokeWidth=1;")
ST_CALL = ("html=1;verticalAlign=bottom;endArrow=block;endFill=1;strokeColor=#000000;"
           "fontSize=10;" + FONT + "labelBackgroundColor=#FFFFFF;")
ST_RET = ("html=1;verticalAlign=bottom;endArrow=open;endFill=0;dashed=1;strokeColor=#000000;"
          "fontSize=10;" + FONT + "labelBackgroundColor=#FFFFFF;")
ST_SELF = ("html=1;verticalAlign=bottom;endArrow=block;endFill=1;strokeColor=#000000;"
           "fontSize=10;" + FONT + "labelBackgroundColor=#FFFFFF;edgeStyle=orthogonalEdgeStyle;")
ST_FRAME = ("rounded=0;whiteSpace=wrap;html=1;fillColor=none;strokeColor=#000000;dashed=1;"
            "verticalAlign=top;align=left;spacingLeft=8;spacingTop=4;fontSize=10;" + FONT)
ST_ACTOR = ("shape=umlActor;verticalLabelPosition=bottom;verticalAlign=top;html=1;"
            "outlineConnect=0;fillColor=#FFFFFF;strokeColor=#000000;fontSize=11;" + FONT)
ST_NAME = ("text;html=1;whiteSpace=wrap;align=center;verticalAlign=middle;fontSize=11;" + FONT)
ST_BOX = ("rounded=0;whiteSpace=wrap;html=1;fillColor=#FFFFFF;strokeColor=#000000;"
          "fontSize=11;" + FONT)


def esc(s):
    return su.escape(str(s), {'"': '&quot;'})


def v(cid, val, style, x, y, w, h):
    return ('<mxCell id="%s" value="%s" style="%s" vertex="1" parent="1">'
            '<mxGeometry x="%.0f" y="%.0f" width="%.0f" height="%.0f" as="geometry" /></mxCell>'
            % (cid, esc(val), style, x, y, w, h))


def e(cid, val, style, pts, extra=""):
    body = ""
    if pts:
        body = '<Array as="points">%s</Array>' % "".join(
            '<mxPoint x="%.0f" y="%.0f" />' % (p[0], p[1]) for p in pts[1:-1])
    return ('<mxCell id="%s" value="%s" style="%s" edge="1" parent="1">'
            '<mxGeometry relative="1" as="geometry">'
            '<mxPoint x="%.0f" y="%.0f" as="sourcePoint" />%s'
            '<mxPoint x="%.0f" y="%.0f" as="targetPoint" />'
            '</mxGeometry></mxCell>'
            % (cid, esc(val), style, pts[0][0], pts[0][1], body, pts[-1][0], pts[-1][1]))


docs = []          # (id, name, width, height, [xml...])
warnings = []


# ---------------------------------------------------------------- activity
ROW_TOP = 150
ROW_H = 104
LW = 340
NODE_W = 290
GAP = 25


def activity(pid, name, title, lanes, nodes, edges, notes=None):
    """nodes: (key, lane, row, label, kind) ; edges: (src, tgt, label, route)"""
    w = 20 + len(lanes) * LW + 20
    maxrow = max(n[2] for n in nodes)
    content_end = ROW_TOP + (maxrow + 1) * ROW_H + 24
    h = content_end + (86 if notes else 24)
    cells = [v(pid + "-t", title, ST_TITLE, 20, 18, w - 40, 36)]
    body_h = content_end - 74
    geo = {}
    for i, ln in enumerate(lanes):
        lx = 20 + i * LW
        cells.append(v("%s-lb%d" % (pid, i), "", ST_LANE, lx, 74, LW, body_h))
        cells.append(v("%s-lh%d" % (pid, i), ln, ST_HEAD, lx, 74, LW, 44))
    hh = {"action": 56, "decision": 92, "start": 36, "end": 36, "note": 56}
    for (key, lane, row, label, kind) in nodes:
        hgt = hh[kind]
        nw = NODE_W
        if kind in ("start", "end"):
            nw = hgt = 36
        x = 20 + lane * LW + (LW - nw) / 2.0
        y = ROW_TOP + row * ROW_H + (ROW_H - hgt) / 2.0
        geo[key] = (x, y, nw, hgt, lane, row)
        st = {"action": ST_ACT, "decision": ST_DEC, "start": ST_START,
              "end": ST_END, "note": ST_NOTE}[kind]
        cells.append(v(pid + "-" + key, label, st, x, y, nw, hgt))
    for i, (cid, tgt, label, route) in enumerate(edges):
        sx, sy, sw, sh, sl, sr = geo[cid]
        tx, ty, tw, th, tl, tr = geo[tgt]
        scx = sx + sw / 2.0
        tcx = tx + tw / 2.0
        if route == "back":
            chan = w - 26
            s = (sx + sw, sy + sh / 2.0)
            t = (tx + tw, ty + th / 2.0)
            pts = [s, s, (chan, s[1]), (chan, t[1]), (t[0] + 14, t[1]), t]
            st = ST_ACT and ST_CALL + "exitX=1;exitY=0.5;entryX=1;entryY=0.5;"
        else:
            gutter = ROW_TOP + sr * ROW_H + ROW_H - 6
            s = (scx, sy + sh)
            t = (tcx, ty)
            if abs(scx - tcx) < 1:
                pts = [s, t]
            else:
                pts = [s, s, (scx, gutter), (tcx, gutter), (tcx, gutter), t]
            st = ST_CALL
        cells.append(e("%s-e%d" % (pid, i), label, st, pts))
    if notes:
        cells.append(v(pid + "-note", notes, ST_TEXT, 20, content_end + 14, w - 40, 60))
    docs.append((pid, name, w, h, cells))


# ---------------------------------------------------------------- sequence
SP = 240
HEAD_Y = 90


def sequence(pid, name, title, parts, msgs, notes=None, frames=None):
    """parts: (label, kind) kind=actor|box ; msgs: (src, tgt, label, type)"""
    n = len(parts)
    w = 40 + n * SP
    cxs = [60 + i * SP + SP / 2.0 for i in range(n)]
    y = 200
    placed = []
    for m in msgs:
        placed.append(y)
        y += 34 if m[3] == "self" else 44
    last_y = placed[-1]
    h = last_y + 90 + (30 if notes else 0)
    cells = [v(pid + "-t", title, ST_TITLE, 20, 18, w - 40, 36)]
    head_bottom = []
    for i, (label, kind) in enumerate(parts):
        if kind == "actor":
            # figur aktor tanpa label; nama digambar sendiri di bawahnya agar garis
            # hidup benar-benar menyambung dari ujung bawah nama
            cells.append(v("%s-h%d" % (pid, i), "", ST_ACTOR,
                           cxs[i] - 20, HEAD_Y, 40, 60))
            cells.append(v("%s-n%d" % (pid, i), label, ST_NAME,
                           cxs[i] - 70, HEAD_Y + 61, 140, 20))
            hh = 83
        else:
            hh = 44
            cells.append(v("%s-h%d" % (pid, i), label, ST_BOX,
                           cxs[i] - 85, HEAD_Y, 170, hh))
        head_bottom.append(HEAD_Y + hh)
    # garis hidup (lifeline): menempel tepat di bawah kepala, putus-putus
    for i in range(n):
        cells.append(e("%s-life%d" % (pid, i), "", ST_LIFE,
                       [(cxs[i], head_bottom[i]), (cxs[i], head_bottom[i]),
                        (cxs[i], last_y + 46)]))
    # kotak aktivasi (activation bar) pada setiap peserta selain aktor
    act = {}
    for (src, tgt, label, typ), my in zip(msgs, placed):
        for k in {src, tgt}:
            lo, hi = act.get(k, (my, my))
            act[k] = (min(lo, my), max(hi, my))
    for i in sorted(act):
        if parts[i][1] == "actor":
            # aktor tetap diberi batang aktivasi tipis agar garis hidupnya terlihat
            lo, hi = act[i]
            cells.append(v("%s-act%d" % (pid, i), "", ST_ACTBAR, cxs[i] - 5, lo - 10, 10, (hi + 16) - (lo - 10)))
            continue
        lo, hi = act[i]
        ay0, ay1 = lo - 12, hi + 18
        cells.append(v("%s-act%d" % (pid, i), "", ST_ACTBAR, cxs[i] - 6, ay0, 12, ay1 - ay0))
    if frames:
        for (i0, i1, a, b, label) in frames:
            fy = placed[a] - 46
            fh = placed[b] + 38 - fy
            cells.append(v("%s-fr%d" % (pid, i0), label, ST_FRAME,
                           cxs[i0] - 70, fy, (cxs[i1] - cxs[i0]) + 140, fh))
    for i, ((src, tgt, label, typ), my) in enumerate(zip(msgs, placed)):
        if typ == "self":
            pts = [(cxs[src], my - 22), (cxs[src], my - 22),
                   (cxs[src] + 64, my - 22), (cxs[src] + 64, my), (cxs[src], my)]
            st = ST_SELF
        elif typ == "ret":
            pts = [(cxs[src], my), (cxs[src], my), (cxs[tgt], my)]
            st = ST_RET
        else:
            pts = [(cxs[src], my), (cxs[src], my), (cxs[tgt], my)]
            st = ST_CALL
        cells.append(e("%s-m%d" % (pid, i), label, st, pts))
    if notes:
        cells.append(v(pid + "-note", notes, ST_TEXT, 20, h - 62, w - 40, 50))
    docs.append((pid, name, w, h, cells))


# ================================================================ HALAMAN 0
def overview():
    pid = "P0"
    w, h = 1520, 590
    cells = [v(pid + "-t", "Peta Alur Aplikasi Hallo.Kafein — satu transaksi, empat lapis manfaat",
               ST_TITLE, 20, 18, w - 40, 36)]
    boxes = {}
    data = [
        # key, x, y, w, h, title, detail
        ("m1", 40, 110, 270, 120, "1 · Masuk & mode Owner",
         "Login email + sandi;<br>PIN untuk fitur owner;<br>sesi berakhir 20 menit"),
        ("m2", 350, 110, 270, 120, "2 · Kasir (POS)",
         "Katalog → keranjang →<br>checkout → bayar tunai/QRIS<br>→ antrean"),
        ("m3", 660, 110, 270, 120, "3 · Persediaan",
         "Resep memotong stok<br>per transaksi; ledger,<br>lot FIFO, opname"),
        ("m4", 970, 110, 270, 120, "4 · Analitik",
         "ETL tiap 30 menit →<br>schema analytics →<br>dashboard BI"),
        ("m5", 1280, 110, 200, 120, "5 · Keputusan",
         "Prediksi 14 hari →<br>ROP → saran belanja"),
    ]
    for key, x, y, bw, bh, t, d in data:
        boxes[key] = (x, y, bw, bh)
        cells.append(v("%s-%s" % (pid, key),
                       '<b>%s</b><br><font style="font-size:10px">%s</font>' % (t, d),
                       ST_ACT, x, y, bw, bh))
    # komponen teknis
    comp = [
        ("c1", 350, 300, 270, 90, "Aplikasi Kasir · Flutter",
         "keranjang, secure storage, sinkronisasi"),
        ("c2", 660, 300, 270, 90, "API Server · NestJS",
         "harga & stok dihitung di server; idempoten"),
        ("c3", 970, 300, 270, 90, "PostgreSQL",
         "schema public + schema analytics"),
        ("c4", 1280, 300, 200, 90, "Layanan ML · Python",
         "Random Forest 200 pohon"),
    ]
    for key, x, y, bw, bh, t, d in comp:
        boxes[key] = (x, y, bw, bh)
        cells.append(v("%s-%s" % (pid, key),
                       '<b>%s</b><br><font style="font-size:10px">%s</font>' % (t, d),
                       ST_NOTE, x, y, bw, bh))
    # panah horizontal antar tahap
    for i, (a, b, lbl) in enumerate([("m1", "m2", ""), ("m2", "m3", "pemakaian bahan"),
                                     ("m3", "m4", "data transaksi"),
                                     ("m4", "m5", "indikator & riwayat")]):
        ax, ay, aw, ah = boxes[a]
        bx, by, bw2, bh = boxes[b]
        pts = [(ax + aw, ay + ah / 2.0), (ax + aw, ay + ah / 2.0), (bx, by + bh / 2.0)]
        cells.append(e("%s-h%d" % (pid, i), lbl, ST_CALL, pts))
    # panah turun ke komponen
    for a, b in [("m2", "c1"), ("m3", "c2"), ("m4", "c3"), ("m5", "c4")]:
        ax, ay, aw, ah = boxes[a]
        bx, by, bw2, bh = boxes[b]
        pts = [(ax + aw / 2.0, ay + ah), (ax + aw / 2.0, ay + ah), (bx + bw2 / 2.0, by)]
        cells.append(e("%s-v%s" % (pid, b), "", ST_CALL, pts))
    # umpan balik keputusan -> persediaan (pembelian)
    pts = [(1330, 110), (1330, 70), (470, 70), (470, 110)]
    cells.append(e(pid + "-fb", "pembelian menambah stok (umpan balik)", ST_CALL, pts))
    cells.append(v(pid + "-ket",
                   "Inti sistem: satu transaksi kasir menjadi sumber data tunggal bagi stok, laporan, dan keputusan pengadaan.",
                   ST_TEXT, 40, 528, w - 80, 40))
    docs.append((pid, "00 Peta menyeluruh", w, h, cells))


# ================================================================ A1
def a1():
    lanes = ["Barista", "Aplikasi Kasir", "Server Aplikasi", "Basis Data"]
    nodes = [
        ("s", 0, 0, "", "start"),
        ("b1", 0, 1, "Masuk dan membuka kasir", "action"),
        ("a1", 1, 2, "Memuat daftar menu", "action"),
        ("b2", 0, 3, "Memilih menu, ukuran,<br>dan tambahan", "action"),
        ("a2", 1, 4, "Mengirim pesanan<br>ke server", "action"),
        ("p1", 2, 5, "Memeriksa sesi dan stok,<br>menghitung total di server", "action"),
        ("d1", 2, 6, "Stok cukup?", "decision"),
        ("a3", 1, 7, "Menampilkan pesan<br>stok tidak mencukupi", "action"),
        ("p2", 2, 8, "Mengurangi stok<br>sesuai resep", "action"),
        ("db1", 3, 9, "Menyimpan pesanan<br>dan mutasi stok", "action"),
        ("b3", 0, 10, "Menerima bayar tunai<br>atau konfirmasi QRIS", "action"),
        ("p3", 2, 11, "Menandai lunas dan<br>menghitung kembalian", "action"),
        ("a4", 1, 12, "Menampilkan struk<br>dan nomor antrean", "action"),
        ("e", 0, 13, "", "end"),
    ]
    edges = [
        ("s", "b1", "", "auto"), ("b1", "a1", "", "auto"),
        ("a1", "b2", "", "auto"), ("b2", "a2", "", "auto"),
        ("a2", "p1", "", "auto"), ("p1", "d1", "", "auto"),
        ("d1", "a3", "Tidak", "auto"), ("a3", "b2", "", "back"),
        ("d1", "p2", "Ya", "auto"), ("p2", "db1", "", "auto"),
        ("db1", "b3", "", "auto"), ("b3", "p3", "", "auto"),
        ("p3", "a4", "", "auto"), ("a4", "e", "", "auto"),
    ]
    activity("P1", "A1 Alur kasir", "A1 · Diagram Aktivitas — alur kasir: memesan → membayar → mengambil antrean",
             lanes, nodes, edges,
             notes="Harga, diskon, pajak, dan ketersediaan stok ditentukan server; aplikasi hanya menampilkan. "
                   "Bila jaringan putus, pesanan tidak tercatat dua kali.")


# ================================================================ A2
def a2():
    lanes = ["Owner", "Server Aplikasi", "Penjadwal Data", "Basis Data Analitik", "Layanan Prediksi"]
    nodes = [
        ("s", 2, 0, "", "start"),
        ("sc", 2, 1, "Menyalin data transaksi<br>setiap 30 menit", "action"),
        ("db2", 3, 2, "Menyimpan data penjualan,<br>pemakaian, dan pembelian", "action"),
        ("o1", 0, 3, "Membuka dashboard<br>dan memilih periode", "action"),
        ("p1", 1, 4, "Mengambil ringkasan<br>penjualan", "action"),
        ("o2", 0, 5, "Membaca omzet, transaksi,<br>dan menu terlaris", "action"),
        ("o3", 0, 6, "Membuka prediksi<br>dan saran belanja", "action"),
        ("p3", 1, 7, "Meminta perkiraan<br>14 hari", "action"),
        ("d1", 1, 8, "Riwayat cukup?", "decision"),
        ("stop", 1, 9, "", "end"),
        ("ml1", 4, 9, "Menghitung perkiraan<br>14 hari ke depan", "action"),
        ("p4", 1, 10, "Menghitung batas aman stok<br>dan saran belanja", "action"),
        ("o4", 0, 11, "Meninjau status dan<br>memutuskan pembelian", "action"),
        ("e", 0, 12, "", "end"),
    ]
    edges = [
        ("s", "sc", "", "auto"), ("sc", "db2", "", "auto"),
        ("db2", "o1", "setelah data siap", "auto"),
        ("o1", "p1", "", "auto"), ("p1", "o2", "", "auto"),
        ("o2", "o3", "", "auto"), ("o3", "p3", "", "auto"),
        ("p3", "d1", "", "auto"),         ("d1", "stop", "Tidak · data belum cukup", "auto"),
        ("d1", "ml1", "Ya", "auto"), ("ml1", "p4", "", "auto"),
        ("p4", "o4", "", "auto"), ("o4", "e", "", "auto"),
    ]
    activity("P2", "A2 Alur data & keputusan",
             "A2 · Diagram Aktivitas — alur data: transaksi → penyalinan data → dashboard → prediksi → saran belanja",
             lanes, nodes, edges,
             notes="Penyalinan data berjalan di latar sehingga dashboard dapat tertinggal paling lama 30 menit. "
                   "Prediksi memakai urutan waktu; batas aman stok memakai waktu tunggu 7 hari, pemakaian 28 hari, "
                   "dan target stok 30 hari.")


# ================================================================ S1
def s1():
    parts = [("Barista", "actor"), ("Aplikasi Kasir", "box"),
             ("API Server", "box"), ("PostgreSQL", "box")]
    msgs = [
        (0, 1, "1: pilih menu, ukuran & tambahan", "call"),
        (1, 1, "2: susun keranjang + estimasi harga", "self"),
        (0, 1, "3: tekan Bayar", "call"),
        (1, 2, "4: POST /orders · Idempotency-Key", "call"),
        (2, 3, "5: SELECT stok & resep (FOR UPDATE)", "call"),
        (3, 2, "6: on_hand, reserved, komposisi resep", "ret"),
        (2, 2, "7: validasi sesi & idempotensi; hitung harga, diskon, PPN 11%", "self"),
        (2, 1, "8: 409 · stok tidak mencukupi", "ret"),
        (1, 0, "9: pesan: sesuaikan keranjang", "ret"),
        (2, 3, "10: BEGIN · order, item, stock_ledger, reservasi · COMMIT", "call"),
        (2, 1, "11: 201 Created · total, kembalian, nomor antrean", "ret"),
        (1, 0, "12: struk & nomor antrean", "ret"),
        (0, 1, "13: tandai pesanan selesai", "call"),
        (1, 2, "14: PATCH /orders/:id/status {SELESAI}", "call"),
        (2, 3, "15: INSERT order_event + UPDATE status", "call"),
        (2, 1, "16: 200 OK", "ret"),
    ]
    frames = [(1, 2, 7, 8, "alt  [stok tidak mencukupi]")]
    sequence("P3", "S1 Sequence checkout", "S1 · Sequence Diagram — checkout & pembayaran (alur utama)",
             parts, msgs,
             notes="Catatan: seluruh perhitungan harga dan pengurangan stok terjadi di server; "
                   "cabang stok kurang mengembalikan 409 tanpa menyimpan pesanan.",
             frames=frames)


# ================================================================ S2
def s2():
    parts = [("Owner", "actor"), ("Aplikasi Kasir", "box"),
             ("API Server", "box"), ("PostgreSQL", "box"), ("Layanan ML", "box")]
    msgs = [
        (0, 1, "1: buka Prediksi & Saran Belanja (14 hari)", "call"),
        (1, 2, "2: GET /ml/forecast?days=14", "call"),
        (2, 3, "3: SELECT penjualan harian, resep, stok, pemakaian 28 hari", "call"),
        (3, 2, "4: deret harian + saldo stok", "ret"),
        (2, 2, "5: cek ketersediaan riwayat (minimal 28 hari)", "self"),
        (2, 4, "6: POST /predict {series, horizon=14}", "call"),
        (4, 4, "7: feature engineering: lag, weekday, rolling", "self"),
        (4, 4, "8: Random Forest + evaluasi walk-forward", "self"),
        (4, 2, "9: forecast 14 hari + MAE/MAPE/R²", "ret"),
        (2, 2, "10: d = konsumsi 28 hari ÷ 28; ROP = d×7 + safety stock; cover days", "self"),
        (2, 1, "11: status AMAN / REORDER / URGENT + qty saran", "ret"),
        (1, 0, "12: kartu prediksi + daftar belanja", "ret"),
        (0, 1, "13: putuskan pembelian (PO manual)", "call"),
    ]
    sequence("P4", "S2 Sequence prediksi", "S2 · Sequence Diagram — prediksi permintaan & saran pengadaan",
             parts, msgs,
             notes="Bila layanan ML tidak dapat dihubungi, API mengembalikan 503 dan aplikasi menampilkan "
                   "pemberitahuan tanpa angka perkiraan; data < 28 hari ditolak lebih awal.")


# ================================================================ S3
def s3():
    parts = [("Owner", "actor"), ("Scheduler", "box"), ("API Server", "box"),
             ("PostgreSQL public", "box"), ("PostgreSQL analytics", "box")]
    msgs = [
        (1, 2, "1: trigger ETL tiap 30 menit (cron)", "call"),
        (2, 3, "2: extract incremental (watermark): orders, items, stock_ledger", "call"),
        (3, 2, "3: baris baru sejak pemuatan terakhir", "ret"),
        (2, 2, "4: transform: kategori/kanal, normalisasi menu, HPP", "self"),
        (2, 4, "5: upsert fact_penjualan, fact_pemakaian_bahan, fact_pembelian", "call"),
        (2, 4, "6: refresh view OLAP", "call"),
        (0, 2, "7: GET /analytics/summary?from&to", "call"),
        (2, 4, "8: SELECT agregat view OLAP", "call"),
        (4, 2, "9: omzet, transaksi, AOV, menu terlaris, konsumsi bahan", "ret"),
        (2, 0, "10: 200 ringkasan periode", "ret"),
    ]
    sequence("P5", "S3 Sequence ETL & BI", "S3 · Sequence Diagram — ETL 30 menit & dashboard Business Intelligence",
             parts, msgs,
             notes="Angka dashboard dapat tertinggal paling lama satu siklus ETL (30 menit) dari transaksi terakhir di kasir.")


overview()
a1()
a2()
s1()
s2()
s3()

xml = ['<?xml version="1.0" encoding="utf-8"?>',
       '<mxfile host="Electron" agent="draw.io" pages="%d">' % len(docs)]
for pid, name, w, h, cells in docs:
    xml.append('<diagram id="%s" name="%s"><mxGraphModel grid="1" page="1" gridSize="10" '
               'guides="1" tooltips="1" connect="1" arrows="1" fold="1" pageScale="1" '
               'pageWidth="%d" pageHeight="%d" background="#FFFFFF" math="0" shadow="0">'
               '<root><mxCell id="0" /><mxCell id="1" parent="0" />' % (pid, esc(name), w, h))
    xml.extend(cells)
    xml.append('</root></mxGraphModel></diagram>')
xml.append('</mxfile>')
open(OUT, "w", encoding="utf-8", newline="\n").write("\n".join(xml))

# ---- verifikasi struktur
import xml.etree.ElementTree as ET
tree = ET.parse(OUT)
root = tree.getroot()
print("pages:", len(root.findall("diagram")))
for d in root.findall("diagram"):
    cells = d.findall(".//mxCell")
    ids = [c.get("id") for c in cells]
    assert len(ids) == len(set(ids)), "id duplikat di " + d.get("name")
    boxes = []
    for c in cells:
        if c.get("vertex") == "1":
            g = c.find("mxGeometry")
            boxes.append((c.get("id"), float(g.get("x")), float(g.get("y")),
                          float(g.get("width")), float(g.get("height"))))
    for i in range(len(boxes)):
        for j in range(i + 1, len(boxes)):
            a, b = boxes[i], boxes[j]
            if (a[1] < b[1] + b[3] - 1 and b[1] < a[1] + a[3] - 1 and
                    a[2] < b[2] + b[4] - 1 and b[2] < a[2] + a[4] - 1):
                skip = tuple(d.get("id") + s for s in ("-l", "-act", "-fr"))
                if not (a[0].startswith(skip) or b[0].startswith(skip)):
                    warnings.append("%s: tumpang tindih %s <-> %s" % (d.get("name"), a[0], b[0]))
    print("  %-24s %4.0f x %4.0f  cells=%d" % (d.get("name"), float(d.find('.//mxGraphModel').get('pageWidth')),
                                               float(d.find('.//mxGraphModel').get('pageHeight')), len(cells)))
print("warning:", len(warnings))
for w_ in warnings:
    print("  -", w_)
