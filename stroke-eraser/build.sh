#!/bin/sh
# Build stroke-eraser-pen (static aarch64 Linux binary for the reMarkable) from pen/.
# Go standard library only; builds in Docker, nothing else to install.
#   ./build.sh              build ./stroke-eraser-pen
#   ./build.sh --if-needed  only if it's missing or older than pen/ (deploy.sh)
set -e
cd "$(dirname "$0")"
GO_IMAGE="${GO_IMAGE:-golang:1.25-bookworm}"
if [ "$1" = "--if-needed" ]; then
    if [ -f "stroke-eraser-pen" ] && [ -z "$(find pen build.sh -newer "stroke-eraser-pen" -type f ! -name '*.bin' 2>/dev/null)" ]; then
        exit 0
    fi
    echo "Building stroke-eraser-pen (Go in Docker)..."
fi
if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
    echo "Building stroke-eraser-pen needs Docker: install Docker Desktop (or another Docker) and start it."
    exit 1
fi
docker run --rm -v "$PWD/pen:/src" -w /src -e GOTOOLCHAIN=local -e GOPROXY=off \
    -e GOFLAGS=-buildvcs=false -e GOCACHE=/tmp/gocache \
    -e CGO_ENABLED=0 -e GOOS=linux -e GOARCH=arm64 "$GO_IMAGE" \
    sh -c 'go vet . && go build -trimpath -ldflags="-s -w" -o stroke-eraser-pen.bin .'
mv pen/stroke-eraser-pen.bin stroke-eraser-pen
chmod +x stroke-eraser-pen
echo "Built $(pwd)/stroke-eraser-pen"
