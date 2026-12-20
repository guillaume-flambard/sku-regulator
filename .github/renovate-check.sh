#!/usr/bin/env bash
# Checks run on each Renovate pull request by the Repair Renovate workflow (Python and Node from
# the caller). Same as .github/workflows/ci.yml: Python lint and unit tests, integration and API
# tests on Postgres with pgvector (started here in Docker), the web app's typecheck, lint and
# build, the video module's typecheck. The e2e job is left out (it needs Ollama and real models).
set -euo pipefail
root=$PWD
venv=$(mktemp -d)/venv
python3 -m venv "$venv"
export PATH="$venv/bin:$PATH"
python -m pip install --quiet --upgrade pip
python -m pip install --quiet -r requirements-dev.txt
ruff check api rag store ingest tests
ruff format --check api rag store ingest tests
pytest -m "not integration and not slow" tests

pg=sku-check-pg-$$
docker run -d --rm --name "$pg" -p 55432:5432 \
  -e POSTGRES_USER=sku -e POSTGRES_PASSWORD=sku -e POSTGRES_DB=sku_regulator \
  pgvector/pgvector:pg16 >/dev/null
trap 'docker rm -f "$pg" >/dev/null 2>&1 || true' EXIT
for _ in $(seq 1 40); do
  docker exec "$pg" pg_isready -q -U sku -d sku_regulator && break
  sleep 3
done
docker exec "$pg" pg_isready -U sku -d sku_regulator
export SKU_DB_DSN="host=localhost port=55432 dbname=sku_regulator user=sku password=sku"
pytest -m "integration and not slow" tests
pytest tests/test_api.py tests/test_resilience.py

cd "$root/web"
npm ci
npx next typegen
npx tsc --noEmit
npx eslint src e2e
npm run build

cd "$root/video"
npm ci --legacy-peer-deps
npx tsc --noEmit
