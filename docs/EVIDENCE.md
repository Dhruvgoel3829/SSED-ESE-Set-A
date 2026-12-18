# Deployment & Monitoring Evidence

Captured on 2026-12-18 (UTC) from the Minikube cluster used for this submission.

## Docker Hub images (published and verified)

| Image | Tag digest | Compressed size |
|-------|-----------|-----------------|
| `dhruvgoel3829/bookstore-backend:v1` | `sha256:8763680edbc3b4185ee82b99fdcce6659f5ad6807927c259b71cf6093dfb9516` | 50,431,253 bytes |
| `dhruvgoel3829/bookstore-frontend:v1` | `sha256:d7c542d1bc1500cc1a7c8e9b5e657277aff93e733ac6db0cc13d032e7fa8986f` | 28,839,347 bytes |

- Digests above are the current images after the two starter-code fixes (frontend rebuilt 06:34Z, backend rebuilt 06:37Z on 2026-12-18) and were re-verified via Docker Hub API tags `v1`.
- Verified with `https://hub.docker.com/v2/repositories/dhruvgoel3829/bookstore-backend/tags/v1/` and `.../bookstore-frontend/tags/v1/` (both present, public).
- Docker Hub URLs: https://hub.docker.com/r/dhruvgoel3829/bookstore-backend and https://hub.docker.com/r/dhruvgoel3829/bookstore-frontend

## Cluster

- Minikube `v1.39.0`, driver `docker`, `--cpus=4 --memory=6144`
- Kubernetes `v1.37.0`, containerd `2.3.4`
- Enabled addons: `ingress`, `metrics-server`, `storage-provisioner`, `default-storageclass`

## Q1 — Application Deployment

### `kubectl get pods -n bookstore`

```text
NAME                        READY   STATUS    RESTARTS   AGE
backend-8575d6fb54-4pnf4    1/1     Running   0          4m40s
backend-8575d6fb54-wxhnl    1/1     Running   0          4m34s
backend-8575d6fb54-xj7z9    1/1     Running   0          4m47s
frontend-84b6f778db-4glx6   1/1     Running   0          8m21s
frontend-84b6f778db-j8mmt   1/1     Running   0          8m14s
postgres-67b6d868d7-9ld4x   1/1     Running   0          12s
```

### `kubectl get svc,pvc,ingress -n bookstore`

```text
NAME               TYPE        CLUSTER-IP       EXTERNAL-IP   PORT(S)    AGE
service/backend    ClusterIP   10.99.79.232     <none>        3000/TCP   32m
service/frontend   ClusterIP   10.99.107.226    <none>        80/TCP     32m
service/postgres   ClusterIP   10.109.195.155   <none>        5432/TCP   32m

NAME                                 STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS   AGE
persistentvolumeclaim/postgres-pvc   Bound    pvc-01897a00-8ab6-42cf-a2b9-470e3080d67f   1Gi        RWO            standard       32m

NAME                                         CLASS   HOSTS             ADDRESS        PORTS   AGE
ingress.networking.k8s.io/frontend-ingress   nginx   bookstore.local   192.168.49.2   80      32m
```

### End-to-end application test through frontend Service port-forward

```text
Frontend HTTP 200 length 169
Books count: 2
{"message":"Demo order accepted","bookIds":[1],"orderId":"ORD-1797570520936"}
```

### Ingress test through ingress-nginx controller port-forward (`Host: bookstore.local`)

```text
Ingress /api/books HTTP 200
Ingress / HTTP 200 length 169
```

### Backend endpoints

- `GET /health` → `{"status":"ok"}`
- `GET /api/books` → 2 seeded books
- `POST /api/orders` → `{"message":"Demo order accepted","bookIds":[1],"orderId":"ORD-..."}`
- `GET /metrics` → Prometheus text format exposing `http_requests_total{method,route,status_code}`

## Q2 — Monitoring, Dashboarding, Alerting

### Prometheus scrape targets (`serviceMonitor/bookstore/bookstore-backend/0`)

