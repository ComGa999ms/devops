FROM jenkins/jenkins:lts-jdk21

USER root

ARG GITLEAKS_VERSION=8.24.2
ARG TRIVY_VERSION=0.70.0
ARG BUILDX_VERSION=0.16.2

RUN apt-get update \
  && apt-get install -y --no-install-recommends ca-certificates curl docker-cli git gnupg python3 python3-pip python3-venv tar \
  && curl -fsSL https://deb.nodesource.com/setup_22.x | bash - \
  && apt-get install -y --no-install-recommends nodejs \
  && npm --version \
  && node --version \
  && docker --version \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

RUN arch="$(dpkg --print-architecture)" \
  && case "${arch}" in amd64) buildx_arch="amd64" ;; arm64) buildx_arch="arm64" ;; *) echo "Unsupported architecture: ${arch}" >&2; exit 1 ;; esac \
  && mkdir -p /usr/local/lib/docker/cli-plugins \
  && curl -fsSL -o /usr/local/lib/docker/cli-plugins/docker-buildx \
    "https://github.com/docker/buildx/releases/download/v${BUILDX_VERSION}/buildx-v${BUILDX_VERSION}.linux-${buildx_arch}" \
  && chmod +x /usr/local/lib/docker/cli-plugins/docker-buildx \
  && docker buildx version

RUN python3 -m venv /opt/semgrep \
  && /opt/semgrep/bin/pip install --no-cache-dir --upgrade pip semgrep \
  && ln -sf /opt/semgrep/bin/semgrep /usr/local/bin/semgrep \
  && semgrep --version

RUN arch="$(dpkg --print-architecture)" \
  && case "${arch}" in amd64) gitleaks_arch="x64"; trivy_arch="64bit" ;; arm64) gitleaks_arch="arm64"; trivy_arch="ARM64" ;; *) echo "Unsupported architecture: ${arch}" >&2; exit 1 ;; esac \
  && curl -fsSL -o /tmp/trivy.tar.gz "https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/trivy_${TRIVY_VERSION}_Linux-${trivy_arch}.tar.gz" \
  && tar -xzf /tmp/trivy.tar.gz -C /usr/local/bin trivy \
  && chmod +x /usr/local/bin/trivy \
  && curl -fsSL -o /tmp/gitleaks.tar.gz "https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_linux_${gitleaks_arch}.tar.gz" \
  && tar -xzf /tmp/gitleaks.tar.gz -C /usr/local/bin gitleaks \
  && chmod +x /usr/local/bin/gitleaks \
  && gitleaks version \
  && trivy --version \
  && rm -rf /tmp/gitleaks.tar.gz /tmp/trivy.tar.gz

USER jenkins

COPY devops/jenkins/plugins.txt /usr/share/jenkins/ref/plugins.txt
RUN jenkins-plugin-cli --plugin-file /usr/share/jenkins/ref/plugins.txt
