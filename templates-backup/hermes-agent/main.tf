# =============================================================================
# Coder template: 個人用 Hermes Agent（Docker）
#
#  - 公式イメージ nousresearch/hermes-agent をそのまま使う（独自ビルド不要）
#  - Hermes の s6 監視はそのまま。Coder agent は s6 サービスとして相乗りさせる
#  - データ（/opt/data）はワークスペースごとの Docker ボリュームに永続化
#  - アップデート = ワークスペースを再起動するだけ（タグの最新 digest を自動 pull）
# =============================================================================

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
  description = "（任意）Docker デーモンのソケット。空なら既定値を使う"
  type        = string
  default     = ""
}

# ホスト固有の値と OIDC の既定値。値はリポジトリの外（secrets/hermes-agent.variables.yaml）に置き、
# push のときに渡す（ソースには書かない）:
#   coder templates push hermes-agent -d templates-backup/hermes-agent \
#     --variables-file secrets/hermes-agent.variables.yaml
# 見本は secrets.example/hermes-agent.variables.yaml。

# ダッシュボード（Webapp）の OIDC 認証（パラメーターの既定値）
variable "oidc_issuer" {
  description = "（既定値）OIDC Issuer URL。Coder サーバーと同じ Entra ID なら https://login.microsoftonline.com/<tenant>/v2.0"
  type        = string
  default     = ""
}

variable "oidc_client_id" {
  description = "（既定値）OIDC Client ID"
  type        = string
  default     = ""
}

variable "oidc_client_secret" {
  description = "（既定値）OIDC Client Secret"
  type        = string
  default     = ""
  sensitive   = true
}

# 共有の作業フォルダ。持ち主がこの Coder ユーザーのワークスペースだけ、ホストのフォルダを
# /opt/data/workspace に重ねる。ユーザー名は変えられるので、判定はユーザー ID で行う。
# どちらかが空なら、どのワークスペースにもマウントしない
variable "shared_workspace_host_path" {
  description = "ホストの共有の作業フォルダ（ホストの Hermes の作業フォルダ）"
  type        = string
  default     = ""
}

variable "shared_workspace_owner_id" {
  description = "共有の作業フォルダをマウントするワークスペースの持ち主の Coder ユーザー ID"
  type        = string
  default     = ""
}

# Microsoft 365（個人契約の Outlook、OneDrive など）の MCP サーバー。
# クライアント ID は Entra のアプリ hermes-m365-personal（パブリック クライアント、デバイスコード。
# operations/m365/ の手順書）。空なら MCP サーバーを設定しない
variable "m365_client_id" {
  description = "Microsoft 365 の MCP サーバー（ms365）に使う Entra のアプリのクライアント ID。空なら設定しない"
  type        = string
  default     = ""
}

variable "m365_mcp_package" {
  description = "Microsoft 365 の MCP サーバーの npm パッケージ（版を固定する）"
  type        = string
  default     = "@softeria/ms-365-mcp-server@0.204.1"
}

provider "docker" {
  host = var.docker_socket != "" ? var.docker_socket : null
}

data "coder_provisioner" "me" {}
data "coder_workspace" "me" {}
data "coder_workspace_owner" "me" {}

# -----------------------------------------------------------------------------
# パラメーター（ワークスペース作成後も変更可）
# -----------------------------------------------------------------------------
data "coder_parameter" "hermes_version" {
  name         = "hermes_version"
  display_name = "Hermes Agent のイメージタグ"
  description  = "latest / stable = 安定版、main = 開発版、2026.9.14 のように書けばそのバージョンに固定（ロールバック用）"
  type         = "string"
  default      = "latest"
  mutable      = true
  order        = 1
  validation {
    regex = "^[A-Za-z0-9._-]+$"
    error = "タグに使えるのは英数字と . _ - だけです"
  }
}

data "coder_parameter" "memory_gb" {
  name         = "memory_gb"
  display_name = "メモリ上限 (GB)"
  description  = "ブラウザツールを使うなら 2GB 以上を推奨"
  type         = "number"
  default      = "4"
  mutable      = true
  order        = 2
  validation {
    min = 1
    max = 16
  }
}

data "coder_parameter" "oidc_issuer" {
  name         = "oidc_issuer"
  display_name = "ダッシュボード認証: OIDC Issuer URL"
  description  = "空にするとダッシュボードの認証を無効化（Coder 経由では開けなくなる）"
  type         = "string"
  default      = var.oidc_issuer
  mutable      = true
  order        = 10
}

