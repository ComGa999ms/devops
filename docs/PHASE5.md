# Phase 5 Completion Summary and Verification Guide

This document summarizes Phase 5 of the NT132 DevOps system: Kubernetes deployment packaging for the `attendance` application.

## Phase 5 Objective

Phase 5 defines how the Nexus-hosted frontend and backend images run in Kubernetes. The implementation uses a Helm chart so Phase 6 can update image tags through GitOps values instead of changing raw manifests by hand.

The chart defines:

- An optional `attendance` namespace template.
- Backend Deployment and Service.
- Frontend Deployment and Service.
- Shared ConfigMap for non-secret runtime configuration.
- Secret references for database and application secrets.
- Optional Ingress for external frontend access.
- Helm-managed Prisma migration Job.
- Nexus image pull secret references.

PostgreSQL is external by default. The chart expects the database to already exist and be reachable from the Kubernetes cluster.

## Files Added or Changed

Added:

- `devops/kubernetes/attendance/Chart.yaml`
- `devops/kubernetes/attendance/values.yaml`
- `devops/kubernetes/attendance/values.local-example.yaml`
- `devops/kubernetes/attendance/README.md`
- `devops/kubernetes/attendance/templates/_helpers.tpl`
- `devops/kubernetes/attendance/templates/namespace.yaml`
- `devops/kubernetes/attendance/templates/configmap.yaml`
- `devops/kubernetes/attendance/templates/secret.yaml`
- `devops/kubernetes/attendance/templates/backend-deployment.yaml`
- `devops/kubernetes/attendance/templates/backend-service.yaml`
- `devops/kubernetes/attendance/templates/frontend-deployment.yaml`
- `devops/kubernetes/attendance/templates/frontend-service.yaml`
- `devops/kubernetes/attendance/templates/ingress.yaml`
- `devops/kubernetes/attendance/templates/migration-job.yaml`
- `devops/kubernetes/attendance/templates/NOTES.txt`
- `docs/PHASE5.md`

Changed:

- `attendance/backend/package.json`
- `attendance/package-lock.json`
- `docs/START.md`

## Architecture and Design Decisions

### Helm Chart

The Phase 5 packaging format is Helm because the later GitOps phase needs a simple, predictable place to update image repositories and tags.

Chart path:

```text
devops/kubernetes/attendance
```

Default release and resource names are stable:

| Resource | Default name |
| --- | --- |
| Namespace | `attendance` |
| Backend Deployment | `attendance-backend` |
| Backend Service | `attendance-backend` |
| Frontend Deployment | `attendance-frontend` |
| Frontend Service | `attendance-frontend` |
| ConfigMap | `attendance-config` |
| Backend Secret reference | `attendance-backend-secret` |
| Image pull secret reference | `nexus-regcred` |

The namespace is created manually by default because the pre-install migration hook needs the namespace and secrets to exist before Helm runs. The chart still includes a namespace template for clusters that prefer Helm-rendered namespaces, but keep `migration.enabled=false` for the first install or pre-create the namespace when migration hooks are enabled.

### Image Source

The chart uses Nexus `docker-hosted` images by default:

```yaml
backend:
  image:
    repository: nexus.local:8082/attendance/backend
    tag: build-42

frontend:
  image:
    repository: nexus.local:8082/attendance/frontend
    tag: build-42
```

`build-42` is only a placeholder. Replace it with a real tag created by the Phase 4 Jenkins pipeline.

### Runtime Configuration

Non-secret values are stored in `attendance-config`:

| Key | Purpose |
| --- | --- |
| `PORT` | Backend listen port, default `5000`. |
| `NODE_ENV` | Backend runtime environment, default `production`. |
| `JWT_EXPIRES_IN` | JWT expiration value, default `7d`. |
| `FRONTEND_URL` | CORS origin used by the backend. |
| `BACKEND_UPSTREAM` | Nginx upstream used by the frontend container. |

Secrets are not committed to Git by default. The backend Deployment and migration Job reference:

| Secret key | Purpose |
| --- | --- |
| `DATABASE_URL` | Prisma pooled or normal PostgreSQL connection URL. |
| `DIRECT_URL` | Prisma direct PostgreSQL connection URL. |
| `JWT_SECRET` | Backend JWT signing secret. |
| `GEMINI_API_KEY` | Optional Gemini API key for exam generation. |

The chart also includes an optional Secret template. It is disabled by default:

```yaml
backend:
  secret:
    create: false
```

