# Phase 4 Completion Summary and Verification Guide

This document summarizes Phase 4 of the NT132 DevOps system: DevSecOps scanning and private image publishing to Nexus.

## Phase 4 Objective

Phase 4 extends the Jenkins pipeline so the `attendance` application is not only built, but also scanned, packaged as Docker images, pushed to Nexus `docker-hosted`, and scanned again from the private registry before later deployment phases use the images.

The pipeline now blocks unsafe builds before Kubernetes or GitOps manifests are updated.

## Files Added or Changed

Added:

- `devops/security/semgrep.yml`
- `devops/security/gitleaks.toml`
- `docs/PHASE4.md`

Changed:

- `Jenkinsfile`
- `attendance/backend/Dockerfile`
- `attendance/frontend/Dockerfile`
- `devops/jenkins/Dockerfile`
- `devops/jenkins/README.md`

## What Was Implemented

### 1. Jenkins Agent Tooling

The Jenkins image now installs the tools needed by Phase 4:

- Docker CLI.
- Semgrep.
- Gitleaks.
- Trivy.
- Existing Node.js 22, npm, Git, and Jenkins plugins.

The Jenkinsfile verifies these tools at the start of the pipeline:

```bash
node --version
npm --version
docker --version
semgrep --version
gitleaks version
trivy --version
```

Important: the repository does not automatically mount the host Docker socket into Jenkins because that gives Jenkins broad control over the host Docker daemon. For Phase 4 image build and push, run Jenkins on a dedicated agent that has Docker daemon access, or explicitly configure Docker daemon access in your local lab after accepting that risk.

### 2. Semgrep Source Scan

Added:

```text
devops/security/semgrep.yml
```

The Semgrep stage scans the `attendance` source tree for high-risk JavaScript and TypeScript patterns, including:

- `eval(...)`
- `new Function(...)`
- risky `child_process.exec(...)`
- hardcoded JWT signing or verification secrets

The Jenkins stage produces:

```text
semgrep.log
semgrep-report.json
```

The build fails if Semgrep finds an `ERROR` severity finding.

### 3. Gitleaks Secret Scan

Added:

```text
devops/security/gitleaks.toml
```

The Gitleaks stage scans the repository for leaked secrets and writes:

```text
gitleaks.log
gitleaks-report.json
```

The config extends the default Gitleaks rules and allowlists local lab placeholders such as `change_this_*`, `.env.example` files, and documentation examples.

The build fails if Gitleaks finds a non-allowlisted secret.

### 4. Trivy Filesystem Scan

The Jenkins pipeline now runs a Trivy filesystem scan against:

```text
attendance/
```

It skips `attendance/node_modules` and uses lockfiles and manifests for dependency analysis.

The stage writes:

```text
trivy-fs.log
trivy-fs-report.json
```

The default failing severity is:

```text
CRITICAL
```

You can raise the strictness with:

```text
TRIVY_SEVERITY=HIGH,CRITICAL
```

### 5. Dockerfile Base Image Proxy Support

The backend and frontend Dockerfiles now accept build arguments for base images.

Backend:

```dockerfile
ARG NODE_IMAGE=node:22-alpine
FROM ${NODE_IMAGE} AS deps
...
FROM ${NODE_IMAGE} AS runtime
```

Frontend:

```dockerfile
ARG NODE_IMAGE=node:22-alpine
ARG NGINX_IMAGE=nginx:1.27-alpine
FROM ${NODE_IMAGE} AS build
...
FROM ${NGINX_IMAGE} AS runtime
```

Jenkins can now build through Nexus `docker-proxy`:

```text
localhost:8083/library/node:22-alpine
localhost:8083/library/nginx:1.27-alpine
```

The normal local Docker Compose flow still works because the Dockerfiles keep public DockerHub defaults.

### 6. Docker Image Build and Tagging

The pipeline builds:

```text
attendance/backend
attendance/frontend
```

It tags images with:

```text
build-<jenkins-build-number>
<git-commit-sha>
```

If `RELEASE_TAG` is set, it also tags:

```text
v1.0.0
```

