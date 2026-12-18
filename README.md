# SSED-ESE-Set-A: Online Bookstore Deployment & Monitoring

**Student:** Dhruv Goel  
**Roll Number:** 2400291520099  
**Course:** AI316B - SSED ESE  
**Set:** A

---

## Project Overview

This project implements a complete deployment and monitoring solution for an Online Bookstore application consisting of:

- **Frontend:** React + Vite (multi-stage build served via Nginx)
- **Backend:** Node.js/Express REST API with Prometheus metrics (`prom-client`)
- **Database:** PostgreSQL 16

The application is containerized, deployed on Kubernetes (Minikube), and monitored with Prometheus + Grafana (via `kube-prometheus-stack`).

---

## Docker Images

| Component | Image | Registry |
|-----------|-------|----------|
| Backend | `dhruvgoel3829/bookstore-backend:v1` | Docker Hub |
| Frontend | `dhruvgoel3829/bookstore-frontend:v1` | Docker Hub |

**Docker Hub Links:**

- Backend: https://hub.docker.com/r/dhruvgoel3829/bookstore-backend
- Frontend: https://hub.docker.com/r/dhruvgoel3829/bookstore-frontend

**Published image digests (verified via Docker Hub API):**

- `dhruvgoel3829/bookstore-backend:v1` → `sha256:8763680edbc3b4185ee82b99fdcce6659f5ad6807927c259b71cf6093dfb9516` (compressed size 50,431,253 bytes)
- `dhruvgoel3829/bookstore-frontend:v1` → `sha256:d7c542d1bc1500cc1a7c8e9b5e657277aff93e733ac6db0cc13d032e7fa8986f` (compressed size 28,839,347 bytes)

### Dockerfile & starter-code highlights

- **`backend/Dockerfile`**: multi-stage (`node:20-alpine` builder → `node:20-alpine` runtime), installs production deps only (`npm install --omit=dev`), runs as non-root user `nodejs`, has a `HEALTHCHECK` on `/health`. (The starter repo had no `package-lock.json`, so `npm install` is used instead of `npm ci`.)
- **`backend/src/server.js` fix**: added `pool.on('error', ...)` so dropped Postgres connections no longer crash the process, and database initialization now retries in the background after the HTTP server starts. During a DB outage backend pods stay `Running` (0 restarts) and return **HTTP 500**; they recover to **200** automatically when Postgres returns.
- **`frontend/Dockerfile`** + **`frontend/src/main.jsx` fix**: multi-stage (`node:20-alpine` builder runs `vite build`, then `nginx:alpine` serves `/usr/share/nginx/html` with the supplied `nginx.conf` which proxies `/api/` and `/metrics` to `backend:3000`). The build arg `VITE_API_URL` now defaults to empty and the app resolves `const API_BASE = import.meta.env.VITE_API_URL || ''`, calling `/api/books` and `/api/orders` same-origin so Nginx proxies them (previously `http://backend:3000` was baked into the browser bundle and was unreachable from the browser).

---

## Prerequisites

- Docker Desktop (with Kubernetes disabled)
- Minikube v1.30+ (installed here via `scoop install minikube`, v1.39.0)
- kubectl (bundled with Docker Desktop, or `scoop install kubectl`)
- Helm v3+ (installed via `scoop install helm`, v4.3.3)
- Git

---

## Quick Start

### 1. Start Minikube Cluster

```bash
minikube start --driver=docker --cpus=4 --memory=6144
minikube addons enable ingress
minikube addons enable metrics-server
```

> Note: Docker Desktop on this machine had ~7.8 GB memory, so `--memory=6144` is used. If your Docker Desktop has more memory, `--memory=8192` also works.

### 2. Build & Push Docker Images

```bash
docker login
docker build -t dhruvgoel3829/bookstore-backend:v1 ./backend
docker build -t dhruvgoel3829/bookstore-frontend:v1 ./frontend
docker push dhruvgoel3829/bookstore-backend:v1
docker push dhruvgoel3829/bookstore-frontend:v1
```

If you are running Minikube with the Docker driver, load the built images into the Minikube image store (kubelet will use them because the manifests use the `:v1` tag, i.e. `imagePullPolicy: IfNotPresent`):

```bash
minikube image load dhruvgoel3829/bookstore-backend:v1
minikube image load dhruvgoel3829/bookstore-frontend:v1
```

### 3. Deploy Application

```bash
kubectl apply -f k8s/
```

### 4. Verify Deployment

