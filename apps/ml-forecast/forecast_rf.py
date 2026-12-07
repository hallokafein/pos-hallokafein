"""Prediksi pemakaian harian per bahan dengan Random Forest.

Layanan Python terpisah dari API NestJS. Modul ini murni (tanpa database):
input berupa deret harian yang sudah diisi nol untuk hari tanpa pemakaian,
sama seperti `toDailySeries` di apps/api.

Fitur untuk hari t hanya memakai data sebelum t (anti-kebocoran):
- hari dalam minggu (0 = Senin)
- pemakaian hari sebelumnya
- rata-rata 7 hari terakhir
- rata-rata 28 hari terakhir

Baseline (rata-rata bergerak 7 dan 28 hari) dihitung dengan cara yang sama
seperti `evaluateMovingAverage` di apps/api, supaya angkanya bisa dibandingkan.

Pemakaian: python forecast_rf.py < input.json
Input JSON: {"days": ["2026-10-01", ...], "quantities": [1.0, ...]}
"""

from __future__ import annotations

import json
import math
import os
import sys
from datetime import date, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from sklearn.ensemble import RandomForestRegressor

LONG_WINDOW = 28
SHORT_WINDOW = 7
DEFAULT_HORIZON = 14
DEFAULT_FOLDS = 3
RANDOM_STATE = 42


def _mean(values: list[float]) -> float:
    return sum(values) / len(values)


def features_for(days: list[str], quantities: list[float], t: int) -> list[float]:
    """Fitur untuk hari t. Hanya membaca quantities[:t]; t harus >= LONG_WINDOW."""
    if t < LONG_WINDOW:
        raise ValueError(f"t harus >= {LONG_WINDOW} agar fitur lengkap")
    history = quantities[:t]
    weekday = date.fromisoformat(days[t]).weekday()
    return [
        float(weekday),
        history[-1],
        _mean(history[-SHORT_WINDOW:]),
        _mean(history[-LONG_WINDOW:]),
    ]


def _metrics(actuals: list[float], predictions: list[float]) -> dict:
    n = len(actuals)
    abs_errors = [abs(a - p) for a, p in zip(actuals, predictions)]
    sq_errors = [(a - p) ** 2 for a, p in zip(actuals, predictions)]
    pct = [
        abs(a - p) / abs(a) * 100 for a, p in zip(actuals, predictions) if a != 0
    ]
    mean_actual = sum(actuals) / n
    total_variance = sum((a - mean_actual) ** 2 for a in actuals)
    # R2 dihitung dari seluruh prediksi uji yang digabung antar fold. Bila semua
    # aktual bernilai sama, SS_tot = 0 dan R2 tidak terdefinisi (bukan 0).
    r2 = (
        None
        if total_variance == 0
        else 1 - sum(sq_errors) / total_variance
    )
    return {
        "mae": sum(abs_errors) / n,
        "rmse": math.sqrt(sum(sq_errors) / n),
        "mape": sum(pct) / len(pct) if pct else None,
        "r2": r2,
        "mapeSkippedDays": n - len(pct),
        "forecastedDays": n,
    }


def predict_future(
    days: list[str],
    quantities: list[float],
    horizon: int = DEFAULT_HORIZON,
) -> dict:
    """Latih ulang dengan seluruh riwayat lalu prediksi secara rekursif."""
    if len(days) != len(quantities):
        raise ValueError("days dan quantities harus panjangnya sama")
    if len(quantities) <= LONG_WINDOW:
        raise ValueError(
            f"Data kurang: butuh minimal {LONG_WINDOW + 1} hari, ada {len(quantities)}"
        )
    if horizon < 1:
        raise ValueError("horizon harus lebih dari nol")

    x_train = [
        features_for(days, quantities, t)
        for t in range(LONG_WINDOW, len(quantities))
    ]
    y_train = quantities[LONG_WINDOW:]
    model = RandomForestRegressor(
        n_estimators=200,
        min_samples_leaf=2,
        random_state=RANDOM_STATE,
    )
    model.fit(x_train, y_train)

    rf_history = list(quantities)
    ma7_history = list(quantities)
    ma28_history = list(quantities)
    forecast_days: list[str] = []
    rf_predictions: list[float] = []
    ma7_predictions: list[float] = []
    ma28_predictions: list[float] = []
    last_day = date.fromisoformat(days[-1])

    for step in range(horizon):
        target_day = (last_day + timedelta(days=step + 1)).isoformat()
        target_days = days + forecast_days + [target_day]
        rf_value = max(
            0.0,
            float(model.predict([features_for(target_days, rf_history, len(rf_history))])[0]),
        )
        ma7_value = _mean(ma7_history[-SHORT_WINDOW:])
        ma28_value = _mean(ma28_history[-LONG_WINDOW:])
        forecast_days.append(target_day)
        rf_predictions.append(rf_value)
        ma7_predictions.append(ma7_value)
        ma28_predictions.append(ma28_value)
        rf_history.append(rf_value)
        ma7_history.append(ma7_value)
        ma28_history.append(ma28_value)

    return {
        "horizonDays": horizon,
        "days": forecast_days,
        "randomForest": rf_predictions,
        "movingAverage7": ma7_predictions,
        "movingAverage28": ma28_predictions,
    }


