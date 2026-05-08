# Phase 3 Completion Summary and Verification Guide

This document summarizes Phase 3 of the NT132 DevOps system: Jenkins CI with Nexus dependency caching.

## Phase 3 Objective

Phase 3 adds the first CI pipeline for the `attendance` application. The goal is to make Jenkins automatically validate source code and install dependencies through Nexus `npm-group` instead of directly from the public npm registry.

The Phase 3 pipeline checks:

- Git checkout.
- Node.js and npm availability.
- npm registry configuration through Nexus.
- Dependency installation through Nexus `npm-group`.
- Prisma Client generation.
- Frontend lint.
- Backend TypeScript build.
- Frontend TypeScript/Vite build.

If any gate fails, Jenkins stops the pipeline before later Docker publishing or deployment phases.

## Files Added or Changed

Added:

- `Jenkinsfile`
- `devops/jenkins/README.md`
- `devops/jenkins/Dockerfile`
- `devops/jenkins/docker-compose.jenkins.yml`
- `devops/jenkins/plugins.txt`
- `docs/PHASE3.md`
- `attendance/frontend/eslint.config.js`

Changed:

- `attendance/frontend/package.json`
- `attendance/package-lock.json`

## Jenkinsfile Implementation

The Phase 3 pipeline is located at:

```text
Jenkinsfile
```

It defines these stages:

1. `Checkout`
2. `Verify Agent Tools`
3. `Configure npm Registry`
4. `Install Dependencies Through Nexus`
5. `Frontend Lint`
6. `Backend Build`
7. `Frontend Build`

The Jenkinsfile writes a temporary npm config file:

```text
attendance/.npmrc
```

That file points npm to:

```text
http://host.docker.internal:8081/repository/npm-group/
```

or whatever value is provided through the Jenkins `NEXUS_NPM_REGISTRY` parameter. If Jenkins runs directly on the host instead of inside the provided Docker Compose container, use `http://localhost:8081/repository/npm-group/`.

The file is deleted in the pipeline `post` block so registry credentials are not left in the workspace.

## Jenkins Parameters

| Parameter | Default | Purpose |
| --- | --- | --- |
| `NEXUS_NPM_REGISTRY` | `http://host.docker.internal:8081/repository/npm-group/` | Nexus npm group endpoint used by `npm ci` from the local Jenkins container. |
| `NEXUS_NPM_AUTH_ENABLED` | `false` | Enable this when Nexus npm reads require authentication. |
| `NEXUS_NPM_CREDENTIALS_ID` | `nexus-npm-credentials` | Jenkins username/password credential for Nexus npm access. |

Important: if Jenkins runs inside Docker, `localhost` means the Jenkins container, not the host machine. The provided Jenkins Compose file already maps `host.docker.internal` to the host gateway, so use:

```text
http://host.docker.internal:8081/repository/npm-group/
```

If Jenkins runs directly on the host, use `http://localhost:8081/repository/npm-group/`. Another option is to place Jenkins and Nexus on the same Docker network and use the Nexus service name.

## Jenkins Credentials

Documented in:

```text
devops/jenkins/README.md
```

Recommended credentials:

| Credential ID | Type | Purpose |
| --- | --- | --- |
| `github-source-credentials` | SSH key or username/token | Checkout source code from GitHub if the repository is private. |
| `nexus-npm-credentials` | Username with password | Read from Nexus `npm-group` when authentication is required. |
| `nexus-docker-jenkins` | Username with password | Reserved for Phase 4 Docker push to Nexus. |
| `gitops-repo-credentials` | SSH key or username/token | Reserved for Phase 6 GitOps tag updates. |

For Phase 3 npm access, use either:

- `developer-reader`
- `jenkins`

from the Nexus users created in Phase 2.

## Jenkins Lab Runtime

Phase 3 also adds a local Jenkins runtime under:

```text
devops/jenkins/
```

Files:

- `Dockerfile`: Jenkins LTS with Git, Node.js 22, npm, and plugins.
- `docker-compose.jenkins.yml`: starts Jenkins on `http://localhost:8085`.
- `plugins.txt`: plugin list for Pipeline, GitHub, credentials, and log/stage visibility.