data "coder_parameter" "oidc_client_id" {
  name         = "oidc_client_id"
  display_name = "ダッシュボード認証: OIDC Client ID"
  description  = "IdP 側にリダイレクト URI「<Coder の URL>/hermes-oidc/auth/callback」の登録が必要（全ワークスペース共通）"
  type         = "string"
  default      = var.oidc_client_id
  mutable      = true
  order        = 11
}

data "coder_parameter" "oidc_client_secret" {
  name         = "oidc_client_secret"
  display_name = "ダッシュボード認証: OIDC Client Secret"
  description  = "空ならパブリッククライアント（PKCE のみ）"
  type         = "string"
  default      = var.oidc_client_secret
  mutable      = true
  order        = 12
  styling = jsonencode({
    mask_input = true
  })
}

locals {
  hermes_image ="nousresearch/hermes-agent:${data.coder_parameter.hermes_version.value}"
  hermes_home  = "/opt/data"
  # Coder の端末で使う HOME（ボリューム内なので再起動しても残る）
  agent_home   = "/opt/data/home"
  # VS Code Desktop・code-server・端末で最初に開くフォルダ（Hermes の作業フォルダ）
  workspace_dir = "/opt/data/workspace"

  # Microsoft 365 の MCP サーバー（ms365）。トークンはボリュームに置き、コンテナを作り直しても残す。
  # 個人の Microsoft アカウントなので、テナントは consumers（common では更新トークンが拒否される）
  m365_enabled   = var.m365_client_id != ""
  m365_cache_dir = "/opt/data/ms365-mcp"
  m365_env = {
    MS365_MCP_CLIENT_ID             = var.m365_client_id
    MS365_MCP_TENANT_ID             = "consumers"
    MS365_MCP_USE_KEYTAR            = "0"
    MS365_MCP_TOKEN_CACHE_PATH      = "/opt/data/ms365-mcp/.token-cache.json"
    MS365_MCP_SELECTED_ACCOUNT_PATH = "/opt/data/ms365-mcp/.selected-account.json"
  }
  m365_server = {
    command = "npx"
    args    = ["-y", var.m365_mcp_package]
    env     = local.m365_env
  }

  # ダッシュボード: Hermes(127.0.0.1:9119) ← 中継(127.0.0.1:9120, X-Forwarded-Prefix 付与) ← Coder
  dashboard_port   = 9119
  proxy_port       = 9120
  dashboard_prefix = "/@${data.coder_workspace_owner.me.name}/${data.coder_workspace.me.name}.main/apps/dashboard"
  # OIDC のコールバックは全ワークスペース共通の URL にまとめる（IdP の登録は
  # https://<coder>/hermes-oidc/auth/callback の 1 件だけ）。フロントの nginx が
  # 中継の付けたクッキー hermes_oidc_return を見て各ワークスペースへ振り分ける
  oidc_route_path = "/hermes-oidc"
  oidc_public_url = "${trimsuffix(data.coder_workspace.me.access_url, "/")}${local.oidc_route_path}"
  # public_url を設定すると Hermes は認証必須になるため、OIDC が揃っているときだけ設定する
  oidc_enabled = data.coder_parameter.oidc_issuer.value != "" && data.coder_parameter.oidc_client_id.value != ""
  oidc_env = local.oidc_enabled ? [
    "HERMES_DASHBOARD_PUBLIC_URL=${local.oidc_public_url}",
    "PROXY_OIDC_ROUTE_PATH=${local.oidc_route_path}",
    "HERMES_DASHBOARD_OIDC_ISSUER=${data.coder_parameter.oidc_issuer.value}",
    "HERMES_DASHBOARD_OIDC_CLIENT_ID=${data.coder_parameter.oidc_client_id.value}",
    "HERMES_DASHBOARD_OIDC_CLIENT_SECRET=${data.coder_parameter.oidc_client_secret.value}",
  ] : []

  container  = "coder-${data.coder_workspace_owner.me.name}-${lower(data.coder_workspace.me.name)}"

  # ホストの hermes-agent の作業フォルダを正とし、/opt/data/workspace に重ねる（変数 shared_workspace_*）。
  # ホストのパスはテンプレートの変数で固定し、ワークスペースごとには選ばせない
  shared_workspace_host_path = var.shared_workspace_host_path
  shared_workspace_owner_id  = var.shared_workspace_owner_id
  mount_shared_workspace     = var.shared_workspace_host_path != "" && var.shared_workspace_owner_id != "" && data.coder_workspace_owner.me.id == var.shared_workspace_owner_id
}

