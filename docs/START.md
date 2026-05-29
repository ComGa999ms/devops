# Start Guide

This guide explains how to start the NT132 DevOps lab after the computer is turned on. It covers the current implemented phases:

- Attendance application with Docker Compose.
- Nexus Repository Manager.
- Jenkins CI pipeline.
- Kubernetes Helm deployment packaging.
- Argo CD GitOps delivery.

Run all commands from the project root unless a step says otherwise:

```bash
cd /home/phan-ban-nhat-nam/workspace/coding/nt132-project
```

## 1. Start Docker

Open Docker Desktop or start the Docker service, then verify Docker is ready:

```bash
docker version
docker compose version
docker ps
```

Expected:

- Docker commands return successfully.
- `docker ps` shows a table, even if no containers are running.

If Docker was just opened, wait until Docker Desktop says it is running before starting the stacks.

## 2. Check Local Configuration Files

Nexus needs a local environment file:

```bash
test -f devops/nexus/.env && echo "OK: Nexus .env exists"
```

If it is missing, create it from the template:

```bash
cp devops/nexus/.env.example devops/nexus/.env
```

Then edit `devops/nexus/.env` and set:

- `NEXUS_ADMIN_PASSWORD`
- `NEXUS_ACCEPT_EULA=true`, only if you accept the Sonatype Nexus Repository Community Edition EULA.
- `NEXUS_JENKINS_PASSWORD`
- `NEXUS_K8S_PASSWORD`
- `NEXUS_DEVELOPER_PASSWORD`

Important: `NEXUS_ADMIN_PASSWORD` does not automatically set the Nexus UI password when the container starts. Nexus creates the first admin password inside `/nexus-data/admin.password`. Use that generated password for the first UI login, then update `devops/nexus/.env` so `NEXUS_ADMIN_PASSWORD` matches the current real admin password.

Do not commit `devops/nexus/.env`; it contains local secrets.

## 3. Start Nexus

Start Nexus first because Jenkins uses it for npm dependency caching:

```bash
docker compose --env-file devops/nexus/.env \
  -f devops/nexus/docker-compose.nexus.yml up -d
```

Check status:

```bash
docker compose --env-file devops/nexus/.env \
  -f devops/nexus/docker-compose.nexus.yml ps
```

Open Nexus:

```text
http://localhost:8081
```

Expected ports:

| Service | URL or Address |
| --- | --- |
| Nexus UI/API | `http://localhost:8081` |
| npm group | `http://localhost:8081/repository/npm-group/` |
| Docker hosted | `localhost:8082` |
| Docker proxy | `localhost:8083` |
| Docker group | `localhost:8084` |

## 4. Wait Until Nexus Is Ready

Nexus can take one or two minutes after boot.

Check readiness:

```bash
curl -fsS http://localhost:8081/service/rest/v1/status
```

Expected:

```text
{"state":"STARTED",...}
```

If the request fails, wait and retry.

## 5. Bootstrap Nexus If Needed

Normally, after the first successful setup, Nexus data stays in the Docker volume and you do not need to bootstrap every morning.

For a first-time login, read the generated admin password:

```bash
docker compose --env-file devops/nexus/.env \
  -f devops/nexus/docker-compose.nexus.yml \
  exec nexus cat /nexus-data/admin.password
```

Login at `http://localhost:8081` with:

```text
Username: admin
Password: value printed from /nexus-data/admin.password
```

If Nexus asks you to change the password after login, put the new password into `devops/nexus/.env` as `NEXUS_ADMIN_PASSWORD`. If you do not change it yet, put the generated password into `NEXUS_ADMIN_PASSWORD` before running the bootstrap script.

Run the bootstrap script when:

- This is the first setup.
- The Nexus volume was deleted.
- Repositories, users, roles, or Docker realm settings are missing.

Run:

```bash
chmod +x devops/nexus/bootstrap-nexus.sh
devops/nexus/bootstrap-nexus.sh
```

Expected:

- Repositories exist or are created.
- Roles exist or are created.
- Users `jenkins`, `k8s-puller`, and `developer-reader` exist or are created.
- Docker Bearer Token Realm is active.

## 6. Verify Nexus npm Access

Use the developer-reader account:

```bash
curl -fsS \
  -u developer-reader:"$(sed -n 's/^NEXUS_DEVELOPER_PASSWORD=//p' devops/nexus/.env)" \
  http://localhost:8081/repository/npm-group/dotenv \
  | head -c 300
```

Expected:

- JSON package metadata is printed.
- No `401 Unauthorized`.
- No `403 Forbidden`.

## 7. Start the Attendance Application

Start the application stack:

```bash
docker compose -f attendance/docker-compose.devops.yml up -d --build
```

This starts:

- PostgreSQL on `localhost:5432`.
- Prisma migration job.
- Backend API on `http://localhost:5000`.
- Frontend on `http://localhost:8080`.

Check status:

```bash
docker compose -f attendance/docker-compose.devops.yml ps
```

