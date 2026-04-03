#!/bin/bash
set -euo pipefail

if [ "$#" -lt 2 ]; then
  echo "usage: $0 <container-name> <podman-run-args...>" >&2
  exit 1
fi

container_name="$1"
shift

podman_bin="${PODMAN_BIN:-/opt/homebrew/bin/podman}"

cleanup() {
  "$podman_bin" rm -f "$container_name" >/dev/null 2>&1 || true
}

trap cleanup EXIT INT TERM

"$podman_bin" rm -f "$container_name" >/dev/null 2>&1 || true
"$podman_bin" run --rm --name "$container_name" "$@"
