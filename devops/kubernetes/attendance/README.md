# Attendance Kubernetes Helm Chart

This chart deploys the attendance frontend and backend from Nexus-hosted images.

The chart expects these secrets to exist before install:

- `nexus-regcred`: Docker registry credentials for Nexus `docker-hosted`.
- `attendance-backend-secret`: backend runtime secrets and PostgreSQL connection strings.

```bash
kubectl create namespace attendance

kubectl -n attendance create secret docker-registry nexus-regcred \
  --docker-server=nexus.local:8082 \
  --docker-username=k8s-puller \
  --docker-password='<nexus-k8s-password>'

kubectl -n attendance create secret generic attendance-backend-secret \
  --from-literal=DATABASE_URL='postgresql://attendance:<password>@<postgres-host>:5432/attendance?schema=public' \
  --from-literal=DIRECT_URL='postgresql://attendance:<password>@<postgres-host>:5432/attendance?schema=public' \
  --from-literal=JWT_SECRET='<strong-jwt-secret>' \
  --from-literal=GEMINI_API_KEY='<gemini-api-key-or-empty>'

helm upgrade --install attendance devops/kubernetes/attendance \
  --namespace attendance \
  --values devops/kubernetes/attendance/values.local-example.yaml \
  --set backend.image.tag=build-42 \
  --set frontend.image.tag=build-42
```

For Minikube with the Docker driver, `host.docker.internal:8082` is the expected Nexus registry host when this command succeeds inside Minikube:

```bash
minikube ssh -- curl -I http://host.docker.internal:8082/v2/
```

An HTTP `401` response means the registry is reachable and requires authentication.
