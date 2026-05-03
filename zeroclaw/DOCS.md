# ZeroClaw

Personal AI assistant — runs as a persistent background service inside Home Assistant.

## What is ZeroClaw?

ZeroClaw is a single Rust binary that connects to LLM providers (Anthropic, OpenAI, Ollama, and ~20 others), reaches the world through 30+ channels (Discord, Telegram, Matrix, email, webhooks, CLI), and acts through tools (shell, browser, HTTP, hardware, custom MCP servers). Everything runs on your machine, with your keys.

## First-time setup

1. Install and start the addon.
2. Open the ZeroClaw web UI at `http://homeassistant.local:42617`.
3. Complete the ZeroClaw onboarding wizard — set your LLM provider API key (e.g., Anthropic, OpenAI, or a local Ollama endpoint).
4. ZeroClaw is now running as a persistent service.

## Configuration

| Option | Default | Description |
|--------|---------|-------------|
| `log_level` | `info` | Rust log level: `trace`, `debug`, `info`, `warn`, `error` |

## Ports

| Port | Description |
|------|-------------|
| 42617 | ZeroClaw gateway — web UI and REST/WebSocket API |

## Data persistence

ZeroClaw stores its configuration and conversation memory in the addon's `/data` volume. This persists across addon restarts and HA reboots.

## More information

- [ZeroClaw documentation](https://github.com/zeroclaw-labs/zeroclaw/tree/master/docs/book/src)
- [ZeroClaw GitHub](https://github.com/zeroclaw-labs/zeroclaw)
- [Docker setup guide](https://github.com/zeroclaw-labs/zeroclaw/blob/master/docs/book/src/setup/container.md)