```bash
kubectl get pods -n bookstore
kubectl get svc -n bookstore
kubectl get pvc -n bookstore
kubectl get ingress -n bookstore
kubectl get hpa -n bookstore
```

### 5. Access Application

The Ingress exposes host `bookstore.local` on the Minikube IP (`192.168.49.2`).

**Option A — `kubectl port-forward` to the ingress controller (works reliably with the Docker driver on Windows):**

```bash
kubectl port-forward -n ingress-nginx svc/ingress-nginx-controller 8080:80
curl -H "Host: bookstore.local" http://localhost:8080/api/books
```

**Option B — port-forward the frontend Service directly:**

```bash
kubectl port-forward -n bookstore svc/frontend 8081:80
# Open http://localhost:8081
```

**Option C — route the Ingress IP to the Windows host** (run `minikube tunnel` in an admin terminal, then map `bookstore.local` to `127.0.0.1` in `C:\Windows\System32\drivers\etc\hosts` and open `http://bookstore.local`).

Get Minikube IP:

```bash
minikube ip
```

---

## Application URLs

| Service | Through Ingress (`Host: bookstore.local`) | Port-forward equivalent |
|---------|------------------------------------------|-------------------------|
| Frontend (Bookstore UI) | http://bookstore.local/ | http://localhost:8081/ |
| Backend API — Books | http://bookstore.local/api/books | http://localhost:3300/api/books |
| Backend API — Orders | http://bookstore.local/api/orders | http://localhost:3300/api/orders |
| Backend API — Health | — (frontend nginx proxies only `/api/` and `/metrics`; use backend port-forward) | http://localhost:3300/health |
| Backend API — Metrics | http://bookstore.local/metrics | http://localhost:3300/metrics |

### API Verification

```bash
# List books (through frontend nginx proxy -> backend)
curl -H "Host: bookstore.local" http://localhost:8080/api/books
# -> [{"id":1,"title":"The Kubernetes Book","author":"Nigel Poulton","price":"29.99",...},
#     {"id":2,"title":"Designing Data-Intensive Applications","author":"Martin Kleppmann","price":"45.00",...}]

# Place a demo order
curl -X POST -H "Content-Type: application/json" -H "Host: bookstore.local" \
  -d '{"bookIds":[1]}' http://localhost:8080/api/orders
# -> {"message":"Demo order accepted","bookIds":[1],"orderId":"ORD-..."}
```

---

## Monitoring Stack

### 1. Install Prometheus + Grafana (`kube-prometheus-stack`)

```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
helm install monitoring prometheus-community/kube-prometheus-stack \
  -n monitoring --create-namespace \
  --set prometheus.prometheusSpec.serviceMonitorSelectorNilUsesHelmValues=false \
  --set grafana.adminPassword=admin123 \
  --timeout 15m
```

> If in-cluster image pulls are slow, pre-pull the images on the host and load them with `minikube image load`: `k8s-sidecar:2.18.0`, `grafana/grafana:13.4.0-distroless`, `prometheus-operator:v0.95.2`, `kube-state-metrics:v2.21.0`, `prometheus-config-reloader:v0.95.2`, `prometheus:v3.17.0-distroless`, `alertmanager:v0.35.1-distroless`.

### 2. Deploy ServiceMonitor for the Backend

```bash
kubectl apply -f monitoring/servicemonitor.yaml
```

Prometheus then scrapes the `backend` Service `/metrics` endpoint (port name `http`, 15s interval) in the `bookstore` namespace. Target state: **UP**.

### 3. Deploy Prometheus Alert Rule

```bash
kubectl apply -f monitoring/alertrule.yaml
```

### 4. Access Grafana

```bash
kubectl port-forward -n monitoring svc/monitoring-grafana 3001:80
```

Open: **http://localhost:3001**
- Username: `admin`
- Password: `admin123`

(Use port `3001` on this machine because host port `3000` was already occupied.)

### 5. Dashboard

Dashboard **Online Bookstore Monitoring** is in the Grafana folder **Online Bookstore** (`uid: bookstore-monitoring`). To re-import from the repository export:

1. Grafana UI → Dashboards → Import
2. Upload `monitoring/dashboard.json`
3. Dashboard name: **Online Bookstore Monitoring**

---

## Grafana Dashboard Panels