Expected:

- `postgres` is running and healthy.
- `migrate` exited successfully with code `0`.
- `backend` is running.
- `frontend` is running.

Open the app:

```text
http://localhost:8080
```

Check the backend health endpoint:

```bash
curl -fsS http://localhost:5000/api/health
```

## 8. Start Jenkins

Start Jenkins after Nexus is running:

```bash
docker compose -f devops/jenkins/docker-compose.jenkins.yml up -d --build
```

Check status:

```bash
docker compose -f devops/jenkins/docker-compose.jenkins.yml ps
```

Open Jenkins:

```text
http://localhost:8085
```

If Jenkins asks for the first admin password:

```bash
docker compose -f devops/jenkins/docker-compose.jenkins.yml \
  exec jenkins cat /var/jenkins_home/secrets/initialAdminPassword
```

## 9. Verify Jenkins Can Reach Nexus

From inside the Jenkins container, check Nexus through the host gateway:

```bash
docker compose -f devops/jenkins/docker-compose.jenkins.yml \
  exec jenkins curl -fsS -o /dev/null -w "%{http_code}\n" \
  http://host.docker.internal:8081/service/rest/v1/status
```

Expected:

```text
200
```

If this fails:

- Confirm Nexus is running.
- Confirm `devops/jenkins/docker-compose.jenkins.yml` has `host.docker.internal:host-gateway`.
- Restart Jenkins after Docker is fully ready.

## 10. Check Jenkins Credentials

In Jenkins, go to:

```text
Manage Jenkins -> Credentials -> System -> Global credentials
```

Recommended credentials:

| ID | Kind | Username | Password |
| --- | --- | --- | --- |
| `github-source-credentials` | Username/token or SSH key | GitHub user | GitHub token or SSH key |
| `nexus-npm-credentials` | Username with password | `developer-reader` | `NEXUS_DEVELOPER_PASSWORD` from `devops/nexus/.env` |
| `nexus-docker-jenkins` | Username with password | `jenkins` | `NEXUS_JENKINS_PASSWORD` from `devops/nexus/.env` |

To read the Nexus developer password:

```bash
sed -n 's/^NEXUS_DEVELOPER_PASSWORD=//p' devops/nexus/.env
```

To read the Nexus Jenkins password:

```bash
sed -n 's/^NEXUS_JENKINS_PASSWORD=//p' devops/nexus/.env
```

## 11. Run the Jenkins Phase 3 Pipeline

Open the job:

```text
attendance-phase3-ci
```

Use:

```text
Build with Parameters
```

Recommended values for the local Docker Compose setup:

| Parameter | Value |
| --- | --- |
| `NEXUS_NPM_REGISTRY` | `http://host.docker.internal:8081/repository/npm-group/` |
| `NEXUS_NPM_AUTH_ENABLED` | `true` |
| `NEXUS_NPM_CREDENTIALS_ID` | `nexus-npm-credentials` |

Expected successful stages:

1. Declarative checkout.
2. Checkout.
3. Verify Agent Tools.
4. Configure npm Registry.
5. Install Dependencies Through Nexus.
6. Frontend Lint.
7. Backend Build.
8. Frontend Build.
9. Declarative Post Actions.

If `NEXUS_NPM_AUTH_ENABLED=false`, the install stage may fail with:

```text
npm error code E401
Unable to authenticate, need: BASIC realm="Sonatype Nexus Repository Manager"
```

Fix it by enabling npm auth and using `nexus-npm-credentials`.

## 12. Deploy Attendance to Kubernetes With Helm

Phase 5 adds a Helm chart at:

```text
devops/kubernetes/attendance
```

Before deploying, Jenkins Phase 4 should have pushed frontend and backend images to Nexus `docker-hosted`.

Create the namespace and required secrets:

```bash
kubectl create namespace attendance

kubectl -n attendance create secret docker-registry nexus-regcred \
  --docker-server=host.docker.internal:8082 \
  --docker-username=k8s-puller \
  --docker-password='<NEXUS_K8S_PASSWORD>'

kubectl -n attendance create secret generic attendance-backend-secret \
  --from-literal=DATABASE_URL='postgresql://attendance:<password>@<postgres-host>:5432/attendance?schema=public' \
  --from-literal=DIRECT_URL='postgresql://attendance:<password>@<postgres-host>:5432/attendance?schema=public' \
  --from-literal=JWT_SECRET='<strong-jwt-secret>' \
  --from-literal=GEMINI_API_KEY='<gemini-api-key-or-empty>'
```

Install or upgrade with a real image tag from Nexus:

```bash
helm upgrade --install attendance devops/kubernetes/attendance \
  --namespace attendance \
  --set backend.image.repository=host.docker.internal:8082/attendance/backend \
  --set frontend.image.repository=host.docker.internal:8082/attendance/frontend \
  --set backend.image.tag=build-11 \
  --set frontend.image.tag=build-11
```

Check the rollout:

```bash
kubectl -n attendance get jobs,pods,svc
kubectl -n attendance rollout status deployment/attendance-backend
kubectl -n attendance rollout status deployment/attendance-frontend
```

For detailed validation and troubleshooting, see `docs/PHASE5.md`.

## 13. Start Argo CD GitOps Delivery

Phase 6 adds Argo CD configuration at:

```text
devops/argocd/
```

Install Argo CD:

```bash
kubectl create namespace argocd
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
```

Wait for core Argo CD workloads:

```bash
kubectl -n argocd rollout status deployment/argocd-server
kubectl -n argocd rollout status deployment/argocd-repo-server
kubectl -n argocd rollout status statefulset/argocd-application-controller
```

Apply the attendance Argo CD Application after repository access is configured:

```bash
kubectl apply -f devops/argocd/attendance-application.yaml
```

The Application uses:

```text
devops/kubernetes/attendance/values.gitops.yaml
```

Jenkins can update this file after successful image scans when:

```text
ENABLE_GITOPS_UPDATE=true
```

For detailed setup, Jenkins parameters, sync, and rollback procedures, see `docs/PHASE6.md`.

## 14. Useful Daily Health Checks

Show all current lab containers:

```bash
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
```

Check Nexus:

```bash
curl -fsS http://localhost:8081/service/rest/v1/status
```

Check attendance backend:

```bash
curl -fsS http://localhost:5000/api/health
```

Check attendance frontend:

```bash
curl -I http://localhost:8080
```

Check Jenkins:

```bash
curl -I http://localhost:8085
```

## 15. Stop the Project

Stop the attendance app:

```bash
docker compose -f attendance/docker-compose.devops.yml down
```

Stop Jenkins:

```bash
docker compose -f devops/jenkins/docker-compose.jenkins.yml down
```

Stop Nexus:

```bash
docker compose --env-file devops/nexus/.env \
  -f devops/nexus/docker-compose.nexus.yml down
```

These commands stop containers but keep Docker volumes, so PostgreSQL data, Nexus data, and Jenkins data remain available next time.

## 16. Full Restart Sequence

Use this sequence when the computer has just turned on:

```bash
cd /home/phan-ban-nhat-nam/workspace/coding/nt132-project

docker compose --env-file devops/nexus/.env \
  -f devops/nexus/docker-compose.nexus.yml up -d

curl -fsS http://localhost:8081/service/rest/v1/status

docker compose -f attendance/docker-compose.devops.yml up -d --build

docker compose -f devops/jenkins/docker-compose.jenkins.yml up -d --build

docker compose -f attendance/docker-compose.devops.yml ps
docker compose --env-file devops/nexus/.env -f devops/nexus/docker-compose.nexus.yml ps
docker compose -f devops/jenkins/docker-compose.jenkins.yml ps
```

Then open:

- Attendance frontend: `http://localhost:8080`
- Backend API health: `http://localhost:5000/api/health`
- Nexus: `http://localhost:8081`
- Jenkins: `http://localhost:8085`

## 17. Common Problems

### Docker Commands Fail After Boot

Wait until Docker Desktop is fully running, then retry:

```bash
docker ps
```

### Nexus Returns Connection Refused

Nexus is not ready yet or is not running.

Check:

```bash
docker compose --env-file devops/nexus/.env \
  -f devops/nexus/docker-compose.nexus.yml ps
```

Then retry:

```bash
curl -fsS http://localhost:8081/service/rest/v1/status
```

### Jenkins npm Install Fails With `ECONNREFUSED localhost:8081`

Cause:

Jenkins is running inside Docker and `localhost` points to the Jenkins container.

Fix:

Use this Jenkins parameter:

```text
NEXUS_NPM_REGISTRY=http://host.docker.internal:8081/repository/npm-group/
```

### Jenkins npm Install Fails With `E401`

Cause:

Nexus requires Basic authentication.

Fix:

Use these Jenkins parameters:

```text
NEXUS_NPM_AUTH_ENABLED=true
NEXUS_NPM_CREDENTIALS_ID=nexus-npm-credentials
```

Confirm `nexus-npm-credentials` exists and uses the `developer-reader` Nexus account.

### Attendance Migration Container Fails

Check logs:

```bash
docker compose -f attendance/docker-compose.devops.yml logs migrate
```

Then rebuild:

```bash
docker compose -f attendance/docker-compose.devops.yml up -d --build
```

### Port Already In Use

Used ports:

| Port | Service |
| --- | --- |
| `5432` | PostgreSQL |
| `5000` | Backend |
| `8080` | Frontend |
| `8081` | Nexus UI/API |
| `8082` | Nexus Docker hosted |
| `8083` | Nexus Docker proxy |
| `8084` | Nexus Docker group |
| `8085` | Jenkins |

Find the process or container using a port:

```bash
docker ps --format "table {{.Names}}\t{{.Ports}}"
```

Stop the conflicting container or change the port mapping in the relevant Compose file.
