# azure-devops-cicd-lab

DevOps lab using Docker and GitHub Actions to automate testing, image scanning, and deployments to Azure Container Apps.

## Week 1 · Local container validation

This lab uses CloudPulse, a read-only dashboard for an existing Render API. A Python worker checks its `/health` endpoint and writes each result to PostgreSQL. FastAPI serves the stored results, and Nginx serves the React dashboard and proxies its API requests.

### Run with Docker Compose

Use Docker Desktop in Linux container mode. From the repository root, create a local environment file if you do not have one yet.

```powershell
if (-not (Test-Path .env)) { Copy-Item .env.example .env }
```

Set `POSTGRES_PASSWORD` in `.env` before the first startup. If you are reusing an initialized volume, keep the password it was initialized with.

```powershell
docker compose config --quiet
docker compose up -d --wait db
docker compose run --rm --build worker
docker compose up -d --build --wait api frontend
Invoke-RestMethod http://localhost:8080/api/ready
```

Open [CloudPulse](http://localhost:8080). The dashboard refreshes the stored results every 30 seconds. To record another measurement, run `docker compose run --rm worker`. To stop the stack and keep the history in the `pgdata` volume, run `docker compose down`.

### Read the monitoring results

- **Up** means the endpoint returned HTTP 2xx within two seconds. **Slow** means HTTP 2xx took more than two seconds.
- HTTP errors, timeouts, and connection failures are recorded separately.
- The dashboard shows the status, HTTP code, time to receive response headers, and recent history. Its 24-hour availability is the percentage of up or slow samples. A dash indicates there are no samples in that window.
- The dashboard marks the latest result as stale after 15 minutes.

### Run directly on Windows

This option requires Python 3.12 or later, Node.js 22.12 or later, PowerShell 7.3 or later, and PostgreSQL 18.

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r backend/requirements-test.txt -r worker/requirements.txt
npm.cmd --prefix frontend ci
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts/local.ps1 start
```

Open [CloudPulse](http://localhost:8080). This mode creates a separate PostgreSQL data directory at `.local/postgres` and uses port 55432. Pass `-PostgresBin` with the path to your PostgreSQL `bin` directory if it is installed elsewhere.

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts/local.ps1 check
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts/local.ps1 test
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts/local.ps1 stop
```

### Validation evidence

See the [Week 1 implementation notes](docs/docker-implementation.md) and [screenshots](screenshots) for the Docker Compose run, volume persistence, network isolation, non-root containers, and test results.
