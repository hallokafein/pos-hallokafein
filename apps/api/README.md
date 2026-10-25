# @hallo-kafein/api

## Jadwal ETL analytics

Data warehouse analytics (`analytics.*`) diisi oleh ETL inkremental (`runAnalyticsEtl`). Laporan BI hanya sesegar terakhir kali ETL berjalan, jadi API bisa menjalankannya secara otomatis.

- **Jadwal:** setiap 30 menit (`CronExpression.EVERY_30_MINUTES`), didefinisikan di `src/analytics/analytics-etl.scheduler.ts`.
- **Default: nonaktif.** Jadwal hanya berjalan jika `ANALYTICS_ETL_SCHEDULE_ENABLED=true`.
- **Overlap:** jika run sebelumnya di proses yang sama masih berjalan, tick berikutnya dilewati.
- **Error:** kegagalan dicatat ke log, dan jadwal berikutnya tetap berjalan.

### Mengaktifkan

Tambahkan ke `apps/api/.env` (atau `.env.local`):

```
ANALYTICS_ETL_SCHEDULE_ENABLED=true
```

Lalu jalankan API seperti biasa. Log akan menampilkan `Analytics ETL selesai untuk N outlet.` setiap kali job berhasil.

### Menjalankan manual

ETL juga bisa dijalankan tanpa menunggu jadwal:

```
npm run analytics:etl                    # semua outlet
npm run analytics:etl -- --outlet <id>   # satu outlet
```

### Catatan deployment

- Jadwal berjalan di setiap instance API. Jika API berjalan lebih dari satu instance, ETL akan berjalan ganda. Jalankan dengan satu instance, atau tunggu penambahan lock database.
- ETL bersifat idempotent (upsert berdasarkan ID sumber), sehingga run ganda tidak merusak data, hanya membuang kerja.
