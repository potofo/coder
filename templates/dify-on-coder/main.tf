terraform {
  required_providers {
    coder = {
      source = "coder/coder"
    }
    docker = {
      source = "kreuzwerker/docker"
    }
  }
}

variable "docker_socket" {
  default     = ""
  description = "(Optional) Docker socket URI"
  type        = string
}

# Host-specific values. They are kept out of Git and passed at push time with
# --variables-file secrets/dify-on-coder.variables.yaml.
variable "dind_bridge_ip" {
  description = "Address and prefix of the bridge of the workspace's inner Docker daemon (dockerd --bip). Must not overlap the workspace's eth0 or the host networks."
  type        = string
}

variable "dind_address_pool" {
  description = "Base network of the inner Docker daemon's default address pool (dockerd --default-address-pool base=...,size=24)."
  type        = string
}

variable "dify_version" {
  default     = "1.20.0"
  description = "Release tag of langgenius/dify whose docker/ directory is deployed. Changing it does not upgrade existing workspaces."
  type        = string
}

variable "dify_app_enabled" {
  default     = false
  description = "Show Dify as a subdomain Coder app. Requires CODER_WILDCARD_ACCESS_URL; until then, use coder port-forward."
  type        = bool
}

variable "vector_store" {
  default     = "elasticsearch-ja"
  description = "Vector store of Dify for knowledge bases: elasticsearch-ja (Elasticsearch with the kuromoji Japanese analyzer) or weaviate. Used only when ~/dify/.env is first created; existing workspaces keep their store."
  type        = string
  validation {
    condition     = contains(["elasticsearch-ja", "weaviate"], var.vector_store)
    error_message = "vector_store must be elasticsearch-ja or weaviate."
  }
}

variable "sso_enabled" {
  default     = false
  description = "Sign in to Dify as the workspace owner through the single sign-on module in sso/. Takes effect for workspaces whose Dify is set up after it is enabled."
  type        = bool
}

locals {
  dify_port   = 8080
  dind_socket = "unix:///run/dind/docker.sock"

  # Owner identity for single sign-on, read from the claims of the owner's OIDC access token
  # (Entra puts the UPN in "upn" for member users). Falls back to the Coder account's email.
  # The token is only decoded, not verified: it comes from Coder over the provisioner channel.
  oidc_payload  = replace(replace(try(split(".", data.coder_workspace_owner.me.oidc_access_token)[1], ""), "-", "+"), "_", "/")
  oidc_claims   = try(jsondecode(base64decode("${local.oidc_payload}${substr("==", 0, (4 - length(local.oidc_payload) % 4) % 4)}")), {})
  sso_upn_claim = try(local.oidc_claims.upn, "") != "" ? "upn" : (try(local.oidc_claims.preferred_username, "") != "" ? "preferred_username" : (try(local.oidc_claims.email, "") != "" ? "email" : "coder_email"))
  sso_upn       = lower(local.sso_upn_claim == "coder_email" ? data.coder_workspace_owner.me.email : local.oidc_claims[local.sso_upn_claim])
  sso_name      = substr(coalesce(data.coder_workspace_owner.me.full_name, data.coder_workspace_owner.me.name), 0, 30)
  # The module files, written into the workspace by coder_script.dify.
  sso_files = { for f in ["sso.py", "gateway.conf", "compose.sso.yaml", "install.sh"] : f => filebase64("${path.module}/sso/${f}") }
  sso_write = join("\n", [for f, b64 in local.sso_files : "      echo '${b64}' | base64 -d > \"$SSO_DIR/${f}\""])
}

provider "docker" {
  host = var.docker_socket != "" ? var.docker_socket : null
}

data "coder_provisioner" "me" {}
data "coder_workspace" "me" {}
data "coder_workspace_owner" "me" {}

