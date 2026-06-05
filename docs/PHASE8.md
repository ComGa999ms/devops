# Phase 8 Final Validation and Demo Guide

Phase 8 validates the complete NT132 DevOps system as one end-to-end workflow. Earlier phases proved individual layers. This phase proves the full delivery story from source control to production-like Kubernetes deployment and monitoring.

## Phase 8 Objective

The final system should demonstrate:

1. A developer change is pushed to GitHub branch `nam`.
2. GitHub webhook triggers Jenkins.
3. Jenkins installs dependencies through Nexus.
4. Jenkins runs quality and DevSecOps gates.
5. Jenkins builds frontend and backend Docker images.
6. Jenkins pushes approved images to Nexus `docker-hosted`.
7. Jenkins updates the GitOps Helm values file in Git.
8. Argo CD detects the GitOps change.
9. Argo CD syncs Kubernetes.
10. Kubernetes rolls out the new image tag.
11. Prometheus, Grafana, and Alertmanager show system health.

## Current Validated Architecture

```text
GitHub branch nam
  -> GitHub webhook
  -> Jenkins attendance-ci
  -> Nexus npm-group for dependency install
  -> lint, build, Semgrep, Gitleaks, Trivy
  -> Docker images pushed to Nexus docker-hosted
  -> Jenkins commits values.gitops.yaml on branch nam
  -> Argo CD tracks branch nam
  -> Helm chart deploys attendance to Minikube
  -> Kubernetes pulls images from host.docker.internal:8082
  -> Prometheus/Grafana/Alertmanager observe the system
```

## Required Running Services

### Docker Services

```bash
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
```

Expected:

| Service | Expected port |
| --- | --- |
| Nexus | `8081-8084` |
| Jenkins | `8085` |
| PostgreSQL | `5432` |

### Kubernetes Namespaces

```bash
kubectl get namespace attendance argocd monitoring
```

Expected:

- `attendance`
- `argocd`
- `monitoring`

### Argo CD

```bash
argocd app get attendance
```

Expected:

```text
Target: nam
Path: devops/kubernetes/attendance
Sync Status: Synced
Health Status: Healthy
```

### Monitoring

```bash
kubectl -n monitoring get pods
```

Expected:

- Prometheus, Grafana, Alertmanager, blackbox-exporter, kube-state-metrics, node-exporter, and Prometheus Operator are running.

## End-to-End Validation

### 1. Confirm Jenkins Job Configuration

Jenkins job:

```text
attendance-ci
```

Expected SCM settings:

```text
Repository URL: https://github.com/nhnamp/devops-system
Branch: */nam
Script Path: Jenkinsfile
```

Expected trigger:

```text
GitHub hook trigger for GITScm polling
```

Expected important parameters:

| Parameter | Value |
| --- | --- |
| `IMAGE_PLATFORM` | `linux/arm64` |
| `ENABLE_GITOPS_UPDATE` | `true` |
| `GITOPS_BRANCH` | `nam` |
| `GITOPS_IMAGE_REGISTRY` | `host.docker.internal:8082` |
| `SKIP_TRIVY_IMAGE_SCAN` | `false` |

### 2. Trigger Jenkins

Option A: GitHub webhook.

Push a small commit to branch `nam`:

```bash
git switch nam
git commit --allow-empty -m "test: phase 8 end-to-end validation"
git push origin nam
```

Expected:

- GitHub webhook delivery returns HTTP `200`.
- Jenkins starts `attendance-ci`.

Option B: Manual Jenkins run.

Use:

```text
Build with Parameters
```

Expected:

- Jenkins pipeline starts with the same parameters used in Phase 6 validation.

### 3. Verify Jenkins Pipeline Result

Expected successful stages:

- Checkout.
- Verify Agent Tools.
- Configure npm Registry.
- Install Dependencies Through Nexus.
- Frontend Lint.
- Backend Build.
- Frontend Build.
- Semgrep Source Scan.
- Gitleaks Secret Scan.
- Trivy Filesystem Scan.
- Prepare Image Metadata.
- Configure Docker Registry Auth.
- Build Docker Images.
- Push Private Images to Nexus.
- Trivy Nexus Image Scan.
- Update GitOps Image Tags.

Check archived artifacts:

```text
image-metadata.json
gitleaks-report.json
semgrep-report.json
trivy-fs-report.json
trivy-backend-image-report.json
trivy-frontend-image-report.json
sbom-backend.cdx.json
sbom-frontend.cdx.json
gitops-update.log
```

