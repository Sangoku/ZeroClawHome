# ── Stage 0: Build the web frontend ─────────────────────────────
FROM node:22-alpine AS web-builder
WORKDIR /web

# Sparse-clone only the web/ directory from zeroclaw master
RUN apk add --no-cache git \
    && git clone --depth=1 --filter=blob:none --sparse \
       https://github.com/zeroclaw-labs/zeroclaw.git /src \
    && cd /src && git sparse-checkout set web \
    && cp -r /src/web/. /web

RUN npm ci --ignore-scripts 2>/dev/null || npm install --ignore-scripts
RUN npm run build

# ── Stage 1: Runtime ─────────────────────────────────────────────
# Use Debian-based HA base image — required for the glibc-linked zeroclaw prebuilt binary
FROM ghcr.io/home-assistant/base-debian:latest

# Install runtime dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    curl \
    git \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Install ZeroClaw using the official installer (prebuilt binary)
# --prebuilt: downloads the pre-compiled binary (fast, no Rust toolchain needed)
# --skip-onboard: skip the interactive wizard; user configures via web UI at :42617
RUN curl -fsSL https://raw.githubusercontent.com/zeroclaw-labs/zeroclaw/master/install.sh \
    | bash -s -- --prebuilt --skip-onboard \
    && ln -sf /root/.cargo/bin/zeroclaw /usr/local/bin/zeroclaw

# python3 is required by run.sh for the kind-injection step (v0.7.3 config bug workaround)
# Kept as a separate layer so it does not invalidate the zeroclaw install layer above
RUN apt-get update && apt-get install -y --no-install-recommends \
    python3 \
    && rm -rf /var/lib/apt/lists/*

# Copy built web frontend to a permanent location inside the image
COPY --from=web-builder /web/dist /opt/zeroclaw/web/dist

# Copy the HA-specific entrypoint script
COPY run.sh /
RUN chmod a+x /run.sh

CMD ["/run.sh"]
