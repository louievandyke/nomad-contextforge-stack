#!/bin/bash
set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "usage: $0 <workspace-root>" >&2
  exit 1
fi

workspace_root="$1"

mkdir -p \
  "$workspace_root/.data/postgres" \
  "$workspace_root/.data/openwebui" \
  "$workspace_root/.data/contextforge" \
  "$workspace_root/.nomad" \
  "$workspace_root/.consul" \
  "$workspace_root/.vault/data"