or any release tag matching:

```text
[A-Za-z0-9_.-]+
```

Generated metadata is stored in:

```text
image-metadata.json
```

### 7. Private Image Publishing to Nexus

The pipeline pushes images to Nexus `docker-hosted`:

```text
localhost:8082/attendance/backend:build-<jenkins-build-number>
localhost:8082/attendance/backend:<git-commit-sha>
localhost:8082/attendance/frontend:build-<jenkins-build-number>
localhost:8082/attendance/frontend:<git-commit-sha>
```

For a release build, it also pushes:

```text
localhost:8082/attendance/backend:<release-tag>
localhost:8082/attendance/frontend:<release-tag>
```

Push logs:

```text
docker-push-backend.log
docker-push-frontend.log
```

### 8. Trivy Remote Image Scan From Nexus

After images are pushed, Trivy scans them from Nexus using:

```text
host.docker.internal:8082/attendance/backend:build-<jenkins-build-number>
host.docker.internal:8082/attendance/frontend:build-<jenkins-build-number>
```

This separates:

- `NEXUS_DOCKER_PUSH_REGISTRY`: registry address as seen by the Docker daemon.
- `NEXUS_DOCKER_SCAN_REGISTRY`: registry address as seen by Trivy on the Jenkins agent.

Reports:

```text
trivy-backend-image.log
trivy-backend-image-report.json
trivy-frontend-image.log
trivy-frontend-image-report.json
```

The build fails if the pushed image has vulnerabilities matching `TRIVY_SEVERITY`.

### 9. SBOM Generation

The pipeline generates CycloneDX SBOM files:

```text
sbom-backend.cdx.json
sbom-frontend.cdx.json
```

These files describe the dependencies contained in the final pushed images.

### 10. Optional Nexus raw-hosted Report Upload

The pipeline can optionally upload logs, JSON reports, and SBOM files to Nexus `raw-hosted`.

Enable:

```text
UPLOAD_SECURITY_REPORTS_TO_NEXUS=true
```

Default target:

```text
http://host.docker.internal:8081/repository/raw-hosted/attendance/build-<jenkins-build-number>/
```

## Jenkins Credentials Required

Create or verify these credentials:

| Credential ID | Kind | Username | Purpose |
| --- | --- | --- | --- |
| `github-source-credentials` | GitHub token or SSH key | GitHub user | Checkout source code. |
| `nexus-npm-credentials` | Username with password | `developer-reader` or `jenkins` | Read from Nexus `npm-group`. |
| `nexus-docker-jenkins` | Username with password | `jenkins` | Pull through `docker-proxy`, push to `docker-hosted`, scan images, optionally upload reports. |

Use the local Nexus passwords from:

```bash
sed -n 's/^NEXUS_DEVELOPER_PASSWORD=//p' devops/nexus/.env
sed -n 's/^NEXUS_JENKINS_PASSWORD=//p' devops/nexus/.env
```

## Jenkins Parameters for Local Lab

Use these values with `Build with Parameters`:

| Parameter | Recommended Local Value |
| --- | --- |
| `NEXUS_NPM_REGISTRY` | `http://host.docker.internal:8081/repository/npm-group/` |
| `NEXUS_NPM_AUTH_ENABLED` | `true` |
| `NEXUS_NPM_CREDENTIALS_ID` | `nexus-npm-credentials` |
| `NEXUS_DOCKER_PUSH_REGISTRY` | `localhost:8082` |
| `NEXUS_DOCKER_SCAN_REGISTRY` | `host.docker.internal:8082` |
| `NEXUS_DOCKER_PROXY_REGISTRY` | `localhost:8083` |
| `NEXUS_DOCKER_CREDENTIALS_ID` | `nexus-docker-jenkins` |
| `RELEASE_TAG` | empty for normal CI |
| `TRIVY_SEVERITY` | `CRITICAL` |
| `UPLOAD_SECURITY_REPORTS_TO_NEXUS` | `false` unless you want raw-hosted evidence upload |
| `NEXUS_RAW_REPORT_URL` | `http://host.docker.internal:8081/repository/raw-hosted/attendance` |

