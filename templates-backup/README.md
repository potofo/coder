# templates-backup

このホストの Coder で使っているテンプレートの写し。Coder にあるテンプレート（削除済みの `docker-export-test` を除く）を、すべてここに置いている。

マスタ（直して push する元）は、すべてこのフォルダ。

| フォルダ | Coder 上の名前 | Coder の Active の版 | マスタ |
|---|---|---|---|
| [`coderserver-with-ai/`](coderserver-with-ai/) | `coder-server`（表示名「Docker コンテナ（code-server と AI ツール）」） | `ja-locale-26-tmux-button`（2026-12-29） | **このフォルダ**。ここを直して push する |
| [`dify-on-coder/`](dify-on-coder/) | `dify`（表示名「Dify」） | `p3-dify-1.20.0-es-docs`（2026-12-05） | **このフォルダ**（`src/`）。ここを直して push する |
| [`hermes-agent/`](hermes-agent/) | `hermes-agent`（表示名「Hermes Agent (Personal)」） | `repo-ms365-home`（2026-12-13） | **このフォルダ**（2026-12-12 に運用者の PC から移した）。ここを直して push する |
| [`personal-agent/`](personal-agent/) | `personal-agent`（表示名「Personal AI Agent」） | `repo-master`（2026-12-12） | **このフォルダ**（2026-12-12 に運用者の PC から移した）。ここを直して push する |
| [`n8n-on-coder/`](n8n-on-coder/) | `n8n`（表示名「n8n」） | `n8n-3.5.6-shorthost`（2026-12-12） | **このフォルダ**。ここを直して push する |

- 2026-12-10 に、4 つとも Coder の Active の版と一致することを確かめた。
- 2026-12-12 に、`hermes-agent` と `personal-agent` のマスタを運用者の PC からこのフォルダに移した。**4 つともこのフォルダがマスタ**で、ここから push する。PC の写しは使わない。
- 2026-12-10 に、フォルダの名前を `templates/` から `templates-backup/` に変えた。フェーズ 1 から 3 の手順書と記録、`coderserver-with-ai/main.tf` のコメントは、変える前のパス（`templates/…`）で書いている。読み替えるときは `templates-backup/…` にする。

## coderserver-with-ai

| 項目 | 内容 |
|---|---|
| Coder 上の名前 | `coder-server`（以前は `docker`。2026-12-29 に、名前が変わっていることを確かめた） |
| 写し元の版 | `ja-locale-21-guide-kiro-vscode`（2026-11-28）。`ja-locale-18-guide-version` を Coder のデータベースから取り出し、共有の作業フォルダのマウント（`ja-locale-19-workspace-mount`）、Kiro for VS Code（`ja-locale-20-kiro-ext`）、チュートリアルの Kiro for VS Code の手順（`ja-locale-21-guide-kiro-vscode`）を足したもの |
| Coder 上の版 | `ja-locale-26-tmux-button`（2026-12-29）。ワークスペースの画面に、tmux のセッション `main` につながる「tmux」ボタンを足した。その前は `ja-locale-25-antigravity-cli`（2026-12-29）。Gemini CLI の後継の Antigravity CLI（`agy`）と、チュートリアルの「Antigravity CLI を使う（Gemini）」を足した。運用者が Antigravity CLI の動作を確認済み（2026-12-29。ワークスペースの再起動後もログインが残ることも確認済み）。その前は `ja-locale-24-grok-cli`（2026-12-29）。Grok CLI と、チュートリアルの「Grok CLI を使う」を足した。運用者が Grok CLI の動作を確認済み（2026-12-29）。その前は `ja-locale-23-readme`（2026-12-05）。この写しを変数化したまま push した版で、README を日本語にした（2026-12-05 の `ja-locale-22-readme-hermes` で変数化した版を初めて push した。変数の値は、変数化する前の版の値と同じであることを確かめた）。Hermes Agent をサブスクリプションで使う手順は、テンプレート `hermes-agent` の README にある |

### 変数

