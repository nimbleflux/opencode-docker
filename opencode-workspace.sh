#!/bin/bash
# Optional git bootstrap for the workspace, then exec the requested command.
# Inert unless WORKSPACE_GIT_URL is set.
#
#   WORKSPACE_GIT_URL               repository to clone into (or fast-forward in) the workspace
#   WORKSPACE_DIR                   the workspace directory (default /home/opencode/workspace)
#   WORKSPACE_GIT_REF               branch to check out (default main)
#   WORKSPACE_GIT_NAME              commit identity written into the clone (user.name)
#   WORKSPACE_GIT_EMAIL             commit identity written into the clone (user.email)
#   WORKSPACE_GIT_CREDENTIALS_FILE  git-credentials file for private HTTP(S) remotes
#
# SSH remotes use git's own settings (GIT_SSH_COMMAND, known_hosts). The script runs as the
# opencode user, so everything it clones is writable by that user.
set -euo pipefail

[ -n "${WORKSPACE_GIT_URL:-}" ] || exec "$@"

log() { echo "[opencode-workspace] $*"; }

WORKSPACE_DIR="${WORKSPACE_DIR:-/home/opencode/workspace}"
WORKSPACE_GIT_REF="${WORKSPACE_GIT_REF:-main}"

# One credential store for every git call: the secret stays in the file, never in the URL
git() {
    if [ -n "${WORKSPACE_GIT_CREDENTIALS_FILE:-}" ]; then
        command git -c "credential.helper=store --file=${WORKSPACE_GIT_CREDENTIALS_FILE}" "$@"
    else
        command git "$@"
    fi
}

if [ -d "$WORKSPACE_DIR/.git" ]; then
    # Local work is kept: a checkout that no longer fast-forwards is served as it is
    if git -C "$WORKSPACE_DIR" pull --ff-only; then
        log "updated $WORKSPACE_DIR"
    else
        log "WARNING: could not update $WORKSPACE_DIR; serving the existing checkout"
    fi
else
    log "cloning $WORKSPACE_GIT_URL into $WORKSPACE_DIR"
    git clone --branch "$WORKSPACE_GIT_REF" "$WORKSPACE_GIT_URL" "$WORKSPACE_DIR"
fi

if [ -n "${WORKSPACE_GIT_NAME:-}" ]; then
    git -C "$WORKSPACE_DIR" config user.name "$WORKSPACE_GIT_NAME"
fi
if [ -n "${WORKSPACE_GIT_EMAIL:-}" ]; then
    git -C "$WORKSPACE_DIR" config user.email "$WORKSPACE_GIT_EMAIL"
fi
log "workspace is at $(git -C "$WORKSPACE_DIR" rev-parse --short HEAD) ($WORKSPACE_GIT_REF)"

exec "$@"
