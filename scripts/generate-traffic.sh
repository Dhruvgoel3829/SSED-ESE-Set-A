#!/usr/bin/env bash
# Generate normal shopper traffic through the Ingress controller port-forward.
# Usage: ./scripts/generate-traffic.sh [seconds] [base_url]
# Default base_url matches the README ingress port-forward:
#   kubectl port-forward -n ingress-nginx svc/ingress-nginx-controller 8080:80
DURATION=${1:-300}; BASE=${2:-http://localhost:8080}; HOST=${HOST:-bookstore.local}
end=$((SECONDS + DURATION)); n=0
while [ $SECONDS -lt $end ]; do
  curl -s -o /dev/null -H "Host: $HOST" "$BASE/api/books"
  curl -s -o /dev/null -H "Host: $HOST" -X POST -H 'Content-Type: application/json' -d '{"bookIds":[1]}' "$BASE/api/orders"
  curl -s -o /dev/null -H "Host: $HOST" "$BASE/api/does-not-exist"        # a few 404s for the status-code panel
  n=$((n+3)); sleep 0.5
done
echo "sent $n requests to $BASE (Host: $HOST)"
