# フェーズ 1 実装手順書 ドライラン検証結果

- **検証日**：2026-12-05（3 回目。1 回目と 2 回目の指摘 #1 から #8 を反映した手順書を検証し直した）
- **対象**：[phase1-手順書.md](phase1-手順書.md)（手順 1 から 11、片付け、付録 A）
- **方法**：手順書のコマンドと前提を、実機の現況とソースに突き合わせた。**Coder とホストの状態は変えていない。**
  - **<自宅サーバー>**：手順 1 のコマンドは書かれたとおりに実行した（読み取りだけ）。Coder の CLI は、`claude-operator` のトークンで一覧の取得と `--help` だけを実行した。Coder の `/bin/` は HTTP の範囲指定で 1 バイトだけ取得した。
  - **テンプレート**：付録 A を手順書から取り出し、1 回目に検証した `main.tf` と比べた（同一）。手順 3 のコードは手順書から取り出し、作業用ディレクトリに作ったリポジトリのコピーで、そのまま 4 回実行した（§2.1 の #8）。コンテナに作った作業用ファイルは、毎回消えていることを確かめた。
  - **Git**：手順 11 の `git add -f` は、このリポジトリの `.gitignore` を置いた作業用の Git リポジトリで試した。
  - **Dify の構成**：1.20.0 の `docker/` を作業用ディレクトリに取得した。付録 A の起動スクリプトと同じ方法で `.env` を生成した。手順 6 の 3) の行は手順書から取り出し、そのまま実行した。コンテナは起動していない。
  - **Dify の動き**：1.20.0 のソースと、1.20.0 が使うワークフローエンジン `graphon`（`api/pyproject.toml` が固定するコミット `4fa2214`）のソースで確かめた。画面の日本語は `web/i18n/locales/ja-JP/` で確かめた。
  - **Coder の動き**：稼働中の v2.39.1（コミット `6e6ab22`）のソースで確かめた。
  - **ワークスペースのイメージ**：`codercom/example-base:ubuntu` を `docker run --rm` で一時的に起動し、コマンドの有無と版を確かめた。
  - **既存の dind**：`coder-potofo-development-dind` の cgroup とコンテナ一覧を読んだ（変更なし）。
  - **秘匿値**：`ops/render-secrets.sh check` を `operations/templates/dify-on-coder` と、生成したテンプレート一式にかけた（実値なし）。
- **結論**：指摘 #1 から #8 は、すべて正しく反映されている（§1）。**新しい指摘はない。** ドライランで確かめられる範囲では、手順書はこのまま実施できる。残るのは、コンテナを動かさないと確かめられない項目（§3）だけ。
- **反映状況**：反映が必要な指摘はない。

---

## 1. これまでの指摘の反映

| # | 回 | 指摘 | 反映後の手順書 | 確認 |
|---|---|---|---|---|
| 1 | 1 | 手順 6 の 3) の検索語 `dify-sandbox` が、イメージ名 `langgenius/dify-sandbox` に一致する | 値としての `dify-sandbox` だけを探す式 | 手順書の行をそのまま取り出して実行し、生成した `.env` で `0` になった。既定値のままの `.env` では、同じ式が `50` になる（1 回目に実測） |
| 2 | 1 | 手順 7-2 のコードが型チェックで失敗し、入力変数のせいで実行できない | 入力変数 `arg1` と `arg2` を削除し、`return {"result": str(1 + 1)}` | 出力 `result` は既定で String 型（`code_node_provider.py`）。文字列以外は `Output result must be a string` になる（`graphon` の `code_node.py`）。入力変数の値が空だと画面の検査で止まる（`nodes/code/default.ts`）。反映後の手順はこれらを避けている |
| 3 | 1 | 手順 8 §9.2 の拒否は 403 ではない | 「404（Resource not found）などで接続できずに終了する」 | v2.39.1 の `coordinate` は `ActionSSH` の認可に失敗すると `ResourceNotFound` を返す。Template Admin はワークスペースの `ActionRead` だけを持つ |
| 4 | 1 | 手順 9 の `du` が一部しか数えられない | `sudo du` | ワークスペースのイメージでパスワードなしの `sudo` が使える（実測） |
| 5 | 1 | ロックファイルがない | 手順 3 で生成し、手順 4 で一緒に push | v2.39.1 のアーカイブは、隠しファイルのうち `.terraform.lock.hcl` だけを例外として含める（`provisionersdk/archive.go`）。警告は、ディレクトリにこのファイルがあれば出ない（`DirHasLockfile`） |
| 6 | 1 | 手順 5 のログのコマンドの時機 | エージェントが Connected になってから実行する、と注記 | 反映を確認 |
| 7 | 2 | ロックファイルが `.gitignore`（`*.lock.hcl`）に一致し、コミットされない | 手順 3 の後に注記。手順 11 に `git add -f templates/dify-on-coder/.terraform.lock.hcl` と、`git status` で `A` と出ることの確認を追加 | このリポジトリで `git check-ignore` が `.gitignore:74:*.lock.hcl` を返す。同じ `.gitignore` を置いた作業用のリポジトリでは、`git add templates/dify-on-coder` で `main.tf` だけが入る。`git add -f` でロックファイルが `A` になった。一度コミットすれば追跡対象になるので、その後の変更は `-f` なしで扱える |
| 8 | 2 | 手順 3 をやり直すと、プロバイダーの版が黙って上がる | 既存のロックファイルがあれば一緒に入れてから `terraform init` する。版を上げるときだけ `UPGRADE=-upgrade` | 手順 3 のコードをそのまま 4 回実行した（下の表） |
| 任意 | 1 | PostgreSQL の停止の確認 | 手順 8 §9.1 に、`db_postgres` のログで `not properly shut down` が `0` 件であることの確認を追加 | 反映を確認 |

