variable "datacenter" {
  type    = string
  default = "dc1"
}

variable "service_provider" {
  type    = string
  default = "nomad"
}

variable "workspace_root" {
  type    = string
  default = "/Users/louie/github/nomad-contextforge-stack"
}

variable "podman_bin" {
  type    = string
  default = "/opt/homebrew/bin/podman"
}

variable "uvx_bin" {
  type    = string
  default = "/Users/louie/.local/bin/uvx"
}

variable "npx_bin" {
  type    = string
  default = "/opt/homebrew/bin/npx"
}

variable "podman_network" {
  type    = string
  default = "contextforge-workshop"
}

variable "postgres_image" {
  type    = string
  default = "docker.io/library/postgres:15-alpine"
}

variable "litellm_image" {
  type    = string
  default = "ghcr.io/berriai/litellm:main-latest"
}

variable "contextforge_image" {
  type    = string
  default = "localhost/contextforge-llmchat:rc2"
}

variable "openwebui_image" {
  type    = string
  default = "ghcr.io/open-webui/open-webui:latest"
}

variable "postgres_user" {
  type    = string
  default = "openwebui"
}

variable "ollama_api_base" {
  type    = string
  default = "http://host.containers.internal:11434"
}

variable "mcp_timezone" {
  type    = string
  default = "America/Los_Angeles"
}

variable "filesystem_root" {
  type    = string
  default = "/Users/louie/Documents"
}

locals {
  postgres_container     = "cfw-postgres"
  litellm_container      = "cfw-litellm"
  contextforge_container = "cfw-contextforge"
  openwebui_container    = "cfw-openwebui"
}

