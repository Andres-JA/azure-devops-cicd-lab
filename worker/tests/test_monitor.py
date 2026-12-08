import unittest
from unittest.mock import MagicMock, patch

import requests

from monitor import TARGET_URL, probe


class MonitorTests(unittest.TestCase):
    def test_http_status_and_latency(self):
        cases = [
            (200, 0.1, ("UP", 200, 100)),
            (204, 2.0, ("UP", 204, 2000)),
            (200, 3.0, ("SLOW", 200, 3000)),
            (302, 0.1, ("HTTP_ERROR", 302, 100)),
            (503, 0.1, ("HTTP_ERROR", 503, 100)),
        ]
        for code, elapsed, expected in cases:
            with self.subTest(code=code, elapsed=elapsed):
                response = MagicMock()
                response.__enter__.return_value.status_code = code
                with (
                    patch("monitor.requests.get", return_value=response) as get,
                    patch("monitor.time.perf_counter", side_effect=[0, elapsed]),
                ):
                    self.assertEqual(probe(), expected)
                get.assert_called_once_with(
                    TARGET_URL, timeout=(5, 10), allow_redirects=False, stream=True,
                )

    def test_timeout(self):
        with patch("monitor.requests.get", side_effect=requests.Timeout):
            self.assertEqual(probe(), ("TIMEOUT", None, None))

    def test_connection_error(self):
        with patch("monitor.requests.get", side_effect=requests.ConnectionError):
            self.assertEqual(probe(), ("UNREACHABLE", None, None))
