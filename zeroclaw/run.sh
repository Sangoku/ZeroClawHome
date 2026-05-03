#!/usr/bin/with-contenv bashio

# ── Read HA addon options ─────────────────────────────────────────────────────
LOG_LEVEL="$(bashio::config 'log_level')"
PROVIDER="$(bashio::config 'provider')"
BASE_URL="$(bashio::config 'provider_base_url')"
API_KEY="$(bashio::config 'api_key')"
MODEL="$(bashio::config 'model')"

bashio::log.info "Starting ZeroClaw (provider=${PROVIDER} model=${MODEL})..."

export RUST_LOG="${LOG_LEVEL}"
export ZEROCLAW_WEB_DIST_DIR="/opt/zeroclaw/web/dist"

# ── Redirect ~/.zeroclaw to the HA persistent volume ─────────────────────────
# ZeroClaw reads/writes config at /root/.zeroclaw/ which is inside the ephemeral
# container layer. Symlink it to /data/.zeroclaw so config survives restarts.
PERSISTENT_DIR="/data/.zeroclaw"
ZEROCLAW_HOME="/root/.zeroclaw"
mkdir -p "${PERSISTENT_DIR}"

if [ -d "${ZEROCLAW_HOME}" ] && [ ! -L "${ZEROCLAW_HOME}" ]; then
    cp -rn "${ZEROCLAW_HOME}/." "${PERSISTENT_DIR}/" 2>/dev/null || true
    rm -rf "${ZEROCLAW_HOME}"
fi
[ ! -L "${ZEROCLAW_HOME}" ] && ln -sf "${PERSISTENT_DIR}" "${ZEROCLAW_HOME}"

# ── Bootstrap config on first run only ───────────────────────────────────────
# Options are only consumed once. After first install the user edits provider
# settings via the ZeroClaw web UI at http://<ha>:42617 (Advanced mode).
CONFIG_FILE="${PERSISTENT_DIR}/config.toml"

if [ ! -f "${CONFIG_FILE}" ]; then
    bashio::log.info "First run: bootstrapping config via zeroclaw onboard..."

    zeroclaw onboard \
        --quick \
        --provider "${PROVIDER}" \
        --model "${MODEL}" \
        --api-key "${API_KEY:-none}"

    # v0.7.3 bug: providers.fallback alias resolution loop.
    # The binary resolves any alias to its canonical form "custom:<base_url>" then
    # looks THAT up in providers.models — failing if the key is a plain alias name.
    # Fix: use the canonical key directly as the TOML section name so the lookup
    # succeeds. The section name contains the full base_url.
    CANONICAL="custom:${BASE_URL}"

    sed -i \
        -e "s|^\\[providers\\.models\\.${PROVIDER}\\]|[\"providers\".\"models\".\"${CANONICAL}\"]|" \
        -e "s|^fallback = \"${PROVIDER}\"|fallback = \"${CANONICAL}\"|" \
        "${CONFIG_FILE}"

    # Inject base_url if provided (required for openai-compatible, ollama, azure-openai)
    if [ -n "${BASE_URL}" ]; then
        sed -i "/^\\[\"providers\"\\.\"models\"\\.\"${CANONICAL//\//\\/}\"\\]/a base_url = \"${BASE_URL}\"" "${CONFIG_FILE}"
    fi

    # Fix gateway: bind all interfaces, disable pairing, expose web UI
    sed -i \
        -e 's/^host = "127\.0\.0\.1"/host = "0.0.0.0"/' \
        -e 's/^require_pairing = true/require_pairing = false/' \
        -e 's/^allow_public_bind = false/allow_public_bind = true/' \
        "${CONFIG_FILE}"
    sed -i '/^\[gateway\]/a web_dist_dir = "/opt/zeroclaw/web/dist"' "${CONFIG_FILE}"

    bashio::log.info "Config written to ${CONFIG_FILE}"
else
    # ── Ensure canonical key and kind are present on every startup ────────────
    # The daemon's migration pass strips the `kind` serde tag in memory but does
    # NOT rewrite the file unless explicitly asked. So kind survives on disk but
    # the in-memory provider resolution uses the canonical "custom:<url>" key.
    # Ensure the canonical section key and kind are present in the file so the
    # daemon reads them correctly on startup.
    CANONICAL="custom:${BASE_URL}"

    # Re-inject kind if it was stripped by a previous PUT /api/config call
    if grep -q "^\[providers\.models\.default\]" "${CONFIG_FILE}"; then
        # Rename plain alias back to canonical (happens if user edited via web UI)
        sed -i \
            -e "s|^\\[providers\\.models\\.default\\]|[\"providers\".\"models\".\"${CANONICAL}\"]|" \
            -e "s|^fallback = \"default\"|fallback = \"${CANONICAL}\"|" \
            "${CONFIG_FILE}"
    fi

    # Inject kind after the canonical section header if missing
    if grep -q "\\[\"providers\"\\.\"models\"\\.\"${CANONICAL}\"\\]" "${CONFIG_FILE}"; then
        SECTION_LINE=$(grep -n "\\[\"providers\"\\.\"models\"\\.\"${CANONICAL}\"\\]" "${CONFIG_FILE}" | cut -d: -f1)
        NEXT_LINE=$((SECTION_LINE + 1))
        NEXT_CONTENT=$(sed -n "${NEXT_LINE}p" "${CONFIG_FILE}")
        if ! echo "${NEXT_CONTENT}" | grep -q "^kind = "; then
            sed -i "${SECTION_LINE}a kind = \"${PROVIDER}\"" "${CONFIG_FILE}"
            bashio::log.info "Re-injected kind = \"${PROVIDER}\" into config."
        fi
    fi

    # Ensure web_dist_dir is present after image upgrades
    if ! grep -q "web_dist_dir" "${CONFIG_FILE}"; then
        sed -i '/^\[gateway\]/a web_dist_dir = "/opt/zeroclaw/web/dist"' "${CONFIG_FILE}"
    fi
fi

# ── Start daemon (foreground) ─────────────────────────────────────────────────
exec zeroclaw daemon --host 0.0.0.0
