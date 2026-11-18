# templates

このホストの Coder で使っているテンプレートの写し。

## coderserver-with-ai

| 項目 | 内容 |
|---|---|
| Coder 上の名前 | `docker`（名前は変えていない） |
| 写し元の版 | `ja-locale-18-guide-version`（2026-11-15。Coder のデータベースから取り出した） |
| Coder 上の版との違い | ホスト固有の値を Terraform の変数にした。変数に実値を入れると、Coder 上の版と同じ内容になる（2026-11-19 に確認）。Coder 上の版は変数化していない |

### 変数

| 変数 | 内容 |
|---|---|
| `dind_bridge_ip` | ワークスペースの中の Docker のブリッジ（`dockerd --bip`） |
| `dind_address_pool` | ワークスペースの中の Docker のアドレスプール（`dockerd --default-address-pool base=…,size=24`） |
| `server_label` | 「ようこそ」画面のチュートリアルに出すホストの名前 |

値は `secrets/coderserver-with-ai.variables.yaml`（Git の対象外）に置く。見本は [`../secrets.example/coderserver-with-ai.variables.yaml`](../secrets.example/coderserver-with-ai.variables.yaml)。

### Coder に反映する

この写しを Coder に push すると、Coder 上の版が変数化された版に置き換わる（値が同じなら、ワークスペースの動作は変わらない）。

```sh
cd /docker/coder
coder templates push docker -d templates/coderserver-with-ai \
  --variables-file secrets/coderserver-with-ai.variables.yaml \
  --name <版の名前> --message "<変更内容>"
```

- `coder` CLI は、Entra でログインしたユーザーのトークンで使う（パスワードログインは止めてある）。
- 既存のワークスペースは、Update するまで前の版のまま動く。
- 構文の確認だけなら、Coder のコンテナの Terraform で `terraform init -backend=false && terraform validate` を実行する。

経緯は [`../operations/coder/coder構築手順書_実行結果.md`](../operations/coder/coder構築手順書_実行結果.md) §7。
