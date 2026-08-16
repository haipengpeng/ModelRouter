# syntax=docker/dockerfile:1

ARG RUST_VERSION=1.96.0
ARG MODELROUTER_VERSION=0.1.0
ARG MODELROUTER_SOURCE_REVISION=unknown
ARG MODELROUTER_SOURCE_STATE=unknown
ARG MODELROUTER_BUILD_DATE=unknown
FROM rust:${RUST_VERSION}-bookworm AS builder

ARG MODELROUTER_SOURCE_REVISION
ARG MODELROUTER_SOURCE_STATE
ENV MODELROUTER_BUILD_REVISION=${MODELROUTER_SOURCE_REVISION}
ENV MODELROUTER_BUILD_SOURCE_STATE=${MODELROUTER_SOURCE_STATE}

WORKDIR /app
COPY Cargo.toml Cargo.lock ./
COPY src ./src
COPY migrations ./migrations

RUN cargo build --release --locked

FROM debian:bookworm-slim AS runtime

RUN apt-get update \
  && apt-get install -y --no-install-recommends ca-certificates curl \
  && rm -rf /var/lib/apt/lists/*

RUN useradd --system --home /nonexistent --shell /usr/sbin/nologin modelrouter
RUN mkdir -p /data /config \
  && chown -R modelrouter:modelrouter /data /config

COPY --from=builder /app/target/release/model-router /usr/local/bin/model-router

# Keep source metadata after dependency and binary layers so a new commit label
# does not invalidate the slow apt or Rust build cache.
ARG MODELROUTER_SOURCE_REVISION
ARG MODELROUTER_SOURCE_STATE
ARG MODELROUTER_VERSION
ARG MODELROUTER_BUILD_DATE
LABEL org.opencontainers.image.title="ModelRouter" \
      org.opencontainers.image.description="Self-hosted multi-protocol model gateway" \
      org.opencontainers.image.source="https://github.com/haipengpeng/ModelRouter" \
      org.opencontainers.image.revision="$MODELROUTER_SOURCE_REVISION" \
      org.opencontainers.image.version="$MODELROUTER_VERSION" \
      org.opencontainers.image.created="$MODELROUTER_BUILD_DATE" \
      org.opencontainers.image.licenses="MIT" \
      io.modelrouter.source-state="$MODELROUTER_SOURCE_STATE"

USER modelrouter

ENV MODELROUTER_BIND=0.0.0.0:38082
ENV MODELROUTER_STATE_DIR=/data
ENV MODELROUTER_CONFIG=/config/config.toml
ENV RUST_LOG=model_router=info,tower_http=info

EXPOSE 38082
VOLUME ["/data"]
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD curl -fsS http://127.0.0.1:38082/livez >/dev/null || exit 1

ENTRYPOINT ["/usr/local/bin/model-router"]
