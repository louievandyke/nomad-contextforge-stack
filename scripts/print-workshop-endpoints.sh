#!/bin/bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
lan_ip="$("$script_dir/local-ip.sh")"

cat <<EOF
OpenWebUI:    http://localhost:3000
LiteLLM:      http://localhost:4000/v1/models
ContextForge: http://localhost:4444/admin
MCPO docs:    http://localhost:8000/docs

OpenWebUI tool server URLs:
  http://$lan_ip:8000/time
  http://$lan_ip:8000/filesystem
  http://$lan_ip:8000/memory

ContextForge SSE server URLs:
  http://$lan_ip:9001/sse
  http://$lan_ip:9002/sse
  http://$lan_ip:9003/sse
EOF
