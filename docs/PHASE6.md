# Phase 6 Completion Summary and Verification Guide

This document summarizes Phase 6 of the NT132 DevOps system: GitOps delivery with Argo CD.

## Phase 6 Objective

Phase 6 separates build and deployment responsibility. Jenkins builds, scans, pushes, and approves images. Jenkins then updates the GitOps Helm values file in Git. Argo CD watches that Git state and synchronizes Kubernetes.

Jenkins does not deploy directly to Kubernetes.

## Files Added or Changed

Added:

- `devops/kubernetes/attendance/values.gitops.yaml`
- `devops/argocd/attendance-application.yaml`
- `devops/argocd/README.md`
- `docs/PHASE6.md`

Changed:

- `Jenkinsfile`

## Architecture and Design Decisions

### GitOps Source of Truth

The existing Phase 5 Helm chart remains the deployment package:

```text
devops/kubernetes/attendance
```

Argo CD uses this GitOps values file:

```text
devops/kubernetes/attendance/values.gitops.yaml
```

The values file keeps the fields Jenkins must update simple and predictable:

```yaml
backend:
  image:
    repository: host.docker.internal:8082/attendance/backend
    tag: build-11

frontend:
  image:
    repository: host.docker.internal:8082/attendance/frontend
    tag: build-11
```

For the current Minikube lab, `host.docker.internal:8082` is used because the Minikube node can resolve it and Nexus returns `401 Unauthorized` for `/v2/`, proving the registry is reachable.

### Argo CD Application

The Argo CD Application is:

```text
devops/argocd/attendance-application.yaml
```

It points to:

| Field | Value |
| --- | --- |
| Repository | `git@github.com:nhnamp/devops-system.git` |
| Target revision | `main` |
| Chart path | `devops/kubernetes/attendance` |
| Helm values | `values.gitops.yaml` |
| Destination namespace | `attendance` |
| Sync mode | Manual by default |

Manual sync is the safer first Phase 6 mode. After stable validation, automatic sync can be enabled by adding:

```yaml
syncPolicy:
  automated:
    prune: false
    selfHeal: true
```

### Jenkins GitOps Update

The Jenkinsfile now includes an optional stage:

```text
Update GitOps Image Tags
```

The stage runs only when:

```text
ENABLE_GITOPS_UPDATE=true
SKIP_TRIVY_IMAGE_SCAN=false
```

It runs after images are pushed and scanned. It clones the GitOps repository, updates `values.gitops.yaml`, commits the new image tag, and pushes to Git.

Jenkins updates:

- `backend.image.repository`
- `backend.image.tag`
- `frontend.image.repository`
- `frontend.image.tag`

It uses the same build tag for both images:

```text
build-<Jenkins build number>
```

## Jenkins Parameters

| Parameter | Default | Purpose |
| --- | --- | --- |
| `ENABLE_GITOPS_UPDATE` | `false` | Enables the GitOps commit stage after image scans pass. |
| `GITOPS_REPO_URL` | `https://github.com/nhnamp/devops-system.git` | HTTPS repository URL Jenkins can clone and push to. |
| `GITOPS_BRANCH` | `main` | Branch containing the GitOps Helm values. |
| `GITOPS_VALUES_FILE` | `devops/kubernetes/attendance/values.gitops.yaml` | Values file Jenkins updates. |
| `GITOPS_IMAGE_REGISTRY` | `host.docker.internal:8082` | Registry host Kubernetes nodes use for image pulls. |
| `GITOPS_CREDENTIALS_ID` | `gitops-repo-credentials` | Jenkins username/password credential with push access. |
| `GITOPS_COMMIT_USER_NAME` | `jenkins` | Git commit author name. |
| `GITOPS_COMMIT_USER_EMAIL` | `jenkins@example.local` | Git commit author email. |

Create this Jenkins credential:

| ID | Kind | Username | Password |
| --- | --- | --- | --- |
| `gitops-repo-credentials` | Username with password | GitHub username | GitHub token with repository push permission |

The Jenkins GitOps stage intentionally requires an HTTP(S) Git URL because it uses username/password credentials. Use a GitHub token, not an SSH-only URL, for `GITOPS_REPO_URL`.

## Argo CD Setup Instructions

Run commands from the repository root.

### 1. Install Argo CD

```bash
kubectl create namespace argocd
kubectl apply --server-side --force-conflicts -n argocd \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
```

Server-side apply avoids oversized client-side apply annotations on Argo CD CRDs. `--force-conflicts` is included so reruns can recover from a partial earlier apply.

Wait for Argo CD:

```bash
kubectl -n argocd rollout status deployment/argocd-server
kubectl -n argocd rollout status deployment/argocd-repo-server
kubectl -n argocd rollout status statefulset/argocd-application-controller
```

Expected:

- Argo CD server, repo server, and application controller become ready.

### 2. Access the Argo CD UI

```bash
kubectl -n argocd port-forward svc/argocd-server 8088:443
```

Open:

```text
https://localhost:8088
```

Read the initial password:

```bash
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d
```

Login:

```text
Username: admin
Password: value from argocd-initial-admin-secret
```

### 3. Configure Repository Access

For a private repository, add repository credentials in Argo CD.

SSH example:

```bash
argocd repo add git@github.com:nhnamp/devops-system.git \
  --ssh-private-key-path ~/.ssh/id_ed25519
```

HTTPS token example:

```bash
argocd repo add https://github.com/nhnamp/devops-system.git \
  --username <github-user> \
  --password <github-token>
```

Expected:

- Argo CD can connect to the repository.

### 4. Confirm Phase 5 Prerequisites

```bash
kubectl get namespace attendance
kubectl -n attendance get secret nexus-regcred
kubectl -n attendance get secret attendance-backend-secret
```

Expected:

- Namespace exists.
- Nexus pull secret exists.
- Backend runtime secret exists.

### 5. Apply Argo CD Application

```bash
kubectl apply -f devops/argocd/attendance-application.yaml
```

Check:

```bash
kubectl -n argocd get application attendance
```

Expected:

- Application exists.
- Initial status may be `OutOfSync` until manually synced.

### 6. Sync Application

From CLI:

```bash
argocd app sync attendance
argocd app wait attendance --health --sync
```

Or use the Argo CD UI and click:

```text
SYNC
```

Expected:

- Argo CD syncs the Phase 5 Helm chart.
- Backend and frontend remain healthy.

## Jenkins GitOps Validation

After a successful Phase 4 build and scan, run Jenkins with:

```text
ENABLE_GITOPS_UPDATE=true
SKIP_TRIVY_IMAGE_SCAN=false
GITOPS_REPO_URL=https://github.com/nhnamp/devops-system.git
GITOPS_BRANCH=main
GITOPS_VALUES_FILE=devops/kubernetes/attendance/values.gitops.yaml
GITOPS_IMAGE_REGISTRY=host.docker.internal:8082
GITOPS_CREDENTIALS_ID=gitops-repo-credentials
```

Expected Jenkins result:

- Images are built, pushed, and scanned.
- `Update GitOps Image Tags` updates `values.gitops.yaml`.
- Jenkins commits and pushes a message like:

```text
chore(gitops): deploy attendance build-12
```

Expected Git result:

```yaml
backend:
  image:
    repository: host.docker.internal:8082/attendance/backend
    tag: build-12

frontend:
  image:
    repository: host.docker.internal:8082/attendance/frontend
    tag: build-12
```

Expected Argo CD result:

- Application becomes `OutOfSync` after the Git commit.
- Manual sync deploys the new tag.
- New backend and frontend pods pull from Nexus.

## Rollback Procedure

Rollback is done by Git, not by direct Kubernetes commands.

Option 1: revert the GitOps commit:

```bash
git revert <gitops-image-tag-commit>
git push origin main
```

Option 2: manually edit `values.gitops.yaml` back to a previous known-good tag:

```yaml
backend:
  image:
    tag: build-11

frontend:
  image:
    tag: build-11
```

Then commit and push:

```bash
git add devops/kubernetes/attendance/values.gitops.yaml
git commit -m "chore(gitops): rollback attendance to build-11"
git push origin main
```

Expected:

- Argo CD detects the Git change.
- Sync returns Kubernetes to the previous image tag.
- Deployment rolls using Phase 5 rolling update settings.

## Manual Test Cases

| Test | Procedure | Expected result |
| --- | --- | --- |
| Argo CD installed | `kubectl -n argocd get pods` | Argo CD pods are Running. |
| App manifest valid | `kubectl apply --dry-run=client -f devops/argocd/attendance-application.yaml` | Manifest validates locally. |
| GitOps values render | `helm template attendance devops/kubernetes/attendance --namespace attendance -f devops/kubernetes/attendance/values.gitops.yaml` | Rendered images use GitOps repository and tag values. |
| Argo app created | `kubectl -n argocd get application attendance` | Application exists. |
| Manual sync | `argocd app sync attendance` | Application becomes Synced and Healthy. |
| Jenkins GitOps update | Run Jenkins with `ENABLE_GITOPS_UPDATE=true`. | `values.gitops.yaml` is committed with the new build tag. |
| New image deploy | Sync Argo CD after Jenkins commit. | New pods use the new `build-<number>` tag. |
| Rollback | Revert GitOps commit and sync. | Pods return to the previous known-good image tag. |

## Troubleshooting

### Argo CD Cannot Access Repository

Check repository credentials in Argo CD. For private repositories, configure SSH key or HTTPS token credentials before applying or syncing the Application.

### Application Is OutOfSync

This is expected after Jenkins pushes a GitOps tag update while manual sync is enabled. Review the diff, then sync through Argo CD.

### Jenkins GitOps Stage Fails

Common causes:

- `ENABLE_GITOPS_UPDATE=false`.
- `SKIP_TRIVY_IMAGE_SCAN=true`; GitOps updates are intentionally skipped when image scanning is skipped.
- `GITOPS_REPO_URL` is an SSH URL instead of HTTP(S).
- `gitops-repo-credentials` is missing or lacks push permission.
- `GITOPS_VALUES_FILE` path is wrong.
- Branch protection prevents Jenkins from pushing directly.

### Argo CD Sync Fails Because Secrets Are Missing

Phase 6 does not store real Kubernetes secrets in Git. Create the Phase 5 secrets before syncing:

```bash
kubectl -n attendance get secret nexus-regcred attendance-backend-secret
```

### ImagePullBackOff After Sync

Check:

```bash
kubectl -n attendance describe pod <pod-name>
```

Common causes:

- GitOps values point to an image tag that Jenkins did not push.
- `GITOPS_IMAGE_REGISTRY` is not reachable from Kubernetes nodes.
- `nexus-regcred` uses a different Docker server than the image repository host.
