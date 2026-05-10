# Jenkins Phase 3 and Phase 4 Setup

This directory documents the Jenkins configuration needed for:

- Phase 3: CI with Nexus dependency caching.
- Phase 4: DevSecOps scanning and private Docker image publishing to Nexus.

## Local Jenkins Lab Runtime

This directory includes a Jenkins image for the lab:

- `Dockerfile`: Jenkins LTS with Git, Node.js 22, npm, Docker CLI, Semgrep, Gitleaks, Trivy, and required plugins.
- `docker-compose.jenkins.yml`: starts Jenkins on `http://localhost:8085`.
- `plugins.txt`: Jenkins plugins installed into the image.

Start Jenkins from the project root:

```bash
docker compose -f devops/jenkins/docker-compose.jenkins.yml up -d --build
```

Read the initial admin password:

```bash
docker compose -f devops/jenkins/docker-compose.jenkins.yml exec jenkins cat /var/jenkins_home/secrets/initialAdminPassword
```

Open:

```text
http://localhost:8085
```

When Jenkins runs in this container and Nexus runs on the host, use this npm registry parameter:

```text
http://host.docker.internal:8081/repository/npm-group/
```

## Required Jenkins Plugins

Install these plugins before creating the pipeline job:

- Pipeline
- Git
- GitHub
- Credentials Binding
- Workspace Cleanup, optional
- Docker Pipeline, optional for Phase 4

## Required Jenkins Agent Tools

The agent that runs `Jenkinsfile` must have:

- Node.js 22 or compatible Node.js runtime.
- npm.
- Git.
- Docker CLI connected to a Docker daemon for Phase 4 image build/push.
- Semgrep.
- Gitleaks.
- Trivy.
- Network access to Nexus at `http://host.docker.internal:8081` from the provided Jenkins container, or `http://localhost:8081` when Jenkins runs directly on the host.

Important: the provided Compose file does not mount the host Docker socket by default. Mounting the Docker socket into Jenkins gives the CI container broad control over the host Docker daemon. For a safer setup, run Phase 4 on a dedicated Jenkins agent or VM that is intended to build images. For a local lab, you may explicitly configure Docker daemon access after accepting that risk.

## Pipeline Location

The Phase 3 and Phase 4 pipeline is defined at the repository root:

```text
Jenkinsfile
```

## Jenkins Job Parameters

The Jenkinsfile defines these parameters:

| Parameter | Default | Purpose |
| --- | --- | --- |
| `NEXUS_NPM_REGISTRY` | `http://host.docker.internal:8081/repository/npm-group/` | npm registry used by `npm ci` from the provided Jenkins container. |
| `NEXUS_NPM_AUTH_ENABLED` | `true` | Set to `true` when Nexus npm reads require authentication. |
| `NEXUS_NPM_CREDENTIALS_ID` | `nexus-npm-credentials` | Jenkins username/password credential ID for Nexus npm access. |
| `NEXUS_DOCKER_PUSH_REGISTRY` | `localhost:8082` | `docker-hosted` registry as seen by the Docker daemon. |
| `NEXUS_DOCKER_SCAN_REGISTRY` | `host.docker.internal:8082` | `docker-hosted` registry as seen by Trivy on the Jenkins agent. |
| `NEXUS_DOCKER_PROXY_REGISTRY` | `localhost:8083` | `docker-proxy` registry used for Dockerfile base images. |
| `NEXUS_DOCKER_CREDENTIALS_ID` | `nexus-docker-jenkins` | Jenkins username/password credential for Docker push and image scan auth. |
| `RELEASE_TAG` | empty | Optional semantic release tag such as `v1.0.0`. |
| `TRIVY_SEVERITY` | `CRITICAL` | Vulnerability severity threshold that fails Trivy scans. |
| `UPLOAD_SECURITY_REPORTS_TO_NEXUS` | `false` | Upload reports to Nexus `raw-hosted` when enabled. |
| `NEXUS_RAW_REPORT_URL` | `http://host.docker.internal:8081/repository/raw-hosted/attendance` | Base raw repository URL for optional report upload. |

For Jenkins running outside the host machine, replace `localhost` with the reachable Nexus DNS name or IP address.

## Recommended Jenkins Credentials

Create these Jenkins credentials:

| Credential ID | Type | Used In | Purpose |
| --- | --- | --- | --- |
| `github-source-credentials` | SSH key or username/token | Jenkins job SCM | Checkout source code from GitHub if the repository is private. |
| `nexus-npm-credentials` | Username with password | Phase 3 Jenkinsfile, optional | Read packages from Nexus `npm-group` when anonymous npm reads are disabled. |
| `nexus-docker-jenkins` | Username with password | Phase 4 | Push Docker images to Nexus `docker-hosted`. |
| `gitops-repo-credentials` | SSH key or username/token | Phase 6 | Commit image tag updates to the GitOps repository. |

The Nexus account for `nexus-npm-credentials` can be `developer-reader` or `jenkins`, depending on the access policy selected in Phase 2.

## GitHub Webhook

Configure the GitHub repository webhook:

```text
Payload URL: http://<jenkins-host>/github-webhook/
Content type: application/json
Events: Just the push event
```

For pull request validation, also enable pull request events or configure a multibranch pipeline.

## Pipeline Stages

The Jenkinsfile runs:

1. Checkout source code.
2. Verify Node.js and npm are available.
3. Write `attendance/.npmrc` pointing to Nexus `npm-group`.
4. Install dependencies through Nexus:

```bash
npm ci --workspace frontend --workspace backend --include-workspace-root
```

5. Generate Prisma Client:

```bash
npm run prisma:generate --workspace backend
```

6. Run frontend lint:

```bash
npm run lint --workspace frontend
```

7. Build backend:

```bash
npm run build:backend
```

8. Build frontend:

```bash
npm run build:frontend
```

9. Run Semgrep source scanning.
10. Run Gitleaks secret scanning.
11. Run Trivy filesystem/dependency scanning.
12. Build backend and frontend Docker images.
13. Push `build-<jenkins-build-number>` and `<git-commit-sha>` tags to Nexus `docker-hosted`.
14. Run Trivy remote image scans against images in Nexus.
15. Generate CycloneDX SBOM files for frontend and backend images.
16. Optionally upload logs, reports, and SBOM files to Nexus `raw-hosted`.

If any command fails, Jenkins stops immediately and marks the build as failed.

## Archived Logs

The pipeline archives:

- `npm-ci.log`
- `prisma-generate.log`
- `frontend-lint.log`
- `backend-build.log`
- `frontend-build.log`
- `semgrep.log`
- `semgrep-report.json`
- `gitleaks.log`
- `gitleaks-report.json`
- `trivy-fs.log`
- `trivy-fs-report.json`
- `docker-build-backend.log`
- `docker-build-frontend.log`
- `docker-push-backend.log`
- `docker-push-frontend.log`
- `trivy-backend-image.log`
- `trivy-backend-image-report.json`
- `trivy-frontend-image.log`
- `trivy-frontend-image-report.json`
- `sbom-backend.cdx.json`
- `sbom-frontend.cdx.json`
- `image-metadata.json`

These logs are useful for identifying exactly which quality gate failed.
