# ZeroClaw — Home Assistant Addon

> **For AI assistants:** This file is the single source of truth for this project. Read it fully before making any changes.

---

## What this repo is

A **Home Assistant Add-on** that runs [ZeroClaw](https://github.com/zeroclaw-labs/zeroclaw) as a persistent background service inside a Docker container, exposing its gateway/web UI on port **42617**.

ZeroClaw is a Rust-based personal AI assistant (CLI + daemon + gateway). It connects to LLM providers (Anthropic, OpenAI, Ollama, etc.), runs channels (Discord, Telegram, webhooks), and exposes a REST/WebSocket gateway.

---

## Repository structure

```
zeroClaw/
├── CONTEXT.md                         ← YOU ARE HERE — full project context
├── repository.yaml                    ← Identifies this as an HA addon repository
├── zeroclaw/                          ← The addon folder (HA Supervisor scans this)
│   ├── config.yaml                    ← Addon metadata: name, version, port, options
│   ├── Dockerfile                     ← Container definition
│   ├── run.sh                         ← Entrypoint script (runs inside the container)
│   ├── DOCS.md                        ← User-facing documentation
│   └── CHANGELOG.md
├── .devcontainer/
│   └── devcontainer.json              ← VS Code devcontainer config (HA dev environment)
├── .vscode/
│   └── tasks.json                     ← VS Code task: "Start Home Assistant"
└── plans/
    ├── ha-addon-dev-environment.md    ← Research notes on HA addon dev best practices
    └── zeroclaw-ha-addon-plan.md      ← Detailed build plan for this addon
```

---

## How the addon works

```
HA Supervisor
  └── Starts zeroclaw/ addon container
        └── Dockerfile: ghcr.io/home-assistant/base-debian:latest
              + Node 22 multi-stage build for web frontend → /opt/zeroclaw/web/dist
              + zeroclaw v0.7.3 prebuilt binary (installed via install.sh)
              + python3 (for config bootstrap scripting in run.sh)
              + run.sh entrypoint
        └── run.sh:
              reads options from /data/options.json via bashio
              symlinks /root/.zeroclaw → /data/.zeroclaw (persistent volume)
              first run: zeroclaw onboard --quick, patches config for v0.7.3 bug workarounds
              subsequent runs: re-injects kind + canonical key if missing
              exec zeroclaw daemon --host 0.0.0.0
        └── zeroclaw daemon binds gateway on 0.0.0.0:42617
              → accessible at http://homeassistant.local:42617
```

### Key technical decisions

| Decision | Choice | Why |
|----------|--------|-----|
| Base image | `ghcr.io/home-assistant/base-debian:latest` | ZeroClaw prebuilt binary is glibc-linked; Alpine (default HA base) doesn't work |
| Install method | `install.sh --prebuilt --skip-onboard` | Downloads pre-compiled binary (~28MB), no Rust toolchain needed |
| Binary location | `/root/.cargo/bin/zeroclaw` → symlinked to `/usr/local/bin/zeroclaw` | Installer puts it in cargo bin; symlink makes it available system-wide |
| Web frontend | Built from `web/` in zeroclaw repo via Node 22 multi-stage build; placed at `/opt/zeroclaw/web/dist` | `web_dist_dir` in config.toml must point here for the dashboard to load |
| Daemon command | `zeroclaw daemon --host 0.0.0.0` | `daemon` = gateway + channels + heartbeat + scheduler in one process; `--host 0.0.0.0` binds to all interfaces (required for container networking) |
| Port | 42617 | ZeroClaw's default gateway port |
| Data dir | `/data` | HA Supervisor standard persistent volume |
| Config persistence | `/root/.zeroclaw` symlinked to `/data/.zeroclaw` | Container layer is ephemeral; symlink to HA persistent volume keeps config across restarts |
| Provider config | Canonical key format `["providers"."models"."custom:<url>"]` | Workaround for v0.7.3 alias resolution bug (bug #6180) — see `.kilo/skills/zeroclaw-ha-addon/SKILL.md` |

---

## Current state (what has been done)

- [x] All addon files created and verified
- [x] `docker build` succeeds — image builds in ~3-4min first time, ~5s for run.sh-only changes
- [x] `zeroclaw --version` returns `zeroclaw 0.7.3` inside the container
- [x] `zeroclaw daemon --host 0.0.0.0` starts successfully
- [x] `GET http://localhost:42617/health` returns `{"status":"ok"}` with all components healthy
- [x] Web dashboard serves at `http://localhost:42617` (`web_dist_dir` configured)
- [x] LLM requests work: `POST /webhook {"message":"pong"}` → `{"model":"claude-opus-4-7","response":"pong"}`
- [x] Config persists across restarts (`/root/.zeroclaw` → `/data/.zeroclaw` symlink)
- [x] HA addon options: `provider`, `provider_base_url`, `api_key`, `model`, `log_level`
- [x] Kilo skills created: `.kilo/skills/zeroclaw-ha-addon/` and `.kilo/skills/ha-addon-devenv/`
- [x] VS Code devcontainer config created (`.devcontainer/devcontainer.json`)
- [x] VS Code task created (`.vscode/tasks.json` → "Start Home Assistant")

### What still needs to happen

- [ ] Open devcontainer in VS Code → "Reopen in Container"
- [ ] Run Task: "Start Home Assistant" inside the container
- [ ] Complete HA onboarding at `http://localhost:7123`
- [ ] Install and test the ZeroClaw addon from HA Local Apps
- [ ] Verify gateway at `http://localhost:42617` from within HA

---

## Dev environment setup

### Prerequisites (already installed on this machine)
- Docker Desktop 29.4.0 ✅
- VS Code 1.117.0 ✅
- Dev Containers extension v0.454.0 ✅
- Docker path configured in VS Code settings ✅

### To start the devcontainer

1. In VS Code: `Cmd+Shift+P` → **"Dev Containers: Reopen in Container"**
2. Wait for `ghcr.io/home-assistant/devcontainer:5-apps` to pull (~500MB, first time only)
3. Once inside: Terminal → **Run Task → "Start Home Assistant"** (runs `supervisor_run`)
4. HA boots at `http://localhost:7123`
5. Complete HA onboarding wizard (create account, etc.)
6. Go to **Settings → Apps → App Store** → 3-dot menu → **"Check for updates"**
7. ZeroClaw appears under **Local Apps** → Install → Start
8. ZeroClaw gateway: `http://localhost:42617`

### Quick standalone Docker test (no HA needed)

```bash
# Build
cd zeroclaw/
docker build -t local/zeroclaw-addon .

# Run
docker run --rm \
  -v /tmp/zeroclaw-test-data:/data \
  -p 42617:42617 \
  --entrypoint /usr/local/bin/zeroclaw \
  local/zeroclaw-addon \
  daemon --host 0.0.0.0

# Health check (in another terminal)
curl http://localhost:42617/health
```

---

## Debugging guide

### Addon doesn't appear in HA Local Apps

1. Check `config.yaml` is valid YAML: `python3 -c "import yaml; yaml.safe_load(open('zeroclaw/config.yaml'))"`
2. In HA: Settings → System → Logs → select **"Supervisor"** from dropdown
3. Click "Check for updates" in App Store, then hard-refresh browser (`Cmd+Shift+R`)

### Container fails to start

Check HA addon logs:
- HA UI → Settings → Apps → ZeroClaw → **Logs** tab
- Or in devcontainer terminal: `docker logs <container_id>`

Common issues:
- `zeroclaw: not found` → binary not on PATH; check symlink: `ls -la /usr/local/bin/zeroclaw`
- `Error relocating zeroclaw: symbol not found` → wrong base image (Alpine instead of Debian); check `FROM` line in Dockerfile
- `Address already in use` → port 42617 already taken; check `docker ps`

### Gateway not reachable at port 42617

- Verify `--host 0.0.0.0` is in the `run.sh` command (not `127.0.0.1`)
- Check port mapping in `config.yaml`: `ports: 42617/tcp: 42617`
- Test from inside container: `curl http://127.0.0.1:42617/health`

### ZeroClaw starts but shows "pairing required"

This is expected on first run. Visit `http://localhost:42617` in a browser — you'll see a pairing code in the logs. Use it to pair, then configure your LLM provider API key via the web UI.

### Devcontainer fails to open ("docker not found")

VS Code settings should already have the Docker path. If not:
1. Open VS Code Settings (`Cmd+,`)
2. Search for `dev.containers.dockerPath`
3. Set to `/usr/local/bin/docker`
4. Also set `remote.containers.dockerPath` to `/usr/local/bin/docker`
5. Reload VS Code window

---

## Key files explained

### `zeroclaw/config.yaml`

```yaml
name: "ZeroClaw"
version: "0.7.3"          # Must match zeroclaw binary version
slug: "zeroclaw"           # Unique ID — must match folder name
arch: [amd64, aarch64]    # Supported architectures
ports:
  42617/tcp: 42617         # ZeroClaw gateway port
map:
  - type: data             # /data volume for persistent storage
    read_only: false
options:
  log_level: "info"        # User-configurable in HA UI
schema:
  log_level: "list(trace|debug|info|warn|error)"
```

### `zeroclaw/Dockerfile`

```dockerfile
FROM node:22-alpine AS web-builder  # Stage 0: clone web/ and build frontend
RUN git clone --sparse ... zeroclaw && npm ci && npm run build

FROM ghcr.io/home-assistant/base-debian:latest  # Stage 1: runtime
RUN apt-get install -y bash curl git ca-certificates
RUN curl ... install.sh | bash -s -- --prebuilt --skip-onboard
    && ln -sf /root/.cargo/bin/zeroclaw /usr/local/bin/zeroclaw
COPY --from=web-builder /web/dist /opt/zeroclaw/web/dist
COPY run.sh /
CMD ["/run.sh"]
```

### `zeroclaw/run.sh`

```bash
#!/usr/bin/with-contenv bashio
# Reads HA options: log_level, provider, provider_base_url, api_key, model
# Symlinks /root/.zeroclaw → /data/.zeroclaw (persistent volume)
# First run: zeroclaw onboard --quick, patches config.toml for v0.7.3 bugs
#   - Uses canonical key ["providers"."models"."custom:<url>"] to fix alias resolution
#   - Sets gateway host=0.0.0.0, pairing=false, web_dist_dir
# Subsequent runs: re-injects kind and canonical key if stripped by web UI saves
# exec zeroclaw daemon --host 0.0.0.0  (foreground)
```

### `.devcontainer/devcontainer.json`

Uses `ghcr.io/home-assistant/devcontainer:5-apps` — an official HA image that runs a full Supervisor + HA stack. Your addon folder is automatically mounted at `/mnt/supervisor/addons/local/zeroClaw` and detected as a Local App.

Ports mapped:
- `7123` → HA web UI (inside container port 8123)
- `7357` → HA debug port (inside container port 4357)
- `42617` → ZeroClaw gateway (same port inside and outside container)

---

## ZeroClaw API reference (for integration work)

Base URL: `http://localhost:42617`

| Endpoint | Method | Description |
|----------|--------|-------------|
| `/health` | GET | Health check — returns component status |
| `/pair` | POST | Pair a new client (header: `X-Pairing-Code: <code>`) |
| `/webhook` | POST | Send a message: `{"message": "your prompt"}` |
| `/api/*` | GET/POST | REST API (requires bearer token after pairing) |
| `/ws/chat` | WebSocket | Real-time agent chat |
| `/metrics` | GET | Prometheus metrics |

---

## ZeroClaw CLI reference (useful inside the container)

```bash
zeroclaw --version                    # Check version
zeroclaw daemon --host 0.0.0.0        # Start daemon (what run.sh does)
zeroclaw daemon --host 0.0.0.0 -p 42617  # Explicit port
zeroclaw status                       # Show system status
zeroclaw doctor                       # Run diagnostics
zeroclaw config show                  # Show current config
zeroclaw onboard                      # Re-run onboarding wizard (interactive)
```

---

## Links

- [ZeroClaw GitHub](https://github.com/zeroclaw-labs/zeroclaw)
- [ZeroClaw Docker docs](https://github.com/zeroclaw-labs/zeroclaw/blob/master/docs/book/src/setup/container.md)
- [HA Addon tutorial](https://developers.home-assistant.io/docs/add-ons/tutorial)
- [HA Addon testing](https://developers.home-assistant.io/docs/add-ons/testing)
- [HA Addon config reference](https://developers.home-assistant.io/docs/add-ons/configuration)
- [HA Devcontainer setup](https://developers.home-assistant.io/docs/setup_devcontainer_environment)
