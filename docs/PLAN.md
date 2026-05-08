# NT132 DevOps System Plan for Attendance

## 1. Deployment Architecture

The DevOps system deploys the `attendance` application through a complete CI/CD workflow centered on Sonatype Nexus Repository. Nexus acts as the internal artifact and dependency hub so Jenkins, Docker, Kubernetes, and security tools do not depend directly on public registries during every build and deployment.

The target application is a web-based attendance and exam generation system. The checked source code contains a React/Vite frontend and an Express.js/TypeScript backend using Socket.IO, Prisma, and PostgreSQL. The DevOps workflow therefore builds and deploys two application services: `attendance/frontend` and `attendance/backend`.

### Overall Workflow

```text
Developer
  -> GitHub Repository
  -> GitHub Webhook
  -> Jenkins Pipeline
  -> Nexus npm-group for dependency installation
  -> Lint, build, test, and security scanning
  -> Docker image build for frontend and backend
  -> Nexus docker-proxy for base image caching
  -> Nexus docker-hosted for private application images
  -> Trivy image scan from Nexus
  -> GitOps manifest or Helm values update
  -> Argo CD synchronization
  -> Kubernetes deployment
  -> Prometheus, Grafana, and Alertmanager monitoring
```

### Architecture Details

1. Developers push source code to GitHub.
2. GitHub sends a webhook event to Jenkins.
3. Jenkins checks out the source code and configures npm to use Nexus `npm-group`.
4. Jenkins installs frontend and backend dependencies through Nexus instead of directly from `registry.npmjs.org`.
5. Jenkins runs linting, TypeScript builds, tests, Semgrep source scanning, Gitleaks secret scanning, and Trivy dependency scanning.
6. Jenkins builds separate Docker images for the frontend and backend.
7. Docker base images such as `node`, `nginx`, or `alpine` are pulled through Nexus `docker-proxy`.
8. Jenkins pushes the built application images to Nexus `docker-hosted`.
9. Trivy scans the exact images stored in the Nexus private registry.
10. If all quality and security gates pass, Jenkins updates image tags in Helm values or Kubernetes manifests in a GitOps repository.
11. Argo CD detects the GitOps change and synchronizes the desired state to Kubernetes.
12. Kubernetes pulls private images from Nexus using the `nexus-regcred` image pull secret.
13. Kubernetes performs rolling updates with readiness and liveness probes.
14. Prometheus, Grafana, and Alertmanager monitor the application, Kubernetes cluster, Jenkins, Argo CD, and Nexus Repository.

### Nexus Repository Design

| Repository | Type | Format | Purpose |
| --- | --- | --- | --- |
| `npm-proxy` | Proxy | npm | Cache packages from the public npm registry. |
| `npm-hosted` | Hosted | npm | Store private internal npm packages if needed later. |
| `npm-group` | Group | npm | Single npm endpoint used by Jenkins and developers. |
| `docker-proxy` | Proxy | Docker | Cache DockerHub base image layers. |
| `docker-hosted` | Hosted | Docker | Store private frontend and backend application images. |
| `docker-group` | Group | Docker | Optional single Docker pull endpoint for proxy and hosted images. |
| `raw-hosted` | Hosted | Raw | Store scan reports, SBOM files, build reports, and release evidence. |

## 2. Tech Stack

| Layer | Tools and Technologies |
| --- | --- |
| Frontend application | React, Vite, TypeScript, Tailwind CSS, Socket.IO Client |
| Backend application | Node.js, Express.js, TypeScript, Socket.IO, Prisma |
| Database | PostgreSQL |
| Source control | GitHub |
| CI/CD automation | Jenkins, Argo CD |
| Artifact and registry management | Sonatype Nexus Repository |
| Dependency management | npm, Nexus `npm-group`, Nexus `npm-proxy` |
| Containerization | Docker |
| Deployment platform | Kubernetes, Helm or Kubernetes manifests |
| Security scanning | Semgrep, Gitleaks, Trivy, SBOM reports |
| Monitoring and alerting | Prometheus, Grafana, Alertmanager, Node Exporter, kube-state-metrics |

## 3. Features and Use Cases

### Feature 1: CI with Nexus Dependency Management

This feature ensures every source code change is checked automatically before it can become a deployable build. Jenkins uses Nexus as the npm dependency gateway, so the frontend and backend install packages through `npm-group` instead of directly from the public npm registry.

The first build downloads dependencies through Nexus and caches them in `npm-proxy`. Later builds reuse cached packages, improving speed and reducing the risk of failure caused by unstable internet access or public registry downtime.

**Use Case 1: Automatic code quality validation**

When a developer pushes code to GitHub, a webhook triggers Jenkins. Jenkins checks out the repository, configures `.npmrc` to use Nexus `npm-group`, installs dependencies, and runs linting, TypeScript builds, and automated tests for the frontend and backend. If any quality check fails, the pipeline stops before Docker images are created.

**Use Case 2: Stable dependency installation through Nexus cache**

When the public npm registry is slow, rate-limited, or temporarily unavailable, Jenkins can still install previously cached packages from Nexus. This keeps common CI builds stable and gives the team better visibility into which dependencies are used by the project.

### Feature 2: DevSecOps Scanning

This feature adds security gates across source code, secrets, dependencies, Docker images, and stored release evidence. Security checks happen before deployment so unsafe code or vulnerable images do not reach Kubernetes.