### 4. Verify GitOps Commit

```bash
git fetch origin nam
git log origin/nam --oneline -5
```

Expected:

```text
chore(gitops): deploy attendance build-<number>
```

Check the values file:

```bash
git show origin/nam:devops/kubernetes/attendance/values.gitops.yaml
```

Expected:

```yaml
backend:
  image:
    repository: host.docker.internal:8082/attendance/backend
    tag: build-<number>

frontend:
  image:
    repository: host.docker.internal:8082/attendance/frontend
    tag: build-<number>
```

### 5. Verify Argo CD Detects OutOfSync

Refresh:

```bash
argocd app get attendance --refresh
argocd app get attendance
```

Expected before sync:

```text
Sync Status: OutOfSync
```

View diff:

```bash
argocd app diff attendance
```

Expected:

- Backend and frontend image tags change to the new `build-<number>`.

### 6. Sync Argo CD

```bash
argocd app sync attendance
argocd app wait attendance --health --sync
```

Expected:

```text
Sync Status: Synced
Health Status: Healthy
```

### 7. Verify Kubernetes Rollout

```bash
kubectl -n attendance rollout status deployment/attendance-backend
kubectl -n attendance rollout status deployment/attendance-frontend
kubectl -n attendance get jobs,pods,svc
```

Verify images:

```bash
kubectl -n attendance get pods \
  -o jsonpath='{range .items[*]}{.metadata.name}{"  "}{range .spec.containers[*]}{.image}{" "}{end}{"\n"}{end}'
```

Expected:

```text
host.docker.internal:8082/attendance/backend:build-<number>
host.docker.internal:8082/attendance/frontend:build-<number>
```

### 8. Verify Application Health

```bash
kubectl -n attendance port-forward svc/attendance-frontend 8080:80
```

In another terminal:

```bash
curl -fsS http://localhost:8080/api/health
```

Expected:

```json
{"status":"OK","timestamp":"..."}
```

### 9. Verify Monitoring

Prometheus:

```bash
kubectl -n monitoring port-forward svc/monitoring-prometheus 9090:9090
```

Open:

```text
http://localhost:9090
```

Useful queries:

```promql
probe_success{app="attendance"}
kube_deployment_status_replicas_available{namespace="attendance"}
argocd_app_info{name="attendance"}
```

Expected:

- Probe values are `1`.
- Attendance deployments have available replicas.
- Argo CD app metric exists.

Grafana:

```bash
kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80
```

Open:

```text
http://localhost:3000
```

Expected:

- Dashboard `Attendance DevOps Overview` is available.
- Probe health is green.

Alertmanager:

```bash
kubectl -n monitoring port-forward svc/monitoring-alertmanager 9093:9093
```

Open:

```text
http://localhost:9093
```

Expected:

- No custom attendance alerts fire when the system is healthy.

## Typical Failure Scenarios

Use these scenarios for demos on temporary branches or controlled local runs. Revert each change after testing.

### Scenario 1: GitHub Webhook Cannot Reach Jenkins

Symptom:

- GitHub webhook delivery fails or times out.
- Jenkins build does not start automatically.

Common causes:

- ngrok tunnel is stopped.
- Payload URL does not end with `/github-webhook/`.
- Jenkins job does not enable `GitHub hook trigger for GITScm polling`.

Validation:

```text
GitHub -> Settings -> Webhooks -> Recent Deliveries
```

Expected failure evidence:

- Non-`200` delivery response.

Fix:

- Restart ngrok.
- Update GitHub webhook URL.
- Confirm Jenkins trigger setting.

### Scenario 2: Nexus npm Authentication Fails

Symptom in Jenkins:

```text
npm error code E401
Unable to authenticate
```

Cause:

- `nexus-npm-credentials` is missing or wrong.
- `NEXUS_NPM_AUTH_ENABLED=false` while Nexus requires auth.

Fix:

```text
NEXUS_NPM_AUTH_ENABLED=true
NEXUS_NPM_CREDENTIALS_ID=nexus-npm-credentials
```

### Scenario 3: Gitleaks Catches Secret

Temporary test:

```bash
printf 'AWS_ACCESS_KEY_ID=AKIAIOSFODNN7EXAMPLE\n' > leak-test.txt
git add leak-test.txt
git commit -m "test: gitleaks catches fake secret"
git push origin nam
```

Expected:

