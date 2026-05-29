# Argo CD GitOps Setup for Attendance

Phase 6 uses Argo CD to deploy the Phase 5 Helm chart from Git. Jenkins only updates `values.gitops.yaml`; Argo CD performs the cluster synchronization.

## Install Argo CD

```bash
kubectl create namespace argocd
kubectl apply --server-side --force-conflicts -n argocd \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl -n argocd rollout status deployment/argocd-server
kubectl -n argocd rollout status deployment/argocd-repo-server
kubectl -n argocd rollout status statefulset/argocd-application-controller
```

Server-side apply avoids oversized client-side apply annotations on Argo CD CRDs. `--force-conflicts` is useful when a previous partial client-side apply already created some resources.

Expose the UI locally:

```bash
kubectl -n argocd port-forward svc/argocd-server 8088:443
```

Read the initial admin password:

```bash
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d
```

## Configure Repository Access

The Application manifest points to:

```text
git@github.com:nhnamp/devops-system.git
```

If the repository is private, add repository credentials in Argo CD before applying the Application. Use the UI or CLI.

CLI example:

```bash
argocd repo add git@github.com:nhnamp/devops-system.git \
  --ssh-private-key-path ~/.ssh/id_ed25519
```

For HTTPS token access:

```bash
argocd repo add https://github.com/nhnamp/devops-system.git \
  --username <github-user> \
  --password <github-token>
```

## Apply the Attendance Application

Make sure Phase 5 prerequisites already exist:

- Namespace: `attendance`
- Docker registry secret: `nexus-regcred`
- Backend secret: `attendance-backend-secret`
- Nexus images referenced by `values.gitops.yaml`

Then apply:

```bash
kubectl apply -f devops/argocd/attendance-application.yaml
```

Check:

```bash
kubectl -n argocd get application attendance
```

The default sync policy is manual. Sync from the Argo CD UI or CLI after reviewing the desired state:

```bash
argocd app sync attendance
argocd app wait attendance --health --sync
```

## GitOps Values

Argo CD uses:

```text
devops/kubernetes/attendance/values.gitops.yaml
```

Jenkins updates only these fields after a successful build, push, and image scan:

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