| 変数 | 内容 |
|---|---|
| `dind_bridge_ip` | ワークスペースの中の Docker のブリッジ（`dockerd --bip`） |
| `dind_address_pool` | ワークスペースの中の Docker のアドレスプール（`dockerd --default-address-pool base=…,size=24`） |
| `server_label` | 「ようこそ」画面のチュートリアルに出すホストの名前 |
| `workspace_folder_host_path` | パラメーター `mount_workspace_folder` をオンにしたワークスペースで、`~/workspace` にマウントするホストのフォルダ |

値は `secrets/coderserver-with-ai.variables.yaml`（Git の対象外）に置く。見本は [`../secrets.example/coderserver-with-ai.variables.yaml`](../secrets.example/coderserver-with-ai.variables.yaml)。

### パラメーター

| パラメーター | 内容 |
|---|---|
| `mount_workspace_folder` | 共有の作業フォルダを `~/workspace` に読み書きできる形でマウントする（bool、既定はオフ、後から変更できる）。ワークスペースの Settings → Parameters で切り替え、再起動で反映する。ホストのパスはテンプレートで固定し、ワークスペースごとには選ばせない（自由に入力できると、ホストの任意のパスをマウントできてしまうため） |

### Coder に反映する

このフォルダがマスタなので、ここを直して push する。変数ファイルを渡す。

```sh
cd /docker/coder
coder templates push coder-server -d templates-backup/coderserver-with-ai \
  --variables-file secrets/coderserver-with-ai.variables.yaml \
  --name <版の名前> --message "<変更内容>"
```

- `coder` CLI は、作業用ユーザー `claude-operator`（Template Admin）のトークン `secrets/coder-operator-token.txt` で使う（[`../operations/coder/coder-public_handoff.md`](../operations/coder/coder-public_handoff.md) §8.4）。
- 既存のワークスペースは、Update するまで前の版のまま動く。
- 構文の確認だけなら、Coder のコンテナの Terraform で `terraform init -backend=false && terraform validate` を実行する。

経緯は [`../operations/coder/coder構築手順書_実行結果.md`](../operations/coder/coder構築手順書_実行結果.md) §7。

## dify-on-coder

| 項目 | 内容 |
|---|---|
| Coder 上の名前 | `dify`（表示名「Dify」） |
| 版 | `p3-dify-1.20.0-es-docs`（2026-12-05）。Dify 1.20.0。中身は [`dify-on-coder/src/`](dify-on-coder/src/) と README（`p3-dify-1.20.0-es` と `main.tf` は同じで、README を足した版） |
| 状態 | フェーズ 1 から 3 の検証を終えた（2026-12-05）。Coder の画面の説明文は「利用者ごとの Dify Community Edition。Coder のサインイン（Entra ID）を引き継ぎ、作った人が Owner の自分専用の Dify に「Dify」ボタンで入れる。ナレッジは Elasticsearch（日本語検索）。」。`vector_store = elasticsearch-ja`（新しいワークスペースのナレッジは Elasticsearch と kuromoji）、`dify_app_enabled = true`、`sso_enabled = true`（「Dify」ボタンで持ち主のアカウントにサインインする。`sso/` のモジュール）。ワークスペースの画面の「Dify」ボタン（`*.coder.<公開ドメイン>` のサブドメイン型のアプリ）で開く |

変数、反映の手順、既知の制約は [`dify-on-coder/README.md`](dify-on-coder/README.md)。値は `secrets/dify-on-coder.variables.yaml`（Git の対象外）、見本は [`../secrets.example/dify-on-coder.variables.yaml`](../secrets.example/dify-on-coder.variables.yaml)。経緯は [`../operations/templates/dify-on-coder/phase1-手順書_実行結果.md`](../operations/templates/dify-on-coder/phase1-手順書_実行結果.md)。

## hermes-agent

| 項目 | 内容 |
|---|---|
| Coder 上の名前 | `hermes-agent`（表示名「Hermes Agent (Personal)」） |
| Coder 上の版 | `repo-master`（2026-12-12）。このフォルダを初めて push した版（中身の動作は、画面を Webapp に切り替えた `webapp` と同じ） |
| マスタ | **このフォルダ**。2026-12-12 に運用者の PC（`do_push_coder.ps1` で push していた）から移した。PC の写しは使わない |
| 構成と現状 | [`../operations/templates/hermes-agent/README.md`](../operations/templates/hermes-agent/README.md) |

### 変数

