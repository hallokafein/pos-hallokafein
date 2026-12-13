#!/usr/bin/env bash
# Ekspor ulang semua diagram ke PNG resolusi tinggi (skala 3) untuk disisipkan ke laporan.
# Jalankan dari folder Apps/diagrams: bash _ekspor_hd.sh [skala]
set -u

SKALA="${1:-3}"
DRAWIO="/c/Program Files/draw.io/draw.io.exe"
OUT="export-hd"
mkdir -p "$OUT" "$OUT/figures-bab4"

export1() { # $1=berkas drawio, $2=keluaran png, $3=halaman (kosong = semua)
  local src="$1" dst="$2" page="${3:-}"
  local args=(--export --format png --scale "$SKALA" --border 10)
  if [ -n "$page" ]; then args+=(--page-index "$page"); fi
  "$DRAWIO" "${args[@]}" --output "$dst" "$src" >/dev/null 2>&1
  if [ -s "$dst" ]; then echo "OK   $dst"; else echo "GAGAL $dst"; fi
}

# 1. Use case (Gambar 4.4)
export1 use-case-hallo-kafein.drawio "$OUT/4.4-use-case.png"

# 2 dan 3. Activity dan sequence per use case (9 + 9 halaman)
# Dibuat oleh _gabung_usecase.py dari 26 alur pada berkas drawio. Langkah
# kecil digabung per layar agar muat satu halaman A4. Gambar tanpa kotak judul
# dan tanpa catatan: judul ada pada caption, penjelasan ditulis di laporan.
python _gabung_usecase.py

# 4. ERD per halaman (7 halaman)
for i in $(seq 1 7); do
  n=$(printf "%02d" "$i")
  export1 erd-hallo-kafein.drawio "$OUT/erd-$n.png" "$i"
done

# 4b. ERD gabungan (Gambar 4.15)
# Halaman ini 3440 x 3039 pt. Pada skala 2 dan 3, draw.io berhenti menggambar
# di tengah halaman sehingga separuh entitas hilang dan muncul ruang kosong.
# Skala 1 sudah memberi 3264 px, tetapi teksnya hanya terbaca 1,1 pt pada lebar
# 14 cm. Karena itu laporan memakai tujuh gambar bagian: skrip _pisah_erd.py
# memecah halaman menjadi 7 kelompok entitas dan mengekspornya pada skala 2.
python _pisah_erd.py

# 5. Diagram per Gambar 4.3.x (18 berkas, satu halaman tiap berkas)
for f in figures-bab4/*.drawio; do
  base=$(basename "$f" .drawio)
  export1 "$f" "$OUT/figures-bab4/$base.png"
done

# 6. Presentasi (6 halaman)
slides=(
  "01-peta-menyeluruh"
  "02-a1-alur-kasir"
  "03-a2-alur-data-keputusan"
  "04-s1-sequence-checkout"
  "05-s2-sequence-prediksi"
  "06-s3-sequence-etl-bi"
)
for i in $(seq 1 6); do
  export1 presentasi-10menit.drawio "$OUT/presentasi-10menit/${slides[$((i-1))]}.png" "$i"
done

# 7. Gambar Bab IV tanpa diagram 4.3.x (4.1, 4.3, 4.14)
export1 gambar-bab4/4-1-flowchart.drawio "$OUT/4.1-flowchart.png"
export1 gambar-bab4/4-3-gambaran-umum.drawio "$OUT/4.3-gambaran-umum.png"
export1 gambar-bab4/4-14-gantt.drawio "$OUT/4.14-gantt.png"

# 4c. Kelompok menu, resep, dan transaksi disusun dua kolom agar teks kolom
#     terbaca saat gambar dilebarkan 14 cm di laporan.
python _susun_erd_tinggi.py

echo "SELESAI skala $SKALA"
