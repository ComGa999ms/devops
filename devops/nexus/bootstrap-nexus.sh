#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ -f "${SCRIPT_DIR}/.env" ]; then
  set -a
  # shellcheck disable=SC1091
  . "${SCRIPT_DIR}/.env"
  set +a
fi

NEXUS_BASE_URL="${NEXUS_BASE_URL:-http://localhost:8081}"
NEXUS_ADMIN_USER="${NEXUS_ADMIN_USER:-admin}"
NEXUS_ADMIN_PASSWORD="${NEXUS_ADMIN_PASSWORD:-}"
NEXUS_ACCEPT_EULA="${NEXUS_ACCEPT_EULA:-false}"

NEXUS_JENKINS_USER="${NEXUS_JENKINS_USER:-jenkins}"
NEXUS_JENKINS_PASSWORD="${NEXUS_JENKINS_PASSWORD:-}"
NEXUS_K8S_USER="${NEXUS_K8S_USER:-k8s-puller}"
NEXUS_K8S_PASSWORD="${NEXUS_K8S_PASSWORD:-}"
NEXUS_DEVELOPER_USER="${NEXUS_DEVELOPER_USER:-developer-reader}"
NEXUS_DEVELOPER_PASSWORD="${NEXUS_DEVELOPER_PASSWORD:-}"

if [ -z "${NEXUS_ADMIN_PASSWORD}" ] || [ "${NEXUS_ADMIN_PASSWORD}" = "change_this_after_first_start" ]; then
  cat >&2 <<'EOF'
NEXUS_ADMIN_PASSWORD is not set.

Start Nexus first, then read the initial password:
  docker compose --env-file devops/nexus/.env -f devops/nexus/docker-compose.nexus.yml exec nexus cat /nexus-data/admin.password

Put that value in devops/nexus/.env as NEXUS_ADMIN_PASSWORD, or export it before running this script.
EOF
  exit 1
fi

require_password() {
  local name="$1"
  local value="$2"
  if [ -z "${value}" ] || [[ "${value}" == change_this_* ]]; then
    echo "${name} must be set to a real password in devops/nexus/.env" >&2
    exit 1
  fi
}

require_password "NEXUS_JENKINS_PASSWORD" "${NEXUS_JENKINS_PASSWORD}"
require_password "NEXUS_K8S_PASSWORD" "${NEXUS_K8S_PASSWORD}"
require_password "NEXUS_DEVELOPER_PASSWORD" "${NEXUS_DEVELOPER_PASSWORD}"

api() {
  local method="$1"
  local path="$2"
  local body="${3:-}"

  if [ -n "${body}" ]; then
    curl -fsS \
      -u "${NEXUS_ADMIN_USER}:${NEXUS_ADMIN_PASSWORD}" \
      -H "Content-Type: application/json" \
      -X "${method}" \
      "${NEXUS_BASE_URL}${path}" \
      --data-binary "${body}"
  else
    curl -fsS \
      -u "${NEXUS_ADMIN_USER}:${NEXUS_ADMIN_PASSWORD}" \
      -X "${method}" \
      "${NEXUS_BASE_URL}${path}"
  fi
}

wait_for_nexus() {
  echo "Waiting for Nexus at ${NEXUS_BASE_URL} ..."
  for _ in $(seq 1 90); do
    if curl -fsS -u "${NEXUS_ADMIN_USER}:${NEXUS_ADMIN_PASSWORD}" \
      "${NEXUS_BASE_URL}/service/rest/v1/repositories" >/dev/null 2>&1; then
      echo "Nexus is reachable."
      return 0
    fi
    sleep 5
  done
  echo "Nexus did not become reachable in time." >&2
  exit 1
}

