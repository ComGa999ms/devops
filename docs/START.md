# Start Guide

This guide explains how to restart and validate the NT132 DevOps lab on the current local setup.

Current validated workflow:

- Branch: `nam`
- Local runtime: Docker Desktop on macOS
- Kubernetes: Minikube Docker driver
- Container platform architecture: `linux/arm64` for Apple Silicon
- Artifact registry: Nexus on `localhost:8081-8084`
- Jenkins: `http://localhost:8085`
- GitOps: Argo CD tracks branch `nam`
- Monitoring: Prometheus, Grafana, Alertmanager, kube-state-metrics, node-exporter, and blackbox-exporter in namespace `monitoring`

Run commands from the repository root:

```bash
cd /Users/nhaatjnamphan/Workspace/coding/devops-system
```

## 1. Start Docker

Open Docker Desktop and wait until it is running.

Check:

```bash
docker version
docker compose version
docker ps
```

Expected:

- Docker commands return successfully.
- `docker ps` prints a table.

## 2. Start Minikube

Use an insecure registry entry for the local HTTP Nexus Docker registry:

```bash
minikube start --driver=docker \
  --insecure-registry=host.docker.internal:8082
```

Check:

```bash
kubectl config current-context
kubectl get nodes
```

Expected:

- Context is `minikube`.
- Node is `Ready`.

## 3. Check Local Nexus Configuration

Nexus uses a local env file:

```bash
test -f devops/nexus/.env && echo "OK: Nexus .env exists"
```

If missing:

```bash
cp devops/nexus/.env.example devops/nexus/.env
```

Set these values in `devops/nexus/.env`:

- `NEXUS_ADMIN_PASSWORD`
- `NEXUS_ACCEPT_EULA=true`, only after accepting the Nexus Community Edition EULA
- `NEXUS_JENKINS_PASSWORD`
- `NEXUS_K8S_PASSWORD`
- `NEXUS_DEVELOPER_PASSWORD`

Do not commit `devops/nexus/.env`.

## 4. Start Nexus

```bash
docker compose --env-file devops/nexus/.env \
  -f devops/nexus/docker-compose.nexus.yml up -d
```

Wait for readiness:

```bash
curl -fsS http://localhost:8081/service/rest/v1/status
```

Expected:

```text
{"state":"STARTED",...}
```

If the Nexus volume was recreated, bootstrap it:

```bash
devops/nexus/bootstrap-nexus.sh
```

Expected ports:

| Service | URL or address |
| --- | --- |
| Nexus UI/API | `http://localhost:8081` |
| Docker hosted | `localhost:8082` |
| Docker proxy | `localhost:8083` |
| Docker group | `localhost:8084` |

## 5. Verify Nexus Access

Npm group:

```bash
curl -fsS \
  -u developer-reader:"$(sed -n 's/^NEXUS_DEVELOPER_PASSWORD=//p' devops/nexus/.env)" \
  http://localhost:8081/repository/npm-group/dotenv \
  | head -c 300
```

Docker registry from Minikube:

```bash
minikube ssh -- curl -I http://host.docker.internal:8082/v2/
```

Expected:

```text
HTTP/1.1 401 Unauthorized
```

The `401` is correct because the registry requires authentication.

## 6. Start PostgreSQL for Kubernetes Runtime

Phase 5-8 use PostgreSQL from the Compose stack as an external database for Kubernetes.

```bash
docker compose -f attendance/docker-compose.devops.yml up -d postgres
```

Check:

```bash
docker compose -f attendance/docker-compose.devops.yml ps postgres
```

Expected:

- `postgres` is `healthy`.

Validate from Kubernetes:

```bash
kubectl -n attendance run pg-test --rm -it --restart=Never \
  --image=postgres:16-alpine \
  -- psql 'postgresql://attendance:attendance@host.docker.internal:5432/attendance' \
  -c 'select current_user, current_database();'
```

Expected:

```text
attendance | attendance
```

