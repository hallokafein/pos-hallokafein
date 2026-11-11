/**
 * Baseline pemakaian harian: rata-rata bergerak. Murni (tanpa I/O).
 * Dipakai sebagai patokan untuk model ML (lihat forecasting-implementation-plan.md, bagian 8.2).
 */

export type BaselineEvaluation = {
  /** Jumlah hari yang diprediksi (dimulai dari hari ke-`window`). */
  forecastedDays: number;
  /** Mean absolute error dalam satuan dasar bahan per hari. */
  mae: number;
  /**
   * Mean absolute percentage error dalam persen. Hari dengan pemakaian aktual 0
   * dilewati karena persentase tidak terdefinisi; jumlahnya ada di `mapeSkippedDays`.
   */
  mape: number | null;
  mapeSkippedDays: number;
};

/**
 * Mengubah baris pemakaian yang sparse (hanya hari ada transaksi) menjadi deret
 * harian lengkap dari `fromDay` s.d. `toDay` (inklusif, format YYYY-MM-DD).
 * Hari tanpa baris dianggap pemakaian 0, karena view hanya mencatat hari dengan konsumsi.
 */
export function toDailySeries(
  rows: { day: string; quantity: number }[],
  fromDay: string,
  toDay: string,
): number[] {
  const byDay = new Map<string, number>();
  for (const row of rows) {
    byDay.set(row.day, (byDay.get(row.day) ?? 0) + row.quantity);
  }
  return isoDaysBetween(fromDay, toDay).map((day) => byDay.get(day) ?? 0);
}

/** Daftar tanggal ISO (YYYY-MM-DD) inklusif dari `fromDay` sampai `toDay`. */
export function isoDaysBetween(fromDay: string, toDay: string): string[] {
  const days: string[] = [];
  const cursor = new Date(`${fromDay}T00:00:00Z`);
  const end = new Date(`${toDay}T00:00:00Z`);
  while (cursor <= end) {
    days.push(cursor.toISOString().slice(0, 10));
    cursor.setUTCDate(cursor.getUTCDate() + 1);
  }
  return days;
}

/**
 * Prediksi untuk hari berikutnya: rata-rata `window` hari terakhir.
 * Jika riwayat lebih pendek dari `window`, memakai seluruh riwayat.
 * Mengembalikan null jika riwayat kosong.
 */
export function movingAverageForecast(
  history: number[],
  window: number,
): number | null {
  if (!Number.isInteger(window) || window < 1) {
    throw new Error('window harus bilangan bulat >= 1');
  }
  if (history.length === 0) return null;
  const recent = history.slice(-window);
  return recent.reduce((sum, value) => sum + value, 0) / recent.length;
}

/**
 * Walk-forward evaluation: untuk setiap hari t >= window, prediksi dari
 * series[t-window .. t-1] lalu bandingkan dengan series[t]. Tidak ada kebocoran
 * karena prediksi hanya memakai data sebelum hari yang diuji.
 */
export function evaluateMovingAverage(
  series: number[],
  window: number,
): BaselineEvaluation {
  if (!Number.isInteger(window) || window < 1) {
    throw new Error('window harus bilangan bulat >= 1');
  }

  let absoluteErrorSum = 0;
  let percentageErrorSum = 0;
  let mapeDays = 0;
  let forecastedDays = 0;

  for (let t = window; t < series.length; t++) {
    const forecast = movingAverageForecast(series.slice(0, t), window);
    if (forecast === null) continue;
    const actual = series[t];
    const error = Math.abs(actual - forecast);
    absoluteErrorSum += error;
    forecastedDays++;
    if (actual !== 0) {
      percentageErrorSum += (error / Math.abs(actual)) * 100;
      mapeDays++;
    }
  }

  return {
    forecastedDays,
    mae: forecastedDays === 0 ? 0 : absoluteErrorSum / forecastedDays,
    mape: mapeDays === 0 ? null : percentageErrorSum / mapeDays,
    mapeSkippedDays: forecastedDays - mapeDays,
  };
}
