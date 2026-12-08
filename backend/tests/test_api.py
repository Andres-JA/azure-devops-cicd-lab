import unittest
from unittest.mock import MagicMock, patch

import psycopg
from fastapi.testclient import TestClient

from main import app

client = TestClient(app)


class ApiTests(unittest.TestCase):
    def test_health(self):
        response = client.get("/health")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["status"], "ok")

    def test_summary_is_read_only(self):
        self.assertEqual(client.post("/summary", json={}).status_code, 405)

    @patch("main.connect", side_effect=psycopg.OperationalError)
    def test_database_unavailable(self, connect):
        self.assertEqual(client.get("/ready").status_code, 503)
        self.assertEqual(client.get("/summary").status_code, 503)

    @patch("main.connect")
    def test_empty_history(self, connect):
        database = connect.return_value.__enter__.return_value
        database.execute.side_effect = [
            MagicMock(),
            MagicMock(**{"fetchall.return_value": []}),
            MagicMock(**{"fetchone.return_value": {"total": 0, "good": 0}}),
        ]
        result = client.get("/summary")
        self.assertEqual(result.status_code, 200)
        self.assertEqual(result.json(), {
            "latest": None, "samples_24h": 0, "availability_pct": None, "history": [],
        })
