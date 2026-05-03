---
name: ha-addon-devenv
description: >
  Operational how-to for the ZeroClaw HA addon dev environment. Load this when
  you need to build, restart, test, debug, or manipulate the running addon container.
  Covers the exact commands for the build→restart→verify cycle.
---

# ZeroClaw HA Addon — Dev Environment Operations

## Environment overview

This is a VS Code devcontainer running `ghcr.io/home-assistant/devcontainer:5-apps`.
Inside it, Docker runs a full HA Supervisor stack plus the ZeroClaw addon container.

### Running containers

```
addon_local_zeroclaw     image: local/aarch64-addon-zeroclaw:0.7.3   ← ZeroClaw addon
homeassistant            image: ghcr.io/home-assistant/qemuarm-64-homeassistant:*
hassio_supervisor        image: ghcr.io/home-assistant/aarch64-hassio-supervisor:*
hassio_cli               image: ghcr.io/home-assistant/aarch64-hassio-cli:*
hassio_dns / audio / multicast / observer   ← HA system services
```

### Key paths

| Path | What it is |
|------|-----------|
| `/mnt/supervisor/addons/local/zeroClaw/` | Addon source files (workspace root) |
| `/mnt/supervisor/addons/local/zeroClaw/zeroclaw/` | The addon folder (Dockerfile, config.yaml, run.sh) |
| `/mnt/supervisor/addons/data/local_zeroclaw/` | Persistent addon data volume |
| `/mnt/supervisor/addons/data/local_zeroclaw/.zeroclaw/` | ZeroClaw config, sessions, memory |
| `/mnt/supervisor/addons/data/local_zeroclaw/options.json` | HA addon options (set in HA UI) |

---

## The build → restart → verify cycle

This is the core workflow. Run these three steps after any change to `Dockerfile`, `run.sh`, or `config.yaml`.

### Step 1 — Rebuild the image

```bash
docker build --platform linux/arm64 \
  -t local/aarch64-addon-zeroclaw:0.7.3 \
  /mnt/supervisor/addons/local/zeroClaw/zeroclaw/
```

Layer caching is aggressive — only changed layers rebuild:
- First build: ~3-4 min (web-builder clones + npm build + zeroclaw install)
- `run.sh`-only change: ~5 seconds (all layers cached)
- `Dockerfile` apt-get change: ~30 seconds

### Step 2 — Restart via Supervisor

```bash
docker exec hassio_cli ha apps restart local_zeroclaw
```

**CRITICAL:** Do NOT use `docker restart addon_local_zeroclaw` — that restarts the same
container and does not pick up the new image. Always use `ha apps restart`.

### Step 3 — Verify

```bash
# Wait for startup (~8s), then check logs
sleep 8 && docker logs addon_local_zeroclaw 2>&1 | tail -20

# Health check (should return {"status":"ok",...})
curl -s http://127.0.0.1:42617/health

# End-to-end LLM test (should return {"model":"claude-opus-4-7","response":"pong"})
curl -s --max-time 30 -X POST http://127.0.0.1:42617/webhook \
  -H "Content-Type: application/json" \
  -d '{"message": "reply with just the word pong"}'

# Web dashboard (should return HTML)
curl -s http://127.0.0.1:42617/ | head -3
```

---

## Log inspection

```bash
# All logs
docker logs addon_local_zeroclaw 2>&1

# Tail live
docker logs -f addon_local_zeroclaw 2>&1

# Filter for errors and provider issues
docker logs addon_local_zeroclaw 2>&1 | grep -E "ERROR|WARN.*provider|model=|401|403|kind"

# Check startup specifically
docker logs addon_local_zeroclaw 2>&1 | grep -E "Gateway listening|Web dashboard|kind injected|bootstrapp|onboard"
```

---

## Exec into the running container

```bash
docker exec addon_local_zeroclaw bash

# Useful commands inside the container:
cat /root/.zeroclaw/config.toml          # live config (symlink → /data/.zeroclaw/)
ls -la /root/.zeroclaw                   # confirm it's a symlink
zeroclaw config list                     # all resolved config values
zeroclaw config get providers.fallback   # check provider resolution
curl -s http://127.0.0.1:42617/health    # health from inside
```

---

## Reading and writing the persistent config

### Read from host (container running or stopped)

```bash
cat /mnt/supervisor/addons/data/local_zeroclaw/.zeroclaw/config.toml
ls /mnt/supervisor/addons/data/local_zeroclaw/.zeroclaw/
```