job "contextforge-workshop" {
  datacenters = [var.datacenter]
  type        = "service"

  group "core" {
    network {
      port "db" {
        static = 5432
      }

      port "litellm" {
        static = 4000
      }

      port "contextforge" {
        static = 4444
      }

      port "openwebui" {
        static = 3000
      }
    }

    restart {
      attempts = 10
      delay    = "10s"
      interval = "30m"
      mode     = "delay"
    }

    vault {}

    task "ensure-workshop-dirs" {
      lifecycle {
        hook = "prestart"
      }

      driver = "raw_exec"

      config {
        command = "${var.workspace_root}/scripts/ensure-workshop-dirs.sh"
        args    = [var.workspace_root]
      }

      resources {
        cpu    = 100
        memory = 64
      }
    }

    task "ensure-podman-network" {
      lifecycle {
        hook = "prestart"
      }

      driver = "raw_exec"

      env {
        PODMAN_BIN = var.podman_bin
      }

      config {
        command = "${var.workspace_root}/scripts/ensure-podman-network.sh"
        args    = [var.podman_network]
      }

      resources {
        cpu    = 100
        memory = 64
      }
    }

    task "postgres" {
      lifecycle {
        hook    = "prestart"
        sidecar = true
      }

      driver       = "raw_exec"
      kill_timeout = "20s"

      env {
        PODMAN_BIN = var.podman_bin
      }

      template {
        data = <<EOH
{{ with secret "secret/data/contextforge/db" }}
POSTGRES_PASSWORD={{ .Data.data.postgres_password }}
{{ end }}
EOH
        destination = "secrets/db.env"
        env         = true
      }

      template {
        destination = "local/initdb.sql"
        data        = <<-EOF
        CREATE DATABASE litellm;
        EOF
      }

      config {
        command = "${var.workspace_root}/scripts/run-podman-foreground.sh"
        args = [
          local.postgres_container,
          "--network", var.podman_network,
          "-p", "${NOMAD_HOST_PORT_db}:5432",
          "-e", "POSTGRES_DB=openwebui",
          "-e", "POSTGRES_USER=${var.postgres_user}",
          "-e", "POSTGRES_PASSWORD=${POSTGRES_PASSWORD}",
          "-v", "${var.workspace_root}/.data/postgres:/var/lib/postgresql/data",
          "-v", "${NOMAD_TASK_DIR}/local/initdb.sql:/docker-entrypoint-initdb.d/01-initdb.sql:ro",
          var.postgres_image,
        ]
      }

      service {
        name     = "workshop-postgres"
        port     = "db"
        provider = var.service_provider

        check {
          type     = "tcp"
          interval = "10s"
          timeout  = "2s"
        }
      }

      resources {
        cpu    = 500
        memory = 512
      }
    }

    task "wait-for-postgres" {
      lifecycle {
        hook = "prestart"
      }

      driver = "raw_exec"

      config {
        command = "${var.workspace_root}/scripts/wait-for-port.sh"
        args = [
          "127.0.0.1",
          "${NOMAD_HOST_PORT_db}",
          "180",
        ]
      }

      resources {
        cpu    = 100
        memory = 64
      }
    }

    task "litellm" {
      lifecycle {
        hook    = "prestart"
        sidecar = true
      }

      driver       = "raw_exec"
      kill_timeout = "20s"

      env {
        PODMAN_BIN = var.podman_bin
      }

      template {
        data = <<EOH
{{ with secret "secret/data/contextforge/db" }}
LITELLM_DB_PASSWORD={{ .Data.data.postgres_password }}
{{ end }}
{{ with secret "secret/data/contextforge/litellm" }}
LITELLM_MASTER_KEY={{ .Data.data.master_key }}
{{ end }}
EOH
        destination = "secrets/litellm.env"
        env         = true
      }

      template {
        destination = "local/config.yaml"
        data        = <<-EOF
        model_list:
          - model_name: granite
            litellm_params:
              model: ollama/granite4:3b
              api_base: ${var.ollama_api_base}
          - model_name: llama
            litellm_params:
              model: ollama/llama3.2
              api_base: ${var.ollama_api_base}
          - model_name: mistral
            litellm_params:
              model: ollama/mistral
              api_base: ${var.ollama_api_base}
          - model_name: mistral-nemo
            litellm_params:
              model: ollama/mistral-nemo
              api_base: ${var.ollama_api_base}

        general_settings:
          master_key: "${LITELLM_MASTER_KEY}"
          database_url: "postgresql://${var.postgres_user}:${LITELLM_DB_PASSWORD}@${local.litellm_container}:5432/litellm"
        EOF
      }

      config {
        command = "${var.workspace_root}/scripts/run-podman-foreground.sh"
        args = [
          local.litellm_container,
          "--network", var.podman_network,
          "-p", "${NOMAD_HOST_PORT_litellm}:4000",
          "-v", "${NOMAD_TASK_DIR}/local/config.yaml:/app/config.yaml:ro",
          var.litellm_image,
          "--config", "/app/config.yaml",
          "--detailed_debug",
        ]
      }

      service {
        name     = "workshop-litellm"
        port     = "litellm"
        provider = var.service_provider

        check {
          type     = "tcp"
          interval = "10s"
          timeout  = "2s"
        }
      }

      resources {
        cpu    = 1000
        memory = 1024
      }
    }

    task "wait-for-litellm" {
      lifecycle {
        hook = "prestart"
      }

      driver = "raw_exec"

      config {
        command = "${var.workspace_root}/scripts/wait-for-port.sh"
        args = [
          "127.0.0.1",
          "${NOMAD_HOST_PORT_litellm}",
          "240",
        ]
      }

      resources {
        cpu    = 100
        memory = 64
      }
    }

    task "contextforge" {
      driver       = "raw_exec"
      kill_timeout = "20s"

      env {
        PODMAN_BIN = var.podman_bin
      }

      template {
        data = <<EOH
{{ with secret "secret/data/contextforge/jwt" }}
CF_JWT_SECRET_KEY={{ .Data.data.jwt_secret_key }}
{{ end }}
{{ with secret "secret/data/contextforge/admin" }}
CF_ADMIN_EMAIL={{ .Data.data.email }}
CF_ADMIN_PASSWORD={{ .Data.data.password }}
{{ end }}
EOH
        destination = "secrets/contextforge.env"
        env         = true
      }

      config {
        command = "${var.workspace_root}/scripts/run-podman-foreground.sh"
        args = [
          local.contextforge_container,
          "--network", var.podman_network,
          "-p", "${NOMAD_HOST_PORT_contextforge}:4444",
          "-v", "${var.workspace_root}/.data/contextforge:/data",
          "-e", "MCPGATEWAY_UI_ENABLED=true",
          "-e", "MCPGATEWAY_ADMIN_API_ENABLED=true",
          "-e", "DATABASE_URL=sqlite:////data/mcp.db",
          "-e", "HOST=0.0.0.0",
          "-e", "JWT_SECRET_KEY=${CF_JWT_SECRET_KEY}",
          "-e", "AUTH_REQUIRED=true",
          "-e", "PLATFORM_ADMIN_EMAIL=${CF_ADMIN_EMAIL}",
          "-e", "PLATFORM_ADMIN_PASSWORD=${CF_ADMIN_PASSWORD}",
          "-e", "SSRF_PROTECTION_ENABLED=false",
          var.contextforge_image,
        ]
      }

      service {
        name     = "workshop-contextforge"
        port     = "contextforge"
        provider = var.service_provider

        check {
          type     = "tcp"
          interval = "10s"
          timeout  = "2s"
        }
      }

      resources {
        cpu    = 1000
        memory = 1024
      }
    }

    task "openwebui" {
      driver       = "raw_exec"
      kill_timeout = "20s"

      env {
        PODMAN_BIN = var.podman_bin
      }

      template {
        data = <<EOH
{{ with secret "secret/data/contextforge/db" }}
OWUI_DB_PASSWORD={{ .Data.data.postgres_password }}
{{ end }}
{{ with secret "secret/data/contextforge/litellm" }}
OWUI_API_KEY={{ .Data.data.master_key }}
{{ end }}
EOH
        destination = "secrets/openwebui.env"
        env         = true
      }

      template {
        destination = "local/openwebui.env"
        env         = false
        data        = <<-EOF
        DATABASE_URL=postgresql://${var.postgres_user}:${OWUI_DB_PASSWORD}@${local.postgres_container}:5432/openwebui
        ENABLE_OAUTH_SIGNUP=false
        ENABLE_SIGNUP=true
        WEBUI_AUTH=true
        OPENAI_API_BASE_URL=http://${local.litellm_container}:4000/v1
        OPENAI_API_KEY=${OWUI_API_KEY}
        WEBUI_NAME=AI Assistant Platform
        DEFAULT_MODELS=granite,llama,mistral,mistral-nemo
        TOOLS_FUNCTION_CALLING_PROMPT=Use available tools to assist
        EOF
      }

      config {
        command = "${var.workspace_root}/scripts/run-podman-foreground.sh"
        args = [
          local.openwebui_container,
          "--network", var.podman_network,
          "-p", "${NOMAD_HOST_PORT_openwebui}:8080",
          "--env-file", "${NOMAD_TASK_DIR}/local/openwebui.env",
          "-v", "${var.workspace_root}/.data/openwebui:/app/backend/data",
          var.openwebui_image,
        ]
      }

      service {
        name     = "workshop-openwebui"
        port     = "openwebui"
        provider = var.service_provider

        check {
          type     = "tcp"
          interval = "10s"
          timeout  = "2s"
        }
      }

      resources {
        cpu    = 2000
        memory = 2048
      }
    }

    task "remove-podman-network" {
      lifecycle {
        hook = "poststop"
      }

      driver = "raw_exec"

      env {
        PODMAN_BIN = var.podman_bin
      }

      config {
        command = "${var.workspace_root}/scripts/remove-podman-network.sh"
        args    = [var.podman_network]
      }

      resources {
        cpu    = 100
        memory = 64
      }
    }
  }

  group "mcp" {
    network {
      port "mcpo" {
        static = 8000
      }

      port "time_sse" {
        static = 9001
      }

      port "filesystem_sse" {
        static = 9002
      }

      port "memory_sse" {
        static = 9003
      }
    }

    restart {
      attempts = 10
      delay    = "10s"
      interval = "30m"
      mode     = "delay"
    }

    vault {}

    task "mcpo" {
      driver = "raw_exec"

      template {
        data = <<EOH
{{ with secret "secret/data/contextforge/mcpo" }}
MCPO_API_KEY={{ .Data.data.api_key }}
{{ end }}
EOH
        destination = "secrets/mcpo.env"
        env         = true
      }

      template {
        destination = "local/mcpo-config.json"
        data        = <<-EOF
        {
          "mcpServers": {
            "time": {
              "command": "${var.uvx_bin}",
              "args": ["mcp-server-time", "--local-timezone=${var.mcp_timezone}"]
            },
            "filesystem": {
              "command": "${var.npx_bin}",
              "args": ["-y", "@modelcontextprotocol/server-filesystem", "/tmp", "/private/tmp", "${var.filesystem_root}"]
            },
            "memory": {
              "command": "${var.npx_bin}",
              "args": ["-y", "@modelcontextprotocol/server-memory"]
            }
          }
        }
        EOF
      }

      config {
        command = var.uvx_bin
        args = [
          "mcpo",
          "--port", "${NOMAD_HOST_PORT_mcpo}",
          "--api-key", "${MCPO_API_KEY}",
          "--config", "${NOMAD_TASK_DIR}/local/mcpo-config.json",
        ]
      }

      service {
        name     = "workshop-mcpo"
        port     = "mcpo"
        provider = var.service_provider

        check {
          type     = "tcp"
          interval = "10s"
          timeout  = "2s"
        }
      }

      resources {
        cpu    = 500
        memory = 512
      }
    }

    task "time-sse" {
      driver = "raw_exec"

      config {
        command = var.uvx_bin
        args = [
          "mcp-proxy",
          "--transport", "sse",
          "--host", "0.0.0.0",
          "--port", "${NOMAD_HOST_PORT_time_sse}",
          "--",
          var.uvx_bin,
          "mcp-server-time",
          "--local-timezone=${var.mcp_timezone}",
        ]
      }

      service {
        name     = "workshop-mcp-time-sse"
        port     = "time_sse"
        provider = var.service_provider

        check {
          type     = "tcp"
          interval = "10s"
          timeout  = "2s"
        }
      }

      resources {
        cpu    = 250
        memory = 256
      }
    }

    task "filesystem-sse" {
      driver = "raw_exec"

      config {
        command = var.uvx_bin
        args = [
          "mcp-proxy",
          "--transport", "sse",
          "--host", "0.0.0.0",
          "--port", "${NOMAD_HOST_PORT_filesystem_sse}",
          "--",
          var.npx_bin,
          "-y",
          "@modelcontextprotocol/server-filesystem",
          "/tmp",
          "/private/tmp",
          var.filesystem_root,
        ]
      }

      service {
        name     = "workshop-mcp-filesystem-sse"
        port     = "filesystem_sse"
        provider = var.service_provider

        check {
          type     = "tcp"
          interval = "10s"
          timeout  = "2s"
        }
      }

      resources {
        cpu    = 250
        memory = 256
      }
    }

    task "memory-sse" {
      driver = "raw_exec"

      config {
        command = var.uvx_bin
        args = [
          "mcp-proxy",
          "--transport", "sse",
          "--host", "0.0.0.0",
          "--port", "${NOMAD_HOST_PORT_memory_sse}",
          "--",
          var.npx_bin,
          "-y",
          "@modelcontextprotocol/server-memory",
        ]
      }

      service {
        name     = "workshop-mcp-memory-sse"
        port     = "memory_sse"
        provider = var.service_provider

        check {
          type     = "tcp"
          interval = "10s"
          timeout  = "2s"
        }
      }

      resources {
        cpu    = 250
        memory = 256
      }
    }
  }
}
