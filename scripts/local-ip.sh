#!/bin/bash
set -euo pipefail

for iface in en0 en1 bridge100; do
  ip=$(/usr/sbin/ipconfig getifaddr "$iface" 2>/dev/null || true)
  if [ -n "$ip" ]; then
    printf '%s\n' "$ip"
    exit 0
  fi
done

echo "could not determine a LAN IP address" >&2
exit 1
