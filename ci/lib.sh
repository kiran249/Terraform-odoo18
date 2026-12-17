#!/usr/bin/env bash
# Shared helpers for the CI scripts. Source it; do not run it.

set -Eeuo pipefail

log()  { printf '[%s] %s\n' "$(date '+%H:%M:%S')" "$*"; }
die()  { printf '[%s] ERROR: %s\n' "$(date '+%H:%M:%S')" "$*" >&2; exit 1; }

# Fail if any of the named environment variables is empty or unset.
require_env() {
    local name
    for name in "$@"; do
        [[ -n "${!name:-}" ]] || die "Required environment variable ${name} is not set."
    done
}

# Normalise MODULES ("a, b ,c") into "a,b,c".
normalised_modules() {
    tr -d '[:space:]' <<<"${MODULES:-}" | sed -e 's/,,*/,/g' -e 's/^,//' -e 's/,$//'
}

image_tag() {
    require_env DOCKER_IMAGE BUILD_NUMBER
    printf '%s:%s' "${DOCKER_IMAGE}" "${BUILD_NUMBER}"
}

# Registry host of an image name, or nothing for Docker Hub. Same rule Docker
# uses: the first part is a registry when it has a "." or ":" or is localhost,
# e.g. 10.20.0.5/library/odoo18-custom-addons -> 10.20.0.5 (Harbor).
registry_host() {
    local first="${1%%/*}"
    if [[ "$1" == */* && ( "${first}" == *.* || "${first}" == *:* || "${first}" == localhost ) ]]; then
        printf '%s' "${first}"
    fi
}
