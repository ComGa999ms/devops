# Phase 7 Completion Summary and Verification Guide

This document summarizes Phase 7 of the NT132 DevOps system: observability and alerting for the Kubernetes-deployed `attendance` application and the local DevOps toolchain.

## Phase 7 Objective

Phase 7 adds a focused observability layer after the Phase 6 GitOps deployment is working. The goal is to prove that the team can see whether the application, Kubernetes workloads, and delivery toolchain are healthy after Argo CD synchronizes the system.

The implementation intentionally stays course-project sized. It uses the standard Kubernetes monitoring stack:

- Prometheus for metrics collection.
- Grafana for dashboards.
- Alertmanager for alert routing and visibility.
- kube-state-metrics for Kubernetes object state.
- node-exporter for node resource metrics.
- blackbox-exporter for HTTP/TCP reachability probes.

The attendance application does not currently expose a Prometheus `/metrics` endpoint, so Phase 7 monitors it through:

- Kubernetes Deployment and Pod state.
- Existing readiness/liveness probes.
- Blackbox HTTP checks against the frontend and backend health path through the frontend proxy.

## Files Added

Added:

- `devops/observability/kube-prometheus-stack-values.yaml`
- `devops/observability/blackbox-exporter-values.yaml`
- `devops/observability/attendance-probes.yaml`
- `devops/observability/attendance-alerts.yaml`
- `devops/observability/attendance-dashboard.yaml`
- `devops/observability/argocd-servicemonitors.yaml`
- `docs/PHASE7.md`

## Architecture and Design Decisions

### Monitoring Stack

Phase 7 uses `kube-prometheus-stack` from the `prometheus-community` Helm repository. This chart installs Prometheus Operator, Prometheus, Alertmanager, Grafana, kube-state-metrics, node-exporter, and standard Kubernetes alert rules.

Values file:

```text
devops/observability/kube-prometheus-stack-values.yaml
```

Important settings:

- Prometheus retention is `7d`.
- Grafana dashboard sidecar is enabled.
- ServiceMonitor, PodMonitor, Probe, and PrometheusRule selectors are open so repo-managed monitoring resources are discovered.
- Alertmanager is enabled with a local dashboard receiver. No external Slack, email, or Telegram credentials are required for the lab.
- The values file keeps the chart's built-in `"null"` receiver defined while routing alerts to `lab-dashboard`; this avoids Alertmanager reconciliation errors in recent `kube-prometheus-stack` chart versions.

### Blackbox Probes

The attendance backend and frontend do not expose native Prometheus metrics. For availability checks, Phase 7 installs `prometheus-blackbox-exporter` and defines `Probe` resources.

Values file:

```text
devops/observability/blackbox-exporter-values.yaml
```

Probe definitions:

```text
devops/observability/attendance-probes.yaml
```

The probes check:

| Target | Purpose |
| --- | --- |
| `http://attendance-frontend.attendance.svc.cluster.local/` | Frontend service availability inside Kubernetes. |
| `http://attendance-frontend.attendance.svc.cluster.local/api/health` | Backend health through the frontend Nginx proxy. |
| `http://host.docker.internal:8081/service/rest/v1/status` | Nexus availability from inside Minikube. |
| `http://host.docker.internal:8085/login` | Jenkins UI availability from inside Minikube. |
| `host.docker.internal:5432` | PostgreSQL TCP reachability from inside Minikube. |

These probes match the current local Minikube lab, where Nexus, Jenkins, and PostgreSQL run outside Kubernetes through Docker Compose.

### Argo CD Metrics

Phase 7 adds ServiceMonitors for Argo CD metrics services:

```text
devops/observability/argocd-servicemonitors.yaml
```

These allow Prometheus to collect Argo CD application state, including sync status for the `attendance` Application.

### Alerts

Custom alert rules are defined in:

```text
devops/observability/attendance-alerts.yaml
```

The alert rules cover:

| Alert | Meaning |
| --- | --- |
| `AttendanceDeploymentReplicasUnavailable` | Backend or frontend has fewer available replicas than desired. |
| `AttendancePodRestarting` | Backend or frontend pods restarted recently. |
| `AttendanceMigrationJobFailed` | Prisma migration Job failed. |
| `AttendanceProbeDown` | HTTP probe for frontend, backend health, Nexus, or Jenkins failed. |
| `AttendancePostgresProbeDown` | PostgreSQL TCP probe failed. |
| `AttendanceArgoCDOutOfSync` | Argo CD `attendance` Application is not synced. |

### Grafana Dashboard

Phase 7 adds a small Grafana dashboard:

```text
devops/observability/attendance-dashboard.yaml
```

It displays:

- Available backend/frontend replicas.
- Overall blackbox probe health.
- Pod restarts over the last 15 minutes.

The dashboard is intentionally compact so it supports the course demo without becoming a separate observability project.

## Prerequisites

Phase 7 assumes Phase 6 is already complete:

```bash
kubectl get namespace attendance
kubectl get namespace argocd
argocd app get attendance
```

Expected:

- `attendance` namespace exists.
- `argocd` namespace exists.
- Argo CD Application `attendance` is `Synced` and `Healthy`.

The local lab services should also be running:

```bash
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
```

Expected:

- Nexus is available on `8081-8084`.
- Jenkins is available on `8085`.
- PostgreSQL is available on `5432`.

## Installation Instructions

Run commands from the repository root.

### 1. Add Helm Repositories

```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
```

### 2. Create Monitoring Namespace

```bash
kubectl create namespace monitoring
```

If it already exists, `AlreadyExists` is acceptable.

### 3. Install kube-prometheus-stack

```bash
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  --namespace monitoring \
  -f devops/observability/kube-prometheus-stack-values.yaml
```

Wait for core workloads:

```bash
kubectl -n monitoring rollout status deployment/monitoring-operator
kubectl -n monitoring rollout status deployment/monitoring-grafana
kubectl -n monitoring rollout status deployment/monitoring-kube-state-metrics
kubectl -n monitoring rollout status daemonset/monitoring-prometheus-node-exporter
kubectl -n monitoring rollout status statefulset/prometheus-monitoring-prometheus
kubectl -n monitoring rollout status statefulset/alertmanager-monitoring-alertmanager
```

### 4. Install Blackbox Exporter

```bash
helm upgrade --install blackbox-exporter prometheus-community/prometheus-blackbox-exporter \
  --namespace monitoring \
  -f devops/observability/blackbox-exporter-values.yaml
```

Wait for it:

```bash
kubectl -n monitoring rollout status deployment/blackbox-exporter
```

### 5. Apply Phase 7 Monitoring Resources

```bash
kubectl apply -f devops/observability/argocd-servicemonitors.yaml
kubectl apply -f devops/observability/attendance-probes.yaml
kubectl apply -f devops/observability/attendance-alerts.yaml
kubectl apply -f devops/observability/attendance-dashboard.yaml
```

## Manual Completeness Checks

### 1. Check Monitoring Pods

```bash
kubectl -n monitoring get pods
```

Expected:

- Prometheus pod is `Running`.
- Alertmanager pod is `Running`.
- Grafana pod is `Running`.
- kube-state-metrics pod is `Running`.
- node-exporter pods are `Running`.
- blackbox-exporter pod is `Running`.

### 2. Check Prometheus Custom Resources

```bash
kubectl -n monitoring get prometheus,alertmanager,servicemonitor,probe,prometheusrule
```

Expected:

- Prometheus and Alertmanager resources exist.
- Argo CD ServiceMonitors exist.
- Attendance Probe resources exist.
- `attendance-devops-alerts` PrometheusRule exists.

### 3. Access Prometheus

```bash
kubectl -n monitoring port-forward svc/monitoring-prometheus 9090:9090
```

Open:

```text
http://localhost:9090
```

Check targets:

```text
Status -> Targets
```

Expected:

- kube-state-metrics target is up.
- node-exporter target is up.
- blackbox-exporter target is up.
- Probe targets for attendance, Nexus, Jenkins, and PostgreSQL appear after discovery.

Useful Prometheus queries:

```promql
up
probe_success
kube_deployment_status_replicas_available{namespace="attendance"}
argocd_app_info{name="attendance"}
```