Start Jenkins:

```bash
docker compose -f devops/jenkins/docker-compose.jenkins.yml up -d --build
```

Read the first admin password:

```bash
docker compose -f devops/jenkins/docker-compose.jenkins.yml exec jenkins cat /var/jenkins_home/secrets/initialAdminPassword
```

If this Jenkins container connects to the Nexus container exposed on the host, use:

```text
http://host.docker.internal:8081/repository/npm-group/
```

as the `NEXUS_NPM_REGISTRY` value.

## Frontend Lint Setup

The frontend already had this script:

```bash
npm run lint --workspace frontend
```

but `eslint` was not installed, so the command failed with:

```text
sh: 1: eslint: not found
```

Phase 3 added ESLint dev dependencies and:

```text
attendance/frontend/eslint.config.js
```

The lint configuration is intentionally practical for the existing codebase:

- Hook rule violations are errors.
- Missing hook dependencies are warnings.
- Unused variables are warnings.
- `any` is allowed for now so CI does not become blocked by a large unrelated refactor.

Current frontend lint status:

```text
0 errors, 9 warnings
```

Warnings should be cleaned up later, but they do not block Phase 3 CI.

## Completed Local Validation

### 1. Nexus npm-group Reachability

Validated that Nexus `npm-group` is reachable and returns package metadata:

```bash
curl -u developer-reader:<developer-password> \
  http://localhost:8081/repository/npm-group/dotenv
```

Result:

```text
dotenv package metadata returned successfully
```

### 2. npm ci Through Nexus

Validated `npm ci` through Nexus in a temporary directory using the root lockfile and workspace package manifests:

```bash
npm ci --workspace frontend --workspace backend --include-workspace-root --ignore-scripts
```

Result:

```text
added 465 packages in 3s
```

This confirms the Phase 3 dependency installation path can use Nexus `npm-group`.

### 3. Prisma Client Generation

Validated:

```bash
cd attendance
npm run prisma:generate --workspace backend
```

Result:

```text
Prisma schema loaded from prisma/schema.prisma
```

The command exited successfully.

### 4. Frontend Lint

Validated:

```bash
cd attendance
npm run lint --workspace frontend
```

Result:

```text
0 errors, 9 warnings
```

### 5. Backend Build

Validated:

```bash
cd attendance
npm run build:backend
```

Result:

```text
backend TypeScript build completed successfully
```

### 6. Frontend Build

Validated:

```bash
cd attendance
npm run build:frontend
```

Result:

```text
frontend TypeScript/Vite build completed successfully
```

Vite still reports a large chunk warning:

```text
Some chunks are larger than 500 kB after minification
```

This is not a build failure and does not block Phase 3.

## How to Check Phase 3 Completeness

Run all local commands from the project root:

```bash
cd /home/phan-ban-nhat-nam/workspace/coding/nt132-project
```

### 1. Check Required Files

```bash
test -f Jenkinsfile && echo "OK: Jenkinsfile exists"
test -f devops/jenkins/README.md && echo "OK: Jenkins setup guide exists"
test -f devops/jenkins/Dockerfile && echo "OK: Jenkins Dockerfile exists"
test -f devops/jenkins/docker-compose.jenkins.yml && echo "OK: Jenkins compose file exists"
test -f devops/jenkins/plugins.txt && echo "OK: Jenkins plugin list exists"
test -f attendance/frontend/eslint.config.js && echo "OK: frontend ESLint config exists"
test -f docs/PHASE3.md && echo "OK: Phase 3 summary exists"
```

### 2. Check Nexus Is Running

```bash
docker compose --env-file devops/nexus/.env -f devops/nexus/docker-compose.nexus.yml ps
```

Expected:

```text
nexus ... Up
```

### 3. Check Nexus npm-group

```bash
curl -fsS -u developer-reader:<developer-password> \
  http://localhost:8081/repository/npm-group/dotenv \
  | head -c 300
```

Expected:

```text
dotenv package metadata
```

