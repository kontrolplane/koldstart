# Base images are pinned by digest beside their tags; dependabot moves both.
FROM --platform=$BUILDPLATFORM golang:1.27.5-alpine@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa AS build
WORKDIR /kontrolplane

COPY go.mod go.sum ./
RUN go mod download

COPY cmd/ cmd/
COPY hack/ hack/
COPY internal/ internal/
COPY pkl/ pkl/

ARG TARGETOS
ARG TARGETARCH
ARG VERSION
ARG COMMIT
ARG DATE
RUN CGO_ENABLED=0 GOOS=$TARGETOS GOARCH=$TARGETARCH go build -trimpath \
    -ldflags "-s -w -X github.com/kontrolplane/koldstart/internal/version.buildVersion=${VERSION} -X github.com/kontrolplane/koldstart/internal/version.buildCommit=${COMMIT} -X github.com/kontrolplane/koldstart/internal/version.buildDate=${DATE}" \
    -o /out/koldstart ./cmd/koldstart
RUN go run ./hack/pkl -os "$TARGETOS" -arch "$TARGETARCH" -out /out/pkl

# Go for the platform of the image, to build go functions in it.
FROM golang:1.27.5-trixie@sha256:9e90ede802d84ae4c908cea5ebd9751386bd5c925d94e51c45b38844341e4e50 AS go

# uv, to install the dependencies of python functions for lambda's platform.
FROM ghcr.io/astral-sh/uv:0.14.0@sha256:63f073253f2826c7776cfd6072c08003422c4ada0ed87c7edc734ad2358f2c7f AS uv

# debian rather than alpine, as pkl has no build for musl on arm64, and rather than distroless,
# for a shell in ci. it runs as root, so a checkout mounted into it is writable; locally, pass
# --user "$(id -u):$(id -g)" to keep the files yours. HOME is /tmp, writable by any user, for the
# caches of go and koldstart.
FROM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979
COPY --from=go /usr/local/go /usr/local/go
COPY --from=go /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/ca-certificates.crt
COPY --from=uv /uv /usr/local/bin/uv
COPY --from=build /out/koldstart /usr/local/bin/koldstart
COPY --from=build /out/pkl /usr/local/bin/pkl
RUN ln -s koldstart /usr/local/bin/kdst
ENV PATH=/usr/local/go/bin:$PATH \
    KOLDSTART_PKL=/usr/local/bin/pkl \
    HOME=/tmp
WORKDIR /work
ENTRYPOINT ["/usr/local/bin/koldstart"]
