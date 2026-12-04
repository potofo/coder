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

locals {
  dify_port   = 8080
  dind_socket = "unix:///run/dind/docker.sock"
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
    DOCKER_HOST = local.dind_socket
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
    COMPOSE_PROFILES=weaviate,postgresql,collaboration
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
    EOF
      )
    fi

    # 3) Publish only nginx, and only on the workspace's loopback. The inner daemon shares
    #    the workspace's network namespace, so 0.0.0.0 would be reachable from other
    #    containers on the host bridge. The plugin debugging port is not published.
    cat > "$DIR/docker-compose.override.yaml" <<'EOF'
    services:
      nginx:
        ports: !override
          - "127.0.0.1:$${EXPOSE_NGINX_PORT:-8080}:$${NGINX_PORT:-80}"
      plugin_daemon:
        ports: !reset []
    EOF

    # 4) Start (or reconcile) the stack and wait for the console API.
    cd "$DIR"
    docker compose -p dify up -d
    for _ in $(seq 1 120); do
      curl -fsS -o /dev/null "http://127.0.0.1:$PORT/console/api/setup" && break
      sleep 5
    done
    curl -fsS "http://127.0.0.1:$PORT/console/api/setup"
    echo
    echo "Dify is up on 127.0.0.1:$PORT"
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