| Panel | Visualization | PromQL Query |
|-------|---------------|--------------|
| HTTP Request Rate Over Time | Time series | `sum(rate(http_requests_total[5m]))` |
| HTTP Requests Grouped by Status Code | Bar gauge | `sum by (status_code) (http_requests_total)` |
| Backend CPU Usage (%) | Time series | `sum(rate(container_cpu_usage_seconds_total{namespace="bookstore", container!="", container!="POD"}[5m])) by (pod) / sum(kube_pod_container_resource_limits{namespace="bookstore", resource="cpu"}) by (pod) * 100` |
| Backend Pod Readiness | Stat | `kube_pod_container_status_ready{namespace="bookstore", container="backend"}` |

---

## PromQL Queries (Q2 Part A)

| # | Query | Observed result |
|---|-------|-----------------|
| 1 | `sum(rate(http_requests_total[5m]))` | `0.11915143794588877` req/s |
| 2 | `sum by (status_code) (http_requests_total)` | `status_code=200: 1131`, `status_code=404: 1`, `status_code=201: 1` |
| 3 | `sum(rate(container_cpu_usage_seconds_total{namespace="bookstore", container!="", container!="POD"}[5m]))` | `0.019856980235140053` cores |

---

## Alerting

### Grafana Alert Rule — `High 5xx Error Rate`

Created via Grafana provisioning API (export saved as `monitoring/grafana-alert-rule.json`):

- **Folder:** Online Bookstore
- **Rule group:** `bookstore-alerts`, evaluation interval **60s**
- **Rule uid:** `high-5xx-error-rate`
- **Condition:** classic condition **C**: query A `> 5`
- **For:** `2m` (must remain true for 2 consecutive minutes)
- **States:** `noDataState: OK`, `execErrState: Error`
- **Labels:** `severity: critical`

**Query A (PromQL):**

```promql
( ((sum(rate(http_requests_total{status_code=~"5.."}[5m])) or vector(0))
   / clamp_min(sum(rate(http_requests_total[5m])), 0.001)) * 100 )
and
(sum(rate(http_requests_total[5m])) > 0.01)
```

**Avoiding false alerts / minimum traffic:** the `and (sum(rate(http_requests_total[5m])) > 0.01)` clause requires at least 0.01 requests/sec total traffic, so the rule never evaluates to a firing state on an idle service. `noDataState: OK` also ensures no alert when there is no data.

**Demonstrated test (final verified run, 2026-12-18 UTC):** scaled Postgres to 0 (`kubectl scale deployment postgres -n bookstore --replicas=0`); `GET /api/books` returned HTTP 500 while all 3 backend pods stayed `Running` with 0 restarts; generated sustained 500 traffic (~2 req/s). Rule state: `inactive` → `pending` at `06:39:00Z` eval → **`firing`** at `06:41:00Z` (`activeAt: 2026-12-18T06:41:00Z`, instance state `Alerting`). Then scaled Postgres back to 1 (`GET /api/books` → HTTP 200) and stopped traffic; the rule returned to `inactive` after the 5-minute rate window cleared (confirmed inactive at the `06:47:00Z` evaluation, `health: ok`). Screenshot: [`docs/screenshots/alert-firing.png`](docs/screenshots/alert-firing.png). (An earlier run fired at `05:31:00Z`, evaluated value ≈ 32.6%.)

### PrometheusRule (in-cluster Prometheus alerting) — `High5xxErrorRate`

Defined in `monitoring/alertrule.yaml` (namespace `bookstore`, label `release: monitoring`):

```promql
(
  sum(rate(http_requests_total{status_code=~"5.."}[5m]))
  /
  clamp_min(sum(rate(http_requests_total[5m])), 0.001)
) * 100 > 5
```

Evaluation: `for: 2m`, severity `critical`.

---

## Kubernetes Resources Summary

| Resource | Name | Namespace | Replicas |
|----------|------|-----------|----------|
| Namespace | bookstore | — | — |
| ConfigMap | bookstore-config | bookstore | — |
| Secret | bookstore-secrets | bookstore | — |
| PVC | postgres-pvc | bookstore | — |
| Deployment | postgres | bookstore | 1 |
| Service | postgres (ClusterIP, 5432) | bookstore | — |
| Deployment | backend | bookstore | 3 |
| Service | backend (ClusterIP, 3000) | bookstore | — |
| Deployment | frontend | bookstore | 2 |
| Service | frontend (ClusterIP, 80) | bookstore | — |
| Ingress | frontend-ingress (`bookstore.local` → frontend:80) | bookstore | — |
| HPA | backend-hpa | bookstore | 3–10 |
| ServiceMonitor | bookstore-backend | bookstore | — |
| PrometheusRule | bookstore-alerts | bookstore | — |
| Grafana folder | Online Bookstore | monitoring (Grafana) | — |
| Grafana alert rule | High 5xx Error Rate | monitoring (Grafana) | — |

