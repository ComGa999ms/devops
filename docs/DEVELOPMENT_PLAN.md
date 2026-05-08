# Development Plan for the NT132 DevOps System

## 1. Goal and Delivery Strategy

This development plan turns the architecture in `PLAN.md` into an implementation roadmap. The system will deploy the `attendance` application through a complete DevOps workflow using Jenkins, Sonatype Nexus Repository, Docker, Kubernetes, Argo CD, Prometheus, Grafana, and Alertmanager.

The work is divided into phases so each layer can be built, tested, and demonstrated independently before the next layer depends on it.

```text
Phase 0: Prepare environment and baseline
Phase 1: Containerize the attendance application
Phase 2: Install and configure Sonatype Nexus Repository
Phase 3: Build Jenkins CI with dependency caching and quality checks
Phase 4: Add DevSecOps scanning and private image publishing
Phase 5: Create Kubernetes deployment manifests or Helm chart
Phase 6: Implement GitOps delivery with Argo CD
Phase 7: Add observability and alerting
Phase 8: Final validation, documentation, and demo scenarios
```

## 2. Phase 0: Environment Preparation and Baseline

### Objective

Prepare the local or lab infrastructure and confirm that the `attendance` application can build before DevOps automation is added.

### Main Tasks

1. Confirm the application structure:
   - Frontend: `attendance/frontend`
   - Backend: `attendance/backend`
   - Database: PostgreSQL through Prisma
2. Define the target environment:
   - One Kubernetes cluster for deployment.
   - One Jenkins server for CI/CD.
   - One Nexus Repository instance for npm and Docker artifacts.
   - One GitHub repository for source code.
   - One GitOps repository or GitOps directory for Kubernetes manifests.
3. Prepare required tools:
   - Docker
   - kubectl
   - Helm
   - Jenkins
   - Sonatype Nexus Repository
   - Argo CD CLI or UI access
   - Trivy
   - Semgrep
   - Gitleaks
4. Verify the application builds manually:
   - Install root, frontend, and backend dependencies.
   - Run frontend TypeScript/Vite build.
   - Run backend TypeScript build.
   - Confirm backend health endpoint: `/api/health`.
5. Decide environment values:
   - `DATABASE_URL`
   - `DIRECT_URL`
   - `JWT_SECRET`
   - `FRONTEND_URL`
   - `GEMINI_API_KEY`

### Deliverables

- Environment checklist.
- Confirmed application build commands.
- Initial `.env.example` values for frontend/backend if missing.
- List of required credentials and secrets.

### Acceptance Criteria

- Frontend and backend can build outside Jenkins.
- PostgreSQL connection settings are known.
- Required DevOps tools are installed or available.
- The team knows where GitOps manifests will be stored.

## 3. Phase 1: Containerize the Attendance Application

### Objective

Create Docker images for the frontend and backend so the application can run consistently in Jenkins and Kubernetes.

### Main Tasks

1. Create a backend Dockerfile:
   - Use a Node.js base image.
   - Install backend dependencies.
   - Generate Prisma client.
   - Build TypeScript into `dist`.
   - Start the service with `npm run start`.
   - Expose port `5000`.
2. Create a frontend Dockerfile:
   - Use a Node.js build stage for Vite.
   - Build static frontend assets.
   - Serve production files with Nginx or another lightweight web server.
   - Expose port `80`.
3. Add `.dockerignore` files:
   - Exclude `node_modules`.
   - Exclude build output.
   - Exclude local environment files.
4. Create a local Docker Compose file for validation if helpful:
   - Frontend container.
   - Backend container.
   - PostgreSQL container.
5. Validate local container behavior:
   - Frontend can load in the browser.
   - Backend returns healthy response at `/api/health`.
   - Backend can connect to PostgreSQL.
   - Frontend can call backend API.

### Deliverables

- `attendance/backend/Dockerfile`
- `attendance/frontend/Dockerfile`
- Docker ignore files.
- Optional local compose file for development validation.

### Acceptance Criteria

- `attendance/backend` image builds successfully.
- `attendance/frontend` image builds successfully.
- Both containers can run locally.
- Backend health check responds successfully.
- Frontend can communicate with backend using environment configuration.

## 4. Phase 2: Install and Configure Sonatype Nexus Repository

### Objective

Set up Nexus as the central dependency and artifact registry for npm packages, Docker images, base image caching, and optional release evidence.

### Main Tasks

1. Deploy Nexus Repository:
   - Run Nexus by Docker, VM, or Kubernetes.
   - Allocate persistent storage.
   - Configure administrator credentials.
2. Create npm repositories:
   - `npm-proxy`: proxy for the public npm registry.
   - `npm-hosted`: hosted repository for private npm packages if needed.
   - `npm-group`: group endpoint used by Jenkins and developers.