```text
scrapePool : serviceMonitor/bookstore/bookstore-backend/0
health     : up
url        : http://10.244.0.9:3000/metrics

scrapePool : serviceMonitor/bookstore/bookstore-backend/0
health     : up
url        : http://10.244.0.10:3000/metrics

scrapePool : serviceMonitor/bookstore/bookstore-backend/0
health     : up
url        : http://10.244.0.11:3000/metrics
```

### PromQL query results (timestamp 1797571487)

| # | Query | Result |
|---|-------|--------|
| 1 | `sum(rate(http_requests_total[5m]))` | `0.11915143794588877` req/s |
| 2 | `sum by (status_code) (http_requests_total)` | `status_code=200: 1131`, `status_code=404: 1`, `status_code=201: 1` |
| 3 | `sum(rate(container_cpu_usage_seconds_total{namespace="bookstore", container!="", container!="POD"}[5m]))` | `0.019856980235140053` cores |

### Monitoring pods (`kubectl get pods -n monitoring`)

```text
NAME                                                     READY   STATUS    RESTARTS   AGE
alertmanager-monitoring-kube-prometheus-alertmanager-0   2/2     Running   0          20m
monitoring-grafana-c6df9d8f6-nmm4l                       3/3     Running   0          21m
monitoring-kube-prometheus-operator-6b77dd6c5b-992wh     1/1     Running   0          21m
monitoring-kube-state-metrics-ff7ff689b-6kj4k            1/1     Running   0          21m
monitoring-prometheus-node-exporter-j2wqb                1/1     Running   0          21m
prometheus-monitoring-kube-prometheus-prometheus-0       2/2     Running   0          20m
```

### Grafana

- Datasources: `Prometheus` (uid `prometheus`, default), `Alertmanager` (uid `alertmanager`)
- Admin login: `admin` / `admin123`
- Dashboard: **Online Bookstore Monitoring** (`uid: bookstore-monitoring`) in folder **Online Bookstore** (`uid: dg7m7itjwhbeob`)
- Panels:
  1. HTTP Request Rate Over Time (timeseries) — `sum(rate(http_requests_total[5m]))`
  2. HTTP Requests Grouped by Status Code (bargauge) — `sum by (status_code) (http_requests_total)`
  3. Backend CPU Usage (%) (timeseries) — container CPU rate divided by CPU limit
  4. Backend Pod Readiness (stat) — `kube_pod_container_status_ready{namespace="bookstore", container="backend"}`

### Grafana alert rule

- Folder: **Online Bookstore** (`dg7m7itjwhbeob`)
- Rule group: **bookstore-alerts**, evaluation interval **60s**
- Rule: **High 5xx Error Rate** (`uid: high-5xx-error-rate`), **for: 2m**, condition **C** (classic condition `> 5`)
- Query A:

```promql
( ((sum(rate(http_requests_total{status_code=~"5.."}[5m])) or vector(0)) / clamp_min(sum(rate(http_requests_total[5m])), 0.001)) * 100 )
and
(sum(rate(http_requests_total[5m])) > 0.01)
```

- `noDataState: OK`, `execErrState: Error`
- Minimum-traffic guard: the `and (sum(rate(http_requests_total[5m])) > 0.01)` clause suppresses evaluation when traffic is near zero, and `noDataState: OK` prevents false alerts when there is no data.
- Exported provisioning payload: `monitoring/grafana-alert-rule.json`

### Alert simulation (final verified run — 2026-12-18 UTC)

