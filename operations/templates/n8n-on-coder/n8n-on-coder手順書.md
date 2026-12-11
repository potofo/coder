# n8n on Coder テンプレート作成手順書（n8n 3.5.6）

利用者ごとのワークスペースで n8n を動かす Coder のテンプレート `n8n` を作り、OpenRouter の API キー（`secrets/openrouter.txt`）を n8n の資格情報として最初から使えるようにする手順。

| 項目 | 内容 |
|---|---|
| n8n の版 | **3.5.6**（2026-12-10 の安定版。`docker.n8n.io/n8nio/n8n` の `stable` と `latest` も同じ digest。3.6.x はまだ pre-release） |
| イメージ | `n8nio/n8n:3.5.6@sha256:9a233a6b05e1265c17b6969e4e8514529981cb2b9711c8b8e3d5be2b6b44eb03`（タグと digest で固定） |
| Coder 上の名前 | `n8n`（表示名「n8n」） |
| テンプレートのマスタ | `templates-backup/n8n-on-coder/`（このリポジトリ。ほかの 4 つと同じ） |
| 変数の値 | `secrets/n8n-on-coder.variables.yaml`（Git の対象外。OpenRouter の API キーを含む） |
| 作業者 | `<自宅サーバー>` の root。ワークスペースの作成とブラウザでの確認は運用者（`potofo`） |
| 参照した資料 | [n8n のリリース](https://github.com/n8n-io/n8n/releases)、[3.0 の破壊的変更](https://github.com/n8n-io/n8n/blob/master/packages/cli/BREAKING-CHANGES.md)、[デプロイの環境変数](https://docs.n8n.io/deploy/host-n8n/configure-n8n/basic-configuration/use-environment-variables/deployment.md)、[リバースプロキシの例](https://docs.n8n.io/deploy/host-n8n/configure-n8n/basic-configuration/configuration-examples/configure-webhook-urls-with-reverse-proxy.md)、[CLI](https://docs.n8n.io/hosting/cli-commands.md)、[OpenRouter の資格情報](https://docs.n8n.io/integrations/builtin/credentials/openrouter.md)、[SSO](https://docs.n8n.io/deploy/host-n8n/configure-n8n/basic-configuration/use-environment-variables/sso.md) |

---

## 1. 事前に理解しておくこと

### 1.1 構成

```
ブラウザ ─ Coder（https://coder.<公開ドメイン>、Entra ID でサインイン）
   └ アプリ「n8n」（サブドメイン型、本人限定）
        https://n8n--main--<ws>--<owner>.coder.<公開ドメイン>/ ─→ 127.0.0.1:5678

ワークスペース
   coder-<owner>-<ws>       codercom/example-base:ubuntu（Coder のエージェント、Web ターミナル）
   coder-<owner>-<ws>-n8n   n8nio/n8n:3.5.6（上のコンテナのネットワーク名前空間を共有し、127.0.0.1:5678 だけで待ち受ける）
   coder-<ワークスペースの ID>-n8n-data ← /home/node/.n8n（SQLite の DB、暗号化の鍵、資格情報）
```

| 決めたこと | 理由 |
|---|---|
| **コンテナを 2 つに分ける**（エージェントのコンテナと n8n のコンテナ。n8n は `network_mode = "container:…"` で同じネットワーク） | n8n の公式イメージは Docker Hardened Images（Alpine）で、`curl` が無く、Coder のエージェントを足せない。`coderserver-with-ai` の dind と同じ形 |
| **サブドメイン型のアプリ**（`subdomain = true`） | n8n は、リバースプロキシの下のサブパス（`N8N_PATH`）での公開を勧めていない（「Use a subdomain」）。このホストではワイルドカード（`*.coder.<公開ドメイン>`）を 2026-12-05 に用意済み（Dify と同じ） |
| **n8n は `127.0.0.1` だけで待ち受ける**（`N8N_LISTEN_ADDRESS=127.0.0.1`） | 同じ Docker のブリッジのほかのコンテナから 5678 番に届かないようにする |
| **イメージはタグと digest で固定** | `stable` や `latest` のままだと、作り直しのたびに版が上がり、DB のマイグレーションが走る（ホストの n8n と同じ考え方） |
| **DB は SQLite**（n8n の既定） | 1 人で使う。Postgres は必須ではない |

### 1.2 OpenRouter の資格情報

- n8n の「OpenRouter Chat Model」のノードが使う資格情報の種類は **`openRouterApi`**。項目は `apiKey`（API キー）と、隠れた `url`（既定 `https://openrouter.ai/api/v1`）（n8n 3.5.6 のイメージの `OpenRouterApi.credentials.js` で確認）。
- テンプレートは、起動のたびに **`n8n import:credentials`** で、この資格情報（名前「OpenRouter (Coder)」、id `coderOpenRouter1`）を取り込む。**取り込みは、n8n の本体が使えるようになった後（`/healthz/readiness` が `200`）に裏で行う。** n8n 3.x は暗号化の鍵を DB にも持ち、それを作るのは本体の起動のときなので、本体より前に取り込むと、新しいボリュームの最初の起動で `No active encryption key found` で失敗する（ドライランで確認）。失敗したら 10 秒おいて 3 回まで試す。`data` を平文の JSON で渡すと、n8n が自分の暗号化の鍵で暗号化して保存する（イメージの `commands/import/credentials.js` で確認）。id を固定しているので、取り込むたびに同じ資格情報が上書きされ、キーを替えたときにも反映される。
- キーの流れ：`secrets/openrouter.txt` → 変数ファイル → テンプレートの変数 `openrouter_api_key`（sensitive）→ n8n のコンテナの `/tmp/coder-openrouter.json`（取り込みに使う）→ n8n の DB（暗号化）。
- **n8n の環境変数には入れない。** 環境変数は n8n の中から読めてしまう（公式の文書も `CREDENTIALS_OVERWRITE_DATA` を「利用者に漏れうる」として勧めていない）。

### 1.3 制約

| 制約 | 内容 |
|---|---|
| **OpenRouter のキーは全ワークスペースで共通** | テンプレートの変数なので、このテンプレートで作ったすべてのワークスペースが同じキー（運用者のキー）を使い、OpenRouter の課金は運用者に付く（§2 の N1）。取り込みのファイル（キーの平文）は n8n のコンテナの `/tmp` に、コンテナが消えるまで（停止まで）残る。root の 644 で、`node`（n8n）は消せない。Coder の端末（エージェントのコンテナ）からは見えないが、ホストの root は読める |
| **外からの Webhook は届かない** | アプリは本人限定（`share = "owner"`）なので、外部のサービスからの Webhook の呼び出しは、Coder のサインインで止まる。n8n の中のスケジュールや手動の実行は動く（§2 の N2） |
| **SSO は無い** | n8n の OIDC は Enterprise、SAML は Business 以上。Community では使えない。n8n のアカウント（Owner）は、初回に画面で作る（§2 の N3） |
| **ワークスペースを削除すると、n8n のデータも消える** | ボリュームは削除のときに消える |

### 1.4 確認済みの前提（2026-12-12）

| 確認 | 結果 |
|---|---|
| n8n の版 | 3.5.6 が安定版（GitHub の Latest）。`docker.n8n.io/n8nio/n8n` の `3.5.6`、`stable`、`latest` は同じ digest |
| イメージ | `n8nio/n8n:3.5.6` は取得済み。ユーザーは `node`、ENTRYPOINT は `tini -- /docker-entrypoint.sh`（引数が無ければ `n8n` を起動）。`wget` はあるが `curl` は無い。`N8N_LISTEN_ADDRESS` と `/healthz` がある |
| 3.0 の破壊的変更 | `~/.n8n/binaryData` が `~/.n8n/storage` に変わった、npm の配布の終了、`N8N_WORKFLOW_TAGS_DISABLED` の削除など。新しく作るテンプレートなので、影響は無い |
| ホストの n8n（`/docker/n8n`） | v2.50.9 で動いている。この手順では変えない（別のもの） |
| `secrets/openrouter.txt` | 1 行、OpenRouter の形式（`sk-or-…`、73 文字）。Git の対象外。**権限が 644**（ほかのユーザーも読める） |
| テンプレートの構文 | 付録 A の `main.tf` は、Coder のコンテナの Terraform で `terraform validate` と `terraform fmt -check` を通る |

---

## 2. 判断が必要な点

| # | 判断すること | 推奨 |
|---|---|---|
| N1 | OpenRouter のキーの持ち方 | このテンプレートは運用者だけが使う前提で、**テンプレートの変数（全ワークスペースで共通）**。ほかの利用者に配るときは、ワークスペースのパラメーター（利用者が自分のキーを入れる）に変える |
| N2 | 外からの Webhook | 使わない（本人限定のまま）。使うときは、Coder のアプリの共有を `public` にするか、Webhook だけを別の経路で公開する必要があり、別の手順にする |
| N3 | n8n の Owner の作り方 | **初回に画面で作る**（メールアドレスとパスワード）。環境変数（`N8N_INSTANCE_OWNER_MANAGED_BY_ENV` と bcrypt のハッシュ）で作る方法もあるが、画面での変更ができなくなる |
| N4 | 版の更新 | 変数 `n8n_image` のタグと digest を変えて push し、Update。DB のマイグレーションが走るので、ボリュームのバックアップを取ってから |
| N5 | n8n の利用状況の送信 | n8n は既定で、利用状況を n8n 社（PostHog）に送る（`N8N_DIAGNOSTICS_ENABLED`、既定 `true`）。止めるなら `N8N_DIAGNOSTICS_ENABLED=false` を足す。止めると Code ノードの「Ask AI」が使えなくなる（公式の文書）。**推奨は既定のまま**（付録 A は設定していない） |

---

## 3. 手順 1：事前の確認

```sh
cd /docker/coder

# 1) OpenRouter のキーのファイル（中身は表示しない）。権限を 600 にする
ls -la secrets/openrouter.txt
chmod 600 secrets/openrouter.txt
echo "lines=$(wc -l < secrets/openrouter.txt) prefix=$(head -1 secrets/openrouter.txt | cut -c1-6)"   # lines=1 prefix=sk-or-
git check-ignore -q secrets/openrouter.txt && echo ignored

# 2) イメージ（タグと digest）
docker buildx imagetools inspect n8nio/n8n:3.5.6 | sed -n 3p    # Digest: sha256:9a233a6b…
docker image inspect n8nio/n8n:3.5.6 --format '{{.Config.User}}'  # node

# 3) Coder のテンプレートとワイルドカード
O=$(cat secrets/coder-operator-token.txt)
c() { docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder "$@"; }
c templates list                                   # n8n がまだ無いこと
docker exec coder-coder-1 printenv CODER_WILDCARD_ACCESS_URL   # *.coder.<公開ドメイン>
```

---

## 4. 手順 2：テンプレートを作る

1. `templates-backup/n8n-on-coder/main.tf` を、付録 A の内容で作る。
2. `templates-backup/n8n-on-coder/README.md` を、付録 B の内容で作る（Coder の画面に出る説明）。
3. 変数ファイルを作る。キーは画面にもログにも出さない。

```sh
cd /docker/coder
python3 - <<'EOF'
import os
key = open('secrets/openrouter.txt', encoding='utf-8').readline().strip()
assert key.startswith('sk-or-'), 'unexpected key format'
out = ('# Values for templates-backup/n8n-on-coder (coder templates push --variables-file). Not committed.\n'
       f'openrouter_api_key: "{key}"\n'
       'timezone: "Asia/Tokyo"\n')
fd = os.open('secrets/n8n-on-coder.variables.yaml', os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
os.write(fd, out.encode()); os.close(fd)
EOF
ls -la secrets/n8n-on-coder.variables.yaml          # -rw-------
grep -E '^[a-z_]+:' secrets/n8n-on-coder.variables.yaml | cut -d: -f1   # openrouter_api_key, timezone
```

4. 見本 `secrets.example/n8n-on-coder.variables.yaml` を作る（キーは `sk-or-...` のような形だけ）。
5. `templates-backup/README.md` の表に `n8n-on-coder/` の行と節を足す。

---

## 5. 手順 3：構文の確認とロックファイル

```sh
cd /docker/coder
D=templates-backup/n8n-on-coder
docker exec -u 0 coder-coder-1 rm -rf /tmp/n8n-tpl-check; docker exec coder-coder-1 mkdir -p /tmp/n8n-tpl-check
tar -C $D -cf - main.tf README.md | docker exec -i coder-coder-1 tar -C /tmp/n8n-tpl-check -xf -
docker exec -w /tmp/n8n-tpl-check coder-coder-1 sh -c \
  'terraform init -backend=false -input=false -no-color >/dev/null && terraform validate -no-color && terraform fmt -check -no-color && echo fmt-ok'
# プロバイダーの版を固定する（.gitignore の *.lock.hcl に当たるので、コミットでは git add -f）
docker exec coder-coder-1 cat /tmp/n8n-tpl-check/.terraform.lock.hcl > $D/.terraform.lock.hcl
grep -E '^provider|^  version' $D/.terraform.lock.hcl
docker exec -u 0 coder-coder-1 rm -rf /tmp/n8n-tpl-check
```

合格：`Success! The configuration is valid.` と `fmt-ok`。ロックファイルに `coder/coder` と `kreuzwerker/docker` の版が入る。

---

## 6. 手順 4：Coder に登録する

```sh
cd /docker/coder
O=$(cat secrets/coder-operator-token.txt)
c() { docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder "$@"; }
D=templates-backup/n8n-on-coder

docker exec -u 0 coder-coder-1 rm -rf /tmp/push-n8n; docker exec coder-coder-1 mkdir -p /tmp/push-n8n
tar -C $D -cf - main.tf README.md .terraform.lock.hcl | docker exec -i coder-coder-1 tar -C /tmp/push-n8n -xf -
docker exec -i coder-coder-1 sh -c 'umask 077; cat > /tmp/n8n-vars.yaml' < secrets/n8n-on-coder.variables.yaml
c templates push n8n -d /tmp/push-n8n --variables-file /tmp/n8n-vars.yaml \
  --name n8n-3.5.6 --message "n8n 3.5.6 with an OpenRouter credential" --yes
docker exec -u 0 coder-coder-1 rm -rf /tmp/push-n8n /tmp/n8n-vars.yaml

c templates edit n8n --display-name "n8n" \
  --description "利用者ごとの n8n（3.5.6）。OpenRouter の資格情報入り。「n8n」ボタンで開く。"
c templates versions list n8n
```

合格：版 `n8n-3.5.6` が Active。「No .terraform.lock.hcl file found」の警告が出ない。

---

## 7. 手順 5：ワークスペースを作る（運用者）

1. `https://coder.<公開ドメイン>/templates/n8n` を開き、「Create Workspace」で名前を `n8n` にして作る。
2. 起動を待つ（初回は、エージェントのイメージとワークスペースの作成で 1 分ほど）。

---

## 8. 手順 6：動作を確認する

```sh
WS=coder-potofo-n8n
docker ps --format '{{.Names}} {{.Image}} {{.Status}}' | grep "$WS"     # $WS と $WS-n8n が Up

# 1) n8n の版と起動
docker exec $WS-n8n n8n --version                                       # 3.5.6
docker logs $WS-n8n 2>&1 | grep -E '\[coder\]|Editor is now accessible|ERROR' | tail -5
#   [coder] OpenRouter credential imported、Editor is now accessible via: https://n8n--main--n8n--potofo.coder.<公開ドメイン>

# 2) 待ち受け（127.0.0.1 だけ）とヘルスチェック
docker exec $WS sh -c 'curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:5678/healthz/readiness'   # 200（DB の準備まで終わっている）
docker exec $WS sh -c 'ss -ltn | grep 5678'                              # 127.0.0.1:5678 だけ（0.0.0.0 ではない）

# 3) 資格情報（暗号化して保存されていること。キーは表示しない）
docker exec $WS-n8n n8n export:credentials --all --output=/tmp/c.json >/dev/null 2>&1 \
  && docker exec $WS-n8n sh -c 'grep -o "\"type\":\"openRouterApi\"" /tmp/c.json; grep -c "sk-or-" /tmp/c.json; rm -f /tmp/c.json'
#   "type":"openRouterApi" と 0（--decrypted を付けない書き出しでは、キーは暗号化されたまま）

# 4) 公開 URL（未サインインなら Coder のサインインへ回される）
curl -s -o /dev/null -w '%{http_code}\n' https://n8n--main--n8n--potofo.coder.<公開ドメイン>/   # 303
```

ブラウザでの確認（運用者）:

| # | 確認 | 期待 |
|---|---|---|
| 1 | ワークスペースの画面 | アプリ「n8n」が Healthy |
| 2 | 「n8n」ボタン | n8n の Owner の作成の画面が出る。メールアドレスとパスワードを入れて作る（§2 の N3） |
| 3 | Overview → Credentials | 「OpenRouter (Coder)」がある。開くと API キーは伏せ字で、「Test」（接続の確認）が成功する |
| 4 | 新しいワークフロー：Manual Trigger → Basic LLM Chain（または AI Agent）→ モデルに「OpenRouter Chat Model」、資格情報に「OpenRouter (Coder)」 | 実行すると、OpenRouter のモデルから応答が返る |
| 5 | ブラウザを閉じて開き直す | サインインが保たれる（Cookie が `https` で働いている） |
| 6 | ワークスペースを Restart | n8n のワークフローと資格情報が残る。ログに `[coder] OpenRouter credential imported` がもう一度出る |

---

## 9. 手順 7：記録とコミット

1. ホストのリソース（CPU、メモリ、ディスク）を測り、`operations/templates/n8n-on-coder/` に記録する（Dify のレポートと同じ方法）。
2. 実行結果を `n8n-on-coder手順書_実行結果.md` にまとめる。
3. コミットする。`.terraform.lock.hcl` は `git add -f`。`secrets/` は入れない。コミットの前に `ops/render-secrets.sh check`。

---

## 10. 切り戻し

| 状況 | 方法 |
|---|---|
| テンプレートを無かったことにする | ワークスペース `n8n` を削除してから、テンプレート `n8n` を削除する（`coder templates delete n8n`。ワークスペースが残っていると削除できない） |
| OpenRouter のキーを替える | `secrets/openrouter.txt` を直し、手順 2 の 3. で変数ファイルを作り直して push、ワークスペースを Update（資格情報は同じ id で上書きされる） |
| OpenRouter の資格情報を取り込まない | 変数ファイルの `openrouter_api_key` を空にして push、Update。すでに取り込んだ資格情報は n8n の画面で消す |

---

## 11. ドライランで確かめたことと、実施で確かめること

2026-12-12 にドライランで確かめた（[検証結果](n8n-on-coder手順書_検証結果.md)。同じ構成の使い捨てのコンテナで、新しいボリュームから）。

| # | 確かめること | 結果 |
|---|---|---|
| D1 | Owner を作る前（初回の起動）に資格情報を取り込めること、資格情報が Owner の個人のプロジェクトに入ること | **確認済み**（取り込みを n8n の起動の後にした形で）。最初の形（起動の前に取り込む）では、最初の起動で `No active encryption key found` で失敗した。資格情報は、Owner を作った後に、その Owner の一覧に出た |
| D2 | `N8N_PROXY_HOPS=1` と `N8N_PROTOCOL=https` で、Coder 経由のサインインの Cookie（Secure）が働くこと | **Coder の転送と同じ形の要求で確認済み**。Cookie は `HttpOnly; Secure; SameSite=Lax`。Coder を通した画面のサインインは、実施のときに確かめる |
| D3 | n8n の画面（WebSocket の push を含む）が動くこと | **n8n の側は確認済み**（`/rest/push` が `101`）。Coder のサブドメイン型のアプリを通した動きは、実施のときに確かめる |
| D4 | 取り込みのファイルを `node` ユーザーが読めること | **確認済み**（root の 644 で読めた）。ファイルは消せないので、コンテナが消えるまで残る（§1.3） |
| D5 | 起動の遅れ | **無い**（取り込みは n8n の起動の後に裏で行う）。新しいボリュームでは、`/healthz/readiness` まで約 11 秒、取り込みまで約 16 秒 |

## 付録 A：`templates-backup/n8n-on-coder/main.tf`

```hcl
# =============================================================================
# Coder template: n8n on Coder（利用者ごとの n8n）
#
#  - n8n は公式イメージ（digest で固定）をそのまま使う
#  - Coder のエージェントは別のコンテナ（codercom/example-base）で動かし、
#    n8n はそのネットワーク名前空間を共有する（n8n のイメージには curl も Coder のエージェントも無いため）
#  - 画面は Coder のサブドメイン型のアプリ（本人限定）。n8n はサブパスでの公開を勧めていない
#  - データ（/home/node/.n8n）はワークスペースごとの Docker ボリューム
#  - OpenRouter の資格情報（openRouterApi）を、起動のたびに n8n に取り込む（n8n が使えるようになった後に裏で。変数が空なら取り込まない）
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
  # サブドメイン型のアプリのホスト名: <slug>--<agent>--<workspace>--<owner>.<access URL のホスト>
  # （ワイルドカード *.coder.<公開ドメイン> の範囲）
  access_host = trimsuffix(replace(data.coder_workspace.me.access_url, "/^https?:\\/\\//", ""), "/")
  n8n_host    = "${local.app_slug}--main--${lower(data.coder_workspace.me.name)}--${lower(data.coder_workspace_owner.me.name)}.${local.access_host}"
  n8n_url     = "https://${local.n8n_host}/"
  container   = "coder-${data.coder_workspace_owner.me.name}-${lower(data.coder_workspace.me.name)}"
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
    exec /docker-entrypoint.sh
  EOT
  ]

  env = [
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
  ]

  volumes {
    volume_name    = docker_volume.n8n_data.name
    container_path = "/home/node/.n8n"
  }

  dynamic "upload" {
    for_each = var.openrouter_api_key != "" ? [1] : []
    content {
      file    = "/tmp/coder-openrouter.json"
      content = local.openrouter_credential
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
```

## 付録 B：`templates-backup/n8n-on-coder/README.md`

```markdown
---
display_name: n8n
description: 利用者ごとの n8n（3.5.6）。OpenRouter の資格情報入り。「n8n」ボタンで開く
icon: /icon/widgets.svg
tags: [n8n, automation, ai, docker]
---

# n8n on Coder

ワークスペースごとに、自分専用の n8n（3.5.6）が動きます。

- 「n8n」ボタンで開きます（Coder にサインインしている本人だけが開けます）。
- 初めて開いたときに、n8n の Owner（メールアドレスとパスワード）を作ります。
- OpenRouter の資格情報「OpenRouter (Coder)」が最初から入っています。「OpenRouter Chat Model」のノードで選んで使います。
- ワークフローと資格情報は、ワークスペースのボリュームに残ります。ワークスペースを削除すると消えます。

## 管理者向け

- テンプレートのマスタは、リポジトリ `potofo/coder`（ブランチ `potofo/selfhost-deployment`）の `templates-backup/n8n-on-coder/`。
- 変数：`n8n_image`（タグと digest で固定）、`openrouter_api_key`（sensitive。空なら取り込まない）、`timezone`。値は `secrets/n8n-on-coder.variables.yaml`。
- 外部のサービスからの Webhook は、アプリが本人限定なので届きません。
```
