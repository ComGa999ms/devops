pipeline {
  agent any

  options {
    buildDiscarder(logRotator(numToKeepStr: '20'))
    disableConcurrentBuilds()
    timestamps()
  }

  parameters {
    string(
      name: 'NEXUS_NPM_REGISTRY',
      defaultValue: 'http://host.docker.internal:8081/repository/npm-group/',
      description: 'Nexus npm group registry used by npm ci.'
    )
    booleanParam(
      name: 'NEXUS_NPM_AUTH_ENABLED',
      defaultValue: true,
      description: 'Enable when Nexus npm-group requires authentication.'
    )
    string(
      name: 'NEXUS_NPM_CREDENTIALS_ID',
      defaultValue: 'nexus-npm-credentials',
      description: 'Jenkins username/password credentials for Nexus npm access.'
    )
    string(
      name: 'NEXUS_DOCKER_PUSH_REGISTRY',
      defaultValue: 'localhost:8082',
      description: 'Nexus docker-hosted registry as seen by the Docker daemon.'
    )
    string(
      name: 'NEXUS_DOCKER_SCAN_REGISTRY',
      defaultValue: 'host.docker.internal:8082',
      description: 'Nexus docker-hosted registry as seen by Trivy running on the Jenkins agent.'
    )
    string(
      name: 'NEXUS_DOCKER_PROXY_REGISTRY',
      defaultValue: 'localhost:8083',
      description: 'Nexus docker-proxy registry used for Dockerfile base images.'
    )
    string(
      name: 'NEXUS_DOCKER_CREDENTIALS_ID',
      defaultValue: 'nexus-docker-jenkins',
      description: 'Jenkins username/password credentials for Docker push and image scans.'
    )
    string(
      name: 'RELEASE_TAG',
      defaultValue: '',
      description: 'Optional release tag such as v1.0.0. Leave empty for CI builds.'
    )
    choice(
      name: 'TRIVY_SEVERITY',
      choices: ['CRITICAL', 'HIGH,CRITICAL'],
      description: 'Vulnerability severities that fail Trivy filesystem and image scans.'
    )
    booleanParam(
      name: 'UPLOAD_SECURITY_REPORTS_TO_NEXUS',
      defaultValue: false,
      description: 'Upload logs and JSON reports to Nexus raw-hosted after the pipeline.'
    )
    booleanParam(
      name: 'SKIP_TRIVY_IMAGE_SCAN',
      defaultValue: false,
      description: 'Temporarily skip Trivy image scan (local lab only).'
    )
    string(
      name: 'NEXUS_RAW_REPORT_URL',
      defaultValue: 'http://host.docker.internal:8081/repository/raw-hosted/attendance',
      description: 'Base URL for optional security report uploads.'
    )
    booleanParam(
      name: 'ENABLE_GITOPS_UPDATE',
      defaultValue: true,
      description: 'After images pass scans, commit the approved image tag to the GitOps Helm values file.'
    )
    string(
      name: 'GITOPS_REPO_URL',
      defaultValue: 'https://github.com/nhnamp/devops-system.git',
      description: 'HTTPS GitOps repository URL that Jenkins can clone and push to.'
    )
    string(
      name: 'GITOPS_BRANCH',
      defaultValue: 'nam',
      description: 'GitOps branch updated by Jenkins.'
    )
    string(
      name: 'GITOPS_VALUES_FILE',
      defaultValue: 'devops/kubernetes/attendance/values.gitops.yaml',
      description: 'Helm values file containing frontend and backend image tags.'
    )
    string(
      name: 'GITOPS_IMAGE_REGISTRY',
      defaultValue: 'host.docker.internal:8082',
      description: 'Nexus Docker registry host as seen by Kubernetes nodes.'
    )
    string(
      name: 'GITOPS_CREDENTIALS_ID',
      defaultValue: 'gitops-repo-credentials',
      description: 'Jenkins username/password credential with push access to the GitOps repository.'
    )
    string(
      name: 'GITOPS_COMMIT_USER_NAME',
      defaultValue: 'jenkins',
      description: 'Git author name for GitOps image tag commits.'
    )
    string(
      name: 'GITOPS_COMMIT_USER_EMAIL',
      defaultValue: 'jenkins@example.local',
      description: 'Git author email for GitOps image tag commits.'
    )
    string(
      name: 'IMAGE_PLATFORM',
      defaultValue: 'linux/arm64',
      description: 'Container image platform for Apple Silicon local lab'
    )
  }

  environment {
    APP_DIR = 'attendance'
    CI = 'true'
    DOCKER_BUILDKIT = '1'
    NPM_CONFIG_AUDIT = 'false'
    NPM_CONFIG_FUND = 'false'
  }

  stages {
    stage('Checkout') {
      steps {
        checkout scm
      }
    }

    stage('Skip CI Commits') {
      steps {
        script {
          def commitMessage = sh(script: 'git log -1 --pretty=%B', returnStdout: true).trim()
          if (commitMessage.contains('[skip ci]') || commitMessage.contains('[ci skip]')) {
            currentBuild.result = 'NOT_BUILT'
            error('Skipping CI because commit message contains [skip ci] or [ci skip].')
          }
        }
      }
    }

    stage('Verify Agent Tools') {
      steps {
        sh '''
          set -eu
          node --version
          npm --version
          docker --version
          semgrep --version
          gitleaks version
          trivy --version
        '''
      }
    }

    stage('Configure npm Registry') {
      steps {
        script {
          def registryUrl = params.NEXUS_NPM_REGISTRY.trim()
          if (!registryUrl.endsWith('/')) {
            registryUrl = "${registryUrl}/"
          }

          def npmrc = """registry=${registryUrl}
fund=false
audit=false
"""

          if (params.NEXUS_NPM_AUTH_ENABLED) {
            withCredentials([
              usernamePassword(
                credentialsId: params.NEXUS_NPM_CREDENTIALS_ID,
                usernameVariable: 'NEXUS_NPM_USER',
                passwordVariable: 'NEXUS_NPM_PASSWORD'
              )
            ]) {
              def registryAuthPath = registryUrl.replaceFirst('^https?://', '//')
              def authToken = sh(
                script: 'printf "%s:%s" "$NEXUS_NPM_USER" "$NEXUS_NPM_PASSWORD" | base64 | tr -d "\\n"',
                returnStdout: true
              ).trim()

              npmrc = """${npmrc}${registryAuthPath}:_auth=${authToken}
${registryAuthPath}:always-auth=true
${registryAuthPath}:email=jenkins@example.local
"""
            }
          }

          writeFile file: "${env.APP_DIR}/.npmrc", text: npmrc
        }
      }
    }

    stage('Install Dependencies Through Nexus') {
      steps {
        sh '''
          set -eu
          cd "$APP_DIR"
          npm ci --workspace frontend --workspace backend --include-workspace-root > ../npm-ci.log 2>&1 || { cat ../npm-ci.log; exit 1; }
          npm run prisma:generate --workspace backend > ../prisma-generate.log 2>&1 || { cat ../prisma-generate.log; exit 1; }
        '''
      }
    }

    stage('Frontend Lint') {
      steps {
        sh '''
          set -eu
          cd "$APP_DIR"
          npm run lint --workspace frontend > ../frontend-lint.log 2>&1 || { cat ../frontend-lint.log; exit 1; }
        '''
      }
    }

    stage('Backend Build') {
      steps {
        sh '''
          set -eu
          cd "$APP_DIR"
          npm run build:backend > ../backend-build.log 2>&1 || { cat ../backend-build.log; exit 1; }
        '''
      }
    }

    stage('Frontend Build') {
      steps {
        sh '''
          set -eu
          cd "$APP_DIR"
          npm run build:frontend > ../frontend-build.log 2>&1 || { cat ../frontend-build.log; exit 1; }
        '''
      }
    }

    stage('Semgrep Source Scan') {
      steps {
        sh '''
          set -eu
          semgrep scan --error --config devops/security/semgrep.yml --json --output semgrep-report.json "$APP_DIR" > semgrep.log 2>&1 || { cat semgrep.log; exit 1; }
          cat semgrep.log
        '''
      }
    }

    stage('Gitleaks Secret Scan') {
      steps {
        sh '''
          set -eu
          gitleaks detect --source . --config devops/security/gitleaks.toml --redact --report-format json --report-path gitleaks-report.json --exit-code 1 > gitleaks.log 2>&1 || { cat gitleaks.log; exit 1; }
          cat gitleaks.log
        '''
      }
    }

    stage('Trivy Filesystem Scan') {
      steps {
        sh '''
          set -eu
          trivy fs --scanners vuln,secret,misconfig --skip-dirs "$APP_DIR/node_modules" --ignore-unfixed --severity "$TRIVY_SEVERITY" --format json --output trivy-fs-report.json --exit-code 1 "$APP_DIR" > trivy-fs.log 2>&1 || { cat trivy-fs.log; exit 1; }
          cat trivy-fs.log
        '''
      }
    }

    stage('Prepare Image Metadata') {
      steps {
        script {
          env.GIT_COMMIT_SHORT = sh(script: 'git rev-parse --short=12 HEAD', returnStdout: true).trim()
          env.IMAGE_TAG_BUILD = "build-${env.BUILD_NUMBER}"
          env.IMAGE_TAG_SHA = env.GIT_COMMIT_SHORT

          def imagePlatform = params.IMAGE_PLATFORM.trim()
          if (!(imagePlatform ==~ /^linux\/(amd64|arm64)$/)) {
            error('IMAGE_PLATFORM must be linux/amd64 or linux/arm64.')
          }
          env.IMAGE_PLATFORM_NORMALIZED = imagePlatform

          def releaseTag = params.RELEASE_TAG.trim()
          if (releaseTag && !(releaseTag ==~ /^[A-Za-z0-9_.-]+$/)) {
            error('RELEASE_TAG may only contain letters, numbers, underscore, dot, and dash.')
          }
          env.RELEASE_TAG_NORMALIZED = releaseTag

          env.BACKEND_IMAGE_BUILD = "${params.NEXUS_DOCKER_PUSH_REGISTRY}/attendance/backend:${env.IMAGE_TAG_BUILD}"
          env.BACKEND_IMAGE_SHA = "${params.NEXUS_DOCKER_PUSH_REGISTRY}/attendance/backend:${env.IMAGE_TAG_SHA}"
          env.FRONTEND_IMAGE_BUILD = "${params.NEXUS_DOCKER_PUSH_REGISTRY}/attendance/frontend:${env.IMAGE_TAG_BUILD}"
          env.FRONTEND_IMAGE_SHA = "${params.NEXUS_DOCKER_PUSH_REGISTRY}/attendance/frontend:${env.IMAGE_TAG_SHA}"

          env.BACKEND_IMAGE_SCAN = "${params.NEXUS_DOCKER_SCAN_REGISTRY}/attendance/backend:${env.IMAGE_TAG_BUILD}"
          env.FRONTEND_IMAGE_SCAN = "${params.NEXUS_DOCKER_SCAN_REGISTRY}/attendance/frontend:${env.IMAGE_TAG_BUILD}"

          if (releaseTag) {
            env.BACKEND_IMAGE_RELEASE = "${params.NEXUS_DOCKER_PUSH_REGISTRY}/attendance/backend:${releaseTag}"
            env.FRONTEND_IMAGE_RELEASE = "${params.NEXUS_DOCKER_PUSH_REGISTRY}/attendance/frontend:${releaseTag}"
          } else {
            env.BACKEND_IMAGE_RELEASE = ''
            env.FRONTEND_IMAGE_RELEASE = ''
          }

          writeFile file: 'image-metadata.json', text: """{
  "buildTag": "${env.IMAGE_TAG_BUILD}",
  "commitTag": "${env.IMAGE_TAG_SHA}",
  "releaseTag": "${releaseTag}",
  "platform": "${env.IMAGE_PLATFORM_NORMALIZED}",
  "backendImage": "${env.BACKEND_IMAGE_BUILD}",
  "frontendImage": "${env.FRONTEND_IMAGE_BUILD}",
  "backendScanImage": "${env.BACKEND_IMAGE_SCAN}",
  "frontendScanImage": "${env.FRONTEND_IMAGE_SCAN}"
}
"""
        }
      }
    }

    stage('Configure Docker Registry Auth') {
      steps {
        withCredentials([
          usernamePassword(
            credentialsId: params.NEXUS_DOCKER_CREDENTIALS_ID,
            usernameVariable: 'NEXUS_DOCKER_USER',
            passwordVariable: 'NEXUS_DOCKER_PASSWORD'
          )
        ]) {
          sh '''
            set +x
            set -eu
            mkdir -p "$WORKSPACE/.docker"
            auth="$(printf "%s:%s" "$NEXUS_DOCKER_USER" "$NEXUS_DOCKER_PASSWORD" | base64 | tr -d "\\n")"
            cat > "$WORKSPACE/.docker/config.json" <<EOF
{"auths":{"${NEXUS_DOCKER_PUSH_REGISTRY}":{"auth":"${auth}"},"${NEXUS_DOCKER_PROXY_REGISTRY}":{"auth":"${auth}"}}}
EOF
          '''
        }
      }
    }

    stage('Build Docker Images') {
      steps {
        sh '''
          set -eu
          export DOCKER_CONFIG="$WORKSPACE/.docker"

          docker build --pull \
            --platform "$IMAGE_PLATFORM_NORMALIZED" \
            --build-arg NODE_IMAGE="$NEXUS_DOCKER_PROXY_REGISTRY/library/node:22-alpine" \
            --label "org.opencontainers.image.revision=$GIT_COMMIT_SHORT" \
            --label "org.opencontainers.image.source=${GIT_URL:-unknown}" \
            -f "$APP_DIR/backend/Dockerfile" \
            -t "$BACKEND_IMAGE_BUILD" \
            -t "$BACKEND_IMAGE_SHA" \
            "$APP_DIR" > docker-build-backend.log 2>&1 || { cat docker-build-backend.log; exit 1; }

          docker build --pull \
            --platform "$IMAGE_PLATFORM_NORMALIZED" \
            --build-arg NODE_IMAGE="$NEXUS_DOCKER_PROXY_REGISTRY/library/node:22-alpine" \
            --build-arg NGINX_IMAGE="$NEXUS_DOCKER_PROXY_REGISTRY/library/nginx:1.27-alpine" \
            --label "org.opencontainers.image.revision=$GIT_COMMIT_SHORT" \
            --label "org.opencontainers.image.source=${GIT_URL:-unknown}" \
            -f "$APP_DIR/frontend/Dockerfile" \
            -t "$FRONTEND_IMAGE_BUILD" \
            -t "$FRONTEND_IMAGE_SHA" \
            "$APP_DIR" > docker-build-frontend.log 2>&1 || { cat docker-build-frontend.log; exit 1; }

          if [ -n "${RELEASE_TAG_NORMALIZED:-}" ]; then
            docker tag "$BACKEND_IMAGE_BUILD" "$BACKEND_IMAGE_RELEASE"
            docker tag "$FRONTEND_IMAGE_BUILD" "$FRONTEND_IMAGE_RELEASE"
          fi
        '''
      }
    }

    stage('Push Private Images to Nexus') {
      steps {
        sh '''
          set -eu
          export DOCKER_CONFIG="$WORKSPACE/.docker"

          docker push "$BACKEND_IMAGE_BUILD" > docker-push-backend.log 2>&1 || { cat docker-push-backend.log; exit 1; }
          docker push "$BACKEND_IMAGE_SHA" >> docker-push-backend.log 2>&1 || { cat docker-push-backend.log; exit 1; }

          docker push "$FRONTEND_IMAGE_BUILD" > docker-push-frontend.log 2>&1 || { cat docker-push-frontend.log; exit 1; }
          docker push "$FRONTEND_IMAGE_SHA" >> docker-push-frontend.log 2>&1 || { cat docker-push-frontend.log; exit 1; }

          if [ -n "${RELEASE_TAG_NORMALIZED:-}" ]; then
            docker push "$BACKEND_IMAGE_RELEASE" >> docker-push-backend.log 2>&1 || { cat docker-push-backend.log; exit 1; }
            docker push "$FRONTEND_IMAGE_RELEASE" >> docker-push-frontend.log 2>&1 || { cat docker-push-frontend.log; exit 1; }
          fi
        '''
      }
    }

    stage('Trivy Nexus Image Scan') {
      when {
        expression { return !params.SKIP_TRIVY_IMAGE_SCAN }
      }
      steps {
        withCredentials([
          usernamePassword(
            credentialsId: params.NEXUS_DOCKER_CREDENTIALS_ID,
            usernameVariable: 'NEXUS_DOCKER_USER',
            passwordVariable: 'NEXUS_DOCKER_PASSWORD'
          )
        ]) {
          sh '''
            set -eu

            trivy image --image-src remote --insecure \
              --platform "$IMAGE_PLATFORM_NORMALIZED" \
              --username "$NEXUS_DOCKER_USER" \
              --password "$NEXUS_DOCKER_PASSWORD" \
              --ignore-unfixed \
              --severity "$TRIVY_SEVERITY" \
              --format json \
              --output trivy-backend-image-report.json \
              --exit-code 1 \
              "$BACKEND_IMAGE_SCAN" > trivy-backend-image.log 2>&1 || { cat trivy-backend-image.log; exit 1; }

            trivy image --image-src remote --insecure \
              --platform "$IMAGE_PLATFORM_NORMALIZED" \
              --username "$NEXUS_DOCKER_USER" \
              --password "$NEXUS_DOCKER_PASSWORD" \
              --ignore-unfixed \
              --severity "$TRIVY_SEVERITY" \
              --format json \
              --output trivy-frontend-image-report.json \
              --exit-code 1 \
              "$FRONTEND_IMAGE_SCAN" > trivy-frontend-image.log 2>&1 || { cat trivy-frontend-image.log; exit 1; }

            trivy image --image-src remote --insecure \
              --platform "$IMAGE_PLATFORM_NORMALIZED" \
              --username "$NEXUS_DOCKER_USER" \
              --password "$NEXUS_DOCKER_PASSWORD" \
              --format cyclonedx \
              --output sbom-backend.cdx.json \
              "$BACKEND_IMAGE_SCAN" > trivy-backend-sbom.log 2>&1 || { cat trivy-backend-sbom.log; exit 1; }

            trivy image --image-src remote --insecure \
              --platform "$IMAGE_PLATFORM_NORMALIZED" \
              --username "$NEXUS_DOCKER_USER" \
              --password "$NEXUS_DOCKER_PASSWORD" \
              --format cyclonedx \
              --output sbom-frontend.cdx.json \
              "$FRONTEND_IMAGE_SCAN" > trivy-frontend-sbom.log 2>&1 || { cat trivy-frontend-sbom.log; exit 1; }
          '''
        }
      }
    }

    stage('Update GitOps Image Tags') {
      when {
        expression { return params.ENABLE_GITOPS_UPDATE && !params.SKIP_TRIVY_IMAGE_SCAN }
      }
      steps {
        withCredentials([
          usernamePassword(
            credentialsId: params.GITOPS_CREDENTIALS_ID,
            usernameVariable: 'GITOPS_USER',
            passwordVariable: 'GITOPS_TOKEN'
          )
        ]) {
          sh '''
            set +x
            set -eu

            case "$GITOPS_REPO_URL" in
              https://*)
                auth_repo_url="https://${GITOPS_USER}:${GITOPS_TOKEN}@${GITOPS_REPO_URL#https://}"
                ;;
              http://*)
                auth_repo_url="http://${GITOPS_USER}:${GITOPS_TOKEN}@${GITOPS_REPO_URL#http://}"
                ;;
              *)
                echo "GITOPS_REPO_URL must be an HTTP(S) URL for username/password credentials."
                exit 1
                ;;
            esac

            rm -rf gitops-work
            git clone --branch "$GITOPS_BRANCH" "$auth_repo_url" gitops-work > gitops-update.log 2>&1 || { cat gitops-update.log; exit 1; }
            cd gitops-work
            test -f "$GITOPS_VALUES_FILE"

            node <<'NODE'
const fs = require('fs');

const file = process.env.GITOPS_VALUES_FILE;
const registry = process.env.GITOPS_IMAGE_REGISTRY.replace(/\\/$/, '');
const tag = process.env.IMAGE_TAG_BUILD;

const repositories = {
  backend: `${registry}/attendance/backend`,
  frontend: `${registry}/attendance/frontend`,
};

const lines = fs.readFileSync(file, 'utf8').split('\\n');
let section = '';
let inImage = false;

for (let i = 0; i < lines.length; i += 1) {
  const line = lines[i];
  const topLevel = line.match(/^([A-Za-z0-9_-]+):\\s*$/);
  if (topLevel) {
    section = topLevel[1];
    inImage = false;
    continue;
  }

  if (/^  image:\\s*$/.test(line) && repositories[section]) {
    inImage = true;
    continue;
  }

  if (inImage && /^  [A-Za-z0-9_-]+:/.test(line)) {
    inImage = false;
  }

  if (inImage && repositories[section] && /^    repository:/.test(line)) {
    lines[i] = `    repository: ${repositories[section]}`;
  }

  if (inImage && repositories[section] && /^    tag:/.test(line)) {
    lines[i] = `    tag: ${tag}`;
  }
}

fs.writeFileSync(file, `${lines.join('\\n').replace(/\\n*$/, '')}\\n`);
NODE

            git config user.name "$GITOPS_COMMIT_USER_NAME"
            git config user.email "$GITOPS_COMMIT_USER_EMAIL"

            if git diff --quiet -- "$GITOPS_VALUES_FILE"; then
              echo "GitOps values already point to ${IMAGE_TAG_BUILD}."
              cd ..
              rm -rf gitops-work
              exit 0
            fi

            git add "$GITOPS_VALUES_FILE"
            git commit -m "chore(gitops): deploy attendance ${IMAGE_TAG_BUILD} [skip ci]" >> ../gitops-update.log 2>&1 || { cat ../gitops-update.log; exit 1; }
            git push origin "$GITOPS_BRANCH" >> ../gitops-update.log 2>&1 || { cat ../gitops-update.log; exit 1; }
            cd ..
            rm -rf gitops-work
          '''
        }
      }
    }

    stage('Upload Reports to Nexus Raw') {
      when {
        expression { return params.UPLOAD_SECURITY_REPORTS_TO_NEXUS }
      }
      steps {
        withCredentials([
          usernamePassword(
            credentialsId: params.NEXUS_DOCKER_CREDENTIALS_ID,
            usernameVariable: 'NEXUS_DOCKER_USER',
            passwordVariable: 'NEXUS_DOCKER_PASSWORD'
          )
        ]) {
          sh '''
            set -eu
            base_url="${NEXUS_RAW_REPORT_URL%/}/build-${BUILD_NUMBER}"
            find . -maxdepth 1 \\( -name "*.log" -o -name "*.json" -o -name "*.cdx.json" \\) -type f | while read -r file; do
              name="$(basename "$file")"
              curl -fsS -u "$NEXUS_DOCKER_USER:$NEXUS_DOCKER_PASSWORD" \
                --upload-file "$file" \
                "$base_url/$name"
            done
          '''
        }
      }
    }
  }

  post {
    always {
      archiveArtifacts artifacts: '*.log,*.json,*.cdx.json', allowEmptyArchive: true
      sh 'rm -f attendance/.npmrc'
      sh 'rm -rf "$WORKSPACE/.docker"'
    }
    success {
      echo 'Pipeline completed: code passed quality checks, DevSecOps scans passed, Docker images were pushed to Nexus, pushed images were scanned, and GitOps was updated when enabled.'
    }
    failure {
      echo 'Phase 4 CI failed. Check archived logs and reports for the failed quality, security, build, push, or image scan gate.'
    }
  }
}