If Jenkins runs directly on the host instead of inside the provided container, use `localhost` for both npm and image scan URLs.

## How to Check Phase 4 Completeness

Run commands from:

```bash
cd /home/phan-ban-nhat-nam/workspace/coding/nt132-project
```

### 1. Check Required Files

```bash
test -f Jenkinsfile && echo "OK: Jenkinsfile exists"
test -f devops/security/semgrep.yml && echo "OK: Semgrep config exists"
test -f devops/security/gitleaks.toml && echo "OK: Gitleaks config exists"
test -f devops/jenkins/Dockerfile && echo "OK: Jenkins Dockerfile exists"
test -f attendance/backend/Dockerfile && echo "OK: backend Dockerfile exists"
test -f attendance/frontend/Dockerfile && echo "OK: frontend Dockerfile exists"
test -f docs/PHASE4.md && echo "OK: Phase 4 summary exists"
```

### 2. Check Dockerfile Base Image Arguments

```bash
grep -n "ARG NODE_IMAGE" attendance/backend/Dockerfile
grep -n "ARG NODE_IMAGE" attendance/frontend/Dockerfile
grep -n "ARG NGINX_IMAGE" attendance/frontend/Dockerfile
```

Expected:

- Backend Dockerfile supports `NODE_IMAGE`.
- Frontend Dockerfile supports `NODE_IMAGE` and `NGINX_IMAGE`.

### 3. Rebuild Jenkins Image

```bash
docker compose -f devops/jenkins/docker-compose.jenkins.yml up -d --build
```

Check Jenkins:

```bash
docker compose -f devops/jenkins/docker-compose.jenkins.yml ps
```

Open:

```text
http://localhost:8085
```

### 4. Check Jenkins Security Tools

```bash
docker compose -f devops/jenkins/docker-compose.jenkins.yml exec jenkins bash -lc '
node --version &&
npm --version &&
docker --version &&
semgrep --version &&
gitleaks version &&
trivy --version
'
```

Expected:

- Every command prints a version.

### 5. Check Docker Daemon Access for Phase 4

Phase 4 image build and push require the Jenkins agent to access a Docker daemon.

Run:

```bash
docker compose -f devops/jenkins/docker-compose.jenkins.yml exec jenkins docker version
```

Expected for a Phase 4-ready agent:

- A `Client` section.
- A `Server` section.

If only the client appears or the command cannot connect to Docker, the Jenkins agent can run Phase 3 and source scans but cannot complete Docker image build/push. Use a dedicated Jenkins agent with Docker daemon access, or explicitly configure local lab Docker access after accepting the security risk.

For the local lab Docker Compose setup, mount the host Docker socket into the Jenkins container. If you see a permission denied error after mounting, run the Jenkins container as root to access the socket.

Example snippet for [devops/jenkins/docker-compose.jenkins.yml](devops/jenkins/docker-compose.jenkins.yml):

```yaml
services:
  jenkins:
    user: "0:0"
    volumes:
      - jenkins-home:/var/jenkins_home
      - /var/run/docker.sock:/var/run/docker.sock
```

### 6. Check Nexus Is Running

```bash
docker compose --env-file devops/nexus/.env \
  -f devops/nexus/docker-compose.nexus.yml ps
```

Check Nexus UI/API:

```bash
curl -fsS -w "HTTP %{http_code}\n" -o /dev/null http://localhost:8081
```

Expected:

```text
HTTP 200
```

### 7. Check Nexus Docker Hosted Push Manually

Use an existing local image or build one:

```bash
docker build -f attendance/backend/Dockerfile -t attendance/backend:phase4-local attendance
```

Push as Jenkins:

```bash
docker tag attendance/backend:phase4-local localhost:8082/attendance/backend:phase4-manual

sed -n 's/^NEXUS_JENKINS_PASSWORD=//p' devops/nexus/.env \
  | docker login localhost:8082 -u jenkins --password-stdin

docker push localhost:8082/attendance/backend:phase4-manual
```

Expected:

- Login succeeds.
- Push succeeds.
- The image appears in Nexus `docker-hosted`.

