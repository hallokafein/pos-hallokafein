"""Perutean garis ortogonal yang tidak menembus kotak.

Dipakai oleh pembuat diagram aktivitas, urutan, ERD, dan use case. Alat ini
mencari jalur siku-siku terpendek pada kisi koordinat dari tepi kotak sumber
ke tepi kotak tujuan, menghindari kotak lain, dan memberi penalti bila jalur
memotong atau menumpuk pada jalur yang sudah dipakai.
"""

from __future__ import annotations

import heapq

LANGKAH = 6
PENALTI_POTONG = 600.0
PENALTI_TUMPUK = 4000.0
PENALTI_BELOK = 30.0
PENALTI_HINDAR = 6.0
HINDAR_JARAK = 12.0
PENALTI_DEKAT = 3.5
DEKAT_KOTAK = 26.0
TEPI = 3.0


def _rapikan(titik):
    """Buang titik yang segaris atau berdekatan agar garis tidak bergerigi."""
    hasil = []
    for p in titik:
        if hasil and abs(hasil[-1][0] - p[0]) < 0.5 and abs(hasil[-1][1] - p[1]) < 0.5:
            continue
        hasil.append(p)
    lagi = True
    while lagi and len(hasil) >= 3:
        lagi = False
        for i in range(1, len(hasil) - 1):
            a, b, c = hasil[i - 1], hasil[i], hasil[i + 1]
            if (a[0] == b[0] == c[0]) or (a[1] == b[1] == c[1]):
                del hasil[i]
                lagi = True
                break
    return hasil


def _segmen_bertemu(a, b):
    """Apakah dua segmen ortogonal bersilangan atau menumpuk."""
    (ax1, ay1), (ax2, ay2) = a
    (bx1, by1), (bx2, by2) = b
    a_h = ay1 == ay2
    b_h = by1 == by2
    if a_h and b_h:
        if ay1 != by1:
            return 0.0
        lo = max(min(ax1, ax2), min(bx1, bx2))
        hi = min(max(ax1, ax2), max(bx1, bx2))
        return PENALTI_TUMPUK if hi > lo else 0.0
    if not a_h and not b_h:
        if ax1 != bx1:
            return 0.0
        lo = max(min(ay1, ay2), min(by1, by2))
        hi = min(max(ay1, ay2), max(by1, by2))
        return PENALTI_TUMPUK if hi > lo else 0.0
    # Satu mendatar, satu tegak.
    if not a_h:
        a, b = b, a
        (ax1, ay1), (ax2, ay2) = a
        (bx1, by1), (bx2, by2) = b
    # a mendatar, b tegak
    if min(bx1, bx2) <= ax1 <= max(bx1, bx2) and min(ay1, ay2) <= by1 <= max(ay1, ay2):
        return PENALTI_POTONG
    return 0.0


def _di_dalam(titik, kotak):
    x, y = titik
    return kotak[0] < x < kotak[2] and kotak[1] < y < kotak[3]