---

## Resource Configuration

### Backend

- **CPU:** 100m request / 500m limit
- **Memory:** 128Mi request / 512Mi limit
- **Probes:** Liveness & Readiness on `/health` (port 3000)
- **HPA:** target CPU > 70%, 3–10 replicas

### Frontend

- **CPU:** 50m request / 200m limit
- **Memory:** 64Mi request / 256Mi limit
- **Probes:** Liveness & Readiness on `/` (port 80)

### PostgreSQL

- **CPU:** 100m request / 500m limit
- **Memory:** 128Mi request / 512Mi limit
- **Storage:** 1Gi PVC (`ReadWriteOnce`, storageClass `standard`)
- **Probes:** `pg_isready` (liveness & readiness) on port 5432

---

## Verification Checklist

### Q1: Containerization & Deployment (50 marks)

- [x] Frontend Dockerfile (multi-stage, nginx)
- [x] Backend Dockerfile (multi-stage, non-root)
- [x] Images built and pushed to Docker Hub
- [x] Namespace `bookstore` created
- [x] Deployments: frontend (2), backend (3), postgres (1)
- [x] Services: ClusterIP for backend, postgres, frontend
- [x] ConfigMap: DB_HOST, DB_NAME, PORT
- [x] Secret: POSTGRES_USER, POSTGRES_PASSWORD, DATABASE_URL
- [x] PVC: 1Gi, Bound
- [x] Ingress: `bookstore.local` → frontend
- [x] Resources & Probes configured
- [x] Application accessible via Ingress (port-forward) / frontend Service
- [x] `/api/books` returns 2 books
- [x] `POST /api/orders` returns demo order

### Q2: Monitoring & Alerting (50 marks)

- [x] Backend exposes `/metrics` with `http_requests_total`
- [x] Prometheus scrapes backend (target UP)
- [x] PromQL Query 1: Request rate works
- [x] PromQL Query 2: Status code distribution works
- [x] PromQL Query 3: CPU usage works
- [x] Grafana dashboard with 4 panels
- [x] Alert rule: High 5xx Error Rate (5% for 2m, min traffic guard)
- [x] Alert tested and verified (pending → firing → recovered)

---

## Deployment Evidence

Detailed command output is saved in [`docs/EVIDENCE.md`](docs/EVIDENCE.md). Summary:

- All 6 application pods Running/Ready in namespace `bookstore`.
- Services `postgres` (5432), `backend` (3000), `frontend` (80) ClusterIP; PVC `postgres-pvc` **Bound**; Ingress `frontend-ingress` host `bookstore.local` address `192.168.49.2`.
- Frontend service returns HTTP 200; `/api/books` returns 2 seeded books; `/api/orders` returns `{"message":"Demo order accepted","bookIds":[1],"orderId":"ORD-..."}`.
- Ingress path verified with `Host: bookstore.local` (HTTP 200 for `/` and `/api/books`).
- Prometheus target for `serviceMonitor/bookstore/bookstore-backend/0` is **up** on all 3 backend pods.
- Grafana dashboard **Online Bookstore Monitoring** imported (uid `bookstore-monitoring`) and moved to folder **Online Bookstore**.
- Grafana alert rule **High 5xx Error Rate** was verified during the Postgres outage test: state `pending` at `06:39:00Z`, `firing` at `06:41:00Z`, then recovered to `inactive` after Postgres was restored.
- Image digests above are for the fixed images (frontend rebuilt 06:34Z, backend rebuilt 06:37Z).

### Screenshots

Captured from the live cluster/UI in [`docs/screenshots/`](docs/screenshots/):

