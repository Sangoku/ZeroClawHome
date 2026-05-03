# Home Assistant Addon / Integration — Local Dev Environment Best Practices

> **User preference:** Docker-based workflow (devcontainer)

---

## 1. Addon vs Integration — What Are You Building?

Before setting up a dev environment, it's important to understand the two main extension types:

| Type | What it is | Language | Runs as |
|------|-----------|----------|---------|
| **Add-on** | A standalone service/app packaged as a Docker container, managed by the HA Supervisor | Any (Bash, Python, Node, etc.) | Separate Docker container |
| **Custom Integration** | Python code that extends HA's entity/device model (sensors, switches, etc.) | Python only | Inside the HA process |

**Choose an Add-on if:**
- You need to run a separate service (e.g., a web server, MQTT broker, custom daemon)
- You want to package third-party software for HA users
- Your app needs its own persistent storage, ports, or system access

**Choose a Custom Integration if:**
- You want to add new devices/sensors/entities to HA
- You want to create automations, config flows, or UI panels
- You are extending HA's internal state machine

---

## 2. Recommended Docker-Based Dev Environment

The official and recommended approach uses **VS Code + Dev Containers** (Docker under the hood). This works on macOS, Linux, and Windows (via WSL2).

### Prerequisites

- [Docker Desktop](https://docs.docker.com/desktop/install/mac-install/) (macOS) or Docker Engine (Linux)
- [Visual Studio Code](https://code.visualstudio.com/)
- VS Code extension: [Dev Containers](https://marketplace.visualstudio.com/items?itemName=ms-vscode-remote.remote-containers)
- Git

---

## 3. Add-on Dev Environment Setup (Docker Devcontainer)

### 3.1 Repository Structure

```
my-addon-repo/
├── repository.yaml          # Required: identifies this as an HA addon repo
├── my_addon/
│   ├── config.yaml          # Addon metadata & configuration schema
│   ├── Dockerfile           # Container definition
│   ├── run.sh               # Entrypoint script
│   ├── DOCS.md              # User documentation
│   ├── CHANGELOG.md
│   ├── icon.png
│   ├── logo.png
│   └── translations/
│       └── en.yaml
├── .devcontainer/
│   └── devcontainer.json    # VS Code devcontainer config
└── .vscode/
    └── tasks.json           # VS Code tasks (Start HA, etc.)
```

### 3.2 `repository.yaml` (root of repo)

```yaml
name: My Addon Repository
url: https://github.com/yourname/my-addon-repo
maintainer: Your Name <you@example.com>
```

### 3.3 `config.yaml` (inside addon folder)

```yaml
name: "My Addon"
version: "1.0.0"
slug: "my_addon"
description: "What my addon does"
arch:
  - aarch64
  - amd64
init: false
# Optional: expose ports
ports:
  8080/tcp: 8080
# Optional: map HA config/share/ssl
map:
  - type: share
    read_only: false
# Optional: user-configurable options
options:
  target: "default_value"
schema:
  target: str
```

### 3.4 `Dockerfile`

```dockerfile
FROM ghcr.io/home-assistant/base:latest

# Install dependencies
RUN apk add --no-cache bash

# Copy addon files
COPY run.sh /
RUN chmod a+x /run.sh

CMD [ "/run.sh" ]
```

### 3.5 `run.sh`

```bash
#!/usr/bin/with-contenv bashio

# Read config option
TARGET="$(bashio::config 'target')"
echo "Hello from addon! Target: ${TARGET}"
```

> **Note:** Use UNIX line endings (LF), not Windows (CRLF).

### 3.6 `.devcontainer/devcontainer.json`

Copy the official file from the HA devcontainer repo:

```json
{
  "name": "HA Addon Dev",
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
      "extensions": ["timonwong.shellcheck", "esbenp.prettier-vscode"],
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

### 3.7 `.vscode/tasks.json`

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

### 3.8 Workflow

```mermaid
flowchart TD
    A[Open repo in VS Code] --> B[Reopen in Container]
    B --> C[Docker pulls devcontainer image]
    C --> D[Run Task: Start Home Assistant]
    D --> E[HA boots at http://localhost:7123]
    E --> F[Your addon appears in Local Apps]
    F --> G[Install and test addon]
    G --> H[Edit code in VS Code]
    H --> I[Rebuild addon in HA UI]
    I --> G
```

---

## 4. Custom Integration Dev Environment Setup

### 4.1 Repository Structure

```
homeassistant-core/           # Forked HA core repo
└── homeassistant/
    └── components/
        └── your_integration/
            ├── __init__.py
            ├── manifest.json
            ├── config_flow.py
            ├── sensor.py
            ├── strings.json
            └── translations/
                └── en.json
```

Or for a **custom component** (outside core):

```
custom_components/
└── your_integration/
    ├── __init__.py
    ├── manifest.json
    ├── config_flow.py
    └── sensor.py
```

### 4.2 `manifest.json`

```json
{
  "domain": "your_integration",
  "name": "Your Integration",
  "version": "1.0.0",
  "codeowners": ["@yourname"],
  "dependencies": [],
  "documentation": "https://github.com/yourname/your-integration",
  "integration_type": "hub",
  "iot_class": "local_polling",
  "requirements": []
}
```

### 4.3 Devcontainer for Core Development

1. Fork [home-assistant/core](https://github.com/home-assistant/core)
2. Clone your fork
3. Open in VS Code → "Reopen in Container"
4. Run Task: **Run Home Assistant Core**
5. Access at `http://localhost:8123`
6. Use scaffold script: `python3 -m script.scaffold integration`

### 4.4 Workflow

```mermaid
flowchart TD
    A[Fork HA core on GitHub] --> B[Clone fork locally]
    B --> C[Open in VS Code devcontainer]
    C --> D[Run scaffold script]
    D --> E[Write integration code]
    E --> F[Run HA Core via VS Code task]
    F --> G[Test at localhost:8123]
    G --> H[Debug with F5 breakpoints]
    H --> E
```

---

## 5. Local Docker Build and Test Without Devcontainer

If you prefer a more manual Docker workflow for addons:

### Build

```bash
cd my_addon/
docker build -t local/my-addon .
```

### Run

```bash
docker run \
  --rm \
  -v /tmp/my_addon_data:/data \
  -p 8080:8080 \
  local/my-addon
```

### Multi-arch build (e.g., for ARM/Raspberry Pi)

```bash
docker build \
  --platform linux/arm64 \
  -t local/my-addon-arm64 \
  .
```

---

## 6. Best Practices

### General

- Use **semantic versioning** (`1.0.0`) or **CalVer** (`2024.1.0`) for addon versions
- Always specify supported `arch` in `config.yaml`
- Use `bashio` for config parsing in shell scripts — it's pre-installed in HA base images
- Store persistent data in `/data` (mapped as a Docker volume by Supervisor)
- Use `DOCS.md` for user-facing documentation

### Dockerfile

- Base on `ghcr.io/home-assistant/base:latest` (Alpine-based, minimal)
- Pin base image versions for production stability
- Add required labels if not using HA GitHub Actions builder:
  ```dockerfile
  LABEL \
    io.hass.version="1.0.0" \
    io.hass.type="app" \
    io.hass.arch="aarch64|amd64"
  ```

### Config / Options

- Define all user options in `config.yaml` under `options` (defaults) and `schema` (types)
- Use `bashio::config` to read options at runtime
- Never hardcode secrets — use HA's secrets mechanism

### Testing

- Use the devcontainer for integration testing (full HA + Supervisor stack)
- Use standalone `docker build` + `docker run` for quick unit-level container tests
- Check logs via HA UI → Settings → System → Logs → select "Supervisor"

### Code Quality

- Use `shellcheck` for shell scripts (included in devcontainer)
- Use `prettier` for YAML/JSON formatting (included in devcontainer)
- For Python integrations: use `ruff`, `mypy`, and `pytest` (all available in HA core devcontainer)

---

## 7. Key URLs

| Resource | URL |
|----------|-----|
| HA Developer Docs | https://developers.home-assistant.io |
| Addon Tutorial | https://developers.home-assistant.io/docs/add-ons/tutorial |
| Addon Testing | https://developers.home-assistant.io/docs/add-ons/testing |
| Addon Config Reference | https://developers.home-assistant.io/docs/add-ons/configuration |
| Devcontainer Setup | https://developers.home-assistant.io/docs/setup_devcontainer_environment |
| Integration Scaffold | https://developers.home-assistant.io/docs/creating_component_index |
| Example Custom Config | https://github.com/home-assistant/example-custom-config |
| HA Devcontainer Repo | https://github.com/home-assistant/devcontainer |
| Bashio | https://github.com/hassio-addons/bashio |