3. Create Docker repositories:
   - `docker-proxy`: proxy cache for DockerHub base images.
   - `docker-hosted`: private registry for application images.
   - `docker-group`: optional combined pull endpoint.
4. Create raw repository:
   - `raw-hosted`: storage for reports, SBOM files, and release evidence.
5. Configure Nexus access control:
   - Jenkins account can pull npm packages and push Docker images.
   - Kubernetes account can pull Docker images.
   - Developers may have read-only access where appropriate.
6. Configure Docker registry access:
   - Choose ports or reverse proxy routes for Docker repositories.
   - Enable HTTP only for lab use or HTTPS for production-like setup.
7. Test Nexus manually:
   - Install npm packages through `npm-group`.
   - Pull a Docker base image through `docker-proxy`.
   - Push a test image to `docker-hosted`.
   - Pull the test image back from `docker-hosted`.

### Deliverables

- Working Nexus Repository instance.
- Created Nexus repositories:
  - `npm-proxy`
  - `npm-hosted`
  - `npm-group`
  - `docker-proxy`
  - `docker-hosted`
  - `docker-group`
  - `raw-hosted`
- Jenkins and Kubernetes service accounts.
- Documented Nexus endpoints.

### Acceptance Criteria

- npm dependencies can be installed from Nexus `npm-group`.
- Docker base images can be pulled through Nexus `docker-proxy`.
- Application images can be pushed to Nexus `docker-hosted`.
- Credentials are separated by responsibility: push for Jenkins, pull for Kubernetes.

## 5. Phase 3: Jenkins CI with Nexus Dependency Caching

### Objective

Build the first Jenkins pipeline that automatically validates source code and installs dependencies through Nexus.

### Main Tasks

1. Install and configure Jenkins:
   - Install required plugins for GitHub, pipeline, Docker, credentials, and notifications.
   - Configure Jenkins agent with Node.js, npm, Docker CLI, and security tools.
2. Add Jenkins credentials:
   - GitHub token or SSH key.
   - Nexus npm credentials if required.
   - Nexus Docker credentials.
   - GitOps repository credentials.
3. Create a `Jenkinsfile`:
   - Checkout source code.
   - Set npm registry to Nexus `npm-group`.
   - Install frontend dependencies.
   - Install backend dependencies.
   - Run frontend lint and build.
   - Run backend TypeScript build.
4. Add CI quality gates:
   - Fail pipeline if dependency install fails.
   - Fail pipeline if frontend build fails.
   - Fail pipeline if backend build fails.
   - Archive build logs if useful.
5. Connect GitHub webhook:
   - Trigger Jenkins on push.
   - Optionally trigger pull request validation.

### Deliverables

- Jenkins server connected to GitHub.
- `Jenkinsfile` with initial CI stages.
- Jenkins credentials configured securely.
- npm registry configured to use Nexus.

### Acceptance Criteria

- A GitHub push triggers Jenkins automatically.
- Jenkins installs dependencies through Nexus `npm-group`.
- Frontend and backend builds run in Jenkins.
- Failed builds stop the pipeline before Docker publishing.

## 6. Phase 4: DevSecOps Scanning and Private Image Publishing

### Objective

Extend Jenkins so only scanned and approved Docker images are pushed forward into the deployment workflow.

### Main Tasks

1. Add source and secret scanning:
   - Run Semgrep against frontend and backend code.
   - Run Gitleaks against the repository.
   - Fail the build for leaked secrets or high-risk source findings.
2. Add dependency scanning:
   - Run Trivy filesystem or dependency scans.
   - Store reports as Jenkins artifacts.
   - Optionally upload reports to Nexus `raw-hosted`.
3. Add Docker build stages:
   - Build `attendance/frontend`.
   - Build `attendance/backend`.
   - Pull base image layers through Nexus `docker-proxy` where possible.
4. Add image tagging:
   - `build-<jenkins-build-number>`
   - `<git-commit-sha>`
   - optional semantic release tag such as `v1.0.0`
5. Push images to Nexus:
   - `nexus.local:8082/attendance/frontend:<tag>`
   - `nexus.local:8082/attendance/backend:<tag>`
6. Scan pushed images:
   - Run Trivy image scan from Nexus `docker-hosted`.
   - Fail the pipeline when critical findings exceed the configured threshold.
7. Store release evidence:
   - Semgrep report.
   - Gitleaks report.
   - Trivy dependency report.
   - Trivy image report.
   - SBOM file if generated.

### Deliverables

- Jenkins DevSecOps stages.
- Private Docker images in Nexus.
- Security reports stored in Jenkins and optionally Nexus `raw-hosted`.
- Clear image tagging policy.