If `localhost:5432` on macOS reaches another local PostgreSQL, stop that local service or keep using `host.docker.internal` from Kubernetes.

## 7. Start Jenkins

```bash
docker compose -f devops/jenkins/docker-compose.jenkins.yml up -d --build
```

Open:

```text
http://localhost:8085
```

Check Jenkins can reach Nexus:

```bash
docker compose -f devops/jenkins/docker-compose.jenkins.yml \
  exec jenkins curl -fsS -o /dev/null -w "%{http_code}\n" \
  http://host.docker.internal:8081/service/rest/v1/status
```

Expected:

```text
200
```

## 8. Jenkins Credentials

In Jenkins:

```text
Manage Jenkins -> Credentials -> System -> Global credentials
```

Required credentials:

| ID | Kind | Username | Purpose |
| --- | --- | --- | --- |
| `github-source-credentials` | Username/token or SSH key | GitHub user | Checkout private repo branch `nam`. |
| `nexus-npm-credentials` | Username with password | `developer-reader` | Read from Nexus `npm-group`. |
| `nexus-docker-jenkins` | Username with password | `jenkins` | Push images and scan Nexus images. |
| `gitops-repo-credentials` | Username with password | GitHub user | Push GitOps tag commits to branch `nam`. |

The GitHub token for `gitops-repo-credentials` needs repository contents write access.

## 9. Jenkins Job Parameters

The Jenkins job should use:

```text
Pipeline script from SCM
Repository URL: https://github.com/nhnamp/devops-system
Branch: */nam
Script Path: Jenkinsfile
```

Use these important parameters for a full CI/CD run:

| Parameter | Value |
| --- | --- |
| `NEXUS_NPM_REGISTRY` | `http://host.docker.internal:8081/repository/npm-group/` |
| `NEXUS_NPM_AUTH_ENABLED` | `true` |
| `NEXUS_NPM_CREDENTIALS_ID` | `nexus-npm-credentials` |
| `NEXUS_DOCKER_PUSH_REGISTRY` | `localhost:8082` |
| `NEXUS_DOCKER_SCAN_REGISTRY` | `host.docker.internal:8082` |
| `NEXUS_DOCKER_PROXY_REGISTRY` | `localhost:8083` |
| `NEXUS_DOCKER_CREDENTIALS_ID` | `nexus-docker-jenkins` |
| `IMAGE_PLATFORM` | `linux/arm64` |
| `TRIVY_SEVERITY` | `CRITICAL` |
| `SKIP_TRIVY_IMAGE_SCAN` | `false` |
| `ENABLE_GITOPS_UPDATE` | `true` |
| `GITOPS_REPO_URL` | `https://github.com/nhnamp/devops-system.git` |
| `GITOPS_BRANCH` | `nam` |
| `GITOPS_VALUES_FILE` | `devops/kubernetes/attendance/values.gitops.yaml` |
| `GITOPS_IMAGE_REGISTRY` | `host.docker.internal:8082` |
| `GITOPS_CREDENTIALS_ID` | `gitops-repo-credentials` |

Expected result:

- Jenkins installs dependencies through Nexus.
- Quality and security gates pass.
- Backend and frontend images are pushed to Nexus.
- Trivy scans pushed images.
- Jenkins commits a new `build-<number>` tag to `values.gitops.yaml` on branch `nam`.

## 10. GitHub Webhook for Jenkins

GitHub cannot reach local `localhost:8085`. For local lab testing, expose Jenkins with a tunnel such as ngrok:

```bash
ngrok http 8085
```

Use the generated public URL:

```text
https://<ngrok-id>.ngrok-free.app/github-webhook/
```

In Jenkins job:

```text
Configure -> Build Triggers -> GitHub hook trigger for GITScm polling
```

In GitHub:

```text
Repository -> Settings -> Webhooks -> Add webhook
```

Use:

```text
Payload URL: https://<ngrok-id>.ngrok-free.app/github-webhook/
Content type: application/json
Events: Just the push event
Active: checked
```

