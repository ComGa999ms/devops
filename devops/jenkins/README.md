# Jenkins Phase 3 Setup

This directory documents the Jenkins configuration needed for Phase 3: CI with Nexus dependency caching.

## Local Jenkins Lab Runtime

This directory includes a Jenkins image for the lab:

- `Dockerfile`: Jenkins LTS with Git, Node.js 22, npm, and required plugins.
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
- Network access to Nexus at `http://host.docker.internal:8081` from the provided Jenkins container, or `http://localhost:8081` when Jenkins runs directly on the host.

Docker, Trivy, Semgrep, and Gitleaks are not required by Phase 3 yet, but they will be needed in Phase 4.

## Pipeline Location

The Phase 3 pipeline is defined at the repository root:

```text
Jenkinsfile
```

## Jenkins Job Parameters

The Jenkinsfile defines these parameters:

| Parameter | Default | Purpose |
| --- | --- | --- |
| `NEXUS_NPM_REGISTRY` | `http://host.docker.internal:8081/repository/npm-group/` | npm registry used by `npm ci` from the provided Jenkins container. |
| `NEXUS_NPM_AUTH_ENABLED` | `false` | Set to `true` when Nexus npm reads require authentication. |
| `NEXUS_NPM_CREDENTIALS_ID` | `nexus-npm-credentials` | Jenkins username/password credential ID for Nexus npm access. |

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

## Phase 3 Pipeline Stages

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

If any command fails, Jenkins stops immediately and marks the build as failed.

## Archived Logs

The pipeline archives:

- `npm-ci.log`
- `prisma-generate.log`
- `frontend-lint.log`
- `backend-build.log`
- `frontend-build.log`

These logs are useful for identifying exactly which quality gate failed.
