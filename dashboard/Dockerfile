# syntax=docker/dockerfile:1

ARG MODELROUTER_VERSION=0.1.0
ARG MODELROUTER_SOURCE_REVISION=unknown
ARG MODELROUTER_SOURCE_STATE=unknown
ARG MODELROUTER_BUILD_DATE=unknown
FROM node:24-bookworm-slim AS builder

WORKDIR /app
COPY dashboard/package.json dashboard/package-lock.json ./
RUN npm ci --no-audit --no-fund

COPY dashboard ./
ARG VITE_API_BASE_URL=
ENV VITE_API_BASE_URL=${VITE_API_BASE_URL}
RUN npm run build

FROM nginx:1.30.4-alpine AS runtime

ARG MODELROUTER_VERSION
ARG MODELROUTER_SOURCE_REVISION
ARG MODELROUTER_SOURCE_STATE
ARG MODELROUTER_BUILD_DATE
LABEL org.opencontainers.image.title="ModelRouter Dashboard" \
      org.opencontainers.image.description="Same-origin administration dashboard for ModelRouter" \
      org.opencontainers.image.source="https://github.com/haipengpeng/ModelRouter" \
      org.opencontainers.image.revision="$MODELROUTER_SOURCE_REVISION" \
      org.opencontainers.image.version="$MODELROUTER_VERSION" \
      org.opencontainers.image.created="$MODELROUTER_BUILD_DATE" \
      org.opencontainers.image.licenses="MIT" \
      io.modelrouter.source-state="$MODELROUTER_SOURCE_STATE"

COPY deploy/docker/dashboard.nginx-main.conf /etc/nginx/nginx.conf
COPY deploy/docker/dashboard.nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=builder /app/dist /usr/share/nginx/html

USER nginx

EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=5s --retries=3 \
  CMD wget -qO- http://127.0.0.1:8080/ >/dev/null || exit 1