### 4. Check npm Install Through Nexus

This test avoids overwriting your current `attendance/node_modules` by using a temporary directory:

```bash
tmp=$(mktemp -d /tmp/phase3-npm-ci.XXXXXX)
cp attendance/package.json attendance/package-lock.json "$tmp/"
mkdir -p "$tmp/backend" "$tmp/frontend"
cp attendance/backend/package.json "$tmp/backend/package.json"
cp attendance/frontend/package.json "$tmp/frontend/package.json"

auth=$(printf '%s:%s' "developer-reader" "$(sed -n 's/^NEXUS_DEVELOPER_PASSWORD=//p' devops/nexus/.env)" | base64 | tr -d '\n')

cat > "$tmp/.npmrc" <<EOF
registry=http://localhost:8081/repository/npm-group/
//localhost:8081/repository/npm-group/:_auth=$auth
//localhost:8081/repository/npm-group/:email=jenkins@example.local
fund=false
audit=false
EOF

cd "$tmp"
npm ci --workspace frontend --workspace backend --include-workspace-root --ignore-scripts
```

Expected:

```text
added ... packages
```

No package should be fetched directly from your project workspace; this test proves the dependency installation pattern works through Nexus.

### 5. Check Local Quality Gates

```bash
cd /home/phan-ban-nhat-nam/workspace/coding/nt132-project/attendance

npm run prisma:generate --workspace backend
npm run lint --workspace frontend
npm run build:backend
npm run build:frontend
```

Expected:

- Prisma generation exits successfully.
- Frontend lint exits successfully.
- Backend build exits successfully.
- Frontend build exits successfully.

Warnings are currently expected for frontend lint and Vite chunk size.

### 6. Check Jenkinsfile Parameters

Open the Jenkinsfile and confirm it contains:

```text
NEXUS_NPM_REGISTRY
NEXUS_NPM_AUTH_ENABLED
NEXUS_NPM_CREDENTIALS_ID
```

Also confirm the install stage uses:

```bash
npm ci --workspace frontend --workspace backend --include-workspace-root
```

### 7. Create Jenkins Credentials

If you want to use the included Jenkins lab container, start it first:

```bash
docker compose -f devops/jenkins/docker-compose.jenkins.yml up -d --build
docker compose -f devops/jenkins/docker-compose.jenkins.yml exec jenkins cat /var/jenkins_home/secrets/initialAdminPassword
```

Then open:

```text
http://localhost:8085
```

In Jenkins, go to:

```text
Manage Jenkins -> Credentials -> System -> Global credentials
```

Create:

```text
ID: nexus-npm-credentials
Kind: Username with password
Username: developer-reader
Password: value from devops/nexus/.env
```

If the GitHub repository is private, also create:

```text
ID: github-source-credentials
Kind: SSH username with private key or username/token
```

### 8. Create Jenkins Pipeline Job

Create a Jenkins job:

```text
New Item -> Pipeline
```

Recommended job name:

```text
attendance-phase3-ci
```

Use:

```text
Pipeline script from SCM
SCM: Git
Repository URL: <your GitHub repository URL>
Branch: main or your working branch
Script Path: Jenkinsfile
```

If the repository is private, select `github-source-credentials`.

### 9. Configure Jenkins Parameters

For a Jenkins process running directly on the host:

```text
NEXUS_NPM_REGISTRY=http://localhost:8081/repository/npm-group/
```

For Jenkins running inside Docker Desktop:

```text
NEXUS_NPM_REGISTRY=http://host.docker.internal:8081/repository/npm-group/
```

If Nexus requires npm authentication:

```text
NEXUS_NPM_AUTH_ENABLED=true
NEXUS_NPM_CREDENTIALS_ID=nexus-npm-credentials
```

If anonymous npm reads are allowed:

```text
NEXUS_NPM_AUTH_ENABLED=false
```

### 10. Run Jenkins Build Manually

Click:

```text
Build with Parameters
```

Expected successful stages:

```text
Checkout
Verify Agent Tools
Configure npm Registry
Install Dependencies Through Nexus
Frontend Lint
Backend Build
Frontend Build
```

