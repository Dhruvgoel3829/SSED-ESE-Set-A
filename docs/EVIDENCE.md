# Deployment & Monitoring Evidence

Captured on 2026-12-18 (UTC) from the Minikube cluster used for this submission.

## Docker Hub images (published and verified)

| Image | Tag digest | Compressed size |
|-------|-----------|-----------------|
| `dhruvgoel3829/bookstore-backend:v1` | `sha256:93b08bcd1a9cf1309746c59a3805b9acc6689711b714caf0513249648c00f90e` | 50,431,124 bytes |
| `dhruvgoel3829/bookstore-frontend:v1` | `sha256:8cc9a6dfca1c2b55be0a4eeb99d6422c4456cbae5cebc95effec3aa6b37193c8` | 28,839,351 bytes |

- Verified with `https://hub.docker.com/v2/repositories/dhruvgoel3829/bookstore-backend/tags/v1/` and `.../bookstore-frontend/tags/v1/` (both present, public).
- `crane digest dhruvgoel3829/bookstore-backend:v1` and `.../bookstore-frontend:v1` return the same digests, matching the locally built images (`docker image inspect --format "{{.Id}}"`).
- Docker Hub URLs: https://hub.docker.com/r/dhruvgoel3829/bookstore-backend and https://hub.docker.com/r/dhruvgoel3829/bookstore-frontend

## Cluster

- Minikube `v1.39.0`, driver `docker`, `--cpus=4 --memory=6144`
- Kubernetes `v1.37.0`, containerd `2.3.4`
- Enabled addons: `ingress`, `metrics-server`, `storage-provisioner`, `default-storageclass`

## Q1 — Application Deployment

### `kubectl get pods -n bookstore`

```text
NAME                        READY   STATUS    RESTARTS      AGE   IP             NODE       NOMINATED NODE   READINESS GATES
backend-7cbbb5d89-8d8tb     1/1     Running   5 (30m ago)   32m   10.244.0.10    minikube   <none>           <none>
backend-7cbbb5d89-g7spg     1/1     Running   5 (30m ago)   32m   10.244.0.11    minikube   <none>           <none>
backend-7cbbb5d89-v4lvl     1/1     Running   6 (29m ago)   32m   10.244.0.9     minikube   <none>           <none>
frontend-7c55bbbf59-5x856   1/1     Running   0             32m   10.244.0.13    minikube   <none>           <none>
frontend-7c55bbbf59-9jgq9   1/1     Running   0             32m   10.244.0.12    minikube   <none>           <none>
postgres-67b6d868d7-ptq68   1/1     Running   0             53s   10.244.0.21    minikube   <none>           <none>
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

### Alert simulation (demonstrated)

1. `kubectl scale deployment postgres -n bookstore --replicas=0`
2. `GET /api/books` returned **HTTP 500**
3. Traffic batch 1 (45 s): `500s=51 200s=0` → alert state **pending**
4. Traffic batch 2 (100 s): `500s=106 200s=0` → alert state **firing** (`activeAt: 2026-12-18T05:31:00Z`, instance state `Alerting`, evaluated value `32.60365614950324`%)
5. `kubectl scale deployment postgres -n bookstore --replicas=1` → `GET /api/books` returned **HTTP 200**
6. Alert returned to **inactive** once the 5m rate window cleared — confirmed at `2026-12-18T05:37:44Z` (`state: inactive`, `health: ok`)

### PrometheusRule (in-cluster Prometheus alerting, `monitoring/alertrule.yaml`)

- Rule: `High5xxErrorRate`, `for: 2m`, expression:
  `(sum(rate(http_requests_total{status_code=~"5.."}[5m])) / clamp_min(sum(rate(http_requests_total[5m])), 0.001)) * 100 > 5`