resource "coder_agent" "main" {
  arch           = data.coder_provisioner.me.arch
  os             = "linux"
  startup_script = <<-EOT
    set -e
    if [ ! -f ~/.init_done ]; then
      cp -rT /etc/skel ~
      touch ~/.init_done
    fi
  EOT

  # The inner Docker daemon (docker_container.dind) serves only this socket.
  env = {
    DOCKER_HOST         = local.dind_socket
    DIFY_SSO_ENABLED    = tostring(var.sso_enabled)
    DIFY_SSO_UPN        = local.sso_upn
    DIFY_SSO_UPN_SOURCE = local.sso_upn_claim
    DIFY_SSO_NAME       = local.sso_name
  }

  metadata {
    display_name = "CPU Usage"
    key          = "0_cpu_usage"
    script       = "coder stat cpu"
    interval     = 10
    timeout      = 1
  }

  metadata {
    display_name = "RAM Usage"
    key          = "1_ram_usage"
    script       = "coder stat mem"
    interval     = 10
    timeout      = 1
  }

  metadata {
    display_name = "Home Disk"
    key          = "2_home_disk"
    script       = "coder stat disk --path $${HOME}"
    interval     = 60
    timeout      = 1
  }

  metadata {
    display_name = "Dify containers (running/all)"
    key          = "3_dify_containers"
    script       = <<-EOT
      r=$(docker ps -q --filter label=com.docker.compose.project=dify 2>/dev/null | wc -l)
      a=$(docker ps -aq --filter label=com.docker.compose.project=dify 2>/dev/null | wc -l)
      echo "$r/$a"
    EOT
    interval     = 15
    timeout      = 5
  }

  metadata {
    display_name = "Dify vector store"
    key          = "34_dify_vector_store"
    script       = "sed -n 's/^VECTOR_STORE=//p' $${HOME}/dify/.env 2>/dev/null | grep . || echo weaviate"
    interval     = 600
    timeout      = 1
  }

  metadata {
    display_name = "Dify SSO account"
    key          = "35_dify_sso"
    script       = var.sso_enabled ? "echo '${local.sso_upn} (${local.sso_upn_claim})'" : "echo off"
    interval     = 600
    timeout      = 1
  }

  metadata {
    display_name = "Memory Usage (Host)"
    key          = "4_mem_usage_host"
    script       = "coder stat mem --host"
    interval     = 10
    timeout      = 1
  }
}