Expected:

- `probe_success` is `1` for healthy targets.
- Attendance deployments show available replicas.
- Argo CD app metrics are present after ServiceMonitors are discovered.

### 4. Access Grafana

```bash
kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80
```

Open:

```text
http://localhost:3000
```

Default lab credentials from `kube-prometheus-stack-values.yaml`:

```text
Username: admin
Password: admin
```

Expected dashboards:

- Standard Kubernetes dashboards from kube-prometheus-stack.
- `Attendance DevOps Overview`.

Open:

```text
Dashboards -> Attendance DevOps Overview
```

Expected:

- Attendance available replica panel shows the backend/frontend replica count.
- Probe health panel is green/healthy when frontend, backend health, Nexus, Jenkins, and PostgreSQL are reachable.
- Pod restart panel shows no recent restarts in a healthy deployment.

### 5. Access Alertmanager

```bash
kubectl -n monitoring port-forward svc/monitoring-alertmanager 9093:9093
```

Open:

```text
http://localhost:9093
```

Expected:

- Alertmanager UI loads.
- No firing custom attendance alerts when the system is healthy.

### 6. Verify App Health Still Works

```bash
kubectl -n attendance port-forward svc/attendance-frontend 8080:80
curl -fsS http://localhost:8080/api/health
```

Expected:

```json
{"status":"OK","timestamp":"..."}
```

### 7. Negative Test: Frontend Probe Alert

Scale the frontend down:

```bash
kubectl -n attendance scale deployment attendance-frontend --replicas=0
```

Wait two to three minutes, then check Prometheus alerts:

```text
http://localhost:9090/alerts
```

Expected:

- `AttendanceDeploymentReplicasUnavailable` fires.
- `AttendanceProbeDown` may fire for frontend and backend-through-frontend health checks.

Restore:

```bash
kubectl -n attendance scale deployment attendance-frontend --replicas=2
kubectl -n attendance rollout status deployment/attendance-frontend
```

If Argo CD self-heal is disabled, this manual scale is not automatically reverted. Use Argo CD sync if needed:

```bash
argocd app sync attendance
argocd app wait attendance --health --sync
```

### 8. Negative Test: GitOps OutOfSync Alert

Run Jenkins with `ENABLE_GITOPS_UPDATE=true` so it commits a new image tag to branch `nam`, but do not sync Argo CD immediately.

Refresh Argo CD:

```bash
argocd app get attendance --refresh
argocd app get attendance
```

Expected:

- Argo CD shows `OutOfSync`.
- After Prometheus scrapes Argo CD metrics for several minutes, `AttendanceArgoCDOutOfSync` fires.

Restore:

```bash
argocd app sync attendance
argocd app wait attendance --health --sync
```

## Phase 7 Completeness Criteria

Phase 7 is complete when:

- kube-prometheus-stack is installed in namespace `monitoring`.
- blackbox-exporter is installed in namespace `monitoring`.
- Prometheus, Grafana, Alertmanager, kube-state-metrics, node-exporter, and blackbox-exporter pods are running.
- Prometheus discovers Kubernetes, Argo CD, and blackbox probe targets.
- Grafana can be opened and shows the `Attendance DevOps Overview` dashboard.
- Alertmanager can be opened.
- Custom alert rules are loaded in Prometheus.
- A healthy system has no custom attendance alerts firing.
- At least one negative test proves an alert fires.

## Known Limitations

- The attendance backend does not expose native Prometheus application metrics yet. Phase 7 therefore uses Kubernetes state and blackbox probes.
- Alertmanager is configured for local UI visibility only. Slack, email, or Telegram routing can be added later if needed.
- Jenkins and Nexus run outside Kubernetes in this lab, so they are monitored by blackbox HTTP probes rather than rich internal metrics.
- Grafana uses a simple lab password in the values file. Use a Kubernetes Secret or external secret manager for production-like environments.
- Blackbox targets use `host.docker.internal`, which is specific to the current Docker Desktop and Minikube lab setup.

## Current Status

Phase 7 is implemented as repository-managed observability configuration. Complete the manual installation and validation steps above on the local Minikube cluster to mark the phase operationally validated.