accept_eula_if_requested() {
  local eula_status

  eula_status="$(api GET "/service/rest/v1/system/eula" || true)"
  if printf '%s' "${eula_status}" | grep -q '"accepted"[[:space:]]*:[[:space:]]*true'; then
    echo "Nexus Community Edition EULA is already accepted."
    return 0
  fi

  if [ "${NEXUS_ACCEPT_EULA}" != "true" ]; then
    cat >&2 <<'EOF'
Nexus Community Edition EULA is not accepted.

Repository/user bootstrap can continue, but Docker registry push/pull operations will return 403 until the EULA is accepted.

Accept it in the Nexus UI, or set this in devops/nexus/.env after reading the EULA:
  NEXUS_ACCEPT_EULA=true
EOF
    return 0
  fi

  echo "Accepting Nexus Community Edition EULA because NEXUS_ACCEPT_EULA=true ..."
  api POST "/service/rest/v1/system/eula" '{
    "disclaimer": "Use of Sonatype Nexus Repository - Community Edition is governed by the End User License Agreement at https://links.sonatype.com/products/nxrm/ce-eula. By returning the value from accepted:false to accepted:true, you acknowledge that you have read and agree to the End User License Agreement at https://links.sonatype.com/products/nxrm/ce-eula.",
    "accepted": true
  }' >/dev/null
}

role_exists() {
  local role_id="$1"
  curl -fsS -u "${NEXUS_ADMIN_USER}:${NEXUS_ADMIN_PASSWORD}" \
    "${NEXUS_BASE_URL}/service/rest/v1/security/roles/${role_id}" >/dev/null 2>&1
}

user_exists() {
  local user_id="$1"
  curl -fsS -u "${NEXUS_ADMIN_USER}:${NEXUS_ADMIN_PASSWORD}" \
    "${NEXUS_BASE_URL}/service/rest/v1/security/users?userId=${user_id}" | grep -q "\"userId\"[[:space:]]*:[[:space:]]*\"${user_id}\""
}

create_role_if_missing() {
  local role_id="$1"
  local role_name="$2"
  local description="$3"
  local privileges_json="$4"
  local body

  body="{
    \"id\": \"${role_id}\",
    \"name\": \"${role_name}\",
    \"description\": \"${description}\",
    \"privileges\": ${privileges_json},
    \"roles\": []
  }"

  if role_exists "${role_id}"; then
    echo "Updating role ${role_id} ..."
    api PUT "/service/rest/v1/security/roles/${role_id}" "${body}" >/dev/null
    return 0
  fi

  echo "Creating role ${role_id} ..."
  api POST "/service/rest/v1/security/roles" "${body}" >/dev/null
}

create_user_if_missing() {
  local user_id="$1"
  local password="$2"
  local first_name="$3"
  local last_name="$4"
  local email="$5"
  local roles_json="$6"

  if user_exists "${user_id}"; then
    echo "User ${user_id} already exists."
    return 0
  fi

  echo "Creating user ${user_id} ..."
  api POST "/service/rest/v1/security/users" "{
    \"userId\": \"${user_id}\",
    \"firstName\": \"${first_name}\",
    \"lastName\": \"${last_name}\",
    \"emailAddress\": \"${email}\",
    \"password\": \"${password}\",
    \"status\": \"active\",
    \"roles\": ${roles_json}
  }" >/dev/null
}

