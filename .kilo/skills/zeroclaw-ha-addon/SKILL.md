---
name: zeroclaw-ha-addon
description: >
  Full project context for the ZeroClaw Home Assistant addon. Load this when
  working on any aspect of the addon — config, provider setup, run.sh, Dockerfile,
  or ZeroClaw API integration. Covers the v0.7.3 config bugs and their workarounds.
---

# ZeroClaw HA Addon — Project Context

## What this project is

A Home Assistant Add-on that wraps [ZeroClaw](https://github.com/zeroclaw-labs/zeroclaw)
(a Rust-based personal AI assistant) as a persistent Docker container. The addon:
- Installs the ZeroClaw prebuilt binary via `install.sh --prebuilt`
- Builds the web frontend from `zeroclaw/web/` at image build time
- Exposes the ZeroClaw gateway + web UI on port **42617**
- Runs as a standard HA addon managed by Supervisor

## Repository layout

```
zeroClaw/                              ← workspace root (mounted at /mnt/supervisor/addons/local/zeroClaw/)
├── zeroclaw/                          ← the addon folder Supervisor scans
│   ├── config.yaml                    ← addon metadata, port, HA options schema
│   ├── Dockerfile                     ← two-stage: web-builder (Node) + runtime (Debian)
│   ├── run.sh                         ← container entrypoint
│   ├── DOCS.md
│   └── CHANGELOG.md
├── .kilo/skills/                      ← Kilo skills for AI agents
├── .devcontainer/devcontainer.json    ← HA devcontainer (ghcr.io/home-assistant/devcontainer:5-apps)
├── .vscode/tasks.json                 ← "Start Home Assistant" task (runs supervisor_run)
├── CONTEXT.md                         ← auto-loaded project instructions
└── repository.yaml
```

## HA addon options (config.yaml)

Options are readable inside the container via `bashio::config 'key'` from `/data/options.json`.

| Option | Type | Description |
|--------|------|-------------|
| `log_level` | dropdown | `trace\|debug\|info\|warn\|error` |
| `provider` | dropdown | ZeroClaw provider kind: `openai-compatible\|anthropic\|openai\|ollama\|openrouter\|gemini\|azure-openai` |
| `provider_base_url` | str? | Base URL for endpoint (required for `openai-compatible`, `ollama`, `azure-openai`) |
| `api_key` | str? | API key (not needed for `ollama`) |
| `model` | str | Model ID passed to the provider (e.g. `claude-opus-4-7`, `gpt-4o`, `llama3.2`) |

**Options are only consumed on first install.** If the user changes them after first run, the existing `config.toml` is left untouched. The user must edit via the ZeroClaw web UI (`http://<ha>:42617`) instead.

## Config persistence

ZeroClaw reads/writes config at `~/.zeroclaw/` (`/root/.zeroclaw/` inside the container).
That path is inside the ephemeral container layer — lost on every restart.

**Fix already in place:** `run.sh` creates `/data/.zeroclaw/` on the HA persistent volume and
symlinks `/root/.zeroclaw` → `/data/.zeroclaw`. All config, sessions, and memory persist there.

Host path: `/mnt/supervisor/addons/data/local_zeroclaw/.zeroclaw/`

## The ZeroClaw v0.7.3 config bugs (critical)

### Bug 1 — `providers.fallback` alias resolution loop (bug #6180)

When `providers.fallback = "openai-compatible"`, the binary:
1. Looks up the `openai-compatible` model entry
2. Converts it to its canonical internal form: `custom:<base_url>`
3. Tries to look up `custom:https://...` as a key in `providers.models` → **fails**
4. Falls through to built-in default (OpenRouter, no key) → 401 errors

**Working fix (in use):** Name the TOML section using the canonical key form directly:

```toml
[providers]
fallback = "custom:https://api.example.com/v1"

["providers"."models"."custom:https://api.example.com/v1"]
base_url = "https://api.example.com/v1"
api_key  = "sk-..."
model    = "claude-opus-4-7"
```

The section name matches exactly what the resolution loop looks up. This is the format `run.sh` bootstrap creates.

### Bug 2 — `kind` serde tag stripping

The `kind = "openai-compatible"` field is a Rust serde discriminant tag — not a struct field. Every time the daemon re-serializes config to disk (via `PUT /api/config` or `zeroclaw config migrate`), it writes the struct without the tag. So `kind` is stripped on every write.

**Impact:** `kind` is stripped from the file if the user saves via the web UI. On the NEXT restart, the file lacks `kind`. But the daemon's in-memory migration does NOT rewrite the file, so `kind` only disappears from disk when a write is explicitly triggered.

**How `run.sh` handles this:** On every startup (non-first-run path), `run.sh` checks whether the canonical section key and `kind` are present in the file and re-injects them if missing before `exec zeroclaw daemon`.

Both bugs are confirmed open in v0.7.3. Fix planned for v0.7.5.

## run.sh startup flow

```
1. Read HA options (log_level, provider, provider_base_url, api_key, model)
2. Symlink /root/.zeroclaw → /data/.zeroclaw
3. If no config.toml exists (first run):
   a. zeroclaw onboard --quick --provider <PROVIDER> --model <MODEL> --api-key <KEY>
   b. sed: rename [providers.models.<PROVIDER>] → ["providers"."models"."custom:<BASE_URL>"]
   c. sed: change fallback = "<PROVIDER>" → fallback = "custom:<BASE_URL>"
   d. sed: inject base_url after the canonical section header
   e. sed: fix gateway (host=0.0.0.0, pairing=false, allow_public_bind=true)
   f. sed: inject web_dist_dir into [gateway]
4. Else (subsequent runs):
   a. If plain alias section exists (user edited via web UI), rename back to canonical key
   b. Re-inject kind = "<PROVIDER>" if missing from the canonical section
   c. Ensure web_dist_dir is present
5. exec zeroclaw daemon --host 0.0.0.0  (foreground)
```

## ZeroClaw web UI

- URL: `http://localhost:42617` (or `http://homeassistant.local:42617` from HA)
- **Advanced mode** (raw TOML editor): safe for editing `[providers.models.*]` — does a verbatim PUT without roundtrip
- **Form mode**: safe for General/Agent/Gateway/Memory settings — does NOT cover providers
- Pairing is disabled (`require_pairing = false`) — all requests accepted without auth token

## ZeroClaw config API

```bash
# Get full config (returns TOML string)
curl -s http://127.0.0.1:42617/api/config

# Replace full config (TOML body)
curl -X PUT http://127.0.0.1:42617/api/config \
  -H "Content-Type: application/toml" \
  --data-binary @config.toml

# Test LLM end-to-end
curl -s --max-time 30 -X POST http://127.0.0.1:42617/webhook \
  -H "Content-Type: application/json" \
  -d '{"message": "reply with just the word pong"}'
# Expected: {"model":"claude-opus-4-7","response":"pong"}

# Health check
curl -s http://127.0.0.1:42617/health
# Expected: {"status":"ok",...}
```

Note: `PATCH /api/config` does not exist in v0.7.3 — coming in v0.7.5.

## What a working config.toml looks like

```toml
schema_version = 2

[providers]
fallback = "custom:https://api.example.com/v1"

# Section name is the canonical key form — required for v0.7.3 alias resolution bug
["providers"."models"."custom:https://api.example.com/v1"]
kind = "openai-compatible"          # may be missing after PUT /api/config — re-injected by run.sh
base_url = "https://api.example.com/v1"
api_key = "enc2:..."                # stored encrypted after first write
model = "claude-opus-4-7"
temperature = 0.7
timeout_secs = 120

[gateway]
web_dist_dir = "/opt/zeroclaw/web/dist"
host = "0.0.0.0"
port = 42617
require_pairing = false
allow_public_bind = true
```

**Note for web UI Advanced editor:** the section name `["providers"."models"."custom:https://..."]`
is unusual TOML syntax (quoted dotted key). This is intentional — it's the canonical form
the binary's internal resolver expects. When editing via the Advanced editor, preserve this
exact section name format. Do not rename it to `[providers.models.default]` or
`[providers.models.openai-compatible]` — those aliases trigger the v0.7.3 resolution bug.

## Available LiteLLM models (https://api.example.com/v1)

Verified with `GET /v1/models` (key: `sk-your-api-key-here`):

| Alias | Model ID |
|-------|----------|
| opus | `claude-opus-4-7` |
| sonnet | `claude-sonnet-4-6` |
| haiku | `claude-haiku-4-5` |
| sonnet-latest | `claude-sonnet-latest` |
| opus-latest | `claude-opus-latest` |
| kimi | `kimi-k2.5-experimental` |
| nova-pro | `nova-pro` |

## Dockerfile structure

```dockerfile
# Stage 0: web-builder (Node 22 Alpine)
# Sparse-clones zeroclaw/web/, runs npm ci && npm run build
# Output: /web/dist

# Stage 1: runtime (ghcr.io/home-assistant/base-debian:latest)
# apt-get: bash curl git ca-certificates python3
# Installs zeroclaw prebuilt binary via install.sh --prebuilt --skip-onboard
# Symlinks /root/.cargo/bin/zeroclaw → /usr/local/bin/zeroclaw
# COPY --from=web-builder /web/dist /opt/zeroclaw/web/dist
# COPY run.sh /
```

**Must use Debian base** (not Alpine) — the zeroclaw binary is glibc-linked.
`python3` is required for the `kind` injection step in `run.sh`.
