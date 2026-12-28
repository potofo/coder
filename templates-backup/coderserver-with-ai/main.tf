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

locals {
  username = data.coder_workspace_owner.me.name
}

variable "docker_socket" {
  default     = ""
  description = "(Optional) Docker socket URI"
  type        = string
}

# Host-specific values. They are kept out of Git and passed at push time:
#   coder templates push coder-server -d templates-backup/coderserver-with-ai \
#     --variables-file secrets/coderserver-with-ai.variables.yaml
# See secrets.example/coderserver-with-ai.variables.yaml.
variable "dind_bridge_ip" {
  description = "Address and prefix of the bridge of the workspace's inner Docker daemon (dockerd --bip). Must not overlap the workspace's eth0 or the host networks."
  type        = string
}

variable "dind_address_pool" {
  description = "Base network of the inner Docker daemon's default address pool (dockerd --default-address-pool base=...,size=24)."
  type        = string
}

variable "server_label" {
  description = "Name of the host server shown in the workspace guide."
  type        = string
}

variable "workspace_folder_host_path" {
  description = "Host folder bind-mounted at ~/workspace when the workspace enables mount_workspace_folder."
  type        = string
}

provider "docker" {
  # Defaulting to null if the variable is an empty string lets us have an optional variable without having to set our own default
  host = var.docker_socket != "" ? var.docker_socket : null
}

data "coder_provisioner" "me" {}
data "coder_workspace" "me" {}
data "coder_workspace_owner" "me" {}

# Opt-in bind mount of the shared working folder at ~/workspace. Only on/off is chosen per
# workspace; the host path is fixed by the template (a free-form path would let anyone who
# creates a workspace mount any host path).
data "coder_parameter" "mount_workspace_folder" {
  name         = "mount_workspace_folder"
  display_name = "共有の作業フォルダを ~/workspace にマウントする"
  description  = "オンにすると、ホストの共有の作業フォルダ（hermes の作業フォルダ）を ~/workspace に読み書きできる形でマウントします。変更はワークスペースの再起動で反映されます。"
  type         = "bool"
  default      = "false"
  mutable      = true
}

resource "coder_agent" "main" {
  arch           = data.coder_provisioner.me.arch
  os             = "linux"
  startup_script = <<-EOT
    set -e

    # Prepare user home with default files on first start.
    if [ ! -f ~/.init_done ]; then
      cp -rT /etc/skel ~
      touch ~/.init_done
    fi

    # New projects go under ~/projects (code-server's folder dialogs and Git clone default there).
    # Claude Code never persists trust for the home folder, so pre-trust ~/projects and ~/workspace
    # (the optional shared working folder).
    mkdir -p ~/projects
    if command -v jq >/dev/null 2>&1; then
      [ -s ~/.claude.json ] || echo '{}' > ~/.claude.json
      jq --arg p "$HOME/projects" --arg w "$HOME/workspace" \
        '.projects[$p].hasTrustDialogAccepted = true | .projects[$w].hasTrustDialogAccepted = true' \
        ~/.claude.json > ~/.claude.json.tmp && mv ~/.claude.json.tmp ~/.claude.json
    fi

    # VS Code Desktop (Remote) reads these from its remote Machine settings, not from code-server's.
    # Merge the same values as code-server's machine_settings (the Coder agent keeps other keys).
    if command -v jq >/dev/null 2>&1; then
      VSM=~/.vscode-server/data/Machine
      mkdir -p "$VSM"
      [ -s "$VSM/settings.json" ] || echo '{}' > "$VSM/settings.json"
      jq '. + {"files.dialog.defaultPath": "/home/coder/projects", "git.defaultCloneDirectory": "/home/coder/projects", "chat.disableAIFeatures": true, "workbench.secondarySideBar.defaultVisibility": "visible", "claudeCode.preferredLocation": "sidebar"}' \
        "$VSM/settings.json" > "$VSM/settings.json.tmp" && mv "$VSM/settings.json.tmp" "$VSM/settings.json" \
        || echo "skip: $VSM/settings.json is not plain JSON"
    fi

    # Docker: a per-workspace Docker daemon (docker:dind sidecar, see docker_container.dind) puts its
    # socket in /run/dind. Link it to the default path so "docker" works without DOCKER_HOST.
    sudo ln -sfn /run/dind/docker.sock /var/run/docker.sock

    # Add any commands that should be executed at workspace startup (e.g install requirements, start a program, etc) here
  EOT

  # These environment variables allow you to make Git commits right away after creating a
  # workspace. Note that they take precedence over configuration defined in ~/.gitconfig!
  # You can remove this block if you'd prefer to configure Git manually or using
  # dotfiles. (see docs/dotfiles.md)
  env = {
    GIT_AUTHOR_NAME     = coalesce(data.coder_workspace_owner.me.full_name, data.coder_workspace_owner.me.name)
    GIT_AUTHOR_EMAIL    = "${data.coder_workspace_owner.me.email}"
    GIT_COMMITTER_NAME  = coalesce(data.coder_workspace_owner.me.full_name, data.coder_workspace_owner.me.name)
    GIT_COMMITTER_EMAIL = "${data.coder_workspace_owner.me.email}"
  }

  # The following metadata blocks are optional. They are used to display
  # information about your workspace in the dashboard. You can remove them
  # if you don't want to display any information.
  # For basic resources, you can use the `coder stat` command.
  # If you need more control, you can write your own script.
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
    key          = "3_home_disk"
    script       = "coder stat disk --path $${HOME}"
    interval     = 60
    timeout      = 1
  }

  metadata {
    display_name = "CPU Usage (Host)"
    key          = "4_cpu_usage_host"
    script       = "coder stat cpu --host"
    interval     = 10
    timeout      = 1
  }

  metadata {
    display_name = "Memory Usage (Host)"
    key          = "5_mem_usage_host"
    script       = "coder stat mem --host"
    interval     = 10
    timeout      = 1
  }

  metadata {
    display_name = "Load Average (Host)"
    key          = "6_load_host"
    # get load avg scaled by number of cores
    script   = <<EOT
      echo "`cat /proc/loadavg | awk '{ print $1 }'` `nproc`" | awk '{ printf "%0.2f", $1/$2 }'
    EOT
    interval = 60
    timeout  = 1
  }

  metadata {
    display_name = "Swap Usage (Host)"
    key          = "7_swap_host"
    script       = <<EOT
      free -b | awk '/^Swap/ { printf("%.1f/%.1f", $3/1024.0/1024.0/1024.0, $2/1024.0/1024.0/1024.0) }'
    EOT
    interval     = 10
    timeout      = 1
  }
}

