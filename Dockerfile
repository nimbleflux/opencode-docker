FROM debian:bookworm-slim

# Install essential tools, language runtimes, and utilities
RUN apt-get update && apt-get install -y --no-install-recommends \
    # Essentials
    curl \
    ca-certificates \
    bash \
    git \
    # Text editors
    vim \
    nano \
    # Utilities
    jq \
    findutils \
    # SSH client
    openssh-client \
    # Go
    golang-go \
    # Python
    python3 \
    python3-pip \
    # Node.js & npm (from Debian repos for better compatibility)
    nodejs \
    npm \
    # Clean up
    && rm -rf /var/lib/apt/lists/*

# Install yq (prebuilt binary with multi-arch support)
RUN YQ_VERSION=v4.40.5 && \
    ARCH=$(uname -m) && \
    case $ARCH in \
        x86_64) YQ_ARCH="amd64" ;; \
        aarch64) YQ_ARCH="arm64" ;; \
        *) echo "Unsupported architecture: $ARCH" && exit 1 ;; \
    esac && \
    curl -L -o /usr/local/bin/yq "https://github.com/mikefarah/yq/releases/download/${YQ_VERSION}/yq_linux_${YQ_ARCH}" && \
    chmod +x /usr/local/bin/yq

# Install GitHub CLI (gh)
RUN GH_VERSION=2.42.1 && \
    ARCH=$(uname -m) && \
    case $ARCH in \
        x86_64) GH_ARCH="amd64" ;; \
        aarch64) GH_ARCH="arm64" ;; \
        *) echo "Unsupported architecture: $ARCH" && exit 1 ;; \
    esac && \
    curl -L -o /tmp/gh.tar.gz "https://github.com/cli/cli/releases/download/v${GH_VERSION}/gh_${GH_VERSION}_linux_${GH_ARCH}.tar.gz" && \
    tar -xzf /tmp/gh.tar.gz -C /tmp && \
    mv /tmp/gh_${GH_VERSION}_linux_${GH_ARCH}/bin/gh /usr/local/bin/gh && \
    chmod +x /usr/local/bin/gh && \
    rm -rf /tmp/gh_${GH_VERSION}_linux_${GH_ARCH} /tmp/gh.tar.gz

# Install CookCLI (prebuilt static binary with multi-arch support, checksum pinned)
RUN COOKCLI_VERSION=0.43.1 && \
    ARCH=$(uname -m) && \
    case $ARCH in \
        x86_64) COOKCLI_ARCH="x86_64"; COOKCLI_SHA256="d622459578fe7b8e192b2c9161f3755be7416ada96c844f9e308cc8510d9d6b5" ;; \
        aarch64) COOKCLI_ARCH="aarch64"; COOKCLI_SHA256="f18cbbeae4c96ea3c0c2a9b515b30dd49e1d3e768e9058bf3e80271ca468112d" ;; \
        *) echo "Unsupported architecture: $ARCH" && exit 1 ;; \
    esac && \
    curl -fsSL -o /tmp/cook.tar.gz "https://github.com/cooklang/CookCLI/releases/download/v${COOKCLI_VERSION}/cook-${COOKCLI_VERSION}-linux-${COOKCLI_ARCH}-musl.tar.gz" && \
    echo "${COOKCLI_SHA256}  /tmp/cook.tar.gz" | sha256sum -c - && \
    tar -xzf /tmp/cook.tar.gz -C /tmp cook && \
    install -m 0755 /tmp/cook /usr/local/bin/cook && \
    rm -f /tmp/cook /tmp/cook.tar.gz

# Create non-root user
RUN groupadd -g 1000 opencode && \
    useradd -u 1000 -g opencode -m -s /bin/bash opencode

# Build argument for OpenCode version
ARG OPENCODE_VERSION=latest

# Install OpenCode CLI as root, then fix ownership
# OpenCode v2 is published as @opencode/cli (v1 was opencode-ai)
RUN if [ "$OPENCODE_VERSION" = "latest" ]; then \
      npm install -g @opencode/cli; \
    else \
      npm install -g @opencode/cli@$OPENCODE_VERSION; \
    fi && \
    chown -R opencode:opencode /usr/local/lib/node_modules /usr/local/bin/opencode

# Create directories that OpenCode needs
RUN mkdir -p /home/opencode/.config /home/opencode/.local/share /home/opencode/.local/state && \
    chown -R opencode:opencode /home/opencode

# Create entrypoint to fix volume permissions at startup (only if running as root)
RUN echo '#!/bin/bash' > /usr/local/bin/opencode-entrypoint.sh && \
    echo '# If running as root, fix permissions and drop privileges' >> /usr/local/bin/opencode-entrypoint.sh && \
    echo 'if [ "$(id -u)" = "0" ]; then' >> /usr/local/bin/opencode-entrypoint.sh && \
    echo '  # Fix ownership of any root-owned directories' >> /usr/local/bin/opencode-entrypoint.sh && \
    echo '  for dir in .config .local .local/share .local/state .local/share/opencode workspace; do' >> /usr/local/bin/opencode-entrypoint.sh && \
    echo '    dir_path="/home/opencode/$dir"' >> /usr/local/bin/opencode-entrypoint.sh && \
    echo '    if [ -d "$dir_path" ] && [ "$(stat -c %U "$dir_path" 2>/dev/null)" = "root" ]; then' >> /usr/local/bin/opencode-entrypoint.sh && \
    echo '      chown -R opencode:opencode "$dir_path"' >> /usr/local/bin/opencode-entrypoint.sh && \
    echo '    fi' >> /usr/local/bin/opencode-entrypoint.sh && \
    echo '  done' >> /usr/local/bin/opencode-entrypoint.sh && \
    echo '  # Drop privileges and run as opencode user' >> /usr/local/bin/opencode-entrypoint.sh && \
    echo '  exec runuser -u opencode -- "$@"' >> /usr/local/bin/opencode-entrypoint.sh && \
    echo 'else' >> /usr/local/bin/opencode-entrypoint.sh && \
    echo '  # Already running as non-root user (e.g., Kubernetes with runAsUser)' >> /usr/local/bin/opencode-entrypoint.sh && \
    echo '  exec "$@"' >> /usr/local/bin/opencode-entrypoint.sh && \
    echo 'fi' >> /usr/local/bin/opencode-entrypoint.sh && \
    chmod +x /usr/local/bin/opencode-entrypoint.sh

# Expose the default port (can be overridden)
EXPOSE 4000

# Set default environment variables
ENV OPENCODE_HOSTNAME=0.0.0.0
ENV OPENCODE_PORT=4000

# Built-in health check (Compose overrides this). /health is served unauthenticated; the
# real status endpoint /api/info requires the server password and is checked by the CI smoke test
HEALTHCHECK --interval=30s --timeout=10s --start-period=40s --retries=3 \
  CMD curl -fsS -o /dev/null http://127.0.0.1:4000/health || exit 1

# Don't switch users here - entrypoint handles it
WORKDIR /home/opencode/workspace

# Run the OpenCode server via entrypoint
ENTRYPOINT ["/usr/local/bin/opencode-entrypoint.sh", "opencode", "serve", "--hostname", "0.0.0.0", "--port", "4000"]