create_repositories() {
  create_repository_if_missing "npm-proxy" "/service/rest/v1/repositories/npm/proxy" '{
    "name": "npm-proxy",
    "online": true,
    "storage": {
      "blobStoreName": "default",
      "strictContentTypeValidation": true
    },
    "proxy": {
      "remoteUrl": "https://registry.npmjs.org",
      "contentMaxAge": 1440,
      "metadataMaxAge": 1440
    },
    "negativeCache": {
      "enabled": true,
      "timeToLive": 1440
    },
    "httpClient": {
      "blocked": false,
      "autoBlock": true
    },
    "npm": {
      "removeQuarantined": true
    }
  }'

  create_repository_if_missing "npm-hosted" "/service/rest/v1/repositories/npm/hosted" '{
    "name": "npm-hosted",
    "online": true,
    "storage": {
      "blobStoreName": "default",
      "strictContentTypeValidation": true,
      "writePolicy": "ALLOW"
    },
    "component": {
      "proprietaryComponents": false
    }
  }'

  create_repository_if_missing "npm-group" "/service/rest/v1/repositories/npm/group" '{
    "name": "npm-group",
    "online": true,
    "storage": {
      "blobStoreName": "default",
      "strictContentTypeValidation": true
    },
    "group": {
      "memberNames": ["npm-hosted", "npm-proxy"]
    }
  }'

  create_repository_if_missing "docker-hosted" "/service/rest/v1/repositories/docker/hosted" '{
    "name": "docker-hosted",
    "online": true,
    "storage": {
      "blobStoreName": "default",
      "strictContentTypeValidation": true,
      "writePolicy": "ALLOW",
      "latestPolicy": true
    },
    "component": {
      "proprietaryComponents": false
    },
    "docker": {
      "v1Enabled": false,
      "forceBasicAuth": true,
      "httpPort": 8082
    }
  }'

  create_repository_if_missing "docker-proxy" "/service/rest/v1/repositories/docker/proxy" '{
    "name": "docker-proxy",
    "online": true,
    "storage": {
      "blobStoreName": "default",
      "strictContentTypeValidation": true
    },
    "proxy": {
      "remoteUrl": "https://registry-1.docker.io",
      "contentMaxAge": 1440,
      "metadataMaxAge": 1440
    },
    "negativeCache": {
      "enabled": true,
      "timeToLive": 1440
    },
    "httpClient": {
      "blocked": false,
      "autoBlock": true
    },
    "docker": {
      "v1Enabled": false,
      "forceBasicAuth": true,
      "httpPort": 8083
    },
    "dockerProxy": {
      "indexType": "HUB",
      "cacheForeignLayers": false,
      "foreignLayerUrlWhitelist": []
    }
  }'

  create_repository_if_missing "docker-group" "/service/rest/v1/repositories/docker/group" '{
    "name": "docker-group",
    "online": true,
    "storage": {
      "blobStoreName": "default",
      "strictContentTypeValidation": true
    },
    "group": {
      "memberNames": ["docker-hosted", "docker-proxy"]
    },
    "docker": {
      "v1Enabled": false,
      "forceBasicAuth": true,
      "httpPort": 8084
    }
  }'

  create_repository_if_missing "raw-hosted" "/service/rest/v1/repositories/raw/hosted" '{
    "name": "raw-hosted",
    "online": true,
    "storage": {
      "blobStoreName": "default",
      "strictContentTypeValidation": true,
      "writePolicy": "ALLOW"
    },
    "component": {
      "proprietaryComponents": false
    },
    "raw": {
      "contentDisposition": "ATTACHMENT"
    }
  }'
}

repository_exists() {
  local repo_name="$1"
  curl -fsS -u "${NEXUS_ADMIN_USER}:${NEXUS_ADMIN_PASSWORD}" \
    "${NEXUS_BASE_URL}/service/rest/v1/repositories/${repo_name}" >/dev/null 2>&1
}

create_repository_if_missing() {
  local repo_name="$1"
  local endpoint="$2"
  local body="$3"

  if repository_exists "${repo_name}"; then
    echo "Repository ${repo_name} already exists."
    return 0
  fi

  echo "Creating repository ${repo_name} ..."
  api POST "${endpoint}" "${body}" >/dev/null
}

enable_docker_realm() {
  local active_realms
  local updated_realms

  active_realms="$(api GET "/service/rest/v1/security/realms/active")"
  if printf '%s' "${active_realms}" | grep -q '"DockerToken"'; then
    echo "Docker Bearer Token Realm is already active."
    return 0
  fi

  updated_realms="$(printf '%s' "${active_realms}" | python3 -c 'import json, sys; realms = json.load(sys.stdin); realms.append("DockerToken"); print(json.dumps(realms))')"

  echo "Enabling Docker Bearer Token Realm for Docker registry authentication ..."
  if ! api PUT "/service/rest/v1/security/realms/active" "${updated_realms}" >/dev/null; then
    echo "WARNING: Could not enable DockerToken realm automatically. Enable 'Docker Bearer Token Realm' in Nexus UI before Docker login/pull tests." >&2
  fi
}

