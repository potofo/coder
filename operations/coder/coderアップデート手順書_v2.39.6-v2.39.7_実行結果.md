# Coder アップデート手順書（v2.39.6 → v2.39.7）実行結果

- **実施日**：2026-12-18（06:45 から、JST）
- **対象**：[coderアップデート手順書_v2.39.6-v2.39.7.md](coderアップデート手順書_v2.39.6-v2.39.7.md)（ドライランの指摘を反映した版。[検証結果](coderアップデート手順書_v2.39.6-v2.39.7_検証結果.md)）
- **作業者**：`<自宅サーバー>` の root（Claude Code）。ブラウザでの確認とワークスペースの再起動は運用者（`potofo`）
- **結論**：**Coder は v2.39.7 で動いている。** DB のマイグレーションはなく（`schema_migrations` は `634|f` のまま）、Coder が止まっていたのはコンテナの作り直しの約 2 秒だった。コマンドでの確認（手順 3 の 1) から 4)）はすべて合格。ブラウザでの確認（手順 3 の表）は運用者の確認待ち。
- **手順書との違い**：
  - U4：`git status --short` は空ではなく、この手順書と検証結果の 2 つ（まだコミットしていない新しいファイル）が出た。書き換える `compose.override.yaml` はコミット済みで変更が無いこと（`git diff --quiet HEAD`）を確かめて進めた。コミットは運用者の指示を待つため。
  - 手順 2 の 4)：`docker compose logs -f` の代わりに、`/healthz` が `OK` を返すまで待つループと、`docker compose logs --since 5m` の同じ絞り込みで確かめた（前回と同じ）。

---

## 1. 経過

| 時刻（JST） | 手順 | 内容 |
|---|---|---|
| 06:45:11 | 1 | 事前の確認とバックアップ（`ts=20261218-064511`）。すべて合格 |
| 06:45:27 | 2 | `compose.override.yaml` を書き換え、イメージを取得（ドライランで取得済み） |
| 06:45:28 | 2 | `coder` だけ作り直した |
| 06:45:30 | 2 | 起動の完了（`/healthz` が `OK`、`Started HTTP listener`、`View the Web UI`）。作り直しから約 2 秒 |
| 06:46 | 3 | コマンドでの確認。すべて合格 |
| 06:47 | 4 | 文書の版の記載の更新 |
| （待ち） | 3 | ブラウザでの確認、ワークスペースの再起動（運用者） |

---

## 2. 手順ごとの結果

### 2.1 手順 1：事前の確認とバックアップ

| 確認 | 結果 |
|---|---|
| 1) 現況 | `v2.39.6+598972d`。`coder-coder-1`（Up 8 days）と `coder-database-1`（Up 4 weeks、healthy）。`schema_migrations` は `634|f` |
| 1) `git status --short` | 2 行（この手順書と検証結果。§冒頭の「手順書との違い」）。`compose.override.yaml` はコミットした状態のまま |
| 2) イメージ | `OK` |
| 3) 設定ファイルの控え | `compose.override.yaml.bak.20261218-064511` |
| 4) DB のバックアップ | `/docker/backup/coder/coder-20261218-064511.sql.gz`（600、6.4 MB）。`gunzip -t` を通った |
| 5) 起動を止める設定 | 何も出ない |
| U5 | `claude-operator` のトークンの期限（2026-12-21）より前に実施 |

### 2.2 手順 2：版の書き換えと起動

| 確認 | 結果 |
|---|---|
| 1) 書き換え | `image: ghcr.io/coder/coder:v2.39.7`。`docker compose config --images` は `postgres:17` と `ghcr.io/coder/coder:v2.39.7` |
| 2) イメージの取得 | `Pulled`（ドライランで取得済みのため、すぐ終わった） |
| 3) 作り直し | `coder-database-1 Healthy`、`coder-coder-1 Started`。DB は作り直していない |
| 4) 起動 | 作り直しから約 2 秒で `/healthz` が `OK`。`Started HTTP listener` と `View the Web UI` が出た。**マイグレーションの行は出なかった** |

起動のログで絞り込みに当たった警告とエラーは 2 行で、どちらも手順書の「問題ではない行」に書いたもの。

| ログ | 判断 |
|---|---|
| `[erro] embedded NATS pubsub is enabled but this replica has no cluster host; ...` | v2.39.6 でも出ていた。1 台の構成では PostgreSQL の pubsub を使う |
| `[warn] coder will not check email_verified for OIDC logins` | `CODER_OIDC_IGNORE_EMAIL_VERIFIED=true` による、意図どおりの警告 |

ドライランの指摘 #1 で直した絞り込み（`\[erro\]` など）で、NATS の `[erro]` の行が実際に拾えることも確かめられた。