| 変数 | 内容 |
|---|---|
| `oidc_issuer`、`oidc_client_id`、`oidc_client_secret` | Webapp のサインイン（Entra の OIDC）。パラメーターの既定値になる。Coder サーバーと同じアプリ登録 |
| `shared_workspace_host_path` | 共有の作業フォルダ（ホストの Hermes の作業フォルダ）。`/opt/data/workspace` に重ねる |
| `shared_workspace_owner_id` | 共有の作業フォルダを重ねるワークスペースの持ち主の Coder ユーザー ID。`shared_workspace_*` のどちらかが空なら、どのワークスペースにも重ねない |
| `docker_socket` | Docker のソケット（既定は空） |
| `m365_client_id` | Microsoft 365 の MCP サーバー（`ms365`）に使う Entra のアプリ `hermes-m365-personal` のクライアント ID。空なら設定しない（2026-12-12 追加） |
| `m365_mcp_package` | MCP サーバーの npm パッケージ（既定 `@softeria/ms-365-mcp-server@0.204.1`） |

値は `secrets/hermes-agent.variables.yaml`（Git の対象外）に置く。見本は [`../secrets.example/hermes-agent.variables.yaml`](../secrets.example/hermes-agent.variables.yaml)。

PC から移したとき、`shared_workspace_*` はテンプレートに直接書かれていた。変数にしたうえで、変数ファイルの値が、移す前の版（`webapp`）に書かれていた値と同じであることを確かめた（2026-12-12）。そのため、この写しを push しても、ワークスペースの動作は変わらない。

### Coder に反映する

このフォルダがマスタなので、ここを直して push する。変数ファイルを渡す。

```sh
cd /docker/coder
coder templates push hermes-agent -d templates-backup/hermes-agent \
  --variables-file secrets/hermes-agent.variables.yaml \
  --name <版の名前> --message "<変更内容>"
```

- `coder` CLI は、ホストには無い。Coder のコンテナの中の CLI を、作業用ユーザー `claude-operator` のトークンで使う。テンプレートと変数ファイルをコンテナの `/tmp` に置いて push し、終わったら消す（[`../operations/templates/hermes-agent/hermes-webapp移行手順書_実行結果.md`](../operations/templates/hermes-agent/hermes-webapp移行手順書_実行結果.md) の手順 3 と同じ）。
- push すると、README の front matter（表示名、説明、アイコン）もテンプレートに反映される。
- 既存のワークスペースは、Update するまで前の版のまま動く（`coder restart` ではテンプレートの変更は入らない）。
- 構文の確認だけなら、Coder のコンテナの Terraform で `terraform init -backend=false && terraform validate` を実行する。

## personal-agent

| 項目 | 内容 |
|---|---|
| Coder 上の名前 | `personal-agent`（表示名「Personal AI Agent」） |
| Coder 上の版 | `repo-master`（2026-12-12）。このフォルダを初めて push した版。前の版 `wide_marvin70`（2026-11-15）と、`main.tf`、`build/`、変数の値は同じで、README だけが違う |
| マスタ | **このフォルダ**。2026-12-12 に運用者の PC から移した。PC の写しは使わない |
| 中身 | `main.tf`、`README.md`、`build/`（エージェントのアプリと Dockerfile）。変数 `image` が空なので、Coder のホストの Docker が `build/` からイメージを作る。`build/` の中身のハッシュがイメージのタグになり、中身が変わったときだけ作り直す |

### 変数

| 変数 | 内容 |
|---|---|
| `image` | レジストリ上の作成済みのイメージ。空なら `build/` から作る（このホストでは空） |
| `azure_openai_endpoint` | Azure OpenAI のエンドポイント（各利用者が変えられる既定値） |
| `realtime_deployment` | Realtime のモデルのデプロイ名（既定 `gpt-realtime-2.1-mini`） |
| `web_search_deployment` | Web 検索に使うチャットのモデルのデプロイ名。空なら Web 検索なし |
| `app_subdomain` | アプリをサブドメインで出す（ワイルドカードのアクセス URL が要る）。このホストでは `false` |
| `docker_socket` | Docker のソケット（既定は空） |