create_access_control() {
  create_role_if_missing \
    "attendance-jenkins-publisher" \
    "Attendance Jenkins Publisher" \
    "Allows Jenkins to read npm dependencies, push Docker images, and upload release evidence." \
    '[
      "nx-search-read",
      "nx-repository-view-npm-npm-group-browse",
      "nx-repository-view-npm-npm-group-read",
      "nx-repository-view-npm-npm-hosted-browse",
      "nx-repository-view-npm-npm-hosted-read",
      "nx-repository-view-npm-npm-hosted-add",
      "nx-repository-view-npm-npm-hosted-edit",
      "nx-repository-view-docker-*-browse",
      "nx-repository-view-docker-*-read",
      "nx-repository-view-docker-*-add",
      "nx-repository-view-docker-*-edit",
      "nx-repository-view-docker-docker-hosted-browse",
      "nx-repository-view-docker-docker-hosted-read",
      "nx-repository-view-docker-docker-hosted-add",
      "nx-repository-view-docker-docker-hosted-edit",
      "nx-repository-view-docker-docker-proxy-browse",
      "nx-repository-view-docker-docker-proxy-read",
      "nx-repository-view-docker-docker-group-browse",
      "nx-repository-view-docker-docker-group-read",
      "nx-repository-view-raw-raw-hosted-browse",
      "nx-repository-view-raw-raw-hosted-read",
      "nx-repository-view-raw-raw-hosted-add",
      "nx-repository-view-raw-raw-hosted-edit"
    ]'

  create_role_if_missing \
    "attendance-k8s-image-puller" \
    "Attendance Kubernetes Image Puller" \
    "Allows Kubernetes to pull private attendance images only." \
    '[
      "nx-repository-view-docker-*-browse",
      "nx-repository-view-docker-*-read",
      "nx-repository-view-docker-docker-hosted-browse",
      "nx-repository-view-docker-docker-hosted-read",
      "nx-repository-view-docker-docker-group-browse",
      "nx-repository-view-docker-docker-group-read"
    ]'

  create_role_if_missing \
    "attendance-developer-reader" \
    "Attendance Developer Reader" \
    "Allows developers to read cached dependencies and release artifacts." \
    '[
      "nx-search-read",
      "nx-repository-view-npm-npm-group-browse",
      "nx-repository-view-npm-npm-group-read",
      "nx-repository-view-docker-*-browse",
      "nx-repository-view-docker-*-read",
      "nx-repository-view-docker-docker-group-browse",
      "nx-repository-view-docker-docker-group-read",
      "nx-repository-view-raw-raw-hosted-browse",
      "nx-repository-view-raw-raw-hosted-read"
    ]'

  create_user_if_missing \
    "${NEXUS_JENKINS_USER}" \
    "${NEXUS_JENKINS_PASSWORD}" \
    "Jenkins" \
    "Publisher" \
    "jenkins@example.local" \
    '["attendance-jenkins-publisher"]'

  create_user_if_missing \
    "${NEXUS_K8S_USER}" \
    "${NEXUS_K8S_PASSWORD}" \
    "Kubernetes" \
    "Puller" \
    "k8s-puller@example.local" \
    '["attendance-k8s-image-puller"]'

  create_user_if_missing \
    "${NEXUS_DEVELOPER_USER}" \
    "${NEXUS_DEVELOPER_PASSWORD}" \
    "Developer" \
    "Reader" \
    "developer-reader@example.local" \
    '["attendance-developer-reader"]'
}

print_summary() {
  cat <<EOF

Nexus Phase 2 bootstrap complete.

Repository endpoints:
  npm group:       ${NEXUS_BASE_URL}/repository/npm-group/
  npm hosted:      ${NEXUS_BASE_URL}/repository/npm-hosted/
  Docker hosted:   localhost:8082
  Docker proxy:    localhost:8083
  Docker group:    localhost:8084
  raw hosted:      ${NEXUS_BASE_URL}/repository/raw-hosted/

Service accounts:
  Jenkins push/read user:      ${NEXUS_JENKINS_USER}
  Kubernetes image pull user:  ${NEXUS_K8S_USER}
  Developer read-only user:    ${NEXUS_DEVELOPER_USER}
EOF
}

wait_for_nexus
accept_eula_if_requested
create_repositories
enable_docker_realm
create_access_control
print_summary