# -----------------------------------------------------------------------------
# Coder agent
# -----------------------------------------------------------------------------
resource "coder_agent" "main" {
  arch = data.coder_provisioner.me.arch
  os   = "linux"
  dir  = local.workspace_dir

  display_apps {
    vscode          = true
    vscode_insiders = false
    web_terminal    = true
    ssh_helper      = true
  }

  metadata {
    display_name = "Hermes バージョン"
    key          = "hermes_version"
    script       = "hermes --version 2>/dev/null | head -n1 || echo '-'"
    interval     = 600
    timeout      = 10
  }

  metadata {
    display_name = "Gateway"
    key          = "gateway_status"
    script       = "hermes gateway status 2>&1 | head -n1"
    interval     = 30
    timeout      = 5
  }

  metadata {
    display_name = "データ使用量"
    key          = "data_usage"
    script       = "du -sh ${local.hermes_home} 2>/dev/null | cut -f1"
    interval     = 600
    timeout      = 30
  }
}

# Hermes ダッシュボード（コンテナ内では 127.0.0.1 のみで待ち受け、
# 外からのアクセスは Coder の認証付きプロキシ → 中継 → Hermes(OIDC) の順）
resource "coder_app" "dashboard" {
  agent_id     = coder_agent.main.id
  slug         = "dashboard"
  display_name = "Hermes Webapp"
  icon         = "/icon/widgets.svg"
  url          = "http://127.0.0.1:${local.proxy_port}"
  subdomain    = false # slug を変えたら local.dashboard_prefix も合わせること
  share        = "owner"
  order        = 1

  healthcheck {
    url       = "http://127.0.0.1:${local.proxy_port}/api/status"
    interval  = 15
    threshold = 20
  }
}

# ブラウザ版 VS Code（code-server）。本体は起動のたびに /tmp/code-server へ入れ直し、
# 拡張機能と設定は HOME（ボリューム内）に置くので再起動しても残る
module "code-server" {
  count    = data.coder_workspace.me.start_count
  source   = "registry.coder.com/coder/code-server/coder"
  version  = "1.5.0"
  agent_id = coder_agent.main.id
  folder   = local.workspace_dir
  order    = 2
  # 日本語 UI。言語パックを入れたうえで、下の code_server_ja が languagepacks.json を作る
  additional_args = "--locale ja"
  extensions      = ["MS-CEINTL.vscode-language-pack-ja", "anthropic.claude-code"]
}

