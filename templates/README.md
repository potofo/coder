# templates

このホストの Coder で使っているテンプレートの写し。

## coderserver-with-ai

| 項目 | 内容 |
|---|---|
| Coder 上の名前 | `docker`（名前は変えていない） |
| 写し元の版 | `ja-locale-21-guide-kiro-vscode`（2026-11-28）。`ja-locale-18-guide-version` を Coder のデータベースから取り出し、共有の作業フォルダのマウント（`ja-locale-19-workspace-mount`）、Kiro for VS Code（`ja-locale-20-kiro-ext`）、チュートリアルの Kiro for VS Code の手順（`ja-locale-21-guide-kiro-vscode`）を足したもの |
| Coder 上の版 | `ja-locale-22-readme-hermes`（2026-12-05）。この写しを変数化したまま push した版で、README を日本語にし、Hermes Agent をサブスクリプションで使う手順を足した。変数の値は push の前に、変数化する前の版の値と同じであることを確かめた |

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

変数ファイルを渡して push する。

```sh
cd /docker/coder
coder templates push docker -d templates/coderserver-with-ai \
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