def evaluate(
    days: list[str],
    quantities: list[float],
    horizon: int = DEFAULT_HORIZON,
    folds: int = DEFAULT_FOLDS,
) -> dict:
    """Walk-forward evaluation dengan `folds` jendela uji bergerak berukuran `horizon`.

    Setiap jendela: model dilatih ulang hanya dengan data sebelum jendela uji,
    lalu memprediksi setiap hari di jendela itu. Baseline 7 dan 28 hari diuji
    pada hari yang sama.
    """
    if len(days) != len(quantities):
        raise ValueError("days dan quantities harus panjangnya sama")
    n = len(quantities)
    # Fold pertama butuh minimal satu baris latih (t dari LONG_WINDOW).
    needed = LONG_WINDOW + 1 + folds * horizon
    if n < needed:
        raise ValueError(
            f"Data kurang: butuh minimal {needed} hari, ada {n}"
        )

    actuals: list[float] = []
    rf_preds: list[float] = []
    ma7_preds: list[float] = []
    ma28_preds: list[float] = []

    for k in range(folds):
        test_start = n - (folds - k) * horizon
        x_train = [features_for(days, quantities, t) for t in range(LONG_WINDOW, test_start)]
        y_train = [quantities[t] for t in range(LONG_WINDOW, test_start)]

        model = RandomForestRegressor(
            n_estimators=200,
            min_samples_leaf=2,
            random_state=RANDOM_STATE,
        )
        model.fit(x_train, y_train)

        for t in range(test_start, test_start + horizon):
            feats = features_for(days, quantities, t)
            rf_preds.append(float(model.predict([feats])[0]))
            ma7_preds.append(feats[2])
            ma28_preds.append(feats[3])
            actuals.append(quantities[t])

    return {
        "randomForest": _metrics(actuals, rf_preds),
        "movingAverage7": _metrics(actuals, ma7_preds),
        "movingAverage28": _metrics(actuals, ma28_preds),
        "horizonDays": horizon,
        "folds": folds,
        "forecast": predict_future(days, quantities, horizon),
    }


class _EvaluateHandler(BaseHTTPRequestHandler):
    """POST /evaluate dengan body JSON yang sama seperti mode stdin."""

    def do_POST(self) -> None:
        if self.path != "/evaluate":
            self._send(404, {"error": "not found"})
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            payload = json.loads(self.rfile.read(length) or b"{}")
            result = evaluate(payload["days"], payload["quantities"])
        except (ValueError, KeyError, TypeError) as exc:
            self._send(400, {"error": str(exc)})
            return
        self._send(200, result)

    def _send(self, status: int, body: dict) -> None:
        data = json.dumps(body, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, format: str, *args: object) -> None:
        pass


def main() -> None:
    if len(sys.argv) > 1 and sys.argv[1] == "serve":
        # Container deployments must listen on all interfaces; the default stays
        # loopback so running the service directly on a host is unchanged.
        host = os.environ.get("ML_FORECAST_HOST", "127.0.0.1")
        port = int(os.environ.get("ML_FORECAST_PORT", "8001"))
        ThreadingHTTPServer((host, port), _EvaluateHandler).serve_forever()
        return
    payload = json.load(sys.stdin)
    result = evaluate(payload["days"], payload["quantities"])
    json.dump(result, sys.stdout, ensure_ascii=False, indent=2)
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
