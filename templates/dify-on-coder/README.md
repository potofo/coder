# dify-on-coder

利用者ごとのワークスペースで、Dify Community Edition を公式の Docker Compose のまま動かすテンプレート。計画と手順は [`../../operations/templates/dify-on-coder/`](../../operations/templates/dify-on-coder/)。

| 項目 | 内容 |
|---|---|
| Coder 上の名前 | `dify` |
| Dify の版 | 変数 `dify_version`（既定 `1.20.0`）。ワークスペースの初回起動時に、そのタグの `docker/` を `~/dify` に取得する |
| Docker | ワークスペース専用の dockerd（特権の `docker:29.9.3-dind`）。ワークスペースのネットワーク名前空間を共有し、ホームのボリュームを同じパス（`/home/coder`）でマウントする（Compose のバインドマウントは dockerd が解決するため） |
| 公開 | Dify の nginx をワークスペースの `127.0.0.1:8080` だけに出す。plugin_daemon のデバッグ用ポート、443 番、Elasticsearch の 9200 番は出さない |
| 秘匿値 | `SECRET_KEY`、DB と Redis のパスワード、各種 API キーは、初回起動時に生成して `~/dify/.env`（600）に置く |
| シングルサインオン | `sso/` のモジュール（変数 `sso_enabled`）。「Dify」ボタンで、ワークスペースの持ち主の UPN のアカウントにサインインする。詳細は [`sso/README.md`](sso/README.md)、手順は [フェーズ 2 実装手順書](../../operations/templates/dify-on-coder/phase2-手順書.md) |

## 変数

| 変数 | 内容 |
|---|---|
| `dind_bridge_ip` | ワークスペースの中の Docker のブリッジ（`dockerd --bip`） |
| `dind_address_pool` | ワークスペースの中の Docker のアドレスプール（`dockerd --default-address-pool base=…,size=24`） |
| `dify_version` | 取得する Dify のリリースタグ |
| `dify_app_enabled` | サブドメイン型の Coder App「Dify」を出す（既定 `false`）。`CODER_WILDCARD_ACCESS_URL` が前提（このホストでは 2026-12-05 に設定し、`true` で運用）。`false` のときは VS Code のポート転送か `coder port-forward <ワークスペース> --tcp 18080:8080` で開く |
| `vector_store` | ナレッジのベクトルストア。`elasticsearch-ja`（既定。Elasticsearch と kuromoji の日本語の解析器）か `weaviate`。ワークスペースが初めて `~/dify/.env` を作るときだけ使う（既存のワークスペースは変わらない）。Elasticsearch は 1 人分のメモリを約 1.5 GiB 増やす（上限 2 GiB）。kuromoji のプラグインは、Elasticsearch のコンテナを作るときにインターネットから取得する |
| `sso_enabled` | シングルサインオンのモジュール（`sso/`）を使う（既定 `false`）。Dify の初回セットアップより前に有効にしたワークスペースだけで働く |

値は `secrets/dify-on-coder.variables.yaml`（Git の対象外）に置く。見本は [`../../secrets.example/dify-on-coder.variables.yaml`](../../secrets.example/dify-on-coder.variables.yaml)。

## Coder に反映する

`.terraform.lock.hcl` はプロバイダーの版を固定するためのファイルで、`main.tf` と `sso/` と一緒に push する。作り方と push の手順は [フェーズ 1 実装手順書](../../operations/templates/dify-on-coder/phase1-手順書.md) の手順 3 と手順 4。

## 既知の制約

- `dify_version` を上げても、既存のワークスペースの Dify は上がらない（起動時に警告を出すだけ）。
- ワークスペースを削除すると、Dify のデータ（`~/dify`）とイメージ（dind のボリューム）も消える。
