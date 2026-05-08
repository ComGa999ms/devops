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
      defaultValue: false,
      description: 'Enable when Nexus npm-group requires authentication.'
    )
    string(
      name: 'NEXUS_NPM_CREDENTIALS_ID',
      defaultValue: 'nexus-npm-credentials',
      description: 'Jenkins username/password credentials for Nexus npm access.'
    )
  }

  environment {
    APP_DIR = 'attendance'
    CI = 'true'
    NPM_CONFIG_AUDIT = 'false'
    NPM_CONFIG_FUND = 'false'
  }

  stages {
    stage('Checkout') {
      steps {
        checkout scm
      }
    }

    stage('Verify Agent Tools') {
      steps {
        sh '''
          set -eu
          node --version
          npm --version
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
  }

  post {
    always {
      archiveArtifacts artifacts: '*.log', allowEmptyArchive: true
      sh 'rm -f attendance/.npmrc'
    }
    success {
      echo 'Phase 3 CI completed: dependencies installed through Nexus, frontend lint passed, backend/frontend builds passed.'
    }
    failure {
      echo 'Phase 3 CI failed. Check archived npm/build/lint logs for the failing quality gate.'
    }
  }
}