#8 の確認（手順 3 のコードを、作業用のリポジトリのコピーでそのまま実行した結果）：

| 実行 | 前の状態 | `UPGRADE` | 結果 |
|---|---|---|---|
| 1 | ロックファイルなし | 空 | 検証が通る。ロックファイルが生成される（`coder/coder` 2.20.0、`kreuzwerker/docker` 4.7.0） |
| 2 | 実行 1 のロックファイル | 空 | 検証が通る。ロックファイルは実行 1 と同一（`cmp` で差なし） |
| 3 | `coder/coder` を 2.19.0 に固定した古いロックファイル | 空 | 検証が通る。`coder/coder` は 2.19.0 のまま |
| 4 | 実行 3 のロックファイル | `-upgrade` | 検証が通る。`coder/coder` は 2.20.0 に上がる |

---

## 2. 確認して問題なかったこと

### 2.1 <自宅サーバー>と Coder

| 手順書の前提 | 実機とソース |
|---|---|
| Coder の版 | `Coder v2.39.1+6e6ab22`（手順 1 を実行） |
| 作業用トークン | `claude-operator`、期限 2026-12-21T16:35:26Z。手順 11 まで、この期限の前に終える |
| テンプレート名 `dify` | 未使用（`dify: not found`） |
| ホストの余力 | メモリ 62 GiB（空き 42 GiB）、Docker のデータ領域の空き 814 GB |
| Dify の最新の安定版 | 手順 1 の式で `1.20.0`。`2.0.0-beta.*` は式で除かれる |
| 手順 4 の CLI のフラグ | `templates push` の `-d`、`--variables-file`、`--name`、`--message`、`--yes`。`templates edit` の `--display-name`、`--description`。`templates delete --yes`。`port-forward --tcp`。すべて v2.39.1 にある |
| 新しいテンプレートの push | テンプレートがなければ、確認なしで作られる（`cli/templatepush.go` の `createTemplate`）。`docker exec` は TTY がないが、`-d` を指定しているので標準入力からは読まない。「Upload?」の確認は `--yes` で通る |
| 変数ファイルの `dify_app_enabled: false` | YAML の真偽値は、文字列の対応表（`map[string]string`）に読むと `"false"` になる（`gopkg.in/yaml.v3` v3.0.1 の `decode.go`）。Terraform の `bool` 変数として受け付けられる |
| 手順 2 の変数の取り出し | `secrets/coderserver-with-ai.variables.yaml` から `dind_bridge_ip` と `dind_address_pool` の 2 行が取れる（値は表示していない） |
| 手順 5 のログの場所 | エージェントのログの既定のディレクトリは `os.TempDir()`（`/tmp`）。起動スクリプトのログは `coder-script-<ログの出どころの ID>.log`（`agent/agentscripts/agentscripts.go`） |
| 手順 7 の CLI の取得 | `https://coder.<公開ドメイン>/bin/` の Windows 用と Linux 用のバイナリが、どちらも 206 を返す（範囲指定で確認） |
| 手順 11 の検査 | `ops/render-secrets.sh check` が動く。dify-on-coder の文書と生成したテンプレート一式で、実値は見つからなかった（終了コード 0） |
| #31633（App プロキシがトークンを取り除く変更） | 稼働中の v2.39.1 には入っていない。フェーズ 1 は Coder のトークンを使わないので影響しない（[plan.md](plan.md)） |

### 2.2 テンプレートと起動スクリプト

