import datetime
import json
import threading
import unittest
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer

from forecast_rf import (
    LONG_WINDOW,
    _EvaluateHandler,
    _metrics,
    evaluate,
    features_for,
    predict_future,
)


def make_series(length: int, start: str = "2026-01-01"):
    first = datetime.date.fromisoformat(start)
    days = [(first + datetime.timedelta(d)).isoformat() for d in range(length)]
    quantities = [float(i % 7) + 1.0 for i in range(length)]
    return days, quantities


class FeaturesForTest(unittest.TestCase):
    def test_weekday_is_monday_zero(self):
        # 2026-10-26 adalah Senin. Deret dimulai 2026-10-26 dan target di indeks LONG_WINDOW.
        days, quantities = make_series(LONG_WINDOW + 1, start="2026-10-26")
        self.assertEqual(days[LONG_WINDOW], "2026-11-23")
        self.assertEqual(features_for(days, quantities, LONG_WINDOW)[0], 0.0)

    def test_features_ignore_target_and_future_values(self):
        days, quantities = make_series(LONG_WINDOW + 10)
        t = LONG_WINDOW + 3
        before = features_for(days, quantities, t)

        changed = list(quantities)
        for i in range(t, len(changed)):
            changed[i] = 999.0
        after = features_for(days, changed, t)

        self.assertEqual(before, after)

    def test_rejects_target_before_full_history(self):
        days, quantities = make_series(LONG_WINDOW + 5)
        with self.assertRaises(ValueError):
            features_for(days, quantities, LONG_WINDOW - 1)


class EvaluateTest(unittest.TestCase):
    def test_rejects_mismatched_lengths(self):
        days, quantities = make_series(100)
        with self.assertRaises(ValueError):
            evaluate(days[:-1], quantities)

    def test_rejects_too_short_series(self):
        days, quantities = make_series(LONG_WINDOW + 3 * 14 - 1)
        with self.assertRaises(ValueError):
            evaluate(days, quantities)

    def test_accepts_minimum_length_with_one_training_row(self):
        days, quantities = make_series(LONG_WINDOW + 1 + 3 * 14)
        result = evaluate(days, quantities)
        self.assertEqual(result["folds"], 3)

    def test_reports_three_folds_of_forecasts(self):
        days, quantities = make_series(LONG_WINDOW + 3 * 14 + 5)
        result = evaluate(days, quantities)
        self.assertEqual(result["folds"], 3)
        self.assertEqual(result["horizonDays"], 14)
        for key in ("randomForest", "movingAverage7", "movingAverage28"):
            self.assertEqual(result[key]["forecastedDays"], 42)


class PredictFutureTest(unittest.TestCase):
    def test_predicts_requested_days_and_returns_non_negative_values(self):
        days, quantities = make_series(LONG_WINDOW + 20)

        result = predict_future(days, quantities, horizon=14)

        self.assertEqual(result["horizonDays"], 14)
        self.assertEqual(len(result["days"]), 14)
        self.assertEqual(result["days"][0], "2026-02-18")
        self.assertEqual(result["days"][-1], "2026-03-03")
        for key in ("randomForest", "movingAverage7", "movingAverage28"):
            self.assertEqual(len(result[key]), 14)
            self.assertTrue(all(value >= 0 for value in result[key]))

    def test_rejects_too_short_history(self):
        days, quantities = make_series(LONG_WINDOW)
        with self.assertRaises(ValueError):
            predict_future(days, quantities)

    def test_evaluation_includes_future_forecast(self):
        days, quantities = make_series(LONG_WINDOW + 1 + 3 * 14)

        result = evaluate(days, quantities)

        self.assertEqual(result["forecast"]["horizonDays"], 14)
        self.assertEqual(len(result["forecast"]["randomForest"]), 14)


class HttpServiceTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), _EvaluateHandler)
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()
        cls.base = f"http://127.0.0.1:{cls.server.server_address[1]}"

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()

    def _post(self, path, body: bytes):
        req = urllib.request.Request(self.base + path, data=body, method="POST")
        req.add_header("Content-Type", "application/json")
        try:
            with urllib.request.urlopen(req) as resp:
                return resp.status, json.loads(resp.read())
        except urllib.error.HTTPError as err:
            return err.code, json.loads(err.read())

    def test_evaluate_returns_metrics_for_valid_payload(self):
        days, quantities = make_series(LONG_WINDOW + 1 + 3 * 14)
        body = json.dumps({"days": days, "quantities": quantities}).encode()
        status, payload = self._post("/evaluate", body)
        self.assertEqual(status, 200)
        self.assertIn("randomForest", payload)
        self.assertEqual(payload["folds"], 3)
        self.assertEqual(payload["forecast"]["horizonDays"], 14)
        self.assertEqual(len(payload["forecast"]["days"]), 14)

    def test_evaluate_rejects_short_history_with_400(self):
        days, quantities = make_series(10)
        body = json.dumps({"days": days, "quantities": quantities}).encode()
        status, payload = self._post("/evaluate", body)
        self.assertEqual(status, 400)
        self.assertIn("Data kurang", payload["error"])

    def test_unknown_path_returns_404(self):
        status, _ = self._post("/other", b"{}")
        self.assertEqual(status, 404)


class MetricsTest(unittest.TestCase):
    def test_mape_skips_zero_actuals(self):
        metrics = _metrics([0.0, 10.0], [3.0, 8.0])
        self.assertEqual(metrics["mapeSkippedDays"], 1)
        self.assertAlmostEqual(metrics["mape"], 20.0)
        self.assertAlmostEqual(metrics["mae"], 2.5)

    def test_mape_is_none_when_all_actuals_zero(self):
        metrics = _metrics([0.0, 0.0], [1.0, 2.0])
        self.assertIsNone(metrics["mape"])

    def test_r2_is_one_for_perfect_predictions(self):
        metrics = _metrics([3.0, 5.0, 7.0], [3.0, 5.0, 7.0])
        self.assertAlmostEqual(metrics["r2"], 1.0)

    def test_r2_matches_manual_computation(self):
        # aktual [0, 10, 20], prediksi [2, 8, 25]: SS_res = 33, SS_tot = 200.
        metrics = _metrics([0.0, 10.0, 20.0], [2.0, 8.0, 25.0])
        self.assertAlmostEqual(metrics["r2"], 1 - 33 / 200)

    def test_r2_is_negative_when_worse_than_predicting_the_mean(self):
        metrics = _metrics([0.0, 0.0, 0.0, 10.0], [10.0, 10.0, 10.0, 0.0])
        self.assertLess(metrics["r2"], 0.0)

    def test_r2_is_none_when_actuals_have_no_variance(self):
        metrics = _metrics([5.0, 5.0, 5.0], [4.0, 5.0, 6.0])
        self.assertIsNone(metrics["r2"])


if __name__ == "__main__":
    unittest.main()
