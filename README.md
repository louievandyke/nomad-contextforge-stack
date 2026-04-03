# ContextForge Workshop on Nomad

Run the full ContextForge local workshop stack (OpenWebUI + Ollama + LiteLLM + MCPO + ContextForge) as a single Nomad job on macOS, with optional Vault-managed secrets and Consul service discovery.

On macOS the official Nomad Podman task driver is a poor fit (Linux-oriented, expects Podman on the same host). This setup keeps Nomad on the Mac, uses `raw_exec` for the host-run MCP tools, and supervises the original Podman containers through small wrapper scripts. That gives you:

- declarative job specs with persistent state across restarts
- restart policy and health checks
- a single `nomad job run`
- optional Nomad, Consul, or Vault integrations
- a clean path to split the stack further later

All agents run as proper servers with local data directories — no `-dev` flags — so state persists across restarts.

## Architecture

```
┌──────────────────────────────────────────────────────────────┐
│  Nomad Agent                                                  │
│                                                              │
│  ┌─────────── core group ───────────┐  ┌── mcp group ─────┐ │
│  │ PostgreSQL  :5432                 │  │ MCPO      :8000   │ │
│  │ LiteLLM     :4000                 │  │ time-sse  :9001   │ │
│  │ ContextForge:4444                 │  │ fs-sse    :9002   │ │
│  │ OpenWebUI   :3000                 │  │ mem-sse   :9003   │ │
│  └──────────────┬────────────────────┘  └────────┬──────────┘ │
│                 │                                │            │
│           ┌─────▼────────────────────────────────▼──┐        │
│           │         Vault (optional)                 │        │
│           │    secret/contextforge/db                │        │
│           │    secret/contextforge/jwt               │        │
│           │    secret/contextforge/litellm           │        │
│           │    secret/contextforge/mcpo              │        │
│           │    secret/contextforge/admin             │        │
│           └─────────────────────────────────────────┘        │
│                                                              │
│  Ollama (host)  :11434                                       │
└──────────────────────────────────────────────────────────────┘
```

## Files

| File | Purpose |
|------|---------|
| `jobs/contextforge-workshop.nomad.hcl` | Main workshop deployment (hardcoded defaults) |
| `jobs/contextforge-workshop-vault.nomad.hcl` | Vault-integrated deployment (secrets from Vault) |
| `images/contextforge-llmchat/Dockerfile` | Bakes LLM Chat deps into the RC-2 ContextForge image |
| `local/nomad.hcl` | Nomad single-node server + client config |
| `local/nomad-consul.hcl` | Nomad + Consul config |
| `local/nomad-vault.hcl` | Nomad + Vault config |
| `local/nomad-consul-vault.hcl` | Nomad + Consul + Vault config |
| `local/consul.hcl` | Consul single-node server config |
| `local/vault.hcl` | Vault server config (file storage backend) |
| `scripts/bootstrap-vault.sh` | Initializes, unseals, and seeds Vault |
| `scripts/print-workshop-endpoints.sh` | Prints browser-facing URLs |

## Prerequisites

Install and start the base tooling from the workshop:

```bash
brew install podman ollama node python uv nomad consul vault
podman machine init
podman machine start
ollama serve
ollama pull granite4:3b
ollama pull llama3.2
ollama pull mistral
ollama pull mistral-nemo
```

Build the ContextForge image once:

```bash
cd nomad-contextforge-stack
podman build -t localhost/contextforge-llmchat:rc2 images/contextforge-llmchat
```

## Run With Nomad Only

Start Nomad (separate terminal):

```bash
nomad agent -config=local/nomad.hcl
```

In another terminal, deploy the workshop:

```bash
nomad job run jobs/contextforge-workshop.nomad.hcl
```

Services use hardcoded default passwords from the jobspec variables. Nomad state persists in `.nomad/` across restarts.

## Run With Vault

Start Vault (separate terminal):

```bash
vault server -config=local/vault.hcl
```

Start Nomad with Vault integration (separate terminal):

```bash
nomad agent -config=local/nomad-vault.hcl
```

