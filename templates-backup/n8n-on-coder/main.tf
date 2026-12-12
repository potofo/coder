# =============================================================================
# Coder template: n8n on Coder（利用者ごとの n8n）
#
#  - n8n は公式イメージ（digest で固定）をそのまま使う
#  - Coder のエージェントは別のコンテナ（codercom/example-base）で動かし、
#    n8n はそのネットワーク名前空間を共有する（n8n のイメージには curl も Coder のエージェントも無いため）
#  - 画面は Coder のサブドメイン型のアプリ（本人限定）。n8n はサブパスでの公開を勧めていない
#  - データ（/home/node/.n8n）はワークスペースごとの Docker ボリューム
#  - OpenRouter の資格情報（openRouterApi）を、起動のたびに n8n に取り込む（n8n が使えるようになった後に裏で。変数が空なら取り込まない）
#  - Microsoft Outlook と OneDrive の資格情報（個人の Microsoft アカウント向け）を、それぞれまだ無いときだけ取り込む（サインインは利用者が画面で 1 回ずつ）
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
  description = "(Optional) Docker socket URI"
  type        = string
  default     = ""
}

# 値は secrets/n8n-on-coder.variables.yaml（Git の対象外）から push のときに渡す:
#   coder templates push n8n -d templates-backup/n8n-on-coder \
#     --variables-file secrets/n8n-on-coder.variables.yaml
variable "n8n_image" {
  description = "n8n のイメージ。版を上げるときは、タグと digest をそろえて変える（DB のマイグレーションが走る）"
  type        = string
  default     = "n8nio/n8n:3.5.6@sha256:9a233a6b05e1265c17b6969e4e8514529981cb2b9711c8b8e3d5be2b6b44eb03"
}

variable "openrouter_api_key" {
  description = "OpenRouter の API キー。空なら資格情報を取り込まない"
  type        = string
  default     = ""
  sensitive   = true
}

variable "instance_ai_model" {
  description = "n8n Assistant（Instance AI）が使うモデル（<プロバイダー>/<モデル>）。openrouter_api_key が空なら設定しない"
  type        = string
  default     = "openrouter/anthropic/claude-sonnet-4.6"
}

variable "sandbox_network" {
  description = "n8n Assistant の Code sandbox に使う、ホストの n8n の Docker ネットワーク（例 n8n_default）。空ならサンドボックスを使わない"
  type        = string
  default     = ""
}

variable "sandbox_service_url" {
  description = "ホストの n8n の Sandbox Service の URL（sandbox_network の中の名前）"
  type        = string
  default     = "http://sandbox-api:8080"
}

variable "sandbox_service_api_key" {
  description = "ホストの n8n の Sandbox Service の API キー（/docker/n8n/.env の N8N_SANDBOX_SERVICE_API_KEY）。空ならサンドボックスを使わない"
  type        = string
  default     = ""
  sensitive   = true
}

variable "m365_client_id" {
  description = "Microsoft Outlook と OneDrive の資格情報に入れる Entra のアプリ（n8n-m365-personal）のクライアント ID。空なら資格情報を取り込まない"
  type        = string
  default     = ""
}

variable "m365_client_secret" {
  description = "同じアプリのクライアントシークレット。空なら資格情報を取り込まない"
  type        = string
  default     = ""
  sensitive   = true
}

variable "timezone" {
  description = "n8n のタイムゾーン（GENERIC_TIMEZONE と TZ）"
  type        = string
  default     = "Asia/Tokyo"
}

provider "docker" {
  host = var.docker_socket != "" ? var.docker_socket : null
}

data "coder_provisioner" "me" {}
data "coder_workspace" "me" {}
data "coder_workspace_owner" "me" {}

