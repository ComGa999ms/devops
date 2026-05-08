# Phase 2 Completion Summary and Verification Guide

This document summarizes Phase 2 of the NT132 DevOps system: installing and configuring Sonatype Nexus Repository as the central repository manager for npm dependencies, Docker images, DockerHub proxy caching, and release evidence.

## Phase 2 Objective

Phase 2 sets up Nexus Repository so later Jenkins and Kubernetes phases can use Nexus instead of public registries directly.

Nexus is prepared to provide:

- npm dependency caching through `npm-group`.
- Private Docker image storage through `docker-hosted`.
- DockerHub base image caching through `docker-proxy`.
- Optional unified Docker pull endpoint through `docker-group`.
- Build/security evidence storage through `raw-hosted`.
- Separate service accounts for Jenkins, Kubernetes, and developers.

## Files Added or Changed

Added:

- `devops/nexus/.env.example`
- `devops/nexus/docker-compose.nexus.yml`
- `devops/nexus/bootstrap-nexus.sh`
- `devops/nexus/README.md`
- `docs/PHASE2.md`
- `.gitignore`

Local-only file created:

- `devops/nexus/.env`

The `.env` file is intentionally ignored by Git because it contains local Nexus credentials.

## Implemented Nexus Runtime

### Docker Compose

Nexus is defined in:

```text
devops/nexus/docker-compose.nexus.yml
```

The compose stack exposes:

| Purpose | Port | URL |
| --- | --- | --- |
| Nexus UI and REST API | `8081` | `http://localhost:8081` |
| Docker hosted registry | `8082` | `localhost:8082` |
| Docker proxy registry | `8083` | `localhost:8083` |
| Docker group registry | `8084` | `localhost:8084` |

The compose file uses:

```text
sonatype/nexus3:latest
```

Note: `sonatype/nexus3:3` was tested and is not a valid Docker Hub tag.

### Persistent Storage

Nexus data is stored in a Docker named volume:

```text
attendance-devops-nexus_nexus-data
```

This keeps Nexus repositories, users, roles, and configuration across container restarts.

## Implemented Nexus Bootstrap

The bootstrap script is:

```text
devops/nexus/bootstrap-nexus.sh
```

The script is executable and validates with:

```bash
bash -n devops/nexus/bootstrap-nexus.sh
```

The script:

- Waits for Nexus REST API readiness.
- Optionally accepts the Nexus Repository Community Edition EULA when `NEXUS_ACCEPT_EULA=true`.
- Creates all required repositories through Nexus REST APIs.
- Enables Docker Bearer Token Realm.
- Creates roles for Jenkins, Kubernetes, and developers.
- Creates service users for Jenkins, Kubernetes, and developers.
- Can be rerun safely; it updates roles and skips existing repositories/users.

The bootstrap originally used Nexus Groovy scripts, but the current `sonatype/nexus3:latest` image runs Nexus `3.92.0-03`, where the Groovy script API failed with:

```text
Unsupported class file major version 69
```

The implementation was changed to use Nexus REST repository APIs instead.

## Created Nexus Repositories

The following repositories were created successfully:

| Repository | Type | Format | Purpose |
| --- | --- | --- | --- |
| `npm-proxy` | Proxy | npm | Cache packages from `https://registry.npmjs.org`. |
| `npm-hosted` | Hosted | npm | Store internal npm packages if needed later. |
| `npm-group` | Group | npm | Single npm endpoint for Jenkins and developers. |
| `docker-hosted` | Hosted | Docker | Store private frontend/backend Docker images. |
| `docker-proxy` | Proxy | Docker | Cache DockerHub base image layers. |
| `docker-group` | Group | Docker | Optional unified Docker pull endpoint. |
| `raw-hosted` | Hosted | Raw | Store scan reports, SBOM files, build reports, and release evidence. |

Verified repository list:

```text
docker-group
docker-hosted
docker-proxy
npm-group
npm-hosted
npm-proxy
raw-hosted
ALL_PHASE2_REPOSITORIES_PRESENT
```