### Acceptance Criteria

- Semgrep, Gitleaks, and Trivy run in the pipeline.
- Images are pushed only after quality checks pass.
- Trivy scans images from the Nexus registry.
- Unsafe builds do not update deployment manifests.
- Nexus contains versioned frontend and backend images.

## 7. Phase 5: Kubernetes Manifests or Helm Chart

### Objective

Define the Kubernetes resources required to run the attendance application from Nexus-hosted images.

### Main Tasks

1. Choose packaging format:
   - Use Helm chart for cleaner values management.
   - Or use plain Kubernetes manifests for a simpler first version.
2. Create namespace:
   - Example: `attendance`.
3. Create backend resources:
   - Deployment.
   - Service.
   - ConfigMap for non-secret environment variables.
   - Secret references for `DATABASE_URL`, `DIRECT_URL`, `JWT_SECRET`, and `GEMINI_API_KEY`.
   - Readiness and liveness probes using `/api/health`.
4. Create frontend resources:
   - Deployment.
   - Service.
   - Ingress if external access is needed.
   - Runtime API URL configuration if required.
5. Create PostgreSQL deployment plan:
   - Use an external PostgreSQL database for production-like setup.
   - Or deploy PostgreSQL in Kubernetes for lab/demo use.
   - Configure persistent volume if PostgreSQL runs inside the cluster.
6. Create image pull secret:
   - `nexus-regcred`
   - Reference it from frontend and backend workloads.
7. Add rollout strategy:
   - Rolling update.
   - Reasonable resource requests and limits.
   - Health probes.
8. Test manual deployment:
   - Apply manifests or install Helm chart.
   - Confirm pods become ready.
   - Confirm frontend reaches backend.
   - Confirm backend reaches PostgreSQL.

### Deliverables

- Helm chart or Kubernetes manifest directory.
- Kubernetes namespace configuration.
- Frontend and backend workload definitions.
- Secret and ConfigMap templates.
- `nexus-regcred` creation instructions.

### Acceptance Criteria

- Kubernetes can pull images from Nexus.
- Frontend and backend pods run successfully.
- Backend health probe passes.
- Application can connect to PostgreSQL.
- A rolling update can replace pods without full downtime.

## 8. Phase 6: GitOps Delivery with Argo CD

### Objective

Use Git as the source of truth for Kubernetes deployments and let Argo CD synchronize approved changes to the cluster.

### Main Tasks

1. Install Argo CD:
   - Deploy Argo CD into the Kubernetes cluster.
   - Expose Argo CD UI if needed.
   - Configure repository access.
2. Prepare GitOps repository or directory:
   - Store Helm chart values or Kubernetes manifests.
   - Keep image repository and tag fields easy for Jenkins to update.
3. Create Argo CD application:
   - Source: GitOps repository/path.
   - Destination: Kubernetes cluster and namespace.
   - Sync policy: manual first, then automatic if stable.
4. Update Jenkins pipeline:
   - After images pass scanning, update image tags in GitOps config.
   - Commit and push the GitOps change.
   - Do not run direct `kubectl apply` from Jenkins.
5. Validate deployment:
   - Jenkins pushes a new image.
   - Jenkins updates GitOps config.
   - Argo CD detects the commit.
   - Argo CD syncs Kubernetes state.
   - New pods pull images from Nexus.
6. Validate rollback:
   - Revert GitOps image tag to the previous build.
   - Argo CD syncs the rollback.
   - Kubernetes returns to the previous known-good image.

### Deliverables

- Argo CD installed and connected to the GitOps repository.
- Argo CD application for the attendance system.
- Jenkins stage that updates GitOps image tags.
- Documented rollback procedure.

### Acceptance Criteria

- Jenkins does not deploy directly to Kubernetes.
- Argo CD controls Kubernetes synchronization.
- New images deploy after GitOps tag updates.
- Rollback works by reverting the image tag in Git.

## 9. Phase 7: Observability and Alerting

### Objective

Monitor the application, Kubernetes cluster, Jenkins pipeline, Argo CD deployment status, and Nexus health.

### Main Tasks

1. Install monitoring stack:
   - Prometheus.
   - Grafana.
   - Alertmanager.
   - Node Exporter.
   - kube-state-metrics.
2. Configure Kubernetes monitoring:
   - Node CPU, memory, disk, and network.
   - Pod status and restart count.
   - Deployment readiness.
   - `ImagePullBackOff` and `CrashLoopBackOff`.
3. Configure application monitoring:
   - Frontend availability.
   - Backend `/api/health` availability.
   - API latency and error rate if metrics are added.
   - PostgreSQL availability and storage.
4. Configure Nexus monitoring:
   - Nexus availability.
   - Disk usage.
   - Response time.
   - Docker push/pull failures.
   - npm proxy availability.