値は `secrets/personal-agent.variables.yaml`（Git の対象外）に置く。見本は [`../secrets.example/personal-agent.variables.yaml`](../secrets.example/personal-agent.variables.yaml)。2026-12-12 に、Coder の Active の版（`wide_marvin70`）に設定されていた値から作った。このフォルダは、その版とバイト単位で同じ（ホスト固有の値は書かれていない）。

利用者の Azure OpenAI の API キーは、ワークスペースのパラメーターで各利用者が入れる。テンプレートには書かない。

### Coder に反映する

このフォルダがマスタなので、ここを直して push する。変数ファイルを渡す。

```sh
cd /docker/coder
coder templates push personal-agent -d templates-backup/personal-agent \
  --variables-file secrets/personal-agent.variables.yaml \
  --name <版の名前> --message "<変更内容>"
```

- `coder` CLI は、Coder のコンテナの中の CLI を、作業用ユーザー `claude-operator` のトークンで使う。フォルダと変数ファイルをコンテナの `/tmp` に置いて push し、終わったら消す。
- `build/` も一緒に送る（イメージを作るのに使う）。`build/` は `.gitignore` の `build/` に当たるので、コミットするときは `git add -f` で入れる。
- 既存のワークスペースは、Update するまで前の版のまま動く。`build/` を変えたときは、Update でイメージが作り直される。
- データのボリュームには `prevent_destroy` が付いている。ワークスペースを削除するときは手動での対応が要る。

## n8n-on-coder

| 項目 | 内容 |
|---|---|
| Coder 上の名前 | `n8n`（表示名「n8n」） |
| Coder 上の版 | `n8n-3.5.6-shorthost`（2026-12-12） |
| マスタ | **このフォルダ** |
| 中身 | `main.tf`、`README.md`、`.terraform.lock.hcl`。n8n 3.5.6（タグと digest で固定）を、Coder のエージェントのコンテナのネットワーク名前空間で動かす。OpenRouter の資格情報を起動のたびに取り込み、n8n Assistant のモデルを環境変数で OpenRouter にし、Code sandbox はホストの n8n の Sandbox Service を共有する。Web 検索は既定で使わない（起動の前に DB に入れる） |
| 手順と記録 | [`../operations/templates/n8n-on-coder/`](../operations/templates/n8n-on-coder/) |

### 変数

| 変数 | 内容 |
|---|---|
| `n8n_image` | n8n のイメージ（タグと digest。既定 `n8nio/n8n:3.5.6@sha256:9a233a6b…`）。版を上げるときに変える（DB のマイグレーションが走る） |
| `openrouter_api_key` | OpenRouter の API キー（sensitive）。空なら資格情報を取り込まず、n8n Assistant も設定しない |
| `instance_ai_model` | n8n Assistant のモデル（既定 `openrouter/anthropic/claude-sonnet-4.6`）。キーは `openrouter_api_key` を使い、n8n の環境変数に入る |
| `sandbox_network` | Assistant の Code sandbox に使う、ホストの n8n の Docker ネットワーク（`n8n_default`）。空なら使わない |
| `sandbox_service_url` | Sandbox Service の URL（既定 `http://sandbox-api:8080`） |
| `sandbox_service_api_key` | Sandbox Service の API キー（sensitive。`/docker/n8n/.env` の `N8N_SANDBOX_SERVICE_API_KEY`）。空なら使わない |
| `timezone` | n8n のタイムゾーン（既定 `Asia/Tokyo`） |
| `docker_socket` | Docker のソケット（既定は空） |

値は `secrets/n8n-on-coder.variables.yaml`（Git の対象外）に置く。キーは `secrets/openrouter.txt` から作る（手順書の手順 2）。見本は [`../secrets.example/n8n-on-coder.variables.yaml`](../secrets.example/n8n-on-coder.variables.yaml)。

### Coder に反映する

```sh
cd /docker/coder
coder templates push n8n -d templates-backup/n8n-on-coder \
  --variables-file secrets/n8n-on-coder.variables.yaml \
  --name <版の名前> --message "<変更内容>"
```

- `coder` CLI は、Coder のコンテナの中の CLI を、作業用ユーザー `claude-operator` のトークンで使う（手順書の手順 4）。
- `.terraform.lock.hcl` は `.gitignore` の `*.lock.hcl` に当たるので、コミットするときは `git add -f` で入れる。