Semgrep checks the source code for insecure patterns, Gitleaks detects leaked credentials, and Trivy scans dependencies and container images. Scan reports and SBOM files can be stored in Nexus `raw-hosted` for auditing and release traceability.

**Use Case 1: Detect source, secret, and dependency risks before build**

During the Jenkins pipeline, Semgrep scans the Express/TypeScript backend and React frontend for insecure code patterns, Gitleaks checks for leaked API keys, JWT secrets, database URLs, and tokens, and Trivy checks dependency vulnerabilities. If secrets or critical vulnerabilities are found, Jenkins marks the build as failed.

**Use Case 2: Allow only scanned images to be deployed**

After Jenkins pushes frontend and backend images to Nexus `docker-hosted`, Trivy scans those exact images from the private registry. Jenkins updates the GitOps deployment manifests only when the image scan passes the configured severity threshold.

### Feature 3: Docker Build and Private Artifact Registry

This feature replaces direct DockerHub usage with a private Nexus-based registry workflow. Jenkins pulls base image layers through `docker-proxy` and pushes internal application images to `docker-hosted`.

The system uses clear image names and tags so every deployment can be traced to a Jenkins build, Git commit, or release version. Old image tags remain available in Nexus, making rollback faster and safer.

**Use Case 1: Build and push private frontend/backend images**

When a change passes CI and security checks, Jenkins builds Docker images for the React/Vite frontend and Express backend. The images are tagged and pushed to Nexus `docker-hosted` instead of DockerHub, keeping internal application artifacts under team-controlled infrastructure.

**Use Case 2: Trace and roll back releases with versioned images**

Each image receives tags such as `build-<jenkins-build-number>`, `<git-commit-sha>`, and optional semantic release tags like `v1.0.0`. If a release fails in Kubernetes, the team can roll back by changing the GitOps image tag to a previous known-good image already stored in Nexus.

### Feature 4: GitOps Continuous Delivery to Kubernetes

This feature separates build responsibility from deployment responsibility. Jenkins builds, scans, pushes images, and updates GitOps configuration. Argo CD performs the Kubernetes synchronization from Git.

Kubernetes deployments point to the Nexus private registry and use `imagePullSecrets` to authenticate. Rolling updates, readiness probes, and liveness probes reduce downtime and help Kubernetes recover unhealthy pods.

**Use Case 1: Automatically deploy approved images from Nexus**

After Jenkins successfully builds, pushes, and scans a new image, it updates the frontend and backend image tags in Helm values or Kubernetes manifests. Argo CD detects the Git commit, syncs the desired state, and Kubernetes pulls the approved images from Nexus using `nexus-regcred`.

**Use Case 2: Reduce deployment failure impact**

During a rolling update, Kubernetes sends traffic to new pods only after readiness probes pass. If a backend pod becomes unhealthy or the app stops responding, liveness probes restart it automatically. If the new version is bad, the team rolls back by restoring the previous image tag in GitOps.

### Feature 5: Observability and Alerting

This feature monitors not only the application and Kubernetes cluster but also the DevOps supply chain. Nexus is treated as a critical system because Jenkins depends on it for dependencies and image pushes, and Kubernetes depends on it for image pulls.

Prometheus collects infrastructure and application metrics, Grafana displays dashboards, and Alertmanager sends notifications through channels such as Slack, email, or Telegram.

**Use Case 1: Monitor application, cluster, and pipeline health**

Prometheus collects CPU, RAM, disk, network, pod restart counts, deployment health, Jenkins build duration, Argo CD sync status, and application availability. Grafana dashboards show whether the attendance frontend, backend API, PostgreSQL database, and Kubernetes workloads are healthy.

**Use Case 2: Alert before failures affect delivery**

Alertmanager sends notifications when pods crash, nodes are overloaded, Nexus is unavailable, Nexus disk usage is high, Jenkins builds repeatedly fail, Argo CD is out of sync, or Kubernetes enters `ImagePullBackOff` because it cannot pull an image from Nexus.

## 4. Interface and Naming Conventions

### Docker Image Names

```text
nexus.local:8082/attendance/frontend:<tag>
nexus.local:8082/attendance/backend:<tag>
```

### Recommended Tags

```text
frontend:build-<jenkins-build-number>
frontend:<git-commit-sha>
frontend:v1.0.0

backend:build-<jenkins-build-number>
backend:<git-commit-sha>
backend:v1.0.0
```

The system should not rely only on the `latest` tag. Build-number tags help Jenkins traceability, commit SHA tags connect images to source code, and semantic version tags are useful for formal releases.

### Kubernetes Image Pull Secret

```text
nexus-regcred
```

This secret stores Nexus Docker registry credentials. Kubernetes deployments for the frontend and backend should reference it through `imagePullSecrets`.

### Helm Values or Manifest Fields

```yaml
frontend:
  image:
    repository: nexus.local:8082/attendance/frontend
    tag: build-42

backend:
  image:
    repository: nexus.local:8082/attendance/backend
    tag: build-42

imagePullSecrets:
  - name: nexus-regcred
```

## 5. Expected Benefits

- Faster dependency installation because npm packages and Docker layers are cached in Nexus.
- More stable builds because Jenkins depends less on public registry availability.
- Stronger artifact control because internal Docker images are stored in a private registry.
- Better security because source code, secrets, dependencies, and deployed images are scanned.
- Easier rollback because previous Docker images remain versioned in Nexus.
- Better operational visibility because the app, Kubernetes, Jenkins, Argo CD, and Nexus are monitored together.