locals {
  n8n_port = 5678
  app_slug = "n8n"
  # サブドメイン型のアプリのホスト名: <slug>--<workspace>--<owner>.<access URL のホスト>
  # Coder がアプリのリンクに使う形（エージェントが 1 つなので、エージェント名を省いた形）。
  # n8n の OAuth の戻り先や Webhook の URL はこのホストで作られるので、ブラウザで開く URL と合わせる
  # （ワイルドカード *.coder.<公開ドメイン> の範囲）
  access_host = trimsuffix(replace(data.coder_workspace.me.access_url, "/^https?:\\/\\//", ""), "/")
  n8n_host    = "${local.app_slug}--${lower(data.coder_workspace.me.name)}--${lower(data.coder_workspace_owner.me.name)}.${local.access_host}"
  n8n_url     = "https://${local.n8n_host}/"
  container   = "coder-${data.coder_workspace_owner.me.name}-${lower(data.coder_workspace.me.name)}"
  # n8n Assistant の Code sandbox は、Assistant のモデルとネットワークとキーがそろうときだけ使う
  use_sandbox = var.openrouter_api_key != "" && var.sandbox_network != "" && var.sandbox_service_api_key != ""
  # OpenRouter の資格情報。id を固定するので、取り込むたびに同じ資格情報を上書きする（キーを替えたときも反映される）
  openrouter_credential = jsonencode([{
    id   = "coderOpenRouter1"
    name = "OpenRouter (Coder)"
    type = "openRouterApi"
    data = {
      apiKey = var.openrouter_api_key
      url    = "https://openrouter.ai/api/v1"
    }
  }])
  # n8n Assistant の Web 検索の既定を「使わない」にするスクリプト（n8n の起動の前に実行する）。
  # Web 検索は環境変数で決められず、DB の settings の instanceAi.settings にだけ保存される。
  # まだ決めていない（searchDisabled が無い）ときだけ入れるので、画面で変えた値は上書きしない
  # Microsoft Outlook と OneDrive の資格情報（個人の Microsoft アカウント向け。アプリは同じ）。
  # サインインのトークン（oauthTokenData）も資格情報に保存されるので、上書きするとサインインが消える。
  # そのため、資格情報ごとに別のファイルにし、その id が DB に無いときだけ取り込む（m365_credential_check_script）。
  # テナントは consumers（common だと組織のアカウントとして扱われることがあり、更新トークンも切れる）。
  # Outlook の既定のスコープには個人のアカウントに無い共有のメールボックス用（*.Shared）が入るので、Custom Scopes にする。
  # OneDrive も Custom Scopes にする。既定のまま（customScopes = false）だと、n8n 3.5.6 ではサインインで openid しか要求されず、
  # ファイルの権限も更新トークンも付かなかった（2026-12-12）
  use_m365 = var.m365_client_id != "" && var.m365_client_secret != ""
  m365_common = {
    clientCredentialType = "clientSecret"
    clientId             = var.m365_client_id
    clientSecret         = var.m365_client_secret
    authUrl              = "https://login.microsoftonline.com/consumers/oauth2/v2.0/authorize"
    accessTokenUrl       = "https://login.microsoftonline.com/consumers/oauth2/v2.0/token"
    graphApiBaseUrl      = "https://graph.microsoft.com"
  }
  # キーはコンテナの中のファイル名（/tmp/coder-m365-<キー>.json）に使う
  m365_credentials = {
    outlook = {
      id   = "coderM365Outlook1"
      name = "Microsoft Outlook (Coder)"
      type = "microsoftOutlookOAuth2Api"
      data = merge(local.m365_common, {
        customScopes  = true
        enabledScopes = "openid offline_access User.Read Mail.ReadWrite Mail.Send MailboxSettings.ReadWrite Calendars.ReadWrite Contacts.ReadWrite"
        useShared     = false
      })
    }
    onedrive = {
      id   = "coderM365OneDrive1"
      name = "Microsoft OneDrive (Coder)"
      type = "microsoftOneDriveOAuth2Api"
      data = merge(local.m365_common, {
        customScopes  = true
        enabledScopes = "openid offline_access User.Read Files.ReadWrite.All"
      })
    }
  }
  # 引数の id の資格情報が DB にあれば 0、無ければ 1、読めなければ 2 で終わる
  m365_credential_check_script = <<-EOT
    const sqlite3 = require('/usr/local/lib/node_modules/n8n/node_modules/sqlite3');
    const db = new sqlite3.Database('/home/node/.n8n/database.sqlite', sqlite3.OPEN_READONLY);
    db.get('SELECT id FROM credentials_entity WHERE id = ?', [process.argv[2]], (err, row) => {
      db.close();
      process.exit(err ? 2 : row ? 0 : 1);
    });
  EOT
  assistant_defaults_script    = <<-EOT
    const sqlite3 = require('/usr/local/lib/node_modules/n8n/node_modules/sqlite3');
    const KEY = 'instanceAi.settings';
    const db = new sqlite3.Database('/home/node/.n8n/database.sqlite');
    const done = (msg) => { console.log(msg); db.close(); };
    db.get('SELECT value FROM settings WHERE key = ?', [KEY], (err, row) => {
      if (err) return done('[coder] Assistant web search default skipped: ' + err.message);
      let value = {};
      if (row) {
        try { value = JSON.parse(row.value); } catch { return done('[coder] Assistant web search default skipped: unreadable settings'); }
      }
      if (value.searchDisabled !== undefined) return done('[coder] Assistant web search already decided');
      value.searchDisabled = true;
      const sql = row
        ? 'UPDATE settings SET value = ? WHERE key = ?'
        : 'INSERT INTO settings (value, key, loadOnStartup) VALUES (?, ?, 1)';
      db.run(sql, [JSON.stringify(value), KEY], (e) =>
        done(e ? '[coder] Assistant web search default skipped: ' + e.message : '[coder] Assistant web search disabled by default'));
    });
  EOT
}