## Created Access Control

### Jenkins Account

User:

```text
jenkins
```

Role:

```text
attendance-jenkins-publisher
```

Purpose:

- Read npm dependencies from `npm-group`.
- Push Docker images to `docker-hosted`.
- Read Docker proxy/group repositories.
- Upload reports and release evidence to `raw-hosted`.

### Kubernetes Account

User:

```text
k8s-puller
```

Role:

```text
attendance-k8s-image-puller
```

Purpose:

- Pull private Docker images from Nexus.
- Intended for later Kubernetes `imagePullSecret`.

### Developer Account

User:

```text
developer-reader
```

Role:

```text
attendance-developer-reader
```

Purpose:

- Read cached npm dependencies.
- Read Docker images/artifacts where appropriate.
- Read raw release evidence.

## Completed Validation

### Docker and Compose Availability

Validated:

```bash
docker --version
docker compose version
```

Observed:

```text
Docker version 29.4.3
Docker Compose version v5.1.3
```

### Nexus Container Startup

Started Nexus with:

```bash
docker compose --env-file devops/nexus/.env -f devops/nexus/docker-compose.nexus.yml up -d
```

Nexus logs confirmed:

```text
Started Sonatype Nexus COMMUNITY 3.92.0-03
```

### Repository Creation

Validated through Nexus REST API that all Phase 2 repositories exist.

### Docker Realm

Validated active realms:

```text
[ "NexusAuthenticatingRealm", "DockerToken" ]
```

This means Docker Bearer Token Realm is active.

### npm Proxy Access

Validated npm package retrieval through Nexus `npm-group` using the developer read account:

```bash
curl -u developer-reader:<developer-password> \
  http://localhost:8081/repository/npm-group/dotenv
```

Nexus returned npm package metadata for `dotenv`, proving the npm group/proxy path works.

## Current EULA-Gated Validation Status

Nexus Repository Community Edition requires explicit EULA acceptance before write-oriented repository operations are allowed.

When Docker push or raw upload was tested before accepting the EULA, Nexus returned:

```text
403 Forbidden
You must accept the End User License Agreement (EULA) through the onboarding wizard or REST API before proceeding.
```

Because accepting a EULA is a legal action, it was not accepted automatically by the first bootstrap run. The bootstrap script now supports this opt-in flag:

```text
NEXUS_ACCEPT_EULA=true
```

Set it only after reading and agreeing to the Nexus Repository Community Edition EULA.

In the current local environment, the EULA has now been accepted and the write-path tests below have passed.

## How to Check Phase 2 Completeness

Run all commands from the project root:

```bash
cd /home/phan-ban-nhat-nam/workspace/coding/nt132-project
```

### 1. Check Required Files

```bash
test -f devops/nexus/.env.example && echo "OK: env template exists"
test -f devops/nexus/docker-compose.nexus.yml && echo "OK: Nexus compose file exists"
test -x devops/nexus/bootstrap-nexus.sh && echo "OK: bootstrap script is executable"
test -f devops/nexus/README.md && echo "OK: Nexus README exists"
test -f docs/PHASE2.md && echo "OK: Phase 2 summary exists"
```

### 2. Prepare Local Nexus Environment

If `.env` does not exist:

```bash
cp devops/nexus/.env.example devops/nexus/.env
```

Edit:

```text
devops/nexus/.env
```

Set real local values for:

```text
NEXUS_JENKINS_PASSWORD
NEXUS_K8S_PASSWORD
NEXUS_DEVELOPER_PASSWORD
```

Leave this as `false` until you have read and accepted the EULA:

```text
NEXUS_ACCEPT_EULA=false
```

### 3. Start Nexus

```bash
docker compose --env-file devops/nexus/.env -f devops/nexus/docker-compose.nexus.yml up -d
```

Check container status:

```bash
docker compose --env-file devops/nexus/.env -f devops/nexus/docker-compose.nexus.yml ps
```

Expected:

```text
nexus ... Up
```

Check logs:

```bash
docker compose --env-file devops/nexus/.env -f devops/nexus/docker-compose.nexus.yml logs --tail=80 nexus
```

Expected:

```text
Started Sonatype Nexus COMMUNITY
```

### 4. Get Initial Admin Password

On first startup:

```bash
docker compose --env-file devops/nexus/.env -f devops/nexus/docker-compose.nexus.yml exec nexus cat /nexus-data/admin.password
```

Copy the output into:

```text
NEXUS_ADMIN_PASSWORD=<value>
```

inside:

```text
devops/nexus/.env
```

### 5. Run Bootstrap

```bash
devops/nexus/bootstrap-nexus.sh
```

Expected output includes:

```text
Nexus is reachable.
Repository npm-proxy already exists.
Repository npm-hosted already exists.
Repository npm-group already exists.
Repository docker-hosted already exists.
Repository docker-proxy already exists.
Repository docker-group already exists.
Repository raw-hosted already exists.
Docker Bearer Token Realm is already active.
Nexus Phase 2 bootstrap complete.
```

On a clean first run, it may say `Creating repository ...` instead of `already exists`.

### 6. Verify Repositories

```bash
curl -fsS -u admin:<admin-password> \
  http://localhost:8081/service/rest/v1/repositories
```

Required repository names:

```text
npm-proxy
npm-hosted
npm-group
docker-hosted
docker-proxy
docker-group
raw-hosted
```

Optional compact check:

```bash
curl -fsS -u admin:<admin-password> \
  http://localhost:8081/service/rest/v1/repositories \
  | python3 -B -c "import json,sys; data=json.load(sys.stdin); found={r['name'] for r in data}; required={'npm-proxy','npm-hosted','npm-group','docker-hosted','docker-proxy','docker-group','raw-hosted'}; print('missing:', sorted(required-found)); print('present:', sorted(required & found))"
```

Expected:

```text
missing: []
```

### 7. Verify Realms

```bash
curl -fsS -u admin:<admin-password> \
  http://localhost:8081/service/rest/v1/security/realms/active
```

Expected:

```text
DockerToken
```

appears in the list.

### 8. Verify Users

```bash
curl -fsS -u admin:<admin-password> \
  "http://localhost:8081/service/rest/v1/security/users?userId=jenkins"

curl -fsS -u admin:<admin-password> \
  "http://localhost:8081/service/rest/v1/security/users?userId=k8s-puller"

curl -fsS -u admin:<admin-password> \
  "http://localhost:8081/service/rest/v1/security/users?userId=developer-reader"
```

Expected:

- `jenkins` exists.
- `k8s-puller` exists.
- `developer-reader` exists.
- Each user has the matching `attendance-*` role.

### 9. Verify npm-group

```bash
curl -fsS -u developer-reader:<developer-password> \
  http://localhost:8081/repository/npm-group/dotenv \
  | head -c 300
```

Expected:

```text
dotenv
```

or npm package metadata JSON appears.

You can also test with npm:

```bash
npm view dotenv version --registry=http://localhost:8081/repository/npm-group/
```

If anonymous npm reads are disabled later, configure npm authentication before using this command.

### 10. Accept EULA Before Write Tests

To complete write validation, accept the Nexus Repository Community Edition EULA in the UI or opt in through `.env`.

UI option:

```text
http://localhost:8081
```

REST/bootstrap option:

```text
NEXUS_ACCEPT_EULA=true
```

Then rerun:

```bash
devops/nexus/bootstrap-nexus.sh
```

Expected:

```text
Nexus Community Edition EULA is already accepted.
```

or:

```text
Accepting Nexus Community Edition EULA because NEXUS_ACCEPT_EULA=true ...
```

### 11. Verify raw-hosted Write and Read

After EULA acceptance:

```bash
printf 'phase2 nexus validation\n' >/tmp/phase2-evidence.txt

curl -fsS -u jenkins:<jenkins-password> \
  --upload-file /tmp/phase2-evidence.txt \
  http://localhost:8081/repository/raw-hosted/phase2/phase2-evidence.txt

curl -fsS -u developer-reader:<developer-password> \
  http://localhost:8081/repository/raw-hosted/phase2/phase2-evidence.txt
```