Expected archived artifacts:

```text
npm-ci.log
prisma-generate.log
frontend-lint.log
backend-build.log
frontend-build.log
```

### 11. Configure GitHub Webhook

In GitHub:

```text
Repository -> Settings -> Webhooks -> Add webhook
```

Use:

```text
Payload URL: http://<jenkins-host>/github-webhook/
Content type: application/json
Events: Just the push event
```

After saving, GitHub should show a successful webhook delivery when Jenkins is reachable.

### 12. Verify Push Trigger

Make a small commit and push to the configured branch:

```bash
git add .
git commit -m "test phase 3 Jenkins trigger"
git push
```

Expected:

- GitHub sends the webhook.
- Jenkins starts the `attendance-phase3-ci` job automatically.
- Pipeline passes the same stages as the manual build.

## Troubleshooting

### Jenkins Cannot Reach Nexus

Symptom:

```text
ECONNREFUSED localhost:8081
```

Cause:

Jenkins is probably running inside Docker, where `localhost` is the Jenkins container.

Fix:

Use:

```text
http://host.docker.internal:8081/repository/npm-group/
```

or attach Jenkins and Nexus to the same Docker network.

### Jenkins Rejects `timestamps()`

Symptom:

```text
Invalid option type "timestamps"
```

Cause:

The Jenkins image does not have the Timestamper plugin installed, so Declarative Pipeline cannot parse the `timestamps()` option in `Jenkinsfile`.

Fix:

- Confirm `devops/jenkins/plugins.txt` contains `timestamper`.
- Rebuild and restart Jenkins:

```bash
docker compose -f devops/jenkins/docker-compose.jenkins.yml up -d --build
```

- Commit and push both `Jenkinsfile` and `devops/jenkins/plugins.txt` to the branch used by the Jenkins job.

### npm Authentication Fails

Symptom:

```text
401 Unauthorized
403 Forbidden
```

Fix:

- Confirm `nexus-npm-credentials` exists in Jenkins.
- Confirm the username/password match `devops/nexus/.env`.
- Set `NEXUS_NPM_AUTH_ENABLED=true`.
- Confirm the Nexus user has read access to `npm-group`.

### Frontend Lint Fails

Run locally:

```bash
cd attendance
npm run lint --workspace frontend
```

If lint exits with errors, fix the errors before rerunning Jenkins. Warnings currently do not fail the build.

### Backend Build Fails

Run locally:

```bash
cd attendance
npm run build:backend
```

Common causes:

- TypeScript errors.
- Missing generated Prisma Client.
- Broken imports.

### Frontend Build Fails

Run locally:

```bash
cd attendance
npm run build:frontend
```

Common causes:

- TypeScript errors.
- Vite configuration errors.
- Missing frontend dependencies.

## Phase 3 Completeness Criteria

Phase 3 is complete when:

- `Jenkinsfile` exists at the project root.
- Jenkins setup notes exist in `devops/jenkins/README.md`.
- Frontend ESLint can run.
- Local `npm ci` through Nexus `npm-group` succeeds.
- Prisma Client generation succeeds.
- Frontend lint exits successfully.
- Backend build exits successfully.
- Frontend build exits successfully.
- Jenkins can run the pipeline manually.
- Jenkins archives the CI logs.
- A GitHub push can trigger Jenkins automatically through webhook.

## Current Status

Implemented and validated locally:

- Root Jenkinsfile.
- Jenkins setup documentation.
- Nexus npm registry configuration in Jenkinsfile.
- Optional Nexus npm authentication support.
- Frontend ESLint toolchain.
- Temporary npm install through Nexus `npm-group`.
- Prisma Client generation.
- Frontend lint with 0 errors and 9 warnings.
- Backend TypeScript build.
- Frontend TypeScript/Vite build.

Needs to be completed in the Jenkins UI:

- Create Jenkins pipeline job.
- Add Jenkins credentials.
- Configure GitHub webhook.
- Run and confirm a Jenkins manual build.
- Push to GitHub and confirm automatic webhook-triggered build.