| # | Preview | File / what it shows |
|---|---------|----------------------|
| 1 | ![kubectl get pods](docs/screenshots/kubectl-get-pods.png) | [`kubectl-get-pods.png`](docs/screenshots/kubectl-get-pods.png) — All 6 application pods Running/Ready |
| 2 | ![kubectl get svc](docs/screenshots/kubectl-get-svc.png) | [`kubectl-get-svc.png`](docs/screenshots/kubectl-get-svc.png) — Services `backend`, `frontend`, `postgres` |
| 3 | ![kubectl get pvc](docs/screenshots/kubectl-get-pvc.png) | [`kubectl-get-pvc.png`](docs/screenshots/kubectl-get-pvc.png) — PVC `postgres-pvc` Bound |
| 4 | ![Frontend UI](docs/screenshots/app-frontend.png) | [`app-frontend.png`](docs/screenshots/app-frontend.png) — Bookstore UI showing seeded books |
| 5 | ![API books](docs/screenshots/api-books.png) | [`api-books.png`](docs/screenshots/api-books.png) — `GET /api/books` output |
| 6 | ![API orders](docs/screenshots/api-orders.png) | [`api-orders.png`](docs/screenshots/api-orders.png) — `POST /api/orders` output |
| 7 | ![Prometheus targets](docs/screenshots/prometheus-targets.png) | [`prometheus-targets.png`](docs/screenshots/prometheus-targets.png) — Backend scrape targets UP |
| 8 | ![Grafana dashboard](docs/screenshots/grafana-dashboard.png) | [`grafana-dashboard.png`](docs/screenshots/grafana-dashboard.png) — "Online Bookstore Monitoring" dashboard, 4 panels |
| 9 | ![Grafana alert rule](docs/screenshots/grafana-alert.png) | [`grafana-alert.png`](docs/screenshots/grafana-alert.png) — Alert rule configured |
| 10 | ![Alert firing](docs/screenshots/alert-firing.png) | [`alert-firing.png`](docs/screenshots/alert-firing.png) — Alert rule Firing during Postgres outage |

---

## Project Structure

```text
SSED-ESE-Set-A/
├── backend/
│   ├── Dockerfile
│   ├── package.json
│   └── src/server.js
├── frontend/
│   ├── Dockerfile
│   ├── nginx.conf
│   ├── index.html
│   ├── package.json
│   ├── vite.config.js
│   └── src/
├── k8s/
│   ├── 00-namespace.yaml
│   ├── 01-configmap.yaml
│   ├── 02-secret.yaml
│   ├── 03-database-pvc.yaml
│   ├── 04-database.yaml
│   ├── 05-backend.yaml
│   ├── 06-frontend.yaml
│   ├── 07-ingress.yaml
│   └── 08-hpa.yaml
├── monitoring/
│   ├── servicemonitor.yaml
│   ├── alertrule.yaml
│   ├── dashboard.json
│   └── grafana-alert-rule.json
├── prometheus/
│   └── prometheus.yml
├── docs/
│   ├── EVIDENCE.md
│   └── screenshots/
├── docker-compose.yml
├── .env.example
└── README.md
```

---

## Troubleshooting

### Pods stuck in Pending

```bash
kubectl describe pod -n bookstore <pod-name>
# Check events for resource constraints or PVC issues
```

### Backend CrashLoopBackOff

```bash
kubectl logs -n bookstore deployment/backend
# Check DATABASE_URL and PostgreSQL connectivity.
# The backend now starts listening immediately and retries DB init in the
# background (with a pool 'error' handler), returning HTTP 500 until Postgres
# is reachable - it does not exit on a transient DB outage.
```

### Slow in-cluster image pulls

Pull on the host and load into Minikube:

```bash
docker pull postgres:16-alpine
minikube image load postgres:16-alpine
```

### Ingress not reachable from Windows host

With the Docker driver, `192.168.49.2` may not be routable from Windows. Use `kubectl port-forward -n ingress-nginx svc/ingress-nginx-controller 8080:80` with `-H "Host: bookstore.local"`, or run `minikube tunnel`.

### Host port 3000 already in use

Use a different local port when port-forwarding (e.g. `3300:3000` for backend, `3001:80` for Grafana, `8081:80` for frontend).

### In-pod `wget http://localhost:3000` fails

Node listens on IPv4 `0.0.0.0`; use `http://127.0.0.1:3000` inside the pod.

### Prometheus target DOWN

```bash
kubectl get servicemonitor -n bookstore
kubectl logs -n monitoring prometheus-monitoring-kube-prometheus-prometheus-0
```

### Grafana dashboard no data

- Verify ServiceMonitor label `release: monitoring` and that Helm was installed with `prometheus.prometheusSpec.serviceMonitorSelectorNilUsesHelmValues=false`.
- Check Prometheus targets: `kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-prometheus 9091:9090` then open `http://localhost:9091/targets`.

---

## Submission Links

- **GitHub Repository (Fork):** https://github.com/Dhruvgoel3829/SSED-ESE-Set-A
- **Pull Request:** https://github.com/atindeRR/SSED-ESE-Set-A/pull/119

---

## License

Educational project for SSED ESE AI316B Set A.