| 手順書の前提 | 結果 |
|---|---|
| 付録 A と検証済みの `main.tf` | 同一（`diff` で差なし） |
| `terraform validate`、`terraform fmt -check` | 手順 3 のとおりに実行して通った。`docker cp` ではなく `cat` で入れれば、コンテナのユーザーで `terraform init` を実行できる |
| ロックファイルのハッシュ | 生成した環境（Coder のコンテナ、linux_amd64）の `h1:` ハッシュが入る。Coder のプロビジョナーは同じコンテナで動くので問題ない |
| 起動スクリプトの `.env` の生成 | 手順書と同じ方法で生成すると、権限は `600`。`SECRET_KEY`、`DB_PASSWORD`、`REDIS_PASSWORD`、`PLUGIN_DAEMON_KEY` の 4 つが値付きで入る（手順 6 の 2) の式で `4`） |
| 生成した値が全サービスに届く | `docker compose config` で、16 サービスすべてに生成値が届き、既定のパスワードが残らない |
| ポートの上書き | nginx は `127.0.0.1:8080` だけ。plugin_daemon の公開はなくなる |
| ワークスペースのイメージ | Docker CLI 29.9.3、Docker Compose v5.7.1、git 2.56.1（`--filter` と `--sparse` に対応）、`openssl`、`curl`、`jq`、`ss`、`sha256sum`、パスワードなしの `sudo`。`coder` ユーザーは GID 996（`docker`）に入っている |
| 手順 6 の 4) の `ss` の式 | `127.0.0.1:8080` と `0.0.0.0:5003` に一致し、`:13337` などには一致しない（模擬の出力で確認）。`:80\b` は `:8080` に一致しない |
| 手順 9 の `docker stats` | dind の中のコンテナは、dind のコンテナの cgroup の下に作られる（既存の `coder-potofo-development-dind` で、cgroup の名前空間は `private`、中のコンテナは `.../docker-<id>.scope/docker/<コンテナ ID>`）。ホストの `docker stats` の dind の値（391.9 MiB）は、中のコンテナの値（182.4 MiB）を含む |

### 2.3 Dify 1.20.0 の動き

| 手順書の前提 | ソース |
|---|---|
| `GET /console/api/setup` | 認証なしで応答する。初回セットアップ前は `{"step":"not_started"}`、後は `{"step":"finished","setup_at":"…"}`（`api/controllers/console/setup.py`）。手順 6 と手順 8 の期待値どおり |
| port-forward の URL で画面が動く | 公開 URL の設定（`CONSOLE_API_URL` など）は既定で空で、空のときは開いたページのオリジンを使う（`docker/README.md`、`envs/core-services/urls.defaults`）。`http://localhost:18080` で開いても API の呼び先がずれない |
| 7-2 のノード名 | 日本語の画面では「コード実行」（`workflow.json` の `blocks.code`） |
| 7-3 のインデックス方法 | 日本語の画面では「経済的」（`dataset-creation.json` の `stepTwo.economical`）。説明は「チャンクあたり 10 個のキーワードを使用」で、埋め込みモデルを使わない |

---

## 3. 実施のときにしか確かめられないこと

ドライランではコンテナを起動していないので、次は手順の実施で確かめる。

| 項目 | 手順 | 確かめ方 |
|---|---|---|
| dind の中で、`/home/coder/dify` からのバインドマウントが解決され、データが再起動後も残る | 6、8 | 手順書のとおり |
| dind の中で sandbox（seccomp を使う）、weaviate、plugin_daemon が動く | 6、7 | 手順書のとおり |
| ワークスペースと名前空間を共有する dind で、`127.0.0.1:8080` の公開がワークスペースから届き、ほかのコンテナから届かない | 6、8 | 手順書のとおり |
| 停止の猶予（`destroy_grace_seconds = 60`、`--shutdown-timeout=30`）の中で PostgreSQL が正常に止まる | 8 | 手順書のとおり（§9.1 の `not properly shut down` の確認） |
| ロックファイルを入れた push で警告が出ず、ビルドがロックファイルの版を使う | 4、5 | 手順 4 の合格条件と、ワークスペースのビルドログ |
| 7-3 の取り込みの画面の流れ（1.20.0 にはナレッジパイプラインもある） | 7 | 「ファイルからインポート」で作る |
| 7-4 のプラグインのインストール（marketplace とパッケージの取得に外へ出る） | 7 | 手順書のとおり |
| 初回のイメージの取得時間、1 人分のメモリ | 5、9 | 手順書のとおり |

ホストの Docker で、Coder を通さずに同じ構成（特権の dind とワークスペースのイメージの組み合わせ）を一時的に動かせば、上の多くを手順の実施前に確かめられる。ただし、特権のコンテナを作り、数 GB のイメージを取得することになるので、行うかどうかは運用者が決める。