Keep it disabled for normal lab and GitOps use so real secrets are created out of band. Enable it only for disposable local testing with values that are not committed.

### Frontend to Backend Routing

The frontend image already uses Nginx to proxy:

- `/api/` to `BACKEND_UPSTREAM`
- `/socket.io/` to `BACKEND_UPSTREAM`

The chart sets:

```text
BACKEND_UPSTREAM=http://attendance-backend:5000
```

This keeps browser API calls relative to the frontend origin and avoids exposing the backend service separately.

### Migration Job

The chart includes a Helm hook Job:

```text
attendance-backend-migrate
```

It runs before install and upgrade:

```bash
npm run prisma:migrate:deploy --workspace backend
```

To support this inside the production backend image, `prisma` was moved from backend `devDependencies` to backend `dependencies`. The backend Dockerfile already prunes dev dependencies, so Prisma must be a production dependency for the migration Job to work.

The hook delete policy keeps successful migration Jobs visible for manual validation and deletes the previous hook Job before the next install or upgrade:

```yaml
helm.sh/hook-delete-policy: before-hook-creation,hook-failed
```

### Rollout and Health Checks

Both application workloads use rolling updates:

```yaml
maxSurge: 1
maxUnavailable: 0
```

Health probes:

| Component | Readiness | Liveness |
| --- | --- | --- |
| Backend | `GET /api/health` | `GET /api/health` |
| Frontend | `GET /` | `GET /` |

The chart also sets conservative CPU and memory requests/limits so it can run in small lab clusters.

## Configuration Reference

### Main Values

```yaml
namespace:
  create: false
  name: attendance

imagePullSecrets:
  - name: nexus-regcred

backend:
  image:
    repository: nexus.local:8082/attendance/backend
    tag: build-42
  secret:
    create: false
    name: attendance-backend-secret

frontend:
  image:
    repository: nexus.local:8082/attendance/frontend
    tag: build-42

ingress:
  enabled: false
```

For a local lab that pulls from a registry exposed on the developer machine, use `values.local-example.yaml` as a starting point.

For the current Minikube Docker-driver lab, `host.docker.internal:8082` is the node-visible Nexus registry host because these checks passed:

```bash
minikube ssh -- getent hosts host.docker.internal
minikube ssh -- curl -I http://host.docker.internal:8082/v2/
```

The `curl` command should return `401 Unauthorized`, which means the registry is reachable and authentication is required.

## Deployment Instructions

Run commands from the repository root.

### 1. Confirm Required Tools

```bash
kubectl version --client
helm version
```

Expected:

- Both commands print version information.
- `kubectl` points to the intended Kubernetes cluster.

### 2. Confirm Nexus Images Exist

Use the image tags produced by Jenkins Phase 4:

```text
nexus.local:8082/attendance/backend:<tag>
nexus.local:8082/attendance/frontend:<tag>
```

For this local Minikube lab, use the node-visible registry host:

```text
host.docker.internal:8082/attendance/backend:<tag>
host.docker.internal:8082/attendance/frontend:<tag>
```

Use the tag from the latest successful Jenkins build. In the current lab evidence, that tag is `build-11`.

Expected:

- Both frontend and backend image tags exist in Nexus `docker-hosted`.
- Kubernetes nodes can reach the Nexus Docker registry host.

### 3. Create Namespace

The chart can render a Namespace when `namespace.create=true`, but the default Phase 5 flow creates it explicitly so image pull and backend secrets can be added before Helm runs:

```bash
kubectl create namespace attendance
```

Expected:

```text
namespace/attendance created
```

If it already exists, Kubernetes reports `AlreadyExists`; that is acceptable.

### 4. Create Nexus Image Pull Secret

Use the Kubernetes Nexus account created in Phase 2:

```bash
kubectl -n attendance create secret docker-registry nexus-regcred \
  --docker-server=nexus.local:8082 \
  --docker-username=k8s-puller \
  --docker-password='<NEXUS_K8S_PASSWORD>'
```

Expected:

```text
secret/nexus-regcred created
```

For the current Minikube lab, use:

```bash
kubectl -n attendance create secret docker-registry nexus-regcred \
  --docker-server=host.docker.internal:8082 \
  --docker-username=k8s-puller \
  --docker-password='<NEXUS_K8S_PASSWORD>'
```

### 5. Create Backend Secret