resource "docker_volume" "home_volume" {
  name = "coder-${data.coder_workspace.me.id}-home"
  # Protect the volume from being deleted due to changes in attributes.
  lifecycle {
    ignore_changes = all
  }
  # Add labels in Docker to keep track of orphan resources.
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
  # This field becomes outdated if the workspace is renamed but can
  # be useful for debugging or cleaning out dangling volumes.
  labels {
    label = "coder.workspace_name_at_creation"
    value = data.coder_workspace.me.name
  }
}

# Per-workspace Docker (docker:dind). The workspace never gets the host's Docker socket:
# the host runs other services (Dify, n8n, Coder itself, ...) that must stay out of reach.
resource "docker_volume" "dind_data" {
  name = "coder-${data.coder_workspace.me.id}-dind"
  # Images, containers and volumes created inside the workspace survive restarts.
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
  count = data.coder_workspace.me.start_count
  image = "codercom/example-base:ubuntu"
  # Uses lower() to avoid Docker restriction on container names.
  name = "coder-${data.coder_workspace_owner.me.name}-${lower(data.coder_workspace.me.name)}"
  # Hostname makes the shell more user friendly: coder@my-workspace:~$
  hostname = data.coder_workspace.me.name
  # Use the docker gateway if the access URL is 127.0.0.1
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
  # Shared working folder (see data.coder_parameter.mount_workspace_folder). The host folder is
  # not deleted when the workspace is deleted; only the mount goes away.
  dynamic "volumes" {
    for_each = data.coder_parameter.mount_workspace_folder.value == "true" ? [1] : []
    content {
      host_path      = var.workspace_folder_host_path
      container_path = "/home/coder/workspace"
      read_only      = false
    }
  }

  # Add labels in Docker to keep track of orphan resources.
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

# Docker daemon for this workspace. It shares the workspace container's network namespace, so ports
# published with "docker run -p" are reachable on the workspace's localhost. The inner networks use
# var.dind_bridge_ip and var.dind_address_pool so they do not overlap the workspace's eth0 (172.17.0.0/16).
resource "docker_container" "dind" {
  count        = data.coder_workspace.me.start_count
  image        = "docker:29.9.3-dind"
  name         = "coder-${data.coder_workspace_owner.me.name}-${lower(data.coder_workspace.me.name)}-dind"
  privileged   = true
  network_mode = "container:${docker_container.workspace[0].id}"
  # The first argument must be "dockerd": if it starts with "-", the image's entrypoint adds
  # --host=tcp://0.0.0.0:2375 (no TLS, no auth), which other containers on the host's default
  # bridge could reach. Only the unix socket in /run/dind is served.
  command = [
    "dockerd",
    "--host=unix:///run/dind/docker.sock",
    "--group=996", # the "docker" group of the coder user in codercom/example-base
    "--bip=${var.dind_bridge_ip}",
    "--default-address-pool=base=${var.dind_address_pool},size=24",
  ]
  volumes {
    container_path = "/var/lib/docker"
    volume_name    = docker_volume.dind_data.name
  }
  volumes {
    container_path = "/run/dind"
    volume_name    = docker_volume.dind_socket.name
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

# Generates code-server's languagepacks.json after the Japanese language pack is
# installed, so the UI opens in Japanese without running "Configure Display Language".
resource "coder_script" "code_server_ja" {
  agent_id     = coder_agent.main.id
  display_name = "code-server Japanese"
  run_on_start = true
  script       = <<-EOT
    #!/usr/bin/env bash
    set -eu
    DATA="$HOME/.local/share/code-server"
    # Wait until the Japanese language pack is installed and code-server is running.
    # (Checking only that lib/node exists races with the code-server install: "Text file busy".)
    for i in $(seq 1 150); do
      ls "$DATA"/extensions/ms-ceintl.vscode-language-pack-ja-*/package.json >/dev/null 2>&1 \
        && curl -fsS -o /dev/null http://localhost:13337/healthz 2>/dev/null && break
      sleep 2
    done
    NODE=$(ls /tmp/code-server/lib/code-server-*/lib/node | head -1)
    "$NODE" - "$DATA" <<'JS'
    const fs = require("fs"), path = require("path"), crypto = require("crypto");
    const dataDir = process.argv[2], extDir = path.join(dataDir, "extensions"), packs = {};
    for (const d of fs.readdirSync(extDir)) {
      let m;
      try { m = JSON.parse(fs.readFileSync(path.join(extDir, d, "package.json"), "utf8")); } catch { continue; }
      const locs = m.contributes && m.contributes.localizations;
      if (!locs) continue;
      const id = (m.publisher + "." + m.name).toLowerCase();
      for (const l of locs) {
        if (!l.translations || !l.translations.length) continue;
        const p = packs[l.languageId] || (packs[l.languageId] = { hash: "", extensions: [], translations: {}, label: l.localizedLanguageName || l.languageName });
        p.extensions.push({ extensionIdentifier: { id: id }, version: m.version });
        for (const t of l.translations) p.translations[t.id] = path.join(extDir, d, t.path);
      }
    }
    for (const p of Object.values(packs)) {
      const h = crypto.createHash("md5");
      for (const e of p.extensions) h.update(e.extensionIdentifier.id).update(e.version);
      p.hash = h.digest("hex");
    }
    fs.writeFileSync(path.join(dataDir, "languagepacks.json"), JSON.stringify(packs));
    console.log("languagepacks.json generated: " + (Object.keys(packs).join(",") || "none"));
    JS
  EOT
}

# "tmux" button on the workspace page: a browser terminal attached to the tmux session "main"
# (created if missing), so work in it continues after the browser is closed. coder_script.dev_tools
# installs tmux after every start, so wait for it, and fall back to a plain shell if it never comes.
resource "coder_app" "tmux" {
  agent_id     = coder_agent.main.id
  slug         = "tmux"
  display_name = "tmux"
  icon         = "/icon/tmux.svg"
  command      = "bash -c 'command -v tmux >/dev/null || echo tmux の準備を待っています...; for i in $(seq 1 90); do command -v tmux >/dev/null && exec env SHELL=/bin/bash tmux -u new-session -A -s main -c ~/projects; sleep 2; done; echo tmux が見つからないため、通常のシェルを開きます。; exec bash -l'"
}

# Claude Code (native CLI), Kiro CLI, Grok CLI, Antigravity CLI, Node.js LTS, tmux (+ claude-tmux) and "python"/"pip" names, installed
# under the persistent home volume (the container is recreated on every start). Installs only what
# is missing. Then installs the workspace guide (Welcome page > Tutorials) for code-server and
# VS Code Desktop.
resource "coder_script" "dev_tools" {
  agent_id     = coder_agent.main.id
  display_name = "Claude Code CLI / Kiro CLI / Grok CLI / Antigravity CLI / Node.js / Python / tmux / Guide"
  icon         = "/icon/nodejs.svg"
  run_on_start = true
  script       = <<-EOT
    #!/usr/bin/env bash
    # Claude Code (native CLI) and Node.js LTS, installed under the persistent home volume.
    # The workspace container is recreated on every start; only /home/coder survives.
    set -eu
    BIN="$HOME/.local/bin"
    mkdir -p "$BIN"
    export PATH="$BIN:$PATH"

    # --- Node.js LTS (official tarball, ~/.local/opt/node-<ver>, symlinked into ~/.local/bin) ---
    if ! [ -x "$BIN/node" ]; then
      VER=$(curl -fsSL https://nodejs.org/dist/index.json | jq -r '[.[] | select(.lts != false)][0].version')
      echo "Installing Node.js $VER ..."
      mkdir -p "$HOME/.local/opt"
      curl -fsSL "https://nodejs.org/dist/$VER/node-$VER-linux-x64.tar.xz" | tar -xJ -C "$HOME/.local/opt"
      ln -sfn "$HOME/.local/opt/node-$VER-linux-x64" "$HOME/.local/opt/node"
      for c in node npm npx corepack; do ln -sfn "$HOME/.local/opt/node/bin/$c" "$BIN/$c"; done
    fi
    # Global npm packages go under ~/.local (persisted, already on PATH).
    [ "$("$BIN/npm" config get prefix)" = "$HOME/.local" ] || "$BIN/npm" config set prefix "$HOME/.local"
    echo "node $("$BIN/node" --version), npm $("$BIN/npm" --version)"

    # --- Claude Code native CLI (installs to ~/.local/bin/claude and updates itself) ---
    if ! [ -x "$BIN/claude" ]; then
      echo "Installing Claude Code CLI ..."
      curl -fsSL https://claude.ai/install.sh | bash
    fi
    echo "claude $("$BIN/claude" --version 2>/dev/null | head -1)"

    # --- Kiro CLI (official installer; verifies checksums, installs to ~/.local/bin/kiro-cli,
    #     "kiro-cli update" updates it). Shell config files are left alone (--no-modify-path). ---
    if ! [ -x "$BIN/kiro-cli" ]; then
      echo "Installing Kiro CLI ..."
      curl -fsSL https://cli.kiro.dev/install | bash -s -- --no-modify-path || echo "Kiro CLI install failed; will retry on next start"
    fi
    [ -x "$BIN/kiro-cli" ] && echo "$("$BIN/kiro-cli" --version 2>/dev/null | head -1)"

    # --- Grok CLI (official installer; verifies checksums, installs to ~/.grok and links
    #     ~/.local/bin/grok, "grok update" updates it). It leaves shell config files alone because
    #     ~/.local/bin is already on PATH here. ---
    if ! [ -x "$BIN/grok" ]; then
      echo "Installing Grok CLI ..."
      curl -fsSL https://x.ai/cli/unified/install.sh | bash || true
      [ -x "$BIN/grok" ] || echo "Grok CLI install failed; will retry on next start"
    fi
    [ -x "$BIN/grok" ] && echo "$("$BIN/grok" --version 2>/dev/null | head -1)"

    # --- Antigravity CLI (Google's successor to Gemini CLI for personal accounts; official installer,
    #     verifies checksums, installs to ~/.local/bin/agy and updates itself). The installer also
    #     adds ~/.local/bin to PATH in ~/.bashrc and ~/.profile and has no option to skip that. ---
    if ! [ -x "$BIN/agy" ]; then
      echo "Installing Antigravity CLI ..."
      curl -fsSL https://antigravity.google/cli/install.sh | bash || true
      [ -x "$BIN/agy" ] || echo "Antigravity CLI install failed; will retry on next start"
    fi
    [ -x "$BIN/agy" ] && echo "agy $("$BIN/agy" --version 2>/dev/null | head -1)"

    # --- tmux: keeps CLI agents (claude) running after you disconnect or close VS Code.
    #     The container is recreated on every start, so the .deb files are kept in the home volume. ---
    DEB="$HOME/.cache/coder-debs/tmux"
    if ! command -v tmux >/dev/null 2>&1; then
      if ! ls "$DEB"/tmux_*.deb >/dev/null 2>&1; then
        echo "Downloading tmux ..."
        mkdir -p "$DEB"
        if ! (sudo apt-get update -qq && cd "$DEB" && apt-get download -qq tmux libevent-core-2.1-7t64 libjemalloc2); then
          rm -rf "$DEB"
          echo "tmux download failed; will retry on next start"
        fi
      fi
      if ls "$DEB"/tmux_*.deb >/dev/null 2>&1; then
        if ! sudo dpkg -i "$DEB"/*.deb >/dev/null; then
          rm -rf "$DEB"
          echo "tmux install failed; the cached .deb files were removed and will be downloaded again on next start"
        fi
      fi
    fi
    command -v tmux >/dev/null 2>&1 && echo "$(tmux -V)"
    [ -f "$HOME/.tmux.conf" ] || cat > "$HOME/.tmux.conf" <<'TMUX'
    set -g mouse on
    set -g history-limit 100000
    set -g default-terminal "tmux-256color"
    TMUX

    # claude-tmux [name]: run Claude Code CLI inside a tmux session (default name: current folder),
    # or re-attach to it. Detach with Ctrl-b d; the session keeps running.
    cat > "$BIN/claude-tmux" <<'CT'
    #!/usr/bin/env bash
    name="$1"
    [ -n "$name" ] || name=$(basename "$PWD")
    name=$(printf '%s' "$name" | tr -c 'A-Za-z0-9_-' '_')
    if tmux has-session -t "=$name" 2>/dev/null; then
      exec tmux attach-session -t "=$name"
    fi
    exec tmux new-session -s "$name" -c "$PWD" "claude; exec bash"
    CT
    chmod 755 "$BIN/claude-tmux"

    # --- Python (from the image). Also provide "python" / "pip", which Ubuntu does not have ---
    ln -sfn /usr/bin/python3 "$BIN/python"
    [ -x /usr/bin/pip3 ] && ln -sfn /usr/bin/pip3 "$BIN/pip"

    # --- Non-login shells (code-server / VS Code terminals) read only ~/.bashrc, and ~/.local/bin
    #     is added to PATH only in ~/.profile. Add it in ~/.bashrc too (once). ---
    if ! grep -q '>>> coder template: local bin >>>' "$HOME/.bashrc" 2>/dev/null; then
      cat >> "$HOME/.bashrc" <<'RC'

    # >>> coder template: local bin >>>
    case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) PATH="$HOME/.local/bin:$PATH" ;; esac
    # <<< coder template: local bin <<<
    RC
    fi
    echo "$(python3 --version), pip $(python3 -m pip --version | awk '{print $2}')"

    # Workspace guide: a tiny local extension that adds "この Coder 環境の使い方" to the
    # Tutorials section of the Welcome page (code-server and VS Code Desktop).
    # Versions in the text are taken from what is actually installed.
    PY=$(python3 --version 2>&1 | awk '{print $2}')
    NODE=$(node --version 2>/dev/null || echo "未インストール")
    NPM=$(npm --version 2>/dev/null || echo "-")
    TMUXV=$(tmux -V 2>/dev/null | awk '{print $2}' || echo "-")
    CLAUDE=$(claude --version 2>/dev/null | awk '{print $1}' || echo "-")
    KIRO=$(kiro-cli --version 2>/dev/null | awk '{print $2}' || echo "-")
    GROK=$(grok --version 2>/dev/null | awk 'NR == 1 {print $2}')
    [ -n "$GROK" ] || GROK="未インストール"
    AGY=$(agy --version 2>/dev/null | awk 'NR == 1 {print $1}')
    [ -n "$AGY" ] || AGY="未インストール"

    # --- VS Code Desktop (Remote): its extensions live in ~/.vscode-server/extensions, separate from
    #     code-server's. Install Claude Code there with the server's own CLI (VS Code Marketplace).
    #     The server exists only after VS Code Desktop has connected once; all servers share the folder. ---
    for CS in "$HOME"/.vscode-server/cli/servers/*/server/bin/code-server; do
      [ -x "$CS" ] || continue
      if "$CS" --list-extensions 2>/dev/null | grep -qi '^anthropic.claude-code$'; then
        echo "Claude Code for VS Code Desktop: installed"
      elif "$CS" --install-extension anthropic.claude-code >/dev/null 2>&1; then
        echo "Claude Code for VS Code Desktop: installed now"
      else
        echo "Claude Code for VS Code Desktop: install failed (will retry on next start)"
      fi
      break
    done

    # Wait for code-server: the code-server module installs its extensions before starting it.
    for i in $(seq 1 150); do
      curl -fsS -o /dev/null http://localhost:13337/healthz 2>/dev/null && break
      sleep 2
    done

    # Installed VS Code extensions (code-server and VS Code Desktop), as Markdown table rows.
    EXTROWS=$(python3 - <<'PY'
    import json, os, glob
    home = os.path.expanduser("~")
    dirs = {"code-server": home + "/.local/share/code-server/extensions",
            "VS Code Desktop": home + "/.vscode-server/extensions"}
    found = {}
    for where, d in dirs.items():
        for pj in glob.glob(d + "/*/package.json"):
            try:
                m = json.load(open(pj, encoding="utf-8"))
            except Exception:
                continue
            ext_id = (m.get("publisher", "") + "." + m.get("name", "")).lower()
            if ext_id == "potofo.workspace-guide":
                continue
            name = m.get("displayName") or m.get("name", "")
            if name.startswith("%") and name.endswith("%"):
                key = name.strip("%")
                for nls in ("package.nls.ja.json", "package.nls.json"):
                    f = os.path.join(os.path.dirname(pj), nls)
                    if os.path.exists(f):
                        v = json.load(open(f, encoding="utf-8")).get(key)
                        if isinstance(v, dict):
                            v = v.get("message")
                        if v:
                            name = v
                            break
            e = found.setdefault(ext_id, {"name": name, "version": m.get("version", ""), "where": []})
            if where not in e["where"]:
                e["where"].append(where)
    for ext_id, e in sorted(found.items(), key=lambda kv: kv[1]["name"].lower()):
        print("| " + e["name"] + " | `" + ext_id + "` | " + e["version"] + " | " + "・".join(e["where"]) + " |")
    PY
    )
    [ -n "$EXTROWS" ] || EXTROWS="| （取得できませんでした） | | | |"

    W=$(mktemp -d)
    E="$W/extension"
    mkdir -p "$E/media"

    cat > "$E/package.json" <<'JSON'
    {
      "name": "workspace-guide",
      "publisher": "potofo",
      "displayName": "この Coder 環境の使い方",
      "description": "Coder ワークスペースの使い方（Claude Code・Python・Node.js・~/projects）",
      "version": "__VERSION__",
      "engines": { "vscode": "^1.80.0" },
      "categories": ["Other"],
      "contributes": {
        "walkthroughs": [
          {
            "id": "coder-workspace",
            "title": "この Coder 環境の使い方",
            "description": "インストール済みのツールと、プロジェクトの作り方",
            "steps": [
              {
                "id": "overview",
                "title": "この環境に入っているもの",
                "description": "Claude Code（CLI と VS Code 拡張）、Python、Node.js がインストール済みです。",
                "media": { "markdown": "media/01-overview.md" }
              },
              {
                "id": "projects",
                "title": "プロジェクトは ~/projects の下に作る",
                "description": "プロジェクトのフォルダーは /home/coder/projects の下に作ってください。\n[フォルダーを開く](command:workbench.action.files.openFolder)",
                "media": { "markdown": "media/02-projects.md" },
                "completionEvents": ["onCommand:workbench.action.files.openFolder"]
              },
              {
                "id": "claude-vscode",
                "title": "Claude Code for VS Code を使う",
                "description": "右側のペインで Claude Code と会話しながら開発できます。\n[Claude Code を開く](command:claude-vscode.sidebar.open)",
                "media": { "markdown": "media/03-claude-vscode.md" },
                "completionEvents": ["onCommand:claude-vscode.sidebar.open"]
              },
              {
                "id": "claude-cli",
                "title": "Claude Code CLI を使う",
                "description": "ターミナルで claude と入力すると、CLI 版の Claude Code が起動します。\n[ターミナルを開く](command:workbench.action.terminal.new)",
                "media": { "markdown": "media/04-claude-cli.md" },
                "completionEvents": ["onCommand:workbench.action.terminal.new"]
              },
              {
                "id": "kiro-vscode",
                "title": "Kiro for VS Code を使う",
                "description": "右側のペインの Kiro で、Kiro のエージェントと会話しながら開発できます。\n[Kiro のチャットを開く](command:kiroAgent.focusChatInput)",
                "media": { "markdown": "media/04a-kiro-vscode.md" },
                "completionEvents": ["onCommand:kiroAgent.focusChatInput"]
              },
              {
                "id": "kiro-cli",
                "title": "Kiro CLI を使う",
                "description": "ターミナルで kiro-cli と入力すると、Kiro のエージェントが起動します。\n[ターミナルを開く](command:workbench.action.terminal.new)",
                "media": { "markdown": "media/04b-kiro-cli.md" }
              },
              {
                "id": "grok-cli",
                "title": "Grok CLI を使う",
                "description": "ターミナルで grok と入力すると、xAI の Grok のエージェントが起動します。\n[ターミナルを開く](command:workbench.action.terminal.new)",
                "media": { "markdown": "media/04c-grok-cli.md" }
              },
              {
                "id": "antigravity-cli",
                "title": "Antigravity CLI を使う（Gemini）",
                "description": "ターミナルで agy と入力すると、Google の Gemini のエージェントが起動します。\n[ターミナルを開く](command:workbench.action.terminal.new)",
                "media": { "markdown": "media/04d-antigravity-cli.md" }
              },
              {
                "id": "keep-running",
                "title": "切断しても AI エージェントを動かし続ける",
                "description": "長い作業は tmux の中の Claude Code CLI で動かすと、ブラウザや VS Code を閉じても止まりません。\n[ターミナルを開く](command:workbench.action.terminal.new)",
                "media": { "markdown": "media/06-keep-running.md" }
              },
              {
                "id": "python-node",
                "title": "Python と Node.js",
                "description": "python / pip、node / npm / npx がそのまま使えます。",
                "media": { "markdown": "media/05-python-node.md" }
              },
              {
                "id": "community-edition",
                "title": "Coder Community 版について（ライセンスと制約）",
                "description": "この環境は Coder の Community 版（無料・AGPL-3.0）です。使えない機能と注意点をまとめています。",
                "media": { "markdown": "media/07-community-edition.md" }
              }
            ]
          }
        ]
      }
    }
    JSON

    cat > "$E/media/01-overview.md" <<MD
    # この環境に入っているもの

    | ツール | 版 | コマンド |
    |---|---|---|
    | Claude Code CLI（Ubuntu ネイティブ版） | $CLAUDE | \`claude\` |
    | Claude Code for VS Code | 拡張機能 | 右側のペイン |
    | Kiro for VS Code | 拡張機能 | 右側のペインの Kiro |
    | Kiro CLI | $KIRO | \`kiro-cli\` |
    | Grok CLI | $GROK | \`grok\` |
    | Antigravity CLI（Gemini） | $AGY | \`agy\` |
    | Python | $PY | \`python\` / \`python3\` / \`pip\` |
    | Node.js（LTS） | $NODE（npm $NPM） | \`node\` / \`npm\` / \`npx\` |
    | tmux | $TMUXV | \`tmux\` / \`claude-tmux\`、Coder の画面の「tmux」ボタン |

    ## VS Code の拡張機能（インストール済み）

    | 拡張機能 | ID | 版 | 入っている場所 |
    |---|---|---|---|
    $EXTROWS

    > VS Code Desktop の拡張機能は、Desktop で接続したときにこのワークスペース側に入ったものです。

    ## 残るもの・消えるもの

    - **ホームディレクトリ（/home/coder）の中身は残ります。** ワークスペースを止めても、再起動しても消えません。
    - **ホーム以外は、ワークスペースを起動するたびに元に戻ります。** \`sudo apt install\` で入れたものは、次の起動で消えます。
    - ツールを追加するときは、ホームの下に入れてください（例: \`npm install -g\`、\`pip install --user\`、Python の仮想環境）。
    MD

    cat > "$E/media/02-projects.md" <<'MD'
    # プロジェクトは ~/projects の下に作る

    プロジェクトのフォルダーは、**/home/coder/projects の下**に作ってください。

    ```
    /home/coder/projects/
    ├── othello/
    └── my-new-app/     ← 新しいプロジェクト
    ```

    ## 作り方

    **画面から**: 「ファイル」→「フォルダーを開く」を選びます。ダイアログは /home/coder/projects から始まるので、新しいフォルダーを作って開きます。

    **ターミナルから**:

    ```bash
    mkdir -p ~/projects/my-new-app
    cd ~/projects/my-new-app
    git init
    ```

    ## ~/projects に作る理由

    - Claude Code は、ホームディレクトリそのものを「信頼済み」として覚えないため、ホームで開くと毎回確認が出ます。~/projects は、あらかじめ信頼済みにしてあります。
    - 「フォルダーを開く」と Git のクローン先の既定も ~/projects です。
    MD

    cat > "$E/media/03-claude-vscode.md" <<'MD'
    # Claude Code for VS Code を使う

    Claude Code は**右側のペイン**で開きます。左側の ✳ アイコンや、エディター右上の ✳ からも開けます。

    ## 使い方

    1. ~/projects の下のプロジェクトのフォルダーを開きます。
    2. 右側の Claude Code に、やりたいことを日本語で書きます。
    3. ファイルの変更やコマンドの実行は、内容を確認してから承認します。

    ## はじめて使うとき

    Claude のアカウントでのログインを求められます。表示される手順に従ってください。

    > 組み込みの Copilot チャットは、この環境では止めてあります。
    MD

    cat > "$E/media/04-claude-cli.md" <<'MD'
    # Claude Code CLI を使う

    ターミナルで `claude` と入力すると、CLI 版の Claude Code が起動します。

    ```bash
    cd ~/projects/my-new-app
    claude
    ```

    ## よく使う形

    | コマンド | 内容 |
    |---|---|
    | `claude` | 対話モードで起動 |
    | `claude "このリポジトリの構成を説明して"` | 最初の指示を付けて起動 |
    | `claude -p "テストを実行して結果を要約して"` | 結果だけを出力して終了 |
    | `claude --continue` | 前回の会話を続ける |

    - CLI は自動で新しい版に更新されます。
    - 設定と会話の履歴は ~/.claude に残ります（VS Code 拡張と共通）。
    MD

    cat > "$E/media/04a-kiro-vscode.md" <<'MD'
    # Kiro for VS Code を使う

    Kiro のエージェントを code-server の中で使える拡張機能です。Kiro IDE と同じエージェントで、プロジェクトの `.kiro` フォルダー（スペック、ステアリング、フック、MCP サーバーの設定）をそのまま読みます。

    ## 開き方

    - **チャット**: 右側のペインの **Kiro**。Claude Code と同じペインに並びます。
    - **左のアクティビティバー**: Kiro のセッションの一覧（Kiro Sessions）と、Kiro の設定（Kiro Settings: スペック、ステアリング、フック、MCP サーバー）のアイコンが増えます。

    ## はじめて使うとき（サインイン）

    Kiro のチャットからサインインします。GitHub、Google、AWS Builder ID、組織の ID プロバイダーが使えます（Kiro IDE と同じアカウントとプラン）。

    > ブラウザで開いている code-server では、サインインの最後に元の画面へ戻れないことがあります。そのときは、VS Code Desktop で接続してサインインするか、ターミナルの Kiro CLI（デバイスフローでログインできます）を使ってください。

    ## 使い方

    1. ~/projects（共有の作業フォルダーをマウントしている場合は ~/workspace）の下のプロジェクトのフォルダーを開きます。
    2. Kiro のチャットで、作業に合わせてセッションを始めます。
       - **Vibe**: 質問や小さな変更。
       - **Spec**: 計画が必要な作業。Kiro が要件、設計、タスクの一覧の順に書きます。タスクは 1 つずつ実行して確かめることも、残りをまとめて実行することもできます。
    3. ファイルの変更やコマンドの実行は、自分で承認します（**Approve for me** で自動承認にもできます）。変更はファイルごとに受け入れたり戻したりでき、直前のチェックポイントに戻すこともできます。

    - 同じプロジェクトで Claude Code と併用できます。
    - 拡張機能の設定やサインインの情報はホームの下に残ります（ワークスペースを再起動しても消えません）。
    MD

    cat > "$E/media/04b-kiro-cli.md" <<'MD'
    # Kiro CLI を使う

    ターミナルで `kiro-cli` と入力すると、Kiro のエージェントが起動します。

    ## はじめて使うとき（ログイン）

    このワークスペースにはブラウザがないので、**デバイスフロー**でログインします。

    ```bash
    kiro-cli login --use-device-flow
    ```

    表示された URL を手元の PC のブラウザで開き、表示されたコードを入力します。Builder ID（無料）、Google、GitHub、IAM Identity Center（Pro）が使えます。ログインできたかは `kiro-cli whoami` で確かめられます。

    ## 使い方

    ```bash
    cd ~/projects/my-new-app
    kiro-cli
    ```

    | コマンド | 内容 |
    |---|---|
    | `kiro-cli` | 対話モードで起動 |
    | `kiro-cli --resume` | このフォルダーでの前回の会話を続ける |
    | `kiro-cli update` | Kiro CLI を新しい版に更新 |

    - 設定やログイン情報は `~/.kiro` と `~/.local/share/kiro-cli` に残ります（ワークスペースを再起動しても消えません）。
    - 長い作業を切断後も続けたいときは、tmux の中で動かします（「切断しても AI エージェントを動かし続ける」を参照）。
    MD

    cat > "$E/media/04c-grok-cli.md" <<'MD'
    # Grok CLI を使う

    ターミナルで `grok` と入力すると、xAI の Grok のエージェント（Grok Build）が起動します。

    ## はじめて使うとき（ログイン）

    このワークスペースにはブラウザがないので、**手元の PC のブラウザ**でログインします。

    ```bash
    grok login --device-auth
    ```

    表示された URL（`cursor.com` のサインイン画面）を手元の PC のブラウザで開き、サインインします。終わるまで、ターミナルのコマンドは止めずに待ちます。ログインできたかは `grok whoami` で確かめられます。

    xAI の API キーで使うこともできます。その場合は、ログインの代わりに環境変数 `XAI_API_KEY` を設定します。

    ## 使い方

    ```bash
    cd ~/projects/my-new-app
    grok
    ```

    | コマンド | 内容 |
    |---|---|
    | `grok` | 対話モードで起動 |
    | `grok "このリポジトリの構成を説明して"` | 最初の指示を付けて起動 |
    | `grok -p "テストを実行して結果を要約して"` | 結果だけを出力して終了 |
    | `grok --continue` | このフォルダーでの前回の会話を続ける |
    | `grok update` | Grok CLI を新しい版に更新 |

    - 本体、設定、ログイン情報は `~/.grok` に残ります（ワークスペースを再起動しても消えません）。
    - 長い作業を切断後も続けたいときは、tmux の中で動かします（「切断しても AI エージェントを動かし続ける」を参照）。
    MD

    cat > "$E/media/04d-antigravity-cli.md" <<'MD'
    # Antigravity CLI を使う（Gemini）

    ターミナルで `agy` と入力すると、Google の Gemini のエージェントが起動します。個人の Google アカウント（無料、Google AI Pro / Ultra）では、2026 年 6 月 18 日に Gemini CLI がこの Antigravity CLI に置き換わりました。

    ## はじめて使うとき（ログイン）

    このワークスペースにはブラウザがないので、**手元の PC のブラウザ**でログインします。

    ```bash
    agy login --no-browser
    ```

    1. 表示された URL を手元の PC のブラウザで開き、Google アカウントでサインインします。
    2. ブラウザに表示された認証コードを、ターミナルに貼り付けて Enter を押します。

    ログインできたかは `agy login --status` で確かめられます。

    > ワークスペースを再起動した後に「not signed in」と出たら、もう一度ログインしてください。

    ## 使い方

    ```bash
    cd ~/projects/my-new-app
    agy
    ```

    | コマンド | 内容 |
    |---|---|
    | `agy` | 対話モードで起動 |
    | `agy -i "このリポジトリの構成を説明して"` | 最初の指示を付けて起動 |
    | `agy -p "テストを実行して結果を要約して"` | 結果だけを出力して終了 |
    | `agy --continue` | 直前の会話を続ける |
    | `agy update` | 新しい版に更新（ふだんは自動で更新されます） |

    - 設定は `~/.gemini/antigravity-cli` に残ります。`GEMINI.md` と `AGENTS.md` は、Gemini CLI と同じように読まれます。
    - 長い作業を切断後も続けたいときは、tmux の中で動かします（「切断しても AI エージェントを動かし続ける」を参照）。
    MD

    cat > "$E/media/06-keep-running.md" <<'MD'
    # 切断しても AI エージェントを動かし続ける

    このワークスペースは自動では止まりません。ただし、**VS Code の中で動いているものは、ウィンドウやタブを閉じると止まります。**

    | 動かし方 | ウィンドウやタブを閉じたとき | 回線断・スリープのとき |
    |---|---|---|
    | Claude Code for VS Code（右側のペイン） | すぐ止まる | 猶予の間は続く（code-server は 30 日） |
    | VS Code のターミナルで動かした `claude` | 止まる | 短い猶予の後に止まる |
    | **tmux の中で動かした `claude`** | **続く** | **続く** |

    ## 長い作業は tmux の中で動かす

    ```bash
    cd ~/projects/my-new-app
    claude-tmux
    ```

    - `claude-tmux` は、今のフォルダー名のセッションで Claude Code CLI を起動します（名前を付けるときは `claude-tmux 名前`）。
    - **抜けるとき**: `Ctrl-b` を押してから `d`。Claude Code は動き続けます。
    - **戻るとき**: もう一度 `claude-tmux`（同じフォルダーで）。セッションの一覧は `tmux ls`。
    - ブラウザを閉じても、PC の電源を切っても続きます。別の PC からつないで戻ることもできます。
    - Kiro CLI を動かすときは `tmux new -As kiro kiro-cli`（戻るときも同じコマンド）。
    - Grok CLI を動かすときは `tmux new -As grok grok`（戻るときも同じコマンド）。
    - Antigravity CLI を動かすときは `tmux new -As agy agy`（戻るときも同じコマンド）。

    ## Coder の画面から tmux を開く

    Coder のワークスペースの画面にある「**tmux**」ボタンを押すと、VS Code を開かずに、ブラウザのターミナルで tmux を使えます。

    - セッション `main` につながります（なければ ~/projects で作ります）。タブを閉じても中の処理は続き、もう一度押すと同じ画面に戻ります。
    - `claude-tmux` などで作ったほかのセッションに移るときは、`Ctrl-b` を押してから `s` で一覧から選びます。
    - VS Code のターミナルから同じセッションに入るときは `tmux attach -t main`。

    ## 止まるとき

    - ワークスペースを Stop / Restart したとき（テンプレートの更新を含む）。
    - サーバー（${var.server_label}）を再起動したとき。

    > 会話の履歴は ~/.claude に残るので、止まった後も `claude --continue` で続きから再開できます。
    MD

    cat > "$E/media/07-community-edition.md" <<'MD'
    # Coder Community 版について（ライセンスと制約）

    この環境は **Coder の Community 版**（オープンソース、AGPL-3.0）で動いています。

    ## 企業で使ってよいか

    - **企業でも無料で使えます。** Community 版は商用利用を禁止していません。公式サイトでも「趣味や小規模チーム向けの無料プラン」として案内されています。
    - ユーザー数やワークスペース数の上限はありません。

    ## AGPL-3.0 の条件

    - **Coder をそのまま社内で使うだけなら、特に気にする必要はありません。**
    - Coder のソースコードを**改変して、社外の人にネットワーク経由で使わせる**場合は、改変したソースコードを公開する義務が生じます。
    - テンプレートやワークスペースの中で作ったもの（あなたのコード）に、AGPL は及びません。

    ## Community 版で使えない・制限がある機能

    | 機能 | Community 版 |
    |---|---|
    | 監査ログ（画面・API）、Groups、テンプレートの権限管理、Quotas | Premium のみ |
    | OIDC のグループ・ロール同期、マルチ Organization | Premium のみ |
    | 高可用性（HA）、ワークスペースプロキシ | Premium のみ |
    | 外部連携（GitHub、JFrog など） | 1 つまで |
    | Coder Agents の同時実行 | 5 つまで |
    | サポート | GitHub・Discord のコミュニティのみ（SLA なし） |

    ### この環境で実際に影響しているもの

    | 機能 | 影響 |
    |---|---|
    | 外観の設定（お知らせバナー、ログイン画面の文言・ロゴ） | 使えない。説明はこのチュートリアルに書いている |
    | 自動停止・自動起動の詳細な設定（テンプレートでの強制） | 使えない。ワークスペースは自動では止まらない設定にしている |
    | 利用者の追加 | 管理者が Coder と Entra ID の両方で行う（グループ同期は使えない） |

    ## Premium を検討する目安

    小規模チームで使うなら Community 版で十分です。**監査への対応、権限の細かな分離、公式サポート**が必要になったら、Premium を検討してください。

    > 出典: Coder Plans & Feature Comparison（公式サイト）。表の「Premium のみ」の項目は、この環境（Coder v2.39.1、ライセンスなし）の機能の状態（entitlements）でも確認しています。「Coder Agents の同時実行」はこの環境では確認していません。
    >
    > これは法的な助言ではありません。社内規程やライセンス審査がある場合は、法務担当の方にも確認してください。
    MD

    cat > "$E/media/05-python-node.md" <<MD
    # Python と Node.js

    ## Python $PY

    プロジェクトごとに仮想環境を作るのがおすすめです。

    \`\`\`bash
    cd ~/projects/my-new-app
    python -m venv .venv
    source .venv/bin/activate
    pip install requests
    \`\`\`

    仮想環境はプロジェクトのフォルダー（ホームの下）にあるので、ワークスペースを再起動しても残ります。

    ## Node.js $NODE（npm $NPM）

    \`\`\`bash
    cd ~/projects/my-new-app
    npm init -y
    npm install express
    \`\`\`

    - \`npm install -g\` で入れたものは ~/.local に入り、再起動しても残ります。
    - Node.js は ~/.local/opt/node に入っています。
    MD

    # Install per target, only when the content changed (the versions are part of the content).
    SUM=$(cd "$E" && find . -type f -print0 | sort -z | xargs -0 cat | sha256sum | awk '{print $1}')
    # The version changes with the content: VS Code caches extensions per version, so reinstalling
    # changed content under the same version can keep showing the old walkthrough.
    GUIDE_VERSION="1.0.$(printf '%d' "0x$(echo "$SUM" | cut -c1-7)")"
    sed -i "s/__VERSION__/$GUIDE_VERSION/" "$E/package.json"
    MARKDIR="$HOME/.local/share/workspace-guide"
    mkdir -p "$MARKDIR"


    # Build a VSIX (a zip with a manifest) without extra tools.
    cat > "$W/extension.vsixmanifest" <<'XML'
    <?xml version="1.0" encoding="utf-8"?>
    <PackageManifest Version="2.0.0" xmlns="http://schemas.microsoft.com/developer/vsx-schema/2011">
      <Metadata>
        <Identity Language="en-US" Id="workspace-guide" Version="__VERSION__" Publisher="potofo"/>
        <DisplayName>この Coder 環境の使い方</DisplayName>
        <Description xml:space="preserve">Coder ワークスペースの使い方</Description>
        <Properties><Property Id="Microsoft.VisualStudio.Code.Engine" Value="^1.80.0"/></Properties>
      </Metadata>
      <Installation><InstallationTarget Id="Microsoft.VisualStudio.Code"/></Installation>
      <Dependencies/>
      <Assets><Asset Type="Microsoft.VisualStudio.Code.Manifest" Path="extension/package.json" Addressable="true"/></Assets>
    </PackageManifest>
    XML
    cat > "$W/[Content_Types].xml" <<'XML'
    <?xml version="1.0" encoding="utf-8"?>
    <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension=".json" ContentType="application/json"/><Default Extension=".md" ContentType="text/markdown"/><Default Extension=".vsixmanifest" ContentType="text/xml"/></Types>
    XML
    sed -i "s/__VERSION__/$GUIDE_VERSION/" "$W/extension.vsixmanifest"
    (cd "$W" && python3 -c 'import zipfile,os
    z=zipfile.ZipFile("guide.vsix","w",zipfile.ZIP_DEFLATED)
    for root,_,files in os.walk("."):
        for f in files:
            p=os.path.relpath(os.path.join(root,f),".")
            if p!="guide.vsix": z.write(p,p)
    z.close()')

    # code-server, and every VS Code Desktop (Remote) server that has connected to this workspace.
    for CS in /tmp/code-server/bin/code-server "$HOME"/.vscode-server/cli/servers/*/server/bin/code-server; do
      [ -x "$CS" ] || continue
      MARK="$MARKDIR/$(echo "$CS" | sha256sum | cut -c1-16)"
      if [ "$(cat "$MARK" 2>/dev/null)" = "$SUM" ]; then
        echo "up to date: $CS"
      elif "$CS" --install-extension "$W/guide.vsix" --force >/dev/null 2>&1; then
        echo "$SUM" > "$MARK"; echo "installed: $CS"
      else
        echo "install failed: $CS"
      fi
    done
    # Remove older versions of the guide where the current version is installed.
    for X in "$HOME/.local/share/code-server/extensions" "$HOME/.vscode-server/extensions"; do
      [ -d "$X/potofo.workspace-guide-$GUIDE_VERSION" ] || continue
      for D in "$X"/potofo.workspace-guide-*; do
        [ "$D" = "$X/potofo.workspace-guide-$GUIDE_VERSION" ] || rm -rf "$D"
      done
    done
    rm -rf "$W"
  EOT
}