Bootstrap Vault — on first run this initializes and unseals Vault, stores the unseal key and root token in `.vault/init.json`, enables the KV engine, writes random secrets, and configures JWT auth for Nomad Workload Identity:

```bash
scripts/bootstrap-vault.sh
```

On subsequent restarts, the same script unseals Vault and is safe to re-run (it overwrites secrets with fresh random values).

Deploy the Vault-enabled job:

```bash
nomad job run jobs/contextforge-workshop-vault.nomad.hcl
```

All secrets are randomly generated and pulled from Vault at task startup.

### Vault After Restart

Vault seals itself on every restart. Re-run the bootstrap script to unseal:

```bash
scripts/bootstrap-vault.sh
```

Or unseal manually:

```bash
export VAULT_ADDR=http://127.0.0.1:8200
vault operator unseal $(jq -r '.unseal_keys_b64[0]' .vault/init.json)
```

The root token and unseal key live in `.vault/init.json` (git-ignored).

## Run With Consul Discovery

Start Consul (separate terminal):

```bash
consul agent -config-file=local/consul.hcl
```

Then start Nomad:

```bash
# Without Vault
nomad agent -config=local/nomad-consul.hcl

# With Vault
nomad agent -config=local/nomad-consul-vault.hcl
```

Deploy with the provider override:

```bash
nomad job run -var="service_provider=consul" jobs/contextforge-workshop.nomad.hcl
```

Consul state persists in `.consul/`.

## Secrets in Vault

| Vault Path | Keys | Used By |
|------------|------|---------|
| `secret/contextforge/db` | `postgres_password` | PostgreSQL, LiteLLM, OpenWebUI |
| `secret/contextforge/jwt` | `jwt_secret_key` | ContextForge |
| `secret/contextforge/litellm` | `master_key` | LiteLLM, OpenWebUI |
| `secret/contextforge/mcpo` | `api_key` | MCPO |
| `secret/contextforge/admin` | `email`, `password` | ContextForge |

## Useful Overrides

The jobspecs are parameterized:

```bash
nomad job run \
  -var="workspace_root=$PWD" \
  -var="mcp_timezone=America/New_York" \
  -var="filesystem_root=$HOME/Documents" \
  jobs/contextforge-workshop.nomad.hcl
```

## What Nomad Starts

The `core` group supervises:

- PostgreSQL on `localhost:5432`
- LiteLLM on `localhost:4000`
- ContextForge on `localhost:4444`
- OpenWebUI on `localhost:3000`

The `mcp` group supervises:

- MCPO on `localhost:8000`
- SSE proxies on `localhost:9001`, `localhost:9002`, `localhost:9003`

Print the browser-facing URLs (includes your LAN IP for tool server registration):

```bash
scripts/print-workshop-endpoints.sh
```

## Local Data

All runtime state is kept in git-ignored directories:

| Directory | Contents |
|-----------|----------|
| `.nomad/` | Nomad server and client state |
| `.consul/` | Consul server state |
| `.vault/data/` | Vault encrypted storage backend |
| `.vault/init.json` | Vault unseal key and root token |
| `.data/postgres/` | PostgreSQL data |
| `.data/openwebui/` | OpenWebUI data |
| `.data/contextforge/` | ContextForge SQLite database |

## Notes

- The PostgreSQL task creates the extra `litellm` database on first boot.
- Internal container-to-container traffic stays on a dedicated Podman network.
- Nomad registers each service, performs health checks, and restarts tasks on failure.
- If you move this repo, update the absolute paths in `local/*.hcl` or pass a different `workspace_root` when running the job.
- Vault seals on restart — re-run `scripts/bootstrap-vault.sh` or unseal manually.

## Stop And Clean Up

```bash
nomad job stop contextforge-workshop
```

The job removes the Podman network on shutdown. Persistent app data stays in `.data/`.

To fully reset:

```bash
rm -rf .nomad/ .consul/ .vault/ .data/postgres/* .data/openwebui/* .data/contextforge/*
```