```bash
kubectl -n attendance create secret generic attendance-backend-secret \
  --from-literal=DATABASE_URL='postgresql://attendance:<password>@<postgres-host>:5432/attendance?schema=public' \
  --from-literal=DIRECT_URL='postgresql://attendance:<password>@<postgres-host>:5432/attendance?schema=public' \
  --from-literal=JWT_SECRET='<strong-jwt-secret>' \
  --from-literal=GEMINI_API_KEY='<gemini-api-key-or-empty>'
```

In this case, database password is temporarily `attendance`.

Expected:

```text
secret/attendance-backend-secret created
```

### 6. Render the Chart Locally

```bash
helm lint devops/kubernetes/attendance
helm template attendance devops/kubernetes/attendance --namespace attendance
```

Expected:

- `helm lint` reports no chart errors.
- `helm template` prints ConfigMap, Services, Deployments, migration Job, optional Namespace when `namespace.create=true`, and optional Ingress when enabled.

### 7. Install or Upgrade

Replace `build-42` with a real image tag from Nexus:

```bash
helm upgrade --install attendance devops/kubernetes/attendance \
  --namespace attendance \
  --set backend.image.tag=build-42 \
  --set frontend.image.tag=build-42
```

For the current Minikube lab, install with the node-visible registry host and the latest successful Jenkins tag:

```bash
helm upgrade --install attendance devops/kubernetes/attendance \
  --namespace attendance \
  --set backend.image.repository=host.docker.internal:8082/attendance/backend \
  --set frontend.image.repository=host.docker.internal:8082/attendance/frontend \
  --set backend.image.tag=build-11 \
  --set frontend.image.tag=build-11
```

Expected:

- Helm release installs or upgrades successfully.
- The migration Job runs before the Deployments are rolled forward.

### 8. Check Workloads

```bash
kubectl -n attendance get jobs,pods,svc
kubectl -n attendance rollout status deployment/attendance-backend
kubectl -n attendance rollout status deployment/attendance-frontend
```

Expected:

- `attendance-backend-migrate` completes.
- Backend pods are `Running` and `Ready`.
- Frontend pods are `Running` and `Ready`.
- Services `attendance-backend` and `attendance-frontend` exist.

### 9. Validate the Application

Without Ingress:

```bash
kubectl -n attendance port-forward svc/attendance-frontend 8080:80
```

Open:

```text
http://localhost:8080
```

Check the backend through the frontend proxy:

```bash
curl -fsS http://localhost:8080/api/health
```

Expected:

```json
{"status":"OK","timestamp":"..."}
```

### 10. Validate Rolling Update

Deploy a new Jenkins image tag:

```bash
helm upgrade attendance devops/kubernetes/attendance \
  --namespace attendance \
  --set backend.image.tag=build-43 \
  --set frontend.image.tag=build-43
```

Then check:

```bash
kubectl -n attendance rollout status deployment/attendance-backend
kubectl -n attendance rollout status deployment/attendance-frontend
```

Expected:

- New pods are created.
- Old pods remain available until new pods pass readiness.
- Rollout finishes successfully.

## Manual Test Cases

| Test | Procedure | Expected result |
| --- | --- | --- |
| Chart files exist | `test -f devops/kubernetes/attendance/Chart.yaml` and check templates directory. | All required chart files are present. |
| Nexus defaults exist | Search `values.yaml` for `nexus.local:8082` and `nexus-regcred`. | Default image repository and pull secret match the project convention. |
| Minikube registry path | Run `minikube ssh -- curl -I http://host.docker.internal:8082/v2/`. | Registry returns `401 Unauthorized`, proving it is reachable from the node. |
| Backend health probe exists | Search backend Deployment template for `/api/health`. | Readiness and liveness probes use `/api/health`. |
| Helm render | Run `helm template attendance devops/kubernetes/attendance --namespace attendance`. | Rendered YAML includes ConfigMap, Deployments, Services, migration Job, and optional Namespace when enabled. |
| Missing backend secret | Install chart without `attendance-backend-secret`. | Backend pods and migration Job fail with missing secret references; create the secret and rerun. |
| Bad image tag | Set image tag to a nonexistent value. | Pods enter `ImagePullBackOff`, proving Kubernetes is pulling from the configured registry. |
| Good image tag | Set image tag to a tag that exists in Nexus. | Pods pull images and become Ready. |
| Backend health | `curl http://localhost:8080/api/health` through frontend port-forward. | Response contains `status: OK`. |
| Frontend routing | Open `http://localhost:8080` after port-forward. | React frontend loads and can call backend APIs through `/api`. |
| Migration Job | Check `kubectl -n attendance logs job/attendance-backend-migrate`. | Prisma reports migrations applied or no pending migrations. |
| Rolling update | Upgrade image tag through Helm. | Deployments roll without taking all replicas down at once. |

