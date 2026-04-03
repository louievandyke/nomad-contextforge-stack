#!/bin/bash
set -euo pipefail

export VAULT_ADDR="${VAULT_ADDR:-http://127.0.0.1:8200}"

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

# Get the Nomad JWKS URL (local dev agent)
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
