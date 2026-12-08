import os
import socket

import psycopg
from fastapi import FastAPI, HTTPException
from psycopg.rows import dict_row

app = FastAPI(title="CloudPulse API", docs_url=None, redoc_url=None, openapi_url=None)


def connect():
    return psycopg.connect(
        host=os.environ["DB_HOST"],
        port=os.getenv("DB_PORT", "5432"),
        dbname=os.environ["DB_NAME"],
        user=os.environ["DB_USER"],
        password=os.environ["DB_PASSWORD"],
        sslmode=os.getenv("DB_SSLMODE", "disable"),
        connect_timeout=5,
        row_factory=dict_row,
    )


@app.get("/health")
def health():
    return {
        "status": "ok",
        "host": socket.gethostname(),
        "version": os.getenv("APP_VERSION", "local"),
    }


@app.get("/ready")
def ready():
    try:
        with connect() as connection:
            connection.execute("SELECT 1 FROM checks LIMIT 1")
    except psycopg.Error as error:
        raise HTTPException(503, "Database or schema unavailable") from error
    return {"status": "ready"}


@app.get("/summary")
def summary():
    try:
        with connect() as connection:
            connection.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY")
            history = connection.execute(
                """
                SELECT id, checked_at, state, http_code, latency_ms,
                       EXTRACT(EPOCH FROM (now() - checked_at)) AS age_seconds
                FROM checks
                ORDER BY checked_at DESC, id DESC
                LIMIT 30
                """
            ).fetchall()
            stats = connection.execute(
                """
                SELECT COUNT(*) AS total,
                       COUNT(*) FILTER (WHERE state IN ('UP', 'SLOW')) AS good
                FROM checks
                WHERE checked_at >= now() - interval '24 hours'
                """
            ).fetchone()
    except psycopg.Error as error:
        raise HTTPException(503, "Monitoring database unavailable") from error

    total = stats["total"]
    return {
        "latest": history[0] if history else None,
        "samples_24h": total,
        "availability_pct": round(100 * stats["good"] / total, 2) if total else None,
        "history": history,
    }