resource "coder_agent" "main" {
  arch = data.coder_provisioner.me.arch
  os   = "linux"

  display_apps {
    vscode          = false
    vscode_insiders = false
    web_terminal    = true
    ssh_helper      = true
  }

  metadata {
    display_name = "n8n"
    key          = "n8n_health"
    script       = "curl -fsS -o /dev/null -w '%%{http_code}' http://127.0.0.1:${local.n8n_port}/healthz/readiness 2>/dev/null || echo down"
    interval     = 30
    timeout      = 5
  }

  metadata {
    display_name = "n8n の URL"
    key          = "n8n_url"
    script       = "echo ${local.n8n_url}"
    interval     = 3600
    timeout      = 5
  }
}

resource "coder_app" "n8n" {
  agent_id     = coder_agent.main.id
  slug         = local.app_slug # 変えたら local.n8n_host も合わせて変わる
  display_name = "n8n"
  icon         = "/icon/widgets.svg"
  url          = "http://127.0.0.1:${local.n8n_port}"
  subdomain    = true
  share        = "owner"

  healthcheck {
    # /healthz は DB のマイグレーションの前から 200 を返すので、使えるようになってから 200 を返す readiness を見る
    url       = "http://127.0.0.1:${local.n8n_port}/healthz/readiness"
    interval  = 10
    threshold = 60
  }
}