Push to branch `nam` and confirm GitHub webhook delivery returns HTTP `200`.

## 11. Create Kubernetes Runtime Secrets

Create namespace:

```bash
kubectl create namespace attendance
```

Create Nexus image pull secret:

```bash
kubectl -n attendance create secret docker-registry nexus-regcred \
  --docker-server=host.docker.internal:8082 \
  --docker-username=k8s-puller \
  --docker-password="$(sed -n 's/^NEXUS_K8S_PASSWORD=//p' devops/nexus/.env)"
```

Create backend runtime secret:

```bash
kubectl -n attendance create secret generic attendance-backend-secret \
  --from-literal=DATABASE_URL='postgresql://attendance:attendance@host.docker.internal:5432/attendance?schema=public' \
  --from-literal=DIRECT_URL='postgresql://attendance:attendance@host.docker.internal:5432/attendance?schema=public' \
  --from-literal=JWT_SECRET='change_me_for_local_phase5_only' \
  --from-literal=GEMINI_API_KEY=''
```

If secrets already exist:

```bash
kubectl -n attendance get secret nexus-regcred attendance-backend-secret
```

## 12. Deploy or Validate Attendance with Helm

Manual Helm deployment is useful before Argo CD takes over:

```bash
helm upgrade --install attendance devops/kubernetes/attendance \
  --namespace attendance \
  --set backend.image.repository=host.docker.internal:8082/attendance/backend \
  --set frontend.image.repository=host.docker.internal:8082/attendance/frontend \
  --set backend.image.tag=build-7 \
  --set frontend.image.tag=build-7
```

For GitOps, Argo CD uses:

```text
devops/kubernetes/attendance/values.gitops.yaml
```

Check:

```bash
kubectl -n attendance get jobs,pods,svc
kubectl -n attendance rollout status deployment/attendance-backend
kubectl -n attendance rollout status deployment/attendance-frontend
kubectl -n attendance logs job/attendance-backend-migrate
```

## 13. Start Argo CD GitOps

Install Argo CD:

```bash
kubectl create namespace argocd
kubectl apply --server-side --force-conflicts -n argocd \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
```

Wait:

```bash
kubectl -n argocd rollout status deployment/argocd-server
kubectl -n argocd rollout status deployment/argocd-repo-server
kubectl -n argocd rollout status statefulset/argocd-application-controller
```

Port-forward:

```bash
kubectl -n argocd port-forward svc/argocd-server 8088:443
```

Login:

```bash
ARGOCD_PASSWORD="$(kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d)"

argocd login localhost:8088 \
  --username admin \
  --password "$ARGOCD_PASSWORD" \
  --insecure
```

Add private GitHub repo access:

```bash
argocd repo add https://github.com/nhnamp/devops-system.git \
  --username <github-user> \
  --password <github-token>
```

Apply the Application:

```bash
kubectl apply -f devops/argocd/attendance-application.yaml
```

The Application tracks:

```text
repoURL: https://github.com/nhnamp/devops-system.git
targetRevision: nam
path: devops/kubernetes/attendance
valueFiles: values.gitops.yaml
```

Sync:

```bash
argocd app sync attendance
argocd app wait attendance --health --sync
```

Expected:

```text
Sync Status: Synced
Health Status: Healthy
```

## 14. Install Observability

Add Helm repo:

```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
```

Create namespace:

```bash
kubectl create namespace monitoring
```

Install kube-prometheus-stack:

```bash
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  --namespace monitoring \
  -f devops/observability/kube-prometheus-stack-values.yaml
```

Install blackbox exporter:

```bash
helm upgrade --install blackbox-exporter prometheus-community/prometheus-blackbox-exporter \
  --namespace monitoring \
  -f devops/observability/blackbox-exporter-values.yaml
```

Apply project monitoring resources:

```bash
kubectl apply -f devops/observability/argocd-servicemonitors.yaml
kubectl apply -f devops/observability/attendance-probes.yaml
kubectl apply -f devops/observability/attendance-alerts.yaml
kubectl apply -f devops/observability/attendance-dashboard.yaml
```

Check pods:

```bash
kubectl -n monitoring get pods
```

Expected:

- Prometheus, Grafana, Alertmanager, blackbox-exporter, node-exporter, kube-state-metrics, and operator pods are `Running`.

## 15. Observability Access

Prometheus:

```bash
kubectl -n monitoring port-forward svc/monitoring-prometheus 9090:9090
```

Open:

```text
http://localhost:9090
```

Grafana:

```bash
kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80
```

Open:

```text
http://localhost:3000
```

Credentials:

```text
admin / admin
```

Alertmanager:

```bash
kubectl -n monitoring port-forward svc/monitoring-alertmanager 9093:9093
```

Open:

```text
http://localhost:9093
```

Useful Prometheus queries:

```promql
up
probe_success
kube_deployment_status_replicas_available{namespace="attendance"}
argocd_app_info{name="attendance"}
```

## 16. Daily Health Checks

Containers:

```bash
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
```

Kubernetes:

```bash
kubectl get nodes
kubectl -n attendance get pods
kubectl -n argocd get application attendance
kubectl -n monitoring get pods
```

Application:

```bash
kubectl -n attendance port-forward svc/attendance-frontend 8080:80
curl -fsS http://localhost:8080/api/health
```

Argo CD:

```bash
argocd app get attendance
```

Prometheus probes:

```promql
probe_success{app="attendance"}
```

## 17. Stop the Project

Stop Compose services:

```bash
docker compose -f attendance/docker-compose.devops.yml down
docker compose -f devops/jenkins/docker-compose.jenkins.yml down
docker compose --env-file devops/nexus/.env \
  -f devops/nexus/docker-compose.nexus.yml down
```

Stop Minikube:

```bash
minikube stop
```

These commands preserve Docker volumes and Kubernetes state unless you explicitly delete them.

## 18. Common Problems

### Nexus Login Fails With Generated Password

The `%` printed by zsh after `cat /nexus-data/admin.password` is not part of the password.

Copy cleanly:

```bash
docker compose --env-file devops/nexus/.env \
  -f devops/nexus/docker-compose.nexus.yml \
  exec -T nexus sh -c 'cat /nexus-data/admin.password' \
  | tr -d '\r\n' \
  | pbcopy
```

### Kubernetes Image Pull Uses HTTPS Against HTTP Nexus

Symptom:

```text
http: server gave HTTP response to HTTPS client
```

Fix:

```bash
minikube delete
minikube start --driver=docker \
  --insecure-registry=host.docker.internal:8082
```

Then recreate namespace and secrets.

### Prisma Migration Fails With `P1010`

Confirm Kubernetes can connect to the intended Compose Postgres:

```bash
kubectl -n attendance run pg-test --rm -it --restart=Never \
  --image=postgres:16-alpine \
  -- psql 'postgresql://attendance:attendance@host.docker.internal:5432/attendance' \
  -c 'select current_user, current_database();'
```

Expected:

```text
attendance | attendance
```

If it fails, check whether another local PostgreSQL is listening on `localhost:5432`.

### Argo CD Says App Path Does Not Exist

Confirm the Application tracks branch `nam`:

```bash
argocd app get attendance
```

Expected:

```text
Target: nam
Path: devops/kubernetes/attendance
```

If needed:

```bash
kubectl -n argocd patch application attendance \
  --type merge \
  -p '{"spec":{"source":{"targetRevision":"nam"}}}'
```

### Alertmanager StatefulSet Is Missing

Check:

```bash
kubectl -n monitoring describe alertmanager monitoring-alertmanager
```

If it reports an undefined receiver, rerun Helm with the current values file:

```bash
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  --namespace monitoring \
  -f devops/observability/kube-prometheus-stack-values.yaml
```
