#!/usr/bin/env bash
# shellcheck source=ci/lib.sh
source "$(dirname "$0")/lib.sh"

: "${DOCKER_USER:?ERROR: DOCKER_USER is not set}"
: "${DOCKER_TOKEN:?ERROR: DOCKER_TOKEN is not set}"

IMAGE="${DOCKER_IMAGE:?ERROR: DOCKER_IMAGE is not set}"
TAG="${BUILD_NUMBER:?ERROR: BUILD_NUMBER is not set}"

# Docker Hub, or the registry named in DOCKER_IMAGE (e.g. Harbor).
REGISTRY="$(registry_host "${IMAGE}")"
echo "Logging in to ${REGISTRY:-Docker Hub}..."

# ${REGISTRY} is empty for Docker Hub, and then must not be passed at all.
# shellcheck disable=SC2086
echo "$DOCKER_TOKEN" | docker login ${REGISTRY} \
    -u "$DOCKER_USER" \
    --password-stdin

echo "Pushing Docker image..."

docker push "${IMAGE}:${TAG}"
docker push "${IMAGE}:latest"

echo "Docker image push completed successfully."