# -----------------------------------------------------------------------------
# 永続データ
# -----------------------------------------------------------------------------
resource "docker_volume" "n8n_data" {
  name = "coder-${data.coder_workspace.me.id}-n8n-data"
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

resource "docker_image" "n8n" {
  name         = var.n8n_image
  keep_locally = true
}

# -----------------------------------------------------------------------------
# Coder のエージェントのコンテナ（n8n はこのネットワーク名前空間を共有する）
# -----------------------------------------------------------------------------
resource "docker_container" "workspace" {
  count      = data.coder_workspace.me.start_count
  image      = "codercom/example-base:ubuntu"
  name       = local.container
  hostname   = data.coder_workspace.me.name
  entrypoint = ["sh", "-c", replace(coder_agent.main.init_script, "/localhost|127\\.0\\.0\\.1/", "host.docker.internal")]
  env        = ["CODER_AGENT_TOKEN=${coder_agent.main.token}"]
  # n8n のコンテナはこのコンテナのネットワークを共有する。サンドボックスを使うときは、
  # 既定の bridge に加えてホストの n8n のネットワークにつなぎ、Sandbox Service に届くようにする
  network_mode = "bridge"
  dynamic "networks_advanced" {
    for_each = local.use_sandbox ? ["bridge", var.sandbox_network] : []
    content {
      name = networks_advanced.value
    }
  }
  host {
    host = "host.docker.internal"
    ip   = "host-gateway"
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
# n8n のコンテナ
# -----------------------------------------------------------------------------
resource "docker_container" "n8n" {
  count        = data.coder_workspace.me.start_count
  image        = docker_image.n8n.image_id
  name         = "${local.container}-n8n"
  network_mode = "container:${docker_container.workspace[0].id}"

  # n8n を起動し、使えるようになってから（/healthz/readiness）裏で OpenRouter の資格情報を取り込む。
  # n8n 3.x の暗号化の鍵は本体の起動のときに DB に作られるので、本体より前に取り込むと最初の起動で失敗する。
  # イメージに curl は無いので wget を使う。取り込みに失敗しても n8n は動き続ける
  entrypoint = ["tini", "--", "/bin/sh", "-c", <<-EOT
    if [ -s /tmp/coder-openrouter.json ]; then
      (
        for attempt in 1 2 3; do
          i=0
          until wget -q -O /dev/null http://127.0.0.1:${local.n8n_port}/healthz/readiness; do
            i=$((i + 1)); [ "$i" -ge 150 ] && break
            sleep 2
          done
          if n8n import:credentials --input=/tmp/coder-openrouter.json >/dev/null 2>&1; then
            echo "[coder] OpenRouter credential imported"; exit 0
          fi
          sleep 10
        done
        echo "[coder] OpenRouter credential import failed" >&2
      ) &
    fi
    if [ -s /tmp/coder-m365-check.js ]; then
      # Microsoft の資格情報は、それぞれまだ無いときだけ取り込む（あるときに取り込むとサインインが消える）
      (
        for f in /tmp/coder-m365-*.json; do
          [ -s "$f" ] || continue
          id=$(node -e 'console.log(require(process.argv[1])[0].id)' "$f")
          ok=
          for attempt in 1 2 3; do
            i=0
            until wget -q -O /dev/null http://127.0.0.1:${local.n8n_port}/healthz/readiness; do
              i=$((i + 1)); [ "$i" -ge 150 ] && break
              sleep 2
            done
            node /tmp/coder-m365-check.js "$id"; rc=$?
            if [ "$rc" -eq 0 ]; then echo "[coder] credential $id already present"; ok=1; break; fi
            if [ "$rc" -eq 1 ] && n8n import:credentials --input="$f" >/dev/null 2>&1; then
              echo "[coder] credential $id imported"; ok=1; break
            fi
            sleep 10
          done
          [ -n "$ok" ] || echo "[coder] credential $id import failed" >&2
        done
      ) &
    fi
    if [ -s /tmp/coder-assistant-defaults.js ]; then
      # 新しいボリュームでは DB がまだ無いので、CLI で DB を作る（マイグレーション。書き出すものが無く失敗で終わるが、DB はできる）
      [ -s /home/node/.n8n/database.sqlite ] || n8n export:workflow --all --output=/tmp/coder-migrate.json >/dev/null 2>&1
      node /tmp/coder-assistant-defaults.js || true
    fi
    exec /docker-entrypoint.sh
  EOT
  ]

  env = concat([
    # ワークスペースの中（127.0.0.1）だけで待ち受ける。外からは Coder のアプリ経由
    "N8N_LISTEN_ADDRESS=127.0.0.1",
    "N8N_PORT=${local.n8n_port}",
    "N8N_HOST=${local.n8n_host}",
    "N8N_PROTOCOL=https",
    "N8N_EDITOR_BASE_URL=${local.n8n_url}",
    "N8N_WEBHOOK_URL=${local.n8n_url}",
    "N8N_PROXY_HOPS=1",
    "GENERIC_TIMEZONE=${var.timezone}",
    "TZ=${var.timezone}",
    ],
    # n8n Assistant のモデルを環境変数で決める（画面の設定より優先される）。
    # キーは n8n のプロセスの環境変数に入る（ワークスペースの持ち主が n8n の中から読める）
    var.openrouter_api_key != "" ? [
      "N8N_INSTANCE_AI_ENABLED=true",
      "N8N_INSTANCE_AI_MODEL=${var.instance_ai_model}",
      "N8N_INSTANCE_AI_MODEL_API_KEY=${var.openrouter_api_key}",
    ] : [],
    # Code sandbox はホストの n8n の Sandbox Service を共有する。名前の接頭辞でワークスペースを見分ける
    local.use_sandbox ? [
      "N8N_INSTANCE_AI_SANDBOX_ENABLED=true",
      "N8N_INSTANCE_AI_SANDBOX_PROVIDER=n8n-sandbox",
      "N8N_INSTANCE_AI_SANDBOX_EPHEMERAL=true",
      "N8N_INSTANCE_AI_SANDBOX_NAME_PREFIX=${local.container}-",
      "N8N_SANDBOX_SERVICE_URL=${var.sandbox_service_url}",
      "N8N_SANDBOX_SERVICE_API_KEY=${var.sandbox_service_api_key}",
    ] : []
  )

  volumes {
    volume_name    = docker_volume.n8n_data.name
    container_path = "/home/node/.n8n"
  }

  dynamic "upload" {
    for_each = var.openrouter_api_key != "" ? [1] : []
    content {
      file    = "/tmp/coder-assistant-defaults.js"
      content = local.assistant_defaults_script
    }
  }

  dynamic "upload" {
    for_each = var.openrouter_api_key != "" ? [1] : []
    content {
      file    = "/tmp/coder-openrouter.json"
      content = local.openrouter_credential
    }
  }

  dynamic "upload" {
    for_each = local.use_m365 ? local.m365_credentials : {}
    content {
      file    = "/tmp/coder-m365-${upload.key}.json"
      content = jsonencode([upload.value])
    }
  }

  dynamic "upload" {
    for_each = local.use_m365 ? [1] : []
    content {
      file    = "/tmp/coder-m365-check.js"
      content = local.m365_credential_check_script
    }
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