### 8. Check Nexus Docker Proxy Manually

```bash
sed -n 's/^NEXUS_DEVELOPER_PASSWORD=//p' devops/nexus/.env \
  | docker login localhost:8083 -u developer-reader --password-stdin

docker pull localhost:8083/library/node:22-alpine
docker pull localhost:8083/library/nginx:1.27-alpine
```

Expected:

- Base images pull through Nexus `docker-proxy`.

### 9. Check Jenkins Credentials

In Jenkins:

```text
Manage Jenkins -> Credentials -> System -> Global credentials
```

Verify:

```text
nexus-npm-credentials
nexus-docker-jenkins
github-source-credentials
```

For `nexus-docker-jenkins`:

```text
Username: jenkins
Password: NEXUS_JENKINS_PASSWORD from devops/nexus/.env
```

### 10. Run Jenkins Phase 4 Build

Open:

```text
attendance-phase3-ci
```

The job name can remain the same, but the Jenkinsfile now contains Phase 4 stages.

Click:

```text
Build with Parameters
```

Use the local parameter table above.

Expected successful stages:

1. Declarative checkout.
2. Checkout.
3. Verify Agent Tools.
4. Configure npm Registry.
5. Install Dependencies Through Nexus.
6. Frontend Lint.
7. Backend Build.
8. Frontend Build.
9. Semgrep Source Scan.
10. Gitleaks Secret Scan.
11. Trivy Filesystem Scan.
12. Prepare Image Metadata.
13. Configure Docker Registry Auth.
14. Build Docker Images.
15. Push Private Images to Nexus.
16. Trivy Nexus Image Scan.
17. Optional Upload Reports to Nexus Raw.
18. Declarative Post Actions.

If the Trivy Nexus image scan fails due to base image vulnerabilities and you need a temporary local lab bypass, set:

```text
SKIP_TRIVY_IMAGE_SCAN=true
```

This skips only the remote image scan stage and keeps the filesystem scan enabled.

### 11. Check Jenkins Archived Artifacts

Open the finished Jenkins build, then check archived artifacts.

Expected artifacts include:

```text
npm-ci.log
prisma-generate.log
frontend-lint.log
backend-build.log
frontend-build.log
semgrep.log
semgrep-report.json
gitleaks.log
gitleaks-report.json
trivy-fs.log
trivy-fs-report.json
docker-build-backend.log
docker-build-frontend.log
docker-push-backend.log
docker-push-frontend.log
trivy-backend-image.log
trivy-backend-image-report.json
trivy-frontend-image.log
trivy-frontend-image-report.json
sbom-backend.cdx.json
sbom-frontend.cdx.json
image-metadata.json
```

### 12. Check Images in Nexus

In Nexus UI:

```text
Browse -> docker-hosted
```

Expected image names:

```text
attendance/backend
attendance/frontend
```

Expected tags:

```text
build-<jenkins-build-number>
<git-commit-sha>
```

If `RELEASE_TAG` was set, also expect:

```text
<release-tag>
```

You can also pull from the host:

```bash
sed -n 's/^NEXUS_K8S_PASSWORD=//p' devops/nexus/.env \
  | docker login localhost:8082 -u k8s-puller --password-stdin

docker pull localhost:8082/attendance/backend:build-<jenkins-build-number>
docker pull localhost:8082/attendance/frontend:build-<jenkins-build-number>
```

Expected:

- Kubernetes pull user can pull the images.
- Kubernetes pull user is still not used for pushing.

### 13. Optional Check raw-hosted Report Upload

Run Jenkins with:

```text
UPLOAD_SECURITY_REPORTS_TO_NEXUS=true
```

Then open Nexus:

```text
Browse -> raw-hosted -> attendance -> build-<jenkins-build-number>
```

Expected:

- Logs are uploaded.
- JSON reports are uploaded.
- SBOM files are uploaded.

## Negative Tests

Use negative tests only on a temporary branch.

### 1. Gitleaks Should Catch a Fake Secret

Create a file with a fake AWS-style key:

