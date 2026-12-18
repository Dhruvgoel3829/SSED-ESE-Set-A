#!/usr/bin/env bash
# Controlled test for the "High 5xx Error Rate" alert.
# Takes PostgreSQL offline (scale to 0) so GET /api/books fails with HTTP 500, while traffic
# keeps flowing above the alert's minimum-traffic threshold, then restores PostgreSQL.
# Data survives because it lives on the postgres-pvc PersistentVolumeClaim.
# Usage: ./scripts/simulate-5xx.sh [outage_seconds] [base_url]
OUTAGE=${1:-180}; BASE=${2:-http://localhost:8080}; HOST=${HOST:-bookstore.local}
set -e
echo "[$(date -u +%TZ)] scaling postgres to 0 (simulated database outage)"
kubectl -n bookstore scale deploy/postgres --replicas=0
kubectl -n bookstore wait --for=delete pod -l app=postgres --timeout=60s || true
end=$((SECONDS + OUTAGE)); ok=0; err=0
while [ $SECONDS -lt $end ]; do
  code=$(curl -s -o /dev/null -w '%{http_code}' -H "Host: $HOST" "$BASE/api/books")
  if [[ $code == 5* ]]; then err=$((err+1)); else ok=$((ok+1)); fi
  curl -s -o /dev/null -H "Host: $HOST" -X POST -H 'Content-Type: application/json' -d '{"bookIds":[1]}' "$BASE/api/orders"
  sleep 0.5
done
echo "[$(date -u +%TZ)] /api/books during outage: $err x 5xx, $ok x non-5xx"
echo "[$(date -u +%TZ)] restoring postgres"
kubectl -n bookstore scale deploy/postgres --replicas=1
kubectl -n bookstore rollout status deploy/postgres --timeout=120s