# 日本語の言語パックが入ったあとに code-server の languagepacks.json を作り、
# 「表示言語を構成する」を実行しなくても UI が日本語で開くようにする
resource "coder_script" "code_server_ja" {
  agent_id     = coder_agent.main.id
  display_name = "code-server Japanese"
  run_on_start = true
  script       = <<-EOT
    #!/usr/bin/env bash
    set -eu
    DATA="$HOME/.local/share/code-server"
    # 言語パックが入り、code-server が起動するまで待つ
    # （lib/node の存在だけを見ると code-server のインストールと競合して "Text file busy" になる）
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

# tmux のセッション main に接続する（無ければ作る）。ブラウザを閉じても中の処理は続く。
# tmux はシェルをログインシェルとして起動するので /etc/profile.d の PATH も効く
resource "coder_app" "tmux" {
  agent_id     = coder_agent.main.id
  slug         = "tmux"
  display_name = "tmux"
  icon         = "/icon/tmux.svg"
  command      = "env SHELL=/bin/bash tmux new-session -A -s main"
  order        = 3
}

# -----------------------------------------------------------------------------
# イメージ：タグの「今の digest」を毎回レジストリに問い合わせ、
# 変わっていれば pull し直す → 再起動するだけで最新版になる
# -----------------------------------------------------------------------------
data "docker_registry_image" "hermes" {
  name = local.hermes_image
}

# digest まで指定して pull する。タグ名だけだと、同じタグの古いイメージが
# ローカルに残っている場合に provider が pull せずそれを使ってしまう。
resource "docker_image" "hermes" {
  name          = "${data.docker_registry_image.hermes.name}@${data.docker_registry_image.hermes.sha256_digest}"
  pull_triggers = [data.docker_registry_image.hermes.sha256_digest]
  keep_locally  = true
}

# -----------------------------------------------------------------------------
# 永続データ（停止・アップデートしても消えない）
# -----------------------------------------------------------------------------
resource "docker_volume" "hermes_data" {
  name = "coder-${data.coder_workspace.me.id}-hermes-data"

  lifecycle {
    ignore_changes = all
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

# -----------------------------------------------------------------------------
# コンテナ本体（ワークスペース起動中だけ存在）
# -----------------------------------------------------------------------------
resource "docker_container" "hermes" {
  count    = data.coder_workspace.me.start_count
  image    = docker_image.hermes.image_id
  name     = local.container
  hostname = lower(data.coder_workspace.me.name)

  # ENTRYPOINT は公式のまま（s6 /init が PID 1 になる）
  command = ["gateway", "run"]

  env = concat([
    "CODER_AGENT_TOKEN=${coder_agent.main.token}",
    "PROXY_LISTEN=127.0.0.1:${local.proxy_port}",
    "PROXY_UPSTREAM=http://127.0.0.1:${local.dashboard_port}",
    "PROXY_PREFIX=${local.dashboard_prefix}",
    # Claude Code CLI（claude-subscription-directsdk プラグインが使う）のログイン情報の置き場所。
    # ターミナル（HOME=/opt/data/home）と gateway（HOME=/opt/data）で共有し、ボリュームに永続化する
    "CLAUDE_CONFIG_DIR=${local.hermes_home}/.claude",
  ], local.oidc_env)

  memory   = data.coder_parameter.memory_gb.value * 1024
  shm_size = 1024 # Chromium 用

  host {
    host = "host.docker.internal"
    ip   = "host-gateway"
  }

  volumes {
    volume_name    = docker_volume.hermes_data.name
    container_path = local.hermes_home
    read_only      = false
  }

  # 共有の作業フォルダ（locals の shared_workspace_*）。ボリュームの workspace を隠して上に重ねる。
  # ワークスペースを削除しても外れるのはマウントだけで、ホストのフォルダは消えない
  dynamic "volumes" {
    for_each = local.mount_shared_workspace ? [1] : []
    content {
      host_path      = local.shared_workspace_host_path
      container_path = local.workspace_dir
      read_only      = false
    }
  }

  # Coder agent の起動スクリプト
  upload {
    file       = "/opt/coder/init.sh"
    executable = true
    content    = replace(coder_agent.main.init_script, "/localhost|127\\.0\\.0\\.1/", "host.docker.internal")
  }

  # Coder agent を s6 の監視サービスとして hermes ユーザーで起動する
  upload {
    file       = "/etc/services.d/coder-agent/run"
    executable = true
    # Windows で編集して CRLF になっても壊れないよう \r を除去（シバンが "sh\r" になると起動不能）
    content    = replace(<<-EOT
      #!/command/with-contenv sh
      mkdir -p ${local.agent_home}
      chown hermes: ${local.agent_home}
      # 共有の作業フォルダをマウントしないワークスペースでも開けるように作る。
      # マウント済みのときはホストのフォルダなので触らない
      [ -d ${local.workspace_dir} ] || { mkdir -p ${local.workspace_dir} && chown hermes: ${local.workspace_dir}; }
      cd ${local.hermes_home}
      exec /command/s6-setuidgid hermes env HOME=${local.agent_home} sh /opt/coder/init.sh
    EOT
    , "\r", "")
  }

  # Coder の端末はログインシェル（/bin/sh -l）で、/etc/profile が PATH を既定値に戻してしまう。
  # Hermes 本体やボリュームに入れたツール（/opt/data/.local/bin の claude など）を使えるよう戻す
  upload {
    file    = "/etc/profile.d/hermes-path.sh"
    content = replace(<<-EOT
      # Hermes コンテナと同じ PATH（テンプレートで生成）
      export PATH="/opt/hermes/bin:/opt/hermes/.venv/bin:${local.hermes_home}/.local/bin:$PATH"
    EOT
    , "\r", "")
  }

  # Webapp（gateway が配信する画面）の設定。s6-overlay は cont-init.d を gateway（CMD）より前に実行する。
  # 待ち受けは中継の転送先（dashboard_port）。public_url は OIDC が揃っているときだけ（設定するとサインインが必須になる）
  upload {
    file       = "/etc/cont-init.d/90-coder-webapp"
    executable = true
    content    = replace(<<-EOT
      #!/command/with-contenv sh
      export HOME=${local.hermes_home}
      set_webapp() { /command/s6-setuidgid hermes /opt/hermes/bin/hermes config set "$1" "$2" || echo "[coder-webapp] failed: $1" >&2; }
      set_webapp webapp.enabled true
      set_webapp webapp.host 127.0.0.1
      set_webapp webapp.port ${local.dashboard_port}
      set_webapp webapp.public_url "${local.oidc_enabled ? local.oidc_public_url : ""}"
    EOT
    , "\r", "")
  }

  # Microsoft 365 の MCP サーバー（ms365）を Hermes の config.yaml の mcp_servers に入れる（gateway の起動の前）。
  # hermes mcp add と同じ保存の関数（危険なコマンドの検査つき）を使う。利用者が足したキー（tools など）は残す
  dynamic "upload" {
    for_each = local.m365_enabled ? [1] : []
    content {
      file       = "/etc/cont-init.d/91-coder-ms365"
      executable = true
      content = replace(<<-EOT
        #!/command/with-contenv sh
        export HOME=${local.hermes_home}
        install -d -o hermes -g hermes -m 700 ${local.m365_cache_dir}
        # upload の executable は所有者（root）だけの実行権なので、Terminal の hermes ユーザーでも実行できるようにする
        chmod 755 /usr/local/bin/ms365-login
        export M365_SERVER='${jsonencode(local.m365_server)}'
        /command/s6-setuidgid hermes sh -c 'cd /opt/hermes && exec /opt/hermes/.venv/bin/python -' <<'PY' || echo "[coder-ms365] failed" >&2
        import json, os
        from hermes_cli.config import load_config
        from hermes_cli.mcp_config import _save_mcp_server
        want = json.loads(os.environ["M365_SERVER"])
        cur = (load_config().get("mcp_servers") or {}).get("ms365") or {}
        new = {**cur, **want}
        if new != cur:
            print("[coder-ms365] mcp_servers.ms365", "updated" if _save_mcp_server("ms365", new) else "rejected")
        PY
      EOT
      , "\r", "")
    }
  }

  # Microsoft 365 へのサインイン（最初の 1 回）。Coder の端末で ms365-login を実行し、表示された URL と
  # コードで、個人の Microsoft アカウントにサインインする。引数を付けると、そのまま MCP サーバーに渡す（例 --verify-login）
  dynamic "upload" {
    for_each = local.m365_enabled ? [1] : []
    content {
      file       = "/usr/local/bin/ms365-login"
      executable = true
      content = replace(<<-EOT
        #!/bin/sh
        # トークンは hermes ユーザーの持ち物にする（gateway が読めるように）
        # docker exec（root、HOME=/root）から実行されたときは、HOME も hermes ユーザーのもの（npm のキャッシュの置き場所）にする
        if [ "$(id -u)" = 0 ]; then exec /command/s6-setuidgid hermes env HOME=${local.hermes_home} "$0" "$@"; fi
        [ $# -gt 0 ] || set -- --login
        exec env ${join(" ", [for k, v in local.m365_env : "${k}='${v}'"])} \
          npx -y '${var.m365_mcp_package}' "$@"
      EOT
      , "\r", "")
    }
  }

  # ダッシュボード前段の中継（X-Forwarded-Prefix を付与）
  upload {
    file    = "/opt/coder/dashboard-proxy.py"
    content = file("${path.module}/dashboard-proxy.py")
  }

  upload {
    file       = "/etc/services.d/dashboard-proxy/run"
    executable = true
    content    = replace(<<-EOT
      #!/command/with-contenv sh
      exec /command/s6-setuidgid hermes /opt/hermes/.venv/bin/python /opt/coder/dashboard-proxy.py
    EOT
    , "\r", "")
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

# ワークスペース画面に、いま動いているイメージを表示
resource "coder_metadata" "image" {
  count       = data.coder_workspace.me.start_count
  resource_id = docker_container.hermes[0].id

  item {
    key   = "image"
    value = local.hermes_image
  }
  item {
    key   = "digest"
    value = substr(data.docker_registry_image.hermes.sha256_digest, 0, 19)
  }
}