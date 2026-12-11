# Coder アップデート手順書（v2.39.1 → v2.39.6）実行結果

- **実施日**：2026-12-10（06:45 から、JST）
- **対象**：[coderアップデート手順書_v2.39.1-v2.39.6.md](coderアップデート手順書_v2.39.1-v2.39.6.md)（ドライランの指摘を反映した版。[検証結果](coderアップデート手順書_v2.39.1-v2.39.6_検証結果.md)）
- **作業者**：`<自宅サーバー>` の root（Claude Code）。ブラウザでの確認とワークスペースの再起動は運用者（`potofo`）
- **結論**：**Coder は v2.39.6 で動いている。** DB のマイグレーションはなく（`schema_migrations` は `634|f` のまま）、Coder が止まっていたのはコンテナの作り直しの約 2 秒だった。コマンドでの確認（手順 3 の 1) から 4)）はすべて合格。ブラウザでの確認（手順 3 の表）は運用者の確認待ち。
- **手順書との違い**：なし。手順 2 の 4) は、`docker compose logs -f` の代わりに、起動を待つループとログの絞り込みで確かめた（同じパターン）。

---

## 1. 経過

| 時刻（JST） | 手順 | 内容 |
|---|---|---|
| 06:45:59 | 1 | 事前の確認とバックアップ（`ts=20261210-064559`）。すべて合格 |
| 06:46:10 | 2 | `compose.override.yaml` を書き換え、イメージを取得（ドライランで取得済み）、`coder` だけ作り直した |
| 06:46:12 | 2 | 起動の完了（`Started HTTP listener`、`View the Web UI`）。作り直しから約 2 秒 |
| 06:46 | 3 | コマンドでの確認。すべて合格 |
| 06:47 | 4 | 文書の版の記載の更新 |
| （待ち） | 3 | ブラウザでの確認、ワークスペースの再起動（運用者） |

---

## 2. 手順ごとの結果

### 2.1 手順 1：事前の確認とバックアップ

| 確認 | 結果 |
|---|---|
| 1) 現況 | `v2.39.1+6e6ab22`。`coder-coder-1`（Up 5 days）と `coder-database-1`（healthy）。`schema_migrations` は `634|f`。`git status --short` は 0 行（U4） |
| 2) イメージ | `OK` |
| 3) 設定ファイルの控え | `compose.override.yaml.bak.20261210-064559` |
| 4) DB のバックアップ | `/docker/backup/coder/coder-20261210-064559.sql.gz`（600、5.5 MB）。`gunzip -t` を通った |
| 5) 起動を止める設定 | 何も出ない |
| U5 | `claude-operator` のトークンの期限（2026-12-21）より前に実施 |

### 2.2 手順 2：版の書き換えと起動

| 確認 | 結果 |
|---|---|
| 1) 書き換え | `image: ghcr.io/coder/coder:v2.39.6`。`docker compose config --images` は `ghcr.io/coder/coder:v2.39.6` と `postgres:17` |
| 2) イメージの取得 | `Pulled`（ドライランで取得済みのため、すぐ終わった） |
| 3) 作り直し | `coder-database-1 Healthy`、`coder-coder-1 Started`。DB は作り直していない |
| 4) 起動 | 約 2 秒で `Started HTTP listener` と `View the Web UI`。**マイグレーションの行は出なかった** |

### 2.3 手順 3：動作の確認（コマンド）

| 確認 | 結果 |
|---|---|
| 1) `/healthz` | `OK` |
| 1) 版 | `v2.39.6+598972d` |
| 1) `docker compose ps` | `coder-coder-1` が `ghcr.io/coder/coder:v2.39.6` で Up、`coder-database-1` は Up 3 weeks（作り直していない） |
| 1) `schema_migrations` | `634|f` のまま |
| 2) 公開 URL | `/healthz` は `200`。OIDC のコールバックは `307` で `login.microsoftonline.com` へ |
| 3) ファイアウォール | `coder-firewall.service` は active。`DOCKER-USER` に規則がある |
| 4) CLI | `Coder v2.39.6+598972d`。`coder templates list` は `dify`、`docker`、`hermes-agent`、`personal-agent` |
| ワークスペース | 起動中は `development`、`dify-p3`、`hermes`、`personal-agent`。`dify-p2` は停止中（更新の前から） |

起動のログの警告とエラーは 2 行で、どちらも v2.39.1 から変わらないもの。

| ログ | 判断 |
|---|---|
| `[erro] embedded NATS pubsub is enabled but this replica has no cluster host; set --cluster-host ...` | v2.39.1 にも同じ処理がある（`cli/server.go`）。クラスターのホストが無いときは、PostgreSQL の pubsub を使う（1 台の構成ではこれで正しい）。設定は変えていないので、更新の前から出ていたもの |
| `[warn] coder will not check email_verified for OIDC logins` | `CODER_OIDC_IGNORE_EMAIL_VERIFIED=true`（Entra の ID トークンに `email_verified` が無いため）による、意図どおりの警告 |

### 2.4 手順 3：ブラウザでの確認（運用者）

| # | 確認 | 期待 | 結果 |
|---|---|---|---|
| 1 | `https://coder.<公開ドメイン>` に Entra ID でサインイン | ダッシュボードが開き、フッターの版が v2.39.6 | 確認待ち |
| 2 | `development` のワークスペースを再起動 | エージェントが Connected。エージェントの版が v2.39.6 | 確認待ち |
| 3 | code-server を開く、ターミナルを開く | 開ける | 確認待ち |
| 4 | `dify-p3` の「Dify」ボタン | Dify に持ち主としてサインインした状態で開く（#31633 の後も SSO が動く） | 確認待ち |
| 5 | `hermes` の「Hermes Dashboard」ボタン | ダッシュボードが開く | 確認待ち |
| 6 | テンプレート `docker` で新しいワークスペースを作る（試験後に削除） | ビルドが成功する | 確認待ち |
| 7 | VS Code（Remote SSH または Coder 拡張）から接続 | 接続できる | 確認待ち |

### 2.5 手順 4：後処理

| 作業 | 結果 |
|---|---|
| 1. ワークスペースの再起動 | 運用者が行う（`development`、`dify-p3`、`hermes`、`personal-agent`。`dify-p2` は次に起動したときに新しい版になる） |
| 2. 文書の版の記載 | [coder-public_handoff.md](coder-public_handoff.md)（版の固定の 2 か所）、[reference/host/05-docker.md](../reference/host/05-docker.md)、[coder構築手順書.md](coder構築手順書.md) の §15.4 の「版の更新」の行（本書へのリンク）、構成図 [images/coder-architecture.svg](images/coder-architecture.svg) の版を `v2.39.6` に直した。`coder-public_handoff.md` の「版の固定は公開後」の行（公開のときの記録）は変えていない |
| 3. コミット | 未実施（運用者の指示を待つ） |
| 4. 控えの削除 | 1 週間ほど運用できたら `compose.override.yaml.bak.20261210-064559` を消す。DB のバックアップは次の版の更新まで残す |

---

## 3. いまの状態

| 対象 | 状態 |
|---|---|
| Coder | `ghcr.io/coder/coder:v2.39.6`（`v2.39.6+598972d`）。Stable のチャネル |
| DB | `postgres:17`。変えていない。`schema_migrations` は `634|f` |
| 切り戻し | `compose.override.yaml.bak.20261210-064559` を戻して `docker compose up -d coder`（手順書 §7）。DB の復元は不要 |
| 次の更新 | 2.39 系の新しいパッチは同じ手順。2.40（ESR）は、2.39 のサポートが終わる前に、新しく手順書を作って行う（手順書 §8） |