- Jenkins fails at `Gitleaks Secret Scan`.
- `gitleaks-report.json` contains the finding.

Cleanup:

```bash
git rm leak-test.txt
git commit -m "test: remove gitleaks fake secret"
git push origin nam
```

### Scenario 4: Semgrep Catches Unsafe Code

Temporary test:

```bash
printf 'eval("console.log(1)")\n' > attendance/frontend/src/semgrep-test.ts
git add attendance/frontend/src/semgrep-test.ts
git commit -m "test: semgrep catches eval"
git push origin nam
```

Expected:

- Jenkins fails at `Semgrep Source Scan`.

Cleanup:

```bash
git rm attendance/frontend/src/semgrep-test.ts
git commit -m "test: remove semgrep unsafe code"
git push origin nam
```

### Scenario 5: Trivy Image Scan Fails

Symptom:

- Jenkins fails at `Trivy Nexus Image Scan`.

Common causes:

- Critical vulnerability in base image.
- Wrong platform scan, for example Trivy looks for `linux/amd64` while local images are `linux/arm64`.

Fix for Apple Silicon:

```text
IMAGE_PLATFORM=linux/arm64
```

Fix for vulnerable base image:

- Update base image.
- Upgrade vulnerable OS package in Dockerfile.
- Rebuild and rescan.

### Scenario 6: Kubernetes ImagePullBackOff

Temporary test:

```bash
helm upgrade attendance devops/kubernetes/attendance \
  --namespace attendance \
  --set backend.image.repository=host.docker.internal:8082/attendance/backend \
  --set frontend.image.repository=host.docker.internal:8082/attendance/frontend \
  --set backend.image.tag=does-not-exist \
  --set frontend.image.tag=does-not-exist
```

Expected:

```text
ImagePullBackOff
```

Check:

```bash
kubectl -n attendance describe pod <pod-name>
```

Restore:

```bash
argocd app sync attendance
argocd app wait attendance --health --sync
```

### Scenario 7: Argo CD OutOfSync

Trigger:

- Run Jenkins with `ENABLE_GITOPS_UPDATE=true`.
- Do not sync Argo CD immediately.

Expected:

```bash
argocd app get attendance --refresh
```

Shows:

```text
Sync Status: OutOfSync
```

Then sync:

```bash
argocd app sync attendance
argocd app wait attendance --health --sync
```

### Scenario 8: Monitoring Detects Frontend Down

Trigger:

```bash
kubectl -n attendance scale deployment attendance-frontend --replicas=0
```

Expected after a few minutes:

- Prometheus alert `AttendanceDeploymentReplicasUnavailable`.
- Blackbox probe for frontend may fail.
- Grafana probe health panel turns unhealthy.

Restore:

```bash
argocd app sync attendance
argocd app wait attendance --health --sync
```

### Scenario 9: PostgreSQL Unreachable

Trigger:

```bash
docker compose -f attendance/docker-compose.devops.yml stop postgres
```

Expected:

- Backend may fail health checks.
- Blackbox PostgreSQL TCP probe fails.
- Alert `AttendancePostgresProbeDown` fires.

Restore:

```bash
docker compose -f attendance/docker-compose.devops.yml up -d postgres
kubectl -n attendance rollout restart deployment/attendance-backend
kubectl -n attendance rollout status deployment/attendance-backend
```

## Final Completeness Checklist

Phase 8 is complete when:

- GitHub webhook or manual Jenkins run starts the pipeline on branch `nam`.
- Jenkins completes all CI, DevSecOps, Docker, Trivy, and GitOps stages.
- Nexus contains the pushed backend/frontend images.
- `values.gitops.yaml` on branch `nam` contains the new image tag.
- Argo CD detects `OutOfSync`.
- Manual Argo CD sync succeeds.
- Kubernetes backend/frontend deployments are healthy.
- `/api/health` through the frontend service returns `OK`.
- Prometheus targets and probes are up.
- Grafana dashboard is available.
- Alertmanager is running.
- At least one negative demo proves a failure is detected.

## Known Limitations

- Nexus Docker registry is HTTP-only for the local lab and requires Minikube `--insecure-registry`.
- Kubernetes secrets are manually created and not managed by GitOps.
- The attendance app does not expose native Prometheus metrics.
- Jenkins and Nexus run outside Kubernetes and are monitored by HTTP probes.
- Alertmanager uses local UI visibility only; external notification channels are not configured.
- ngrok or another tunnel is required for GitHub webhooks to reach local Jenkins.