1. `kubectl scale deployment postgres -n bookstore --replicas=0` (~06:38Z)
2. `GET /api/books` → **HTTP 500**; all 3 backend pods stayed `Running` with **0 restarts** (backend resilience fix)
3. Sustained 500 traffic generated against `http://localhost:3300/api/books` (port-forward `svc/backend 3300:3000`; every logged batch: `last=500`, e.g. `n=130 last=500` at 06:40:52Z)
4. Grafana rule state `pending` at the `06:39:00Z` evaluation; **`firing`** at the `06:41:00Z` evaluation (`lastEvaluation: 2026-12-18T06:41:00Z`, alert `status.state: active`, `startsAt: 2026-12-18T06:41:00Z`) → screenshot captured: `screenshots/alert-firing.png`
5. `kubectl scale deployment postgres -n bookstore --replicas=1` → `GET /api/books` → **HTTP 200**
6. Alert returned to **`inactive`** after the 5-minute rate window cleared - confirmed at the `06:47:00Z` evaluation (`state: inactive`, `health: ok`; errors stopped and Postgres restored ~06:42Z).

Earlier run: `pending` after 51 × 500s, `firing` at `2026-12-18T05:31:00Z` (evaluated value `32.60365614950324`%), recovered to `inactive` at `2026-12-18T05:37:44Z`.

### Raw evidence files (`evidence/`)

- `evidence/api-test.txt` — `/api/books`, `POST /api/orders` (HTTP 201), `/health`
- `evidence/docker-images.txt` — `docker buildx imagetools inspect` + Docker Hub API digests/sizes
- `evidence/kubectl-output.txt` — nodes, pods, svc, deploy/hpa, pvc, configmap/secret, ingress, endpoints, top pods, monitoring
- `evidence/service-dns.txt` — backend env (`DATABASE_URL`, `PORT`), ConfigMap, `nslookup postgres.bookstore.svc.cluster.local`
- `evidence/simulate-5xx.txt` — recorded Postgres outage test (500s → alert pending/firing → restore → inactive)
- `evidence/screenshots/` — copy of the 10 screenshots in `docs/screenshots/`
- Reproduction scripts: `scripts/generate-traffic.sh`, `scripts/simulate-5xx.sh`

### Backend resilience during DB outage (verified)

- With Postgres scaled to 0: `kubectl get pods -n bookstore -l app=backend` → all 3 pods `1/1 Running`, restarts `0`; `GET /api/books` → HTTP 500.
- With Postgres restored to 1: `GET /api/books` → HTTP 200; all pods still `Running`, restarts `0`.
- Root cause fix: `backend/src/server.js` now handles `pg.Pool` `'error'` events and retries `initDb()` in the background after `app.listen()` (instead of exiting the process when the DB is unavailable).

## Fixes applied to starter code

- `frontend/Dockerfile`: `ARG VITE_API_URL=http://backend:3000` → `ARG VITE_API_URL=` (empty). Previously `http://backend:3000` was baked into the browser bundle by Vite, which the user's browser cannot resolve.
- `frontend/src/main.jsx`: added `const API_BASE = import.meta.env.VITE_API_URL || '';` and fetches `${API_BASE}/api/books` and `${API_BASE}/api/orders` (same-origin; Nginx proxies `/api/` to the `backend` Service).
- `backend/src/server.js`: added `pool.on('error', ...)` and non-blocking `ensureDb()` retry loop as described above.

## Screenshots (`docs/screenshots/`)

1. `kubectl-get-pods.png` — all application pods Running/Ready
2. `kubectl-get-svc.png` — services `backend`, `frontend`, `postgres`
3. `kubectl-get-pvc.png` — PVC `postgres-pvc` Bound
4. `app-frontend.png` — Bookstore UI with books loaded
5. `api-books.png` — `GET /api/books` output
6. `api-orders.png` — `POST /api/orders` output
7. `prometheus-targets.png` — backend scrape targets UP
8. `grafana-dashboard.png` — Online Bookstore Monitoring dashboard (4 panels)
9. `grafana-alert.png` — High 5xx Error Rate alert rule
10. `alert-firing.png` — alert rule Firing during the Postgres outage

### PrometheusRule (in-cluster Prometheus alerting, `monitoring/alertrule.yaml`)

- Rule: `High5xxErrorRate`, `for: 2m`, expression:
  `(sum(rate(http_requests_total{status_code=~"5.."}[5m])) / clamp_min(sum(rate(http_requests_total[5m])), 0.001)) * 100 > 5`