Expected:

```text
phase2 nexus validation
```

### 12. Verify Docker Hosted Push and Pull

After EULA acceptance, use an existing local image such as `attendance/backend:phase1`.

If the image does not exist, build it first:

```bash
cd attendance
docker build -f backend/Dockerfile -t attendance/backend:phase1 .
cd ..
```

Push as Jenkins:

```bash
docker tag attendance/backend:phase1 localhost:8082/attendance/backend:phase2-test

sed -n 's/^NEXUS_JENKINS_PASSWORD=//p' devops/nexus/.env \
  | docker login localhost:8082 -u jenkins --password-stdin

docker push localhost:8082/attendance/backend:phase2-test
```

Pull as Kubernetes:

```bash
docker logout localhost:8082

sed -n 's/^NEXUS_K8S_PASSWORD=//p' devops/nexus/.env \
  | docker login localhost:8082 -u k8s-puller --password-stdin

docker pull localhost:8082/attendance/backend:phase2-test
```

Verify Kubernetes cannot push:

```bash
docker tag attendance/backend:phase1 localhost:8082/attendance/backend:k8s-deny-test
docker push localhost:8082/attendance/backend:k8s-deny-test
```

Expected denial:

```text
error from registry: access to the requested resource is not authorized
```

Expected:

- Jenkins can push to `docker-hosted`.
- Kubernetes pull user can pull from `docker-hosted`.
- Kubernetes pull user should not be used for pushing.

### 13. Verify Docker Proxy

After EULA acceptance:

```bash
sed -n 's/^NEXUS_DEVELOPER_PASSWORD=//p' devops/nexus/.env \
  | docker login localhost:8083 -u developer-reader --password-stdin
docker pull localhost:8083/library/alpine:latest
```

Expected:

- Image pulls through Nexus `docker-proxy`.
- Later pulls should be faster because layers are cached.

### 14. Cleanup Commands

Stop Nexus but keep data:

```bash
docker compose --env-file devops/nexus/.env -f devops/nexus/docker-compose.nexus.yml down
```

Delete Nexus data volume:

```bash
docker compose --env-file devops/nexus/.env -f devops/nexus/docker-compose.nexus.yml down -v
```

Use `down -v` only when you want to remove all Nexus repositories, users, roles, and stored artifacts.

## Phase 2 Completeness Criteria

Phase 2 is complete when:

- Nexus starts successfully from `devops/nexus/docker-compose.nexus.yml`.
- Nexus UI is reachable at `http://localhost:8081`.
- The seven planned repositories exist.
- Docker Bearer Token Realm is active.
- Jenkins, Kubernetes, and developer users exist.
- Jenkins has publish/read permissions.
- Kubernetes has pull-only Docker permissions.
- Developer account has read permissions.
- npm package metadata can be retrieved through `npm-group`.
- After EULA acceptance, Jenkins can upload to `raw-hosted`.
- After EULA acceptance, Jenkins can push to `docker-hosted`.
- After EULA acceptance, Kubernetes pull account can pull from `docker-hosted`.
- Docker proxy can pull/cache a public base image.

## Current Status

Implemented and validated:

- Nexus Compose runtime.
- Nexus image startup with `sonatype/nexus3:latest`.
- REST-based repository bootstrap.
- All seven repositories created.
- Docker Bearer Token Realm active.
- Jenkins, Kubernetes, and developer service accounts created.
- npm-group package retrieval through Nexus works.
- Nexus Community Edition EULA accepted in the current local environment.
- Jenkins upload to `raw-hosted` works.
- Jenkins push to `docker-hosted` works.
- Kubernetes pull account can pull from `docker-hosted`.
- Kubernetes pull account is denied when trying to push.
- Docker proxy can pull/cache `library/alpine:latest` through `localhost:8083`.

On a fresh machine, EULA acceptance is still required before repeating the write-path validation.
