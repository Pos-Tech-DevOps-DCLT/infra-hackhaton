# syntax=docker/dockerfile:1.7
#
# Shared Dockerfile for the Go services (donation-service).
# Build context = the service repo. Build args:
#   GO_VERSION  Go toolchain (default 1.27)
#   BUILD_PATH  package with main() (default ".")
#   PORT        port the service listens on (default 8080)

ARG GO_VERSION=1.27

# ---------- Build stage ----------
FROM --platform=$BUILDPLATFORM golang:${GO_VERSION}-alpine AS builder

ARG TARGETOS=linux
ARG TARGETARCH=amd64
ARG BUILD_PATH=.

WORKDIR /src

# Dependencies first (cached layer while go.mod/go.sum do not change)
COPY go.mod go.sum* ./
RUN --mount=type=cache,target=/go/pkg/mod \
    if [ -f go.sum ]; then go mod download; fi

COPY . .

# go.sum should be committed; while it is not, `go mod tidy` generates it.
RUN --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build \
    if [ ! -f go.sum ]; then go mod tidy; fi && \
    CGO_ENABLED=0 GOOS=$TARGETOS GOARCH=$TARGETARCH \
    go build -trimpath -ldflags="-s -w" -o /out/app ${BUILD_PATH}

# ---------- Runtime stage ----------
# distroless/static: CA certificates (HTTPS calls to AWS), no shell,
# no package manager, non-root user (UID 65532).
FROM gcr.io/distroless/static-debian12:nonroot

ARG PORT=8080
ENV PORT=${PORT}

WORKDIR /app
COPY --from=builder /out/app /app/app

EXPOSE ${PORT}
USER nonroot:nonroot

ENTRYPOINT ["/app/app"]
