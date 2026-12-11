# templates-backup

このホストの Coder で使っているテンプレートの写し。Coder にあるテンプレート（削除済みの `docker-export-test` を除く）を、すべてここに置いている。

テンプレートによって、マスタ（直して push する元）の場所が違う。

| フォルダ | Coder 上の名前 | Coder の Active の版 | マスタ |
|---|---|---|---|
| [`coderserver-with-ai/`](coderserver-with-ai/) | `docker`（表示名「Docker コンテナ（code-server と AI ツール）」） | `ja-locale-23-readme`（2026-12-05） | **このフォルダ**。ここを直して push する |
| [`dify-on-coder/`](dify-on-coder/) | `dify`（表示名「Dify」） | `p3-dify-1.20.0-es-docs`（2026-12-05） | **このフォルダ**（`src/`）。ここを直して push する |
| [`hermes-agent/`](hermes-agent/) | `hermes-agent`（表示名「Hermes Agent (Personal)」） | `repo-master`（2026-12-12） | **このフォルダ**（2026-12-12 に運用者の PC から移した）。ここを直して push する |
| [`personal-agent/`](personal-agent/) | `personal-agent`（表示名「Personal AI Agent」） | `wide_marvin70`（2026-11-15） | 運用者の PC。ここは Coder から取り出したバックアップ |

- 2026-12-10 に、4 つとも Coder の Active の版と一致することを確かめた（`personal-agent` は、プレースホルダーを実値に戻した形で一致）。
- 2026-12-12 に、`hermes-agent` のマスタを運用者の PC からこのフォルダに移した。ホスト固有の値を変数にしたので、プレースホルダーは無い（§hermes-agent）。
- 2026-12-10 に、フォルダの名前を `templates/` から `templates-backup/` に変えた。フェーズ 1 から 3 の手順書と記録、`coderserver-with-ai/main.tf` のコメントは、変える前のパス（`templates/…`）で書いている。読み替えるときは `templates-backup/…` にする。

## coderserver-with-ai

| 項目 | 内容 |
|---|---|
| Coder 上の名前 | `docker`（名前は変えていない） |
| 写し元の版 | `ja-locale-21-guide-kiro-vscode`（2026-11-28）。`ja-locale-18-guide-version` を Coder のデータベースから取り出し、共有の作業フォルダのマウント（`ja-locale-19-workspace-mount`）、Kiro for VS Code（`ja-locale-20-kiro-ext`）、チュートリアルの Kiro for VS Code の手順（`ja-locale-21-guide-kiro-vscode`）を足したもの |
| Coder 上の版 | `ja-locale-23-readme`（2026-12-05）。この写しを変数化したまま push した版で、README を日本語にした（2026-12-05 の `ja-locale-22-readme-hermes` で変数化した版を初めて push した。変数の値は、変数化する前の版の値と同じであることを確かめた）。Hermes Agent をサブスクリプションで使う手順は、テンプレート `hermes-agent` の README にある |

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
coder templates push docker -d templates-backup/coderserver-with-ai \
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

## personal-agent（PC がマスタ）

### 実値の扱い

ホスト固有の値は、`ops/render-secrets.sh sanitize` でプレースホルダーに置き換えてある（2026-12-10 の時点では該当なし）。実値は `secrets/placeholders.tsv`（Git の対象外）にある。

取り出したときに、`render` で実値に戻すと Coder の版とバイト単位で一致することを確かめた。

API キーやクライアントシークレットは、テンプレートに書かれていない（変数とパラメーターで渡す）。

### 戻し方

PC のマスタを失ったときに、この写しから Coder に push し直す手順。

```sh
cd /docker/coder
# 実値に戻した写しを、Git の対象外の場所に作る
mkdir -p secrets/render
ops/render-secrets.sh render templates-backup/personal-agent secrets/render/personal-agent

O=$(cat secrets/coder-operator-token.txt)
c() { docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder "$@"; }
docker exec coder-coder-1 mkdir -p /tmp/push-personal
tar -C secrets/render/personal-agent -cf - . | docker exec -i coder-coder-1 tar -C /tmp/push-personal -xf -
c templates push personal-agent -d /tmp/push-personal --variable image=<イメージ> \
  --name <版の名前> --message "<変更内容>" --yes
docker exec -u 0 coder-coder-1 rm -rf /tmp/push-personal
rm -rf secrets/render/personal-agent
```

- `personal-agent` の変数（`image`、`azure_openai_endpoint`、`realtime_deployment`、`web_search_deployment`、`app_subdomain`）のファイルは、このリポジトリにない。今の値は、Coder の画面のテンプレートの版の変数で確かめて、`--variable 名前=値` で渡す。

### 取り直し方

PC のマスタから push した後は、ここを取り直して最新に保つ。

```sh
cd /docker/coder
O=$(cat secrets/coder-operator-token.txt)
c() { docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder "$@"; }
T=personal-agent
docker exec -u 0 coder-coder-1 rm -rf /tmp/pull-$T
c templates pull $T /tmp/pull-$T --yes
rm -rf templates-backup/$T && mkdir -p templates-backup/$T
docker exec coder-coder-1 tar -C /tmp/pull-$T -cf - . | tar -C templates-backup/$T -xf -
docker exec -u 0 coder-coder-1 rm -rf /tmp/pull-$T
ops/render-secrets.sh sanitize $(find templates-backup/$T -type f)
ops/render-secrets.sh check    # 0 で終わること
```

新しい実値が出てきたら、`check` は通っても置き換わらないので、`git diff` で確かめる。必要なら `secrets/placeholders.tsv` に足してから `sanitize` し直す。その後、上の表の版と日付を直す。

`personal-agent/build/` は `.gitignore` の `build/` に当たるので、コミットするときは `git add -f` で入れる。