def rute(mulai, akhir, halangan, jalur_lain=(), hindari_x=()):
    """Kembalikan daftar titik belok dari `mulai` ke `akhir`.

    `mulai` dan `akhir` adalah titik di tepi kotak. `halangan` berisi kotak
    (x1, y1, x2, y2). `hindari_x` berisi koordinat x garis yang tidak boleh
    diikuti garis tegak, misalnya garis batas lajur. Hasil tidak memuat titik
    awal dan titik akhir.
    """
    xs = {mulai[0], akhir[0]}
    ys = {mulai[1], akhir[1]}
    for x1, y1, x2, y2 in halangan:
        xs.update((x1, x2))
        ys.update((y1, y2))
    for jalur in jalur_lain:
        for x, y in jalur:
            xs.add(x)
            ys.add(y)
    for x in list(xs):
        xs.update((x - LANGKAH, x + LANGKAH))
    for y in list(ys):
        ys.update((y - LANGKAH, y + LANGKAH))
    xs = sorted(xs)
    ys = sorted(ys)
    ix = {x: i for i, x in enumerate(xs)}
    iy = {y: i for i, y in enumerate(ys)}

    segmen_lain = []
    for jalur in jalur_lain:
        for a, b in zip(jalur, jalur[1:]):
            segmen_lain.append((a, b))

    mulai_i = (ix[mulai[0]], iy[mulai[1]])
    akhir_i = (ix[akhir[0]], iy[akhir[1]])

    def bebas(i, j):
        titik = (xs[i], ys[j])
        if titik == mulai or titik == akhir:
            return True
        return not any(_di_dalam(titik, kotak) for kotak in halangan)

    def dekat(i, j):
        """Penalti bila titik dekat sisi kotak, agar garis tidak menyusur kotak."""
        titik = (xs[i], ys[j])
        if titik == mulai or titik == akhir:
            return 0.0
        total = 0.0
        for x1, y1, x2, y2 in halangan:
            dx = max(x1 - titik[0], 0.0, titik[0] - x2)
            dy = max(y1 - titik[1], 0.0, titik[1] - y2)
            jarak = (dx * dx + dy * dy) ** 0.5
            if jarak < DEKAT_KOTAK:
                total += PENALTI_DEKAT * (DEKAT_KOTAK - jarak)
        return total

    # Arah: 0 mendatar, 1 tegak. Biaya awal 0 dengan arah bebas.
    terbuka = [(0.0, mulai_i[0], mulai_i[1], -1)]
    biaya = {(mulai_i[0], mulai_i[1], -1): 0.0}
    induk = {}
    tujuan = akhir_i

    while terbuka:
        biaya_kini, i, j, arah = heapq.heappop(terbuka)
        kunci = (i, j, arah)
        if biaya.get(kunci, 1e18) < biaya_kini:
            continue
        if (i, j) == tujuan:
            langkah = []
            k = kunci
            while k in induk:
                langkah.append((xs[k[0]], ys[k[1]]))
                k = induk[k]
            langkah.reverse()
            isi = langkah[1:-1] if langkah and langkah[-1] == akhir else langkah
            return _rapikan(isi)
        for di, dj, arah_baru in ((1, 0, 0), (-1, 0, 0), (0, 1, 1), (0, -1, 1)):
            ni, nj = i + di, j + dj
            if not (0 <= ni < len(xs) and 0 <= nj < len(ys)):
                continue
            if not bebas(ni, nj):
                continue
            seg = ((xs[i], ys[j]), (xs[ni], ys[nj]))
            tambah = abs(xs[ni] - xs[i]) + abs(ys[nj] - ys[j]) + dekat(ni, nj)
            if arah != -1 and arah != arah_baru:
                tambah += PENALTI_BELOK
            if arah_baru == 1:
                for hx in hindari_x:
                    jarak = abs(xs[ni] - hx)
                    if jarak < HINDAR_JARAK:
                        tambah += PENALTI_HINDAR * (HINDAR_JARAK - jarak)
            for lain in segmen_lain:
                tambah += _segmen_bertemu(seg, lain)
            baru = biaya_kini + tambah
            nk = (ni, nj, arah_baru)
            if baru < biaya.get(nk, 1e18):
                biaya[nk] = baru
                induk[nk] = kunci
                heapq.heappush(terbuka, (baru, ni, nj, arah_baru))
    return []


def tepi_terdekat(kotak_asal, kotak_tujuan):
    """Pilih titik keluar dan masuk pada sisi kotak yang saling berhadapan."""
    ax1, ay1, ax2, ay2 = kotak_asal
    bx1, by1, bx2, by2 = kotak_tujuan
    acx, acy = (ax1 + ax2) / 2, (ay1 + ay2) / 2
    bcx, bcy = (bx1 + bx2) / 2, (by1 + by2) / 2
    dx, dy = bcx - acx, bcy - acy
    if abs(dx) >= abs(dy):
        if dx >= 0:
            return (ax2, acy), (bx1, bcy), "0.5"
        return (ax1, acy), (bx2, bcy), "0.5"
    if dy >= 0:
        return (acx, ay2), (bcx, by1), "0.5"
    return (acx, ay1), (bcx, by2), "0.5"
