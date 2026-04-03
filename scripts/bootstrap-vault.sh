#!/bin/bash
set -euo pipefail

export VAULT_ADDR="${VAULT_ADDR:-http://127.0.0.1:8200}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
INIT_FILE="$WORKSPACE_ROOT/.vault/init.json"

# ── Initialize Vault (first run only) ────────────────────────
if ! vault status -format=json 2>/dev/null | grep -q '"initialized":true'; then
  echo "==> Initializing Vault (1 key share, threshold 1)"
  mkdir -p "$WORKSPACE_ROOT/.vault"
  vault operator init -key-shares=1 -key-threshold=1 -format=json > "$INIT_FILE"
  chmod 600 "$INIT_FILE"
  echo "    Init output saved to .vault/init.json"
fi

# ── Unseal if sealed ─────────────────────────────────────────
if vault status -format=json 2>/dev/null | grep -q '"sealed":true'; then
  if [ ! -f "$INIT_FILE" ]; then
    echo "ERROR: Vault is sealed but .vault/init.json not found." >&2
    echo "       Provide VAULT_TOKEN and unseal manually, or remove .vault/data/ to start fresh." >&2
    exit 1
  fi
  echo "==> Unsealing Vault"
  UNSEAL_KEY=$(jq -r '.unseal_keys_b64[0]' "$INIT_FILE")
  vault operator unseal "$UNSEAL_KEY" > /dev/null
fi

# ── Set root token if not already exported ────────────────────
if [ -z "${VAULT_TOKEN:-}" ]; then
  if [ -f "$INIT_FILE" ]; then
    export VAULT_TOKEN
    VAULT_TOKEN=$(jq -r '.root_token' "$INIT_FILE")
  else
    echo "ERROR: VAULT_TOKEN not set and .vault/init.json not found." >&2
    exit 1
  fi
fi

echo "==> Enabling KV v2 secrets engine at secret/"
vault secrets enable -version=2 -path=secret kv 2>/dev/null || true

echo "==> Writing ContextForge secrets"
vault kv put secret/contextforge/db \
  postgres_password="$(openssl rand -base64 24)"

vault kv put secret/contextforge/jwt \
  jwt_secret_key="$(openssl rand -base64 32)"

vault kv put secret/contextforge/litellm \
  master_key="sk-litellm-$(openssl rand -hex 16)"

vault kv put secret/contextforge/mcpo \
  api_key="mcpo-$(openssl rand -hex 16)"

vault kv put secret/contextforge/admin \
  email="admin@example.com" \
  password="$(openssl rand -base64 16)"

echo "==> Creating Vault policy: contextforge-workshop"
vault policy write contextforge-workshop - <<'POLICY'
path "secret/data/contextforge/*" {
  capabilities = ["read"]
}
POLICY

echo "==> Configuring JWT auth method for Nomad Workload Identity"
vault auth enable jwt 2>/dev/null || true

NOMAD_ADDR="${NOMAD_ADDR:-http://127.0.0.1:4646}"

vault write auth/jwt/config \
  jwks_url="${NOMAD_ADDR}/.well-known/jwks.json" \
  default_role="nomad-workload"

vault write auth/jwt/role/nomad-workload \
  role_type="jwt" \
  bound_audiences="vault.io" \
  user_claim="/nomad_job_id" \
  user_claim_json_pointer=true \
  claim_mappings='{
    "nomad_namespace": "nomad_namespace",
    "nomad_job_id": "nomad_job_id",
    "nomad_task": "nomad_task"
  }' \
  token_type="service" \
  token_policies="contextforge-workshop" \
  token_period="30m" \
  bound_claims='{
    "nomad_job_id": "contextforge-workshop"
  }'

echo ""
echo "==> Vault bootstrap complete"
echo ""
echo "Secrets written:"
echo "  secret/contextforge/db       -> postgres_password"
echo "  secret/contextforge/jwt      -> jwt_secret_key"
echo "  secret/contextforge/litellm  -> master_key"
echo "  secret/contextforge/mcpo     -> api_key"
echo "  secret/contextforge/admin    -> email, password"
echo ""
echo "Policy: contextforge-workshop (read secret/data/contextforge/*)"
echo "Auth:   jwt/role/nomad-workload (bound to job contextforge-workshop)"
echo ""
echo "Root token: $(jq -r '.root_token' "$INIT_FILE" 2>/dev/null || echo '<see VAULT_TOKEN>')"
echo "Unseal key stored in: .vault/init.json"
