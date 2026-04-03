#!/bin/bash
set -euo pipefail

if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
  echo "usage: $0 <host> <port> [timeout-seconds]" >&2
  exit 1
fi

host="$1"
port="$2"
timeout_seconds="${3:-180}"
deadline=$((SECONDS + timeout_seconds))

until /usr/bin/nc -z "$host" "$port" >/dev/null 2>&1; do
  if [ "$SECONDS" -ge "$deadline" ]; then
    echo "timed out waiting for $host:$port" >&2
    exit 1
  fi

  sleep 2
done