```bash
printf 'AWS_ACCESS_KEY_ID=AKIAIOSFODNN7EXAMPLE\n' > leak-test.txt
git add leak-test.txt
git commit -m "test gitleaks failure"
git push origin <temporary-branch>
```

Run Jenkins on that branch.

Expected:

- `Gitleaks Secret Scan` fails.
- `gitleaks-report.json` contains the finding.

Delete the test file and commit the removal before continuing.

### 2. Semgrep Should Catch eval

Create a temporary JavaScript or TypeScript file:

```bash
printf 'eval("console.log(1)")\n' > attendance/frontend/src/semgrep-test.ts
git add attendance/frontend/src/semgrep-test.ts
git commit -m "test semgrep failure"
git push origin <temporary-branch>
```

Expected:

- `Semgrep Source Scan` fails.
- `semgrep-report.json` contains `javascript-eval-execution`.

Delete the test file and commit the removal before continuing.

## Troubleshooting

### Jenkins Cannot Connect to Docker

Symptom:

```text
Cannot connect to the Docker daemon
```

Cause:

The Jenkins agent has Docker CLI but no Docker daemon access.

Fix:

- Use a dedicated Jenkins agent with Docker installed.
- Or explicitly configure Docker daemon access for your local lab after accepting the host-control risk.

### Docker Push Fails With HTTPS Error

Symptom:

```text
http: server gave HTTP response to HTTPS client
```

Cause:

Docker is treating the local HTTP registry as HTTPS.

Fix:

- For local lab, use `localhost:8082` as `NEXUS_DOCKER_PUSH_REGISTRY`.
- If using another hostname, configure it as an insecure registry in Docker Desktop or Docker daemon settings.
- For production-like environments, put Nexus behind HTTPS.

### Docker Build Cannot Pull Base Images

Symptom:

```text
pull access denied
401 Unauthorized
```

Fix:

- Confirm `nexus-docker-jenkins` uses the Nexus `jenkins` account.
- Confirm the `jenkins` Nexus account can read `docker-proxy`.
- Confirm `NEXUS_DOCKER_PROXY_REGISTRY=localhost:8083` for local Docker daemon builds.

### npm Install Fails With E401

Symptom:

```text
npm error code E401
Unable to authenticate
```

Fix:

- Set `NEXUS_NPM_AUTH_ENABLED=true`.
- Confirm `nexus-npm-credentials` exists.
- Confirm the credential password matches `devops/nexus/.env`.

### Trivy Image Scan Cannot Reach Nexus

Symptom:

```text
failed to do request
connection refused
```

Fix:

- If Trivy runs inside the Jenkins container, use `NEXUS_DOCKER_SCAN_REGISTRY=host.docker.internal:8082`.
- If Trivy runs directly on the host, use `NEXUS_DOCKER_SCAN_REGISTRY=localhost:8082`.
- Confirm Nexus Docker hosted is exposed on port `8082`.

### Docker Push Returns 403 Forbidden

Possible causes:

- Nexus EULA was not accepted.
- Docker Bearer Token Realm is not enabled.
- `jenkins` Nexus user does not have add/edit permission on `docker-hosted`.

Fix:

```bash
devops/nexus/bootstrap-nexus.sh
```

Then retry the Jenkins build.

## Phase 4 Completeness Criteria

Phase 4 is complete when:

- Jenkinsfile includes Semgrep, Gitleaks, Trivy filesystem scan, Docker build, Nexus push, Trivy image scan, and SBOM stages.
- Jenkins agent has Node.js, npm, Git, Docker CLI, Semgrep, Gitleaks, and Trivy.
- Backend and frontend Dockerfiles support Nexus proxy base images.
- `devops/security/semgrep.yml` exists.
- `devops/security/gitleaks.toml` exists.
- Jenkins can push backend and frontend images to Nexus `docker-hosted`.
- Images are tagged with `build-<jenkins-build-number>` and `<git-commit-sha>`.
- Trivy scans the pushed images from Nexus.
- Jenkins archives scan reports, push logs, image metadata, and SBOM files.
- Unsafe builds fail before deployment manifests are changed.
