#!/bin/bash
set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "usage: $0 <network-name>" >&2
  exit 1
fi

network_name="$1"
podman_bin="${PODMAN_BIN:-/opt/homebrew/bin/podman}"

if "$podman_bin" network inspect "$network_name" >/dev/null 2>&1; then
  "$podman_bin" network rm "$network_name" >/dev/null 2>&1 || true
fi
