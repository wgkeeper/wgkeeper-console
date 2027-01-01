# Stage 1: Build frontend
FROM node:26-alpine@sha256:5f34ae846dc28d3666d2929d94301a3cf79ca946c36f467525ee869dfb171e33 AS frontend-builder

# Node 25+ no longer ships corepack, so install pnpm with npm.
RUN npm install -g pnpm@12.16.1

WORKDIR /app
COPY frontend/package.json frontend/pnpm-lock.yaml ./frontend/
RUN cd frontend && pnpm install --frozen-lockfile

COPY frontend/ ./frontend/
RUN mkdir -p backend/public && cd frontend && pnpm run build

# Stage 2: Build backend
FROM golang:1.27-alpine@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa AS backend-builder

WORKDIR /app

RUN apk add --no-cache git gcc musl-dev

COPY backend/go.mod backend/go.sum ./
RUN go mod download

COPY backend/ .

RUN go run github.com/swaggo/swag/cmd/swag@v1.16.6 init -g cmd/server/main.go -o ./docs

RUN CGO_ENABLED=1 GOOS=linux go build -ldflags="-s -w" -o server ./cmd/server

# Stage 3: Final image
FROM alpine:3.25@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e

WORKDIR /app

RUN apk add --no-cache sqlite ca-certificates

RUN addgroup -S appgroup && adduser -S appuser -G appgroup

COPY --from=backend-builder /app/server .
COPY --from=frontend-builder /app/backend/public ./public

RUN mkdir -p /app/data && chown -R appuser:appgroup /app

USER appuser

ENV PORT=8000
ENV DATABASE_URL=file:/app/data/wgkeeper-console.db

EXPOSE 8000

# Liveness: the process answers HTTP. Readiness (/readyz) also checks the database.
HEALTHCHECK --interval=30s --timeout=3s --start-period=15s --retries=3 \
  CMD wget -q -O /dev/null "http://127.0.0.1:${PORT}/healthz" || exit 1

CMD ["./server"]