### 2.3 手順 3：動作の確認（コマンド）

| 確認 | 結果 |
|---|---|
| 1) `/healthz` | `OK` |
| 1) 版 | `v2.39.7+10ead11` |
| 1) `docker compose ps` | `coder-coder-1` が `ghcr.io/coder/coder:v2.39.7` で Up、`coder-database-1` は Up 4 weeks（作り直していない） |
| 1) `schema_migrations` | `634|f` のまま |
| 2) 公開 URL | `/healthz` は `200`。OIDC のコールバックは `307` で `login.microsoftonline.com` へ |
| 3) ファイアウォール | `coder-firewall.service` は active。`DOCKER-USER` に規則がある（`CODER` などのチェーンへの分岐） |
| 4) コンテナの中の道具 | `3.25.0`、`Terraform v1.17.3`、`/usr/bin/wget`、`/bin/tar` |
| 4) CLI | `Coder v2.39.7+10ead11`。`coder templates list` は `dify`、`docker`、`hermes-agent`、`n8n`、`personal-agent`。`coder templates versions list hermes-agent` が読める |
| ワークスペース | 5 つ（`development`、`dify`、`hermes`、`n8n`、`personal-agent`）とも起動中で、エージェントは `connected`。エージェントの版は再起動までは `v2.39.6+598972d` |

### 2.4 手順 3：ブラウザでの確認（運用者）

| # | 確認 | 期待 | 結果 |
|---|---|---|---|
| 1 | `https://coder.<公開ドメイン>` に Entra ID でサインイン | ダッシュボードが開き、フッターの版が v2.39.7。v2.39.7 の通知が消える | 確認待ち |
| 2 | `development` のワークスペースを再起動 | エージェントが Connected。エージェントの版が v2.39.7 | 確認待ち |
| 3 | code-server を開く、ターミナルを開く | 開ける | 確認待ち |
| 4 | `dify` の「Dify」ボタン | Dify に持ち主としてサインインした状態で開く | 確認待ち |
| 5 | `n8n` の「n8n」ボタン | n8n が開く | 確認待ち |
| 6 | `hermes` の「Hermes Dashboard」ボタン | ダッシュボードが開く | 確認待ち |
| 7 | テンプレート `docker` で新しいワークスペースを作る（試験後に削除） | ビルドが成功する（Terraform 1.17.3） | 確認待ち |
| 8 | VS Code（Remote SSH または Coder 拡張）から接続 | 接続できる | 確認待ち |

### 2.5 手順 4：後処理

| 作業 | 結果 |
|---|---|
| 1. ワークスペースの再起動 | 運用者が行う（`development`、`dify`、`hermes`、`n8n`、`personal-agent`）。`hermes` は再起動でイメージのタグ `latest` も読み直す |
| 2. 文書の版の記載 | [coder-public_handoff.md](coder-public_handoff.md)（版の固定の 2 か所。本書の手順書へのリンクを足した）、[reference/host/05-docker.md](../reference/host/05-docker.md)、[coder構築手順書.md](coder構築手順書.md) の §15.4 の「版の更新」の行（手順書へのリンクを足した）、構成図 [images/coder-architecture.svg](images/coder-architecture.svg) の版を `v2.39.7` に直した。過去の記録の `v2.39.6` は直していない |
| 3. コミット | 未実施（運用者の指示を待つ） |
| 4. 控えの削除 | 1 週間ほど運用できたら、`compose.override.yaml.bak.20261218-064511` と前回までの控え（`.bak.20261115-*`、`.bak.20261205-*`、`.bak.20261210-*`）、前回の DB のバックアップ `coder-20261210-064559.sql.gz` を消す。今回の DB のバックアップは次の版の更新まで残す |

---

## 3. いまの状態

| 対象 | 状態 |
|---|---|
| Coder | `ghcr.io/coder/coder:v2.39.7`（`v2.39.7+10ead11`）。Stable のチャネル |
| DB | `postgres:17`。変えていない。`schema_migrations` は `634|f` |
| 切り戻し | `compose.override.yaml.bak.20261218-064511` を戻して `docker compose up -d coder`（手順書 §7）。DB の復元は不要 |
| 作業用ユーザーのトークン | 2026-12-18 に、[coder-public_handoff.md](coder-public_handoff.md) §8.4 の手順で作り直した。新しい名前は `claude-operator-20261218`、期限は 2027-01-17（JST）。前のトークン（`claude-operator`、期限 2026-12-21）は削除した。新しいトークンで `claude-operator` として認証でき、`coder templates versions list` が動く |
| 次の更新 | 2.39 系の新しいパッチは同じ手順。2.40（ESR）は、2.39 のサポートが終わる前に、新しく手順書を作って行う（手順書 §8） |
