# Membuka paket diagram di draw.io / diagrams.net

Sumber diagram Mermaid tetap disimpan di folder ini sebagai berkas `.mmd`. Dokumen terpisah [pos-database-diagrams.drawio](pos-database-diagrams.drawio) berisi 16 halaman draw.io dengan shape dan konektor native yang dapat diedit. Untuk membuka, cukup buka berkas `.drawio` melalui [app.diagrams.net](https://app.diagrams.net/) atau aplikasi draw.io desktop. Versi draw.io adalah visual ringkas; berkas `.mmd` tetap menjadi sumber Mermaid yang lebih lengkap.

## Cara membuka dan menyunting

1. Buka berkas [pos-database-diagrams.drawio](pos-database-diagrams.drawio) langsung lewat [app.diagrams.net](https://app.diagrams.net/) (**File → Open From → Device**) atau aplikasi desktop draw.io.
2. Pilih halaman diagram dari pemilih halaman (Pages) di bagian bawah editor; dokumen berisi 16 halaman dalam satu berkas multi-page; halaman 16 adalah ERD implementasi Prisma v1; ikhtisar Owner, ikhtisar Barista, dan relasi use case disajikan terpisah agar terbaca.
3. Sunting shape, label, relasi, warna, dan tata letak sesuai kebutuhan. Gunakan `01 Use Case — Owner` dan `02 Use Case — Operasional Barista` untuk ikhtisar tiap aktor, lalu buka `03 Use Case — Relasi Include & Extend` untuk membaca tiap relasi satu per satu. Label `<<include>>`/`<<extend>>` dicetak sebagai teks polos di tengah garis putus-putus; arah panah menunjuk use case yang disertakan atau diperluas.
4. Simpan salinan `.drawio` dengan **File → Save As** bila ingin mempertahankan versi paket awal. Jangan menimpa berkas `.mmd`.
5. Untuk membuat ulang bentuk dari sintaks Mermaid, gunakan **Arrange → Insert → Mermaid**, tempel source `.mmd`, lalu pilih mode **Diagram** (bukan **Image**). `usecase-beta` belum didukung oleh beberapa build draw.io; gunakan halaman `01 Use Case — Owner`, `02 Use Case — Operasional Barista`, dan `03 Use Case — Relasi Include & Extend` native dalam dokumen ini sebagai alternatif, dan pertahankan [use-case.mmd](use-case.mmd) sebagai sumber lengkap.
6. Ekspor halaman aktif melalui **File → Export as** ke SVG/PNG/PDF; periksa ukuran dan keterbacaan teks pada halaman laporan.

## Notasi ERD native

Halaman ERD detail menggunakan komponen entity/table dari library Entity Relation draw.io (header tabel dan baris atribut), serta konektor crow’s-foot untuk kardinalitas. `PK` dan `FK` ditandai eksplisit pada baris atribut; lingkaran = opsional, garis = satu, kaki gagak = banyak. `ERD Overview` adalah peta domain, bukan tabel detail.

## Sumber dan ekspor

- `.mmd` adalah sumber Mermaid yang ringkas dan tetap dipertahankan. Halaman 16 `Implemented — Prisma v1` merangkum ERD schema aktual; tiap halaman roadmap/use case campuran memiliki label status pada nama halaman dan catatan di kanvas.
- [pos-database-diagrams.drawio](pos-database-diagrams.drawio) adalah dokumen multi-halaman native yang dapat diformat, diatur ulang, dan diekspor sebagai SVG/PNG/PDF untuk laporan.
- Ekspor dari draw.io melalui **File → Export as**. Periksa keterbacaan teks pada ukuran halaman laporan sebelum menyisipkan gambar.
- Paket ini tidak menyimpan data di layanan draw.io secara otomatis. Pilih perangkat atau lokasi penyimpanan yang sesuai saat dialog meminta tempat menyimpan.

## Catatan kompatibilitas

Draw.io mendukung banyak sintaks Mermaid, tetapi dukungan dapat berbeda dari Mermaid Live Editor dan tergantung versi. Khususnya, `usecase-beta` tidak didukung oleh build draw.io yang dipakai saat paket ini disiapkan. Karena itu, halaman use case dalam berkas native `.drawio` memisahkan ikhtisar fungsi dan relasi detail agar label dan arah panah terbaca; semantiknya mengikuti [use-case.mmd](use-case.mmd). ERD detail memakai entity/table dan crow’s-foot dari library Entity Relation draw.io. Relasi UML `include`/`extend` hanya digunakan pada diagram use case, bukan diagram lain.