# Downloads the pinned Dify release into ~/dify on first start, writes per-workspace
# secrets, and starts the Compose project on the inner Docker daemon. Safe to rerun.
resource "coder_script" "dify" {
  agent_id     = coder_agent.main.id
  display_name = "Dify"
  icon         = "/icon/container.svg"
  run_on_start = true
  script       = <<-EOT
    #!/usr/bin/env bash
    set -euo pipefail
    export DOCKER_HOST="${local.dind_socket}"
    VERSION="${var.dify_version}"
    DIR="$HOME/dify"
    PORT="${local.dify_port}"

    echo "waiting for the inner Docker daemon"
    for _ in $(seq 1 90); do docker info >/dev/null 2>&1 && break; sleep 2; done
    docker info >/dev/null

    # 1) Dify's docker/ directory, pinned to a release tag.
    if [ ! -f "$DIR/.dify-version" ]; then
      SRC=$(mktemp -d)
      git clone -q --depth 1 --branch "$VERSION" --filter=blob:none --sparse \
        https://github.com/langgenius/dify.git "$SRC/dify"
      git -C "$SRC/dify" sparse-checkout set docker
      mkdir -p "$DIR"
      cp -a "$SRC/dify/docker/." "$DIR/"
      rm -rf "$SRC"
      echo "$VERSION" > "$DIR/.dify-version"
    elif [ "$(cat "$DIR/.dify-version")" != "$VERSION" ]; then
      echo "WARNING: ~/dify is $(cat "$DIR/.dify-version"), the template pins $VERSION. Not upgrading."
    fi

    # 2) Per-workspace secrets. Written once and never printed.
    if [ ! -f "$DIR/.env" ]; then
      (
        umask 077
        hex() { openssl rand -hex 32; }
        WV=$(hex)
        SB=$(hex)
        cat > "$DIR/.env" <<EOF
    COMPOSE_PROFILES=${var.vector_store},postgresql,collaboration
    VECTOR_STORE=${var.vector_store}
    EXPOSE_NGINX_PORT=$PORT
    SECRET_KEY=$(openssl rand -base64 42)
    DIFY_AGENT_LOCAL_SANDBOX_AUTH_TOKEN=$(hex)
    DB_PASSWORD=$(hex)
    REDIS_PASSWORD=$(hex)
    WEAVIATE_API_KEY=$WV
    WEAVIATE_AUTHENTICATION_APIKEY_ALLOWED_KEYS=$WV
    SANDBOX_API_KEY=$SB
    CODE_EXECUTION_API_KEY=$SB
    PLUGIN_DAEMON_KEY=$(hex)
    PLUGIN_DIFY_INNER_API_KEY=$(hex)
    ELASTICSEARCH_PASSWORD=$(hex)
    EOF
      )
    fi

    # 3) Publish only nginx, and only on the workspace's loopback. The inner daemon shares
    #    the workspace's network namespace, so 0.0.0.0 would be reachable from other
    #    containers on the host bridge. The plugin debugging port and Elasticsearch (9200)
    #    are not published.
    cat > "$DIR/docker-compose.override.yaml" <<'EOF'
    services:
      nginx:
        ports: !override
          - "127.0.0.1:$${EXPOSE_NGINX_PORT:-8080}:$${NGINX_PORT:-80}"
      plugin_daemon:
        ports: !reset []
      elasticsearch:
        ports: !reset []
    EOF

    # 3b) Single sign-on module (sso/ in the template). It puts a gateway in front of Dify's
    #     nginx; opening the app signs in as the workspace owner. See sso/README.md.
    SSO_DIR="$HOME/dify-sso"
    export SSO_DIR DIFY_DIR="$DIR" DIFY_URL="http://127.0.0.1:$PORT"
    if [ "${var.sso_enabled}" = true ]; then
      mkdir -p "$SSO_DIR"
      ${local.sso_write}
      chmod +x "$SSO_DIR/install.sh"
      bash "$SSO_DIR/install.sh" configure
    elif [ -f "$SSO_DIR/install.sh" ]; then
      bash "$SSO_DIR/install.sh" disable
    fi

    # 4) Start (or reconcile) the stack and wait for the console API.
    cd "$DIR"
    docker compose -p dify up -d --remove-orphans
    for _ in $(seq 1 120); do
      curl -fsS -o /dev/null "http://127.0.0.1:$PORT/console/api/setup" && break
      sleep 5
    done
    curl -fsS "http://127.0.0.1:$PORT/console/api/setup"
    echo
    echo "Dify is up on 127.0.0.1:$PORT"
    if [ "${var.sso_enabled}" = true ]; then
      bash "$SSO_DIR/install.sh" bootstrap
    fi
  EOT
}

resource "coder_app" "dify" {
  count        = var.dify_app_enabled ? 1 : 0
  agent_id     = coder_agent.main.id
  slug         = "dify"
  display_name = "Dify"
  icon         = "/icon/container.svg"
  url          = "http://localhost:${local.dify_port}"
  share        = "owner"
  subdomain    = true

  healthcheck {
    url       = "http://localhost:${local.dify_port}/console/api/setup"
    interval  = 10
    threshold = 60
  }
}

resource "docker_volume" "home_volume" {
  name = "coder-${data.coder_workspace.me.id}-home"
  lifecycle {
    ignore_changes = all
  }
  labels {
    label = "coder.owner"
    value = data.coder_workspace_owner.me.name
  }
  labels {
    label = "coder.owner_id"
    value = data.coder_workspace_owner.me.id
  }
  labels {
    label = "coder.workspace_id"
    value = data.coder_workspace.me.id
  }
  labels {
    label = "coder.workspace_name_at_creation"
    value = data.coder_workspace.me.name
  }
}