5. Configure Jenkins and Argo CD visibility:
   - Jenkins build result and duration.
   - Failed build count.
   - Argo CD sync status.
   - Argo CD application health.
6. Create Grafana dashboards:
   - Kubernetes overview.
   - Attendance application overview.
   - Nexus overview.
   - CI/CD overview.
7. Configure alerts:
   - Backend is unavailable.
   - Pod restart count is high.
   - Node CPU or RAM is high.
   - Nexus disk usage is above threshold.
   - Kubernetes cannot pull images from Nexus.
   - Argo CD app is degraded or out of sync.
   - Jenkins pipeline fails repeatedly.

### Deliverables

- Prometheus, Grafana, and Alertmanager installed.
- Dashboards for app, cluster, Nexus, Jenkins, and Argo CD.
- Alert rules and notification channel configuration.

### Acceptance Criteria

- Grafana shows Kubernetes and application health.
- Nexus storage and availability are visible.
- Alerts are sent when a critical condition is simulated.
- `ImagePullBackOff` and pod crash cases can be detected.

## 10. Phase 8: Final Validation, Documentation, and Demo

### Objective

Prove the full workflow works end to end and prepare the project for presentation or assessment.

### Main Tasks

1. Run an end-to-end successful release:
   - Push source code to GitHub.
   - Jenkins runs CI and security scans.
   - Jenkins builds images.
   - Jenkins pushes images to Nexus.
   - Jenkins updates GitOps image tags.
   - Argo CD syncs Kubernetes.
   - Application becomes healthy.
2. Run failure scenarios:
   - Break frontend build and confirm Jenkins stops.
   - Add a fake secret and confirm Gitleaks catches it.
   - Use a bad image tag and confirm Kubernetes reports image pull failure.
   - Fill or simulate high Nexus disk usage and confirm alerting.
3. Run rollback scenario:
   - Deploy `build-N`.
   - Deploy `build-N+1`.
   - Roll back to `build-N` through GitOps.
4. Write final documentation:
   - Architecture diagram.
   - Tool installation notes.
   - Nexus repository setup.
   - Jenkins pipeline explanation.
   - Kubernetes deployment guide.
   - Argo CD deployment guide.
   - Monitoring and alerting guide.
   - Known limitations and future improvements.
5. Prepare presentation material:
   - Explain why Nexus is used.
   - Explain why GitOps is safer than direct Jenkins deployment.
   - Show how scanning prevents unsafe deployments.
   - Show dashboards and alert examples.

### Deliverables

- End-to-end working DevOps workflow.
- Final documentation.
- Demo checklist.
- Screenshots or evidence for Jenkins, Nexus, Argo CD, Kubernetes, and Grafana.

### Acceptance Criteria

- A source code push can trigger the complete pipeline.
- Approved images are stored in Nexus and deployed by Argo CD.
- Failed quality or security gates block deployment.
- Rollback works from GitOps configuration.
- Monitoring and alerting demonstrate system health and failure detection.

## 11. Recommended Implementation Order

| Order | Phase | Why It Comes Here |
| --- | --- | --- |
| 1 | Phase 0 | Confirms the app and environment before automation starts. |
| 2 | Phase 1 | Containers are required before registry and Kubernetes work. |
| 3 | Phase 2 | Nexus must exist before Jenkins can use cached dependencies and push images. |
| 4 | Phase 3 | CI validates code before Docker publishing and deployment. |
| 5 | Phase 4 | Security and registry publishing prepare deployable artifacts. |
| 6 | Phase 5 | Kubernetes resources define how artifacts run. |
| 7 | Phase 6 | Argo CD automates deployment after manifests are ready. |
| 8 | Phase 7 | Monitoring is added after deployable services exist. |
| 9 | Phase 8 | Final validation proves the complete workflow. |

## 12. Final Success Criteria

The DevOps system is complete when all of the following are true:

- GitHub push triggers Jenkins automatically.
- Jenkins installs dependencies through Nexus `npm-group`.
- Jenkins runs quality checks and security scans.
- Docker base images are pulled through Nexus `docker-proxy`.
- Frontend and backend images are pushed to Nexus `docker-hosted`.
- Trivy scans images from Nexus before deployment.
- Jenkins updates GitOps manifests or Helm values with approved image tags.
- Argo CD deploys the application to Kubernetes.
- Kubernetes pulls private images from Nexus using `nexus-regcred`.
- Readiness and liveness probes protect the rollout.
- Prometheus and Grafana show application, Kubernetes, Nexus, Jenkins, and Argo CD health.
- Alertmanager sends alerts for important failures.
- Rollback works by restoring an older image tag in GitOps.
