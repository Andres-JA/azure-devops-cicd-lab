import json
import os
import time

import psycopg
import requests

TARGET_URL = "https://examen-nfcorpu.onrender.com/health"
SLOW_THRESHOLD_MS = 2000


def probe():
    start = time.perf_counter()
    try:
        with requests.get(
            TARGET_URL, timeout=(5, 10), allow_redirects=False, stream=True
        ) as response:
            elapsed_ms = round((time.perf_counter() - start) * 1000)
            code = response.status_code
            if not 200 <= code < 300:
                return "HTTP_ERROR", code, elapsed_ms
            state = "SLOW" if elapsed_ms > SLOW_THRESHOLD_MS else "UP"
            return state, code, elapsed_ms
    except requests.Timeout:
        return "TIMEOUT", None, None
    except requests.RequestException:
        return "UNREACHABLE", None, None


def connect():
    return psycopg.connect(
        host=os.environ["DB_HOST"],
        port=os.getenv("DB_PORT", "5432"),
        dbname=os.environ["DB_NAME"],
        user=os.environ["DB_USER"],
        password=os.environ["DB_PASSWORD"],
        sslmode=os.getenv("DB_SSLMODE", "disable"),
        connect_timeout=5,
    )


def main():
    state, status, latency = probe()
    with connect() as connection:
        connection.execute("SELECT pg_advisory_xact_lock(42107)")
        connection.execute(
            """
            CREATE TABLE IF NOT EXISTS checks (
                id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
                checked_at TIMESTAMPTZ NOT NULL DEFAULT now(),
                state TEXT NOT NULL,
                http_code INTEGER,
                latency_ms INTEGER
            )
            """
        )
        connection.execute(
            "INSERT INTO checks (state, http_code, latency_ms) VALUES (%s, %s, %s)",
            (state, status, latency),
        )
    print(json.dumps({
        "event": "probe_saved",
        "state": state,
        "http_code": status,
        "latency_ms": latency,
    }))


if __name__ == "__main__":
    main()
