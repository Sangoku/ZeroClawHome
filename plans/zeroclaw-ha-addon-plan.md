# ZeroClaw HA Addon — Plan

## Goal

Build a Home Assistant Add-on that runs ZeroClaw as a persistent background service (daemon), accessible via its gateway/web UI on port **42617**.

ZeroClaw ships an official multi-arch Docker image (`zeroclawlabs/zeroclaw:latest`), so the addon wraps that image — no Rust compilation needed.

---

## Step 1: Setup Dev Environment for Testing

This is the first and most important step. The goal is to have a local Home Assistant instance running inside Docker where you can install, test, and iterate on the addon without touching a real HA device.

### What you need

| Tool | Purpose |
|------|---------|
| [Docker Desktop](https://docs.docker.com/desktop/install/mac-install/) | Runs all containers |
| [VS Code](https://code.visualstudio.com/) | Editor + devcontainer host |
| [Dev Containers extension](https://marketplace.visualstudio.com/items?itemName=ms-vscode-remote.remote-containers) | Opens the project inside the HA dev container |
| Git | Clone/manage the repo |

### How it works

The official HA devcontainer image (`ghcr.io/home-assistant/devcontainer:5-apps`) runs a full **Home Assistant + Supervisor** stack inside Docker. Any addon folder in your repo is automatically detected as a **Local App** in the HA UI — no need to publish or add a remote repo URL.

```mermaid
flowchart TD
    A[VS Code opens repo] --> B[Reopen in Container]
    B --> C[Docker pulls HA devcontainer image]
    C --> D[Run Task: Start Home Assistant]
    D --> E[Full HA + Supervisor boots at http://localhost:7123]
    E --> F[ZeroClaw addon auto-detected as Local App]
    F --> G[Install and start addon in HA UI]
    G --> H[ZeroClaw gateway at http://localhost:42617]
    H --> I[Edit files in VS Code]
    I --> J[Rebuild addon in HA UI]
    J --> H
```

### Files to create

```
zeroclaw-ha-addon/                  ← repo root
├── repository.yaml
├── zeroclaw/
│   ├── config.yaml
│   ├── Dockerfile
│   ├── run.sh
│   └── DOCS.md
├── .devcontainer/
│   └── devcontainer.json
└── .vscode/
    └── tasks.json
```

### Setup steps (ordered)

1. **Create the repo** `zeroclaw-ha-addon` (can be local-only for now)
2. **Create all addon files** (`config.yaml`, `Dockerfile`, `run.sh`, `repository.yaml`)
3. **Add `.devcontainer/devcontainer.json`** — tells VS Code to use the HA devcontainer image
4. **Add `.vscode/tasks.json`** — adds the "Start Home Assistant" task
5. **Open repo in VS Code** → click "Reopen in Container" when prompted
6. **Run Task: Start Home Assistant** (Terminal → Run Task)
7. **Open `http://localhost:7123`** → complete HA onboarding wizard
8. **Go to Settings → Apps → App Store** → 3-dot menu → "Check for updates"
9. **ZeroClaw appears in Local Apps** → Install → Start
10. **Open `http://localhost:42617`** → ZeroClaw gateway is live

### Quick sanity test (Docker only, no HA)

Before wiring into HA, verify the container works standalone:

```bash
docker run --rm \
  -v /tmp/zeroclaw-data:/data \
  -p 42617:42617 \
  -e ZEROCLAW_ALLOW_PUBLIC_BIND=1 \
  zeroclawlabs/zeroclaw:latest
```

If `http://localhost:42617` responds → the image works on your machine.

---

## Step 2: Addon Files (what gets built)

### `repository.yaml`

```yaml
name: ZeroClaw Addons
url: https://github.com/zeroclaw-labs/zeroclaw-ha-addon
maintainer: ZeroClaw Labs
```

### `zeroclaw/config.yaml`

```yaml
name: "ZeroClaw"
version: "0.7.3"
slug: "zeroclaw"
description: "Personal AI assistant — persistent service with gateway on port 42617"
url: "https://github.com/zeroclaw-labs/zeroclaw"
arch:
  - amd64
  - aarch64

# Comment out during local dev to force local docker build
image: "zeroclawlabs/zeroclaw:{version}"

init: false
startup: application

ports:
  42617/tcp: 42617

map:
  - type: data
    read_only: false

options:
  log_level: "info"

schema:
  log_level: "list(trace|debug|info|warn|error)"
```

### `zeroclaw/Dockerfile`

```dockerfile
FROM zeroclawlabs/zeroclaw:latest

COPY run.sh /
RUN chmod a+x /run.sh

CMD ["/run.sh"]
```

### `zeroclaw/run.sh`

```bash
#!/usr/bin/with-contenv bashio

LOG_LEVEL="$(bashio::config 'log_level')"

bashio::log.info "Starting ZeroClaw (log level: ${LOG_LEVEL})..."

export ZEROCLAW_DATA_DIR="/data"
export RUST_LOG="${LOG_LEVEL}"
export ZEROCLAW_ALLOW_PUBLIC_BIND="1"

exec zeroclaw service run
```

### `.devcontainer/devcontainer.json`

```json
{
  "name": "ZeroClaw HA Addon Dev",
  "image": "ghcr.io/home-assistant/devcontainer:5-apps",
  "overrideCommand": false,
  "remoteUser": "vscode",
  "appPort": ["7123:8123", "7357:4357"],
  "postStartCommand": "bash devcontainer_bootstrap",
  "runArgs": ["-e", "GIT_EDITOR=code --wait", "--privileged"],
  "workspaceFolder": "/mnt/supervisor/addons/local/${localWorkspaceFolderBasename}",
  "workspaceMount": "source=${localWorkspaceFolder},target=${containerWorkspaceFolder},type=bind,consistency=cached",
  "containerEnv": {
    "WORKSPACE_DIRECTORY": "${containerWorkspaceFolder}",
    "SUPERVISOR_CHANNEL": "beta"
  },
  "customizations": {
    "vscode": {
      "extensions": ["timonwong.shellcheck", "esbenp.prettier-vscode", "redhat.vscode-yaml"],
      "settings": {
        "editor.formatOnSave": true,
        "files.trimTrailingWhitespace": true
      }
    }
  },
  "mounts": [
    "type=volume,target=/var/lib/docker",
    "type=volume,target=/var/lib/containerd",
    "type=volume,target=/mnt/supervisor",
    "type=tmpfs,target=/tmp"
  ]
}
```

### `.vscode/tasks.json`

```json
{
  "version": "2.0.0",
  "tasks": [
    {
      "label": "Start Home Assistant",
      "type": "shell",
      "command": "supervisor_run",
      "group": { "kind": "test", "isDefault": true },
      "presentation": { "reveal": "always", "panel": "new" },
      "problemMatcher": []
    }
  ]
}
```

---

## Key Notes

- **`image:` in `config.yaml`:** Comment it out during dev to force a local `docker build`. Uncomment for production so HA pulls the pre-built image from Docker Hub.
- **`ZEROCLAW_ALLOW_PUBLIC_BIND=1`:** Required so ZeroClaw binds to `0.0.0.0` — without it the gateway is only reachable inside the container.
- **First run:** ZeroClaw bootstraps a default config. Users visit `http://homeassistant.local:42617` to set their LLM provider API keys via ZeroClaw's own web UI.
- **Data persistence:** ZeroClaw's SQLite memory and config live in `/data` (HA Supervisor volume). Without this mount, every restart loses history.
- **Port 42617:** ZeroClaw's default gateway port. Exposed directly — no ingress proxy needed for local use.
