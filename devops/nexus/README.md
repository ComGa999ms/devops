# Nexus Phase 2 Setup

This directory contains the Phase 2 Nexus Repository setup for the NT132 DevOps system.

## Files

- `.env.example`: local configuration template for ports and service account passwords.
- `docker-compose.nexus.yml`: runs Sonatype Nexus Repository with persistent storage.
- `bootstrap-nexus.sh`: creates repositories, roles, users, and enables Docker registry authentication.

## Repository Layout

| Repository | Type | Format | Purpose |
| --- | --- | --- | --- |
| `npm-proxy` | Proxy | npm | Cache public packages from `https://registry.npmjs.org`. |
| `npm-hosted` | Hosted | npm | Store internal npm packages if needed. |
| `npm-group` | Group | npm | Single npm install endpoint for Jenkins and developers. |
| `docker-hosted` | Hosted | Docker | Store private `attendance/frontend` and `attendance/backend` images. |
| `docker-proxy` | Proxy | Docker | Cache DockerHub base image layers. |
| `docker-group` | Group | Docker | Single Docker pull endpoint for hosted and proxy repositories. |
| `raw-hosted` | Hosted | Raw | Store scan reports, SBOMs, build reports, and release evidence. |

## Quick Start

Run from the project root:

```bash
cp devops/nexus/.env.example devops/nexus/.env
docker compose --env-file devops/nexus/.env -f devops/nexus/docker-compose.nexus.yml up -d
```

Wait until Nexus is ready, then read the initial administrator password:

```bash
docker compose --env-file devops/nexus/.env -f devops/nexus/docker-compose.nexus.yml exec nexus cat /nexus-data/admin.password
```

Edit `devops/nexus/.env`:

- Set `NEXUS_ADMIN_PASSWORD` to the initial password or the new admin password after first login.
- Read the Nexus Repository Community Edition EULA. If you accept it, set `NEXUS_ACCEPT_EULA=true`; otherwise Docker registry push/pull tests will return `403 Forbidden`.
- Replace all `change_this_*` service account passwords.

Then bootstrap the repositories and users:

```bash
chmod +x devops/nexus/bootstrap-nexus.sh
devops/nexus/bootstrap-nexus.sh
```

## Endpoints

| Purpose | Endpoint |
| --- | --- |
| Nexus UI/API | `http://localhost:8081` |
| npm group | `http://localhost:8081/repository/npm-group/` |
| npm hosted | `http://localhost:8081/repository/npm-hosted/` |
| Docker hosted registry | `localhost:8082` |
| Docker proxy registry | `localhost:8083` |
| Docker group registry | `localhost:8084` |
| raw hosted | `http://localhost:8081/repository/raw-hosted/` |

For non-localhost HTTP registries, configure Docker insecure registries or place Nexus behind HTTPS.