Note: the host path is root-owned. Use `sudo` or write via a container.

### Write via running container (simplest)

```bash
docker exec addon_local_zeroclaw sed -i 's/old/new/' /root/.zeroclaw/config.toml
```

### Write via throwaway container (when addon is stopped)

```bash
docker run --rm \
  -v /mnt/supervisor/addons/data/local_zeroclaw:/data \
  alpine \
  sh -c 'cat > /data/.zeroclaw/config.toml << "TOML"
schema_version = 2
...
TOML
echo OK && cat /data/.zeroclaw/config.toml'
```

### Write via ZeroClaw API (while daemon is running — preferred for config)

```bash
# GET current config
curl -s http://127.0.0.1:42617/api/config

# PUT new config (full TOML replacement)
curl -X PUT http://127.0.0.1:42617/api/config \
  -H "Content-Type: application/toml" \
  --data-binary "$(cat /path/to/config.toml)"
```

---

## Wipe and fresh start

Use this to trigger re-onboarding (e.g. after changing provider options in HA UI).

```bash
# 1. Stop the addon
docker exec hassio_cli ha apps stop local_zeroclaw

# 2. Wipe persistent zeroclaw data
docker run --rm \
  -v /mnt/supervisor/addons/data/local_zeroclaw:/data \
  alpine sh -c 'rm -rf /data/.zeroclaw && echo wiped'

# 3. Start fresh (triggers zeroclaw onboard on first run)
docker exec hassio_cli ha apps start local_zeroclaw

# 4. Watch logs
sleep 10 && docker logs addon_local_zeroclaw 2>&1 | tail -30
```

---

## Supervisor API (via hassio_cli)

```bash
docker exec hassio_cli ha apps restart local_zeroclaw
docker exec hassio_cli ha apps stop local_zeroclaw
docker exec hassio_cli ha apps start local_zeroclaw
docker exec hassio_cli ha apps info local_zeroclaw
docker exec hassio_cli ha apps logs local_zeroclaw
```

---

## Port mapping

| Host port | Container port | Service |
|-----------|---------------|---------|
| 42617 | 42617 | ZeroClaw gateway + web UI |
| 7123 | 8123 | Home Assistant web UI |
| 4357 | 4357 | HA debug/observer |

---

## HA addon options

Options set in the HA UI are stored at:
```bash
cat /mnt/supervisor/addons/data/local_zeroclaw/options.json
```

These are read by `run.sh` via `bashio::config 'key'` on startup.

---

## Common failure modes

| Symptom in logs | Cause | Fix |
|-----------------|-------|-----|
| `provider=custom:... model=anthropic/claude-sonnet-4 ... 401` | `kind` stripped, binary using built-in default | Kind injection failed; check for "PUT /api/config failed" warning in logs |
| `providers.fallback references '...' which does not exist` | Expected v0.7.3 warning — harmless if kind injection succeeds after | Check that "Provider kind injected" appears after this warning |
| `Web dashboard: not available` | `web_dist_dir` not set | Verify `ZEROCLAW_WEB_DIST_DIR` env var in run.sh and `[gateway] web_dist_dir` in config |
| `Error: Unknown provider: default` | `[providers.models.default]` entry missing `kind` | Kind injection ran before entry existed; rebuild image to ensure run.sh is correct |
| `All providers/models failed` after `401 Unauthorized` | API key wrong or not being sent | Check api_key in config: `docker exec addon_local_zeroclaw grep api_key /root/.zeroclaw/config.toml` |
| Container exits immediately after s6 init | bashio error reading options.json | Check `options.json` has all required fields: `cat /mnt/supervisor/addons/data/local_zeroclaw/options.json` |
| Image not updated after `ha apps restart` | Using `docker restart` instead of `ha apps restart` | Always use `docker exec hassio_cli ha apps restart local_zeroclaw` |
| Build fails at `npm run build` | Web frontend build error | Check Node version and web/ source; sparse checkout may have failed |

---

## Quick reference — one-liner to apply a run.sh change

```bash
docker build --platform linux/arm64 -t local/aarch64-addon-zeroclaw:0.7.3 \
  /mnt/supervisor/addons/local/zeroClaw/zeroclaw/ 2>&1 | tail -5 \
&& docker exec hassio_cli ha apps restart local_zeroclaw \
&& sleep 10 \
&& docker logs addon_local_zeroclaw 2>&1 | tail -20
```