## Completed Re-Validation Before Phase 6

Phase 5 was re-checked on the local Minikube cluster before Phase 6 work started.

Validated environment:

```text
kubectl context: minikube
Minikube node: Ready
Nexus registry from node: host.docker.internal:8082 returns HTTP 401 for /v2/
Helm release: attendance revision 4, deployed
Image tag: build-11
```

Validation results:

| Check | Result |
| --- | --- |
| `helm lint devops/kubernetes/attendance` | Passed. |
| Default `helm template` render | Passed. |
| Minikube local values render | Passed with `host.docker.internal:8082` and `build-11`. |
| Optional Secret template render | Passed with `backend.secret.create=true`. |
| Backend rollout | `deployment "attendance-backend" successfully rolled out`. |
| Frontend rollout | `deployment "attendance-frontend" successfully rolled out`. |
| Migration Job | `attendance-backend-migrate` completed `1/1`. |
| Migration logs | Prisma found one migration and reported no pending migrations. |
| Backend pods | `2/2` Ready. |
| Frontend pods | `2/2` Ready. |
| Image pull secret | Backend and frontend pods reference `nexus-regcred`. |
| Images | Both workloads use `host.docker.internal:8082/attendance/*:build-11`. |
| Health check through frontend proxy | Returned `{"status":"OK","timestamp":"..."}`. |
| Rolling update settings | `maxUnavailable=0`, `maxSurge=1`. |

Fixes made during re-validation:

- Added an optional `templates/secret.yaml` with `backend.secret.create=false` by default.
- Updated the migration hook delete policy to `before-hook-creation,hook-failed` so successful migration Jobs remain visible for validation.
- Updated `values.local-example.yaml`, `docs/PHASE5.md`, `docs/START.md`, and chart README commands to use `host.docker.internal:8082` for the Minikube Docker-driver lab.

Conclusion:

Phase 5 is complete and reliable enough to be used as the foundation for Phase 6 GitOps delivery.

## Troubleshooting

### Pods Are `ImagePullBackOff`

Check:

```bash
kubectl -n attendance describe pod <pod-name>
kubectl -n attendance get secret nexus-regcred
```

Common causes:

- `nexus-regcred` does not exist.
- `--docker-server` does not match the image registry host.
- Kubernetes nodes cannot reach Nexus.
- Local Nexus is HTTP-only and the cluster runtime does not allow the insecure registry.
- The configured image tag does not exist in Nexus.

### Migration Job Fails

Check:

```bash
kubectl -n attendance logs job/attendance-backend-migrate
```

Common causes:

- `DATABASE_URL` or `DIRECT_URL` is wrong.
- PostgreSQL is unreachable from the cluster.
- The backend image was built before Prisma was moved to production dependencies.
- Database user does not have migration privileges.

### Backend Pods Are Not Ready

Check:

```bash
kubectl -n attendance logs deployment/attendance-backend
kubectl -n attendance describe deployment attendance-backend
```

Common causes:

- Missing backend secret.
- Invalid `JWT_SECRET`.
- PostgreSQL connection failure.
- Backend health endpoint cannot start because required environment values are wrong.

### Frontend Loads But API Calls Fail

Check:

```bash
kubectl -n attendance exec deployment/attendance-frontend -- printenv BACKEND_UPSTREAM
kubectl -n attendance logs deployment/attendance-frontend
```

Expected:

```text
BACKEND_UPSTREAM=http://attendance-backend:5000
```

If the value is wrong, update `frontend.config.backendUpstream` in Helm values.

### CORS Errors

Set `backend.config.frontendUrl` to the external URL users open in the browser. For Ingress, this is usually:

```yaml
backend:
  config:
    frontendUrl: http://attendance.local
```

## Known Limitations

- The chart does not deploy PostgreSQL. Use an existing PostgreSQL instance or add a dedicated database chart later.
- Secrets are created manually for Phase 5. A later phase can replace this with External Secrets, Sealed Secrets, or another secret-management workflow.
- Ingress is disabled by default because ingress controller setup differs between clusters.
- This environment did not have `helm` or `kubectl` installed during implementation, so cluster validation must be run on a machine with Kubernetes tooling.