resource "docker_volume" "dind_data" {
  name = "coder-${data.coder_workspace.me.id}-dind"
  lifecycle {
    ignore_changes = all
  }
  labels {
    label = "coder.owner"
    value = data.coder_workspace_owner.me.name
  }
  labels {
    label = "coder.owner_id"
    value = data.coder_workspace_owner.me.id
  }
  labels {
    label = "coder.workspace_id"
    value = data.coder_workspace.me.id
  }
}

resource "docker_volume" "dind_socket" {
  name = "coder-${data.coder_workspace.me.id}-dindsock"
  lifecycle {
    ignore_changes = all
  }
  labels {
    label = "coder.workspace_id"
    value = data.coder_workspace.me.id
  }
}

resource "docker_container" "workspace" {
  count      = data.coder_workspace.me.start_count
  image      = "codercom/example-base:ubuntu"
  name       = "coder-${data.coder_workspace_owner.me.name}-${lower(data.coder_workspace.me.name)}"
  hostname   = data.coder_workspace.me.name
  entrypoint = ["sh", "-c", replace(coder_agent.main.init_script, "/localhost|127\\.0\\.0\\.1/", "host.docker.internal")]
  env        = ["CODER_AGENT_TOKEN=${coder_agent.main.token}"]
  host {
    host = "host.docker.internal"
    ip   = "host-gateway"
  }
  volumes {
    container_path = "/home/coder"
    volume_name    = docker_volume.home_volume.name
    read_only      = false
  }
  volumes {
    container_path = "/run/dind"
    volume_name    = docker_volume.dind_socket.name
    read_only      = false
  }
  labels {
    label = "coder.owner"
    value = data.coder_workspace_owner.me.name
  }
  labels {
    label = "coder.owner_id"
    value = data.coder_workspace_owner.me.id
  }
  labels {
    label = "coder.workspace_id"
    value = data.coder_workspace.me.id
  }
  labels {
    label = "coder.workspace_name"
    value = data.coder_workspace.me.name
  }
}

# Docker daemon for this workspace, in the workspace container's network namespace.
# The home volume is mounted at the same path as in the workspace, because Compose bind
# mounts (./volumes, ./nginx, ...) are resolved by this daemon, not by the workspace.
# On stop, dockerd stops the Dify containers with their own stop signals before exiting.
resource "docker_container" "dind" {
  count                 = data.coder_workspace.me.start_count
  image                 = "docker:29.9.3-dind"
  name                  = "coder-${data.coder_workspace_owner.me.name}-${lower(data.coder_workspace.me.name)}-dind"
  privileged            = true
  network_mode          = "container:${docker_container.workspace[0].id}"
  destroy_grace_seconds = 60
  # The first argument must be "dockerd": if it starts with "-", the image's entrypoint adds
  # --host=tcp://0.0.0.0:2375 (no TLS, no auth).
  command = [
    "dockerd",
    "--host=${local.dind_socket}",
    "--group=996", # the "docker" group of the coder user in codercom/example-base
    "--bip=${var.dind_bridge_ip}",
    "--default-address-pool=base=${var.dind_address_pool},size=24",
    "--shutdown-timeout=30",
  ]
  volumes {
    container_path = "/var/lib/docker"
    volume_name    = docker_volume.dind_data.name
  }
  volumes {
    container_path = "/run/dind"
    volume_name    = docker_volume.dind_socket.name
  }
  volumes {
    container_path = "/home/coder"
    volume_name    = docker_volume.home_volume.name
  }
  labels {
    label = "coder.owner"
    value = data.coder_workspace_owner.me.name
  }
  labels {
    label = "coder.workspace_id"
    value = data.coder_workspace.me.id
  }
}
