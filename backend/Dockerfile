FROM python:3.12-slim-trixie AS base
RUN apt-get update \
    && apt-get install -y --no-install-recommends --only-upgrade \
        libc-bin libc6 libssl3t64 libzstd1 openssl openssl-provider-legacy \
    && rm -rf /var/lib/apt/lists/*

FROM base AS build
WORKDIR /app
COPY requirements.txt .
RUN python -m venv /opt/venv \
    && /opt/venv/bin/pip install --no-cache-dir -r requirements.txt

FROM base AS runtime
ARG APP_VERSION=local
ENV APP_VERSION=$APP_VERSION PATH="/opt/venv/bin:$PATH" \
    PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1
WORKDIR /app
RUN useradd --create-home --uid 10001 appuser
COPY --from=build /opt/venv /opt/venv
COPY --chown=appuser:appuser main.py .
USER appuser
EXPOSE 8000
HEALTHCHECK --interval=10s --timeout=5s --start-period=5s --retries=5 \
    CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=3).close()"]
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
