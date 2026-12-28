# Coder アップデート手順書（v2.39.7 → v2.39.9）実行結果

- **実施日**：2026-12-26（06:54 から、JST）
- **対象**：[coderアップデート手順書_v2.39.7-v2.39.9.md](coderアップデート手順書_v2.39.7-v2.39.9.md)（ドライランの指摘を反映した版。[検証結果](coderアップデート手順書_v2.39.7-v2.39.9_検証結果.md)）
- **作業者**：`<自宅サーバー>` の root（Claude Code）。ブラウザでの確認とワークスペースの再起動は運用者（`potofo`）
- **結論**：**Coder は v2.39.9 で動いている。** DB のマイグレーションはなく（`schema_migrations` は `634|f` のまま）、Coder が止まっていたのはコンテナの作り直しの約 2 秒だった。コマンドでの確認（手順 3 の 1) から 4)）はすべて合格。ブラウザでの確認（手順 3 の表の 1 と 3 から 6。#33978 の確認を含む）も運用者が 2026-12-27 に行い、問題はなかった。ワークスペースの再起動（2）と 7、8 はまだ。
- **手順書との違い**：
  - U7：ghcr.io の認証情報はまだ無効だったので、手順書に書いた代わりの方法で進めた。手順 1 の 2) の確認と、手順 2 の 2) の取得（`docker compose pull` の代わり）を、認証情報の無い一時の設定（`DOCKER_CONFIG` に空の一時フォルダ。終わった後に消した）で行った。運用者の Docker の設定は変えていない。
  - U4：`git status --short` は空ではなく、ドライランの指摘を反映した手順書と検証結果の 2 つ（変更をまだコミットしていない）が出た。書き換える `compose.override.yaml` はコミット済みで変更が無いこと（`git diff --quiet HEAD`）を確かめて進めた。
  - 手順 2 の 4)：`docker compose logs -f` の代わりに、`/healthz` が `OK` を返すまで待つループと、`docker compose logs --since 5m` の同じ絞り込みで確かめた（前回と同じ）。

---

## 1. 経過

| 時刻（JST） | 手順 | 内容 |
|---|---|---|
| 06:54:28 | 1 | 事前の確認とバックアップ（`ts=20261226-065428`）。合格（2) は代わりの方法で） |
| 06:54:43 | 2 | `compose.override.yaml` を書き換え、イメージを取得（代わりの方法。ドライランで取得済み） |
| 06:54:44 | 2 | `coder` だけ作り直した |
| 06:54:46 | 2 | 起動の完了（`/healthz` が `OK`、`Started HTTP listener`、`View the Web UI`）。作り直しから約 2 秒 |
| 06:55 | 3 | コマンドでの確認。すべて合格 |
| 06:56 | 4 | 文書の版の記載の更新 |
| 12-27 | 3 | ブラウザでの確認（1、3 から 6）。問題なし（運用者） |
| 12-27 06:14 | 4 | `dify` を再起動。エージェントは v2.39.9、アプリは healthy（運用者） |
| （待ち） | 3、4 | ほかの 4 つのワークスペースの再起動、表の 7 と 8（運用者） |

---

## 2. 手順ごとの結果

### 2.1 手順 1：事前の確認とバックアップ

| 確認 | 結果 |
|---|---|
| 1) 現況 | `v2.39.7+10ead11`。`coder-coder-1`（Up 8 days）と `coder-database-1`（Up 6 weeks、healthy）。`schema_migrations` は `634|f` |
| 1) `git status --short` | 2 行（冒頭の「手順書との違い」）。`compose.override.yaml` はコミットした状態のまま |
| 2) イメージ | 書かれたとおりでは `denied`（U7）。代わりの方法で `OK` |
| 3) 設定ファイルの控え | `compose.override.yaml.bak.20261226-065428` |
| 4) DB のバックアップ | `/docker/backup/coder/coder-20261226-065428.sql.gz`（600、9.1 MB）。`gunzip -t` を通った |
| 5) 起動を止める設定 | 何も出ない |
| U5 | `claude-operator-20261218` のトークンの期限（2027-01-17）より前に実施 |

### 2.2 手順 2：版の書き換えと起動

| 確認 | 結果 |
|---|---|
| 1) 書き換え | `image: ghcr.io/coder/coder:v2.39.9`。`docker compose config --images` は `ghcr.io/coder/coder:v2.39.9` と `postgres:17` |
| 2) イメージの取得 | 代わりの方法で取得（ドライランで取得済みのため、すぐ終わった）。ローカルのイメージは `sha256:778c5ec5…` |
| 3) 作り直し | `coder-database-1 Healthy`、`coder-coder-1 Started`。DB は作り直していない。取得しに行かず、ローカルのイメージを使った |
| 4) 起動 | 作り直しから約 2 秒で `/healthz` が `OK`。`Started HTTP listener` と `View the Web UI` が出た。**マイグレーションの行は出なかった** |

起動のログで絞り込みに当たった警告とエラーは 2 行で、どちらも手順書の「問題ではない行」に書いたもの（NATS の `[erro]`、`email_verified` の `[warn]`）。

### 2.3 手順 3：動作の確認（コマンド）

| 確認 | 結果 |
|---|---|
| 1) `/healthz` | `OK` |
| 1) 版 | `v2.39.9+0c5f1ab` |
| 1) `docker compose ps` | `coder-coder-1` が `ghcr.io/coder/coder:v2.39.9` で Up、`coder-database-1` は Up 6 weeks（作り直していない） |
| 1) `schema_migrations` | `634|f` のまま |
| 2) 公開 URL | `/healthz` は `200`。OIDC のコールバックは `307` で `login.microsoftonline.com` へ |
| 3) ファイアウォール | `coder-firewall.service` は active。`DOCKER-USER` に規則がある（`CODER` などのチェーンへの分岐） |
| 4) コンテナの中の道具 | `3.25.0`、`Terraform v1.17.3`、`/usr/bin/wget`、`/bin/tar`（v2.39.7 と同じ） |
| 4) CLI | `Coder v2.39.9+0c5f1ab`。`coder templates list` は `dify`、`docker`、`hermes-agent`、`n8n`、`personal-agent`。`coder templates versions list hermes-agent` が読める |
| ワークスペース | 5 つとも起動中で、エージェントは `connected`。エージェントの版は、`hermes` が `v2.39.7+10ead11`、ほかの 4 つは `v2.39.6+598972d`（前回の更新の後に再起動していない）。再起動で v2.39.9 になる |

### 2.4 手順 3：ブラウザでの確認（運用者）

| # | 確認 | 期待 | 結果 |
|---|---|---|---|
| 1 | `https://coder.<公開ドメイン>` に Entra ID でサインイン | ダッシュボードが開き、フッターの版が v2.39.9。v2.39.9 の通知が消える | 合格（12-27） |
| 2 | `development` のワークスペースを再起動 | エージェントが Connected。版が v2.39.9 | 未実施（12-27 の時点でエージェントは v2.39.6） |
| 3 | code-server でファイルを保存。Web ターミナル | 開けて、保存できる（WebSocket） | 合格（12-27） |
| 4 | `dify` の「Dify」ボタン。チャットフロー「Outlook メール確認」を実行 | サインインした状態で開き、実行できる（#33978 の後も同じオリジンの POST が通る） | 合格（12-27） |
| 5 | `n8n` の「n8n」ボタン。ワークフローを保存 | 保存でき、接続中のまま（POST と push の WebSocket） | 合格（12-27） |
| 6 | `hermes` の「Hermes Webapp」ボタン。短い会話 | OIDC のサインインの後に会話でき、応答が返る | 合格（12-27） |
| 7 | テンプレート `docker` で新しいワークスペースを作る（試験後に削除） | ビルドが成功する | 確認待ち |
| 8 | VS Code（Remote SSH または Coder 拡張）から接続 | 接続できる | 確認待ち |

### 2.5 手順 4：後処理

| 作業 | 結果 |
|---|---|
| 1. ワークスペースの再起動 | 運用者が行う（`development`、`dify`、`hermes`、`n8n`、`personal-agent`）。12-27 の時点で済んだのは `dify`（エージェント `v2.39.9+0c5f1ab`、アプリ `dify` は healthy）。ほかはまだで、エージェントは `hermes` が v2.39.7、残りが v2.39.6。`hermes` は再起動でイメージのタグ `latest` も読み直す |
| 2. 文書の版の記載 | [coder-public_handoff.md](coder-public_handoff.md)（版の固定の 2 か所。本書の手順書へのリンクを足した）、[reference/host/05-docker.md](../reference/host/05-docker.md)、[coder構築手順書.md](coder構築手順書.md) の §15.4 の「版の更新」の行（手順書へのリンクを足した）、構成図 [images/coder-architecture.svg](images/coder-architecture.svg) の版を `v2.39.9` に直した。過去の記録の `v2.39.7` は直していない |
| 3. コミット | `0ad3a250f3`（chore: upgrade Coder to v2.39.9）。`potofo/selfhost-deployment` にプッシュした |
| 4. 控えの削除 | 1 週間ほど運用できたら、`compose.override.yaml.bak.20261226-065428` と前回までの控え（`compose.override.yaml.bak.2026*`）、それより前の DB のバックアップ（`coder-20261115-*`、`coder-20261210-*`、`coder-20261218-*`）を消す。今回の DB のバックアップは次の版の更新まで残す |

---

## 3. いまの状態

| 対象 | 状態 |
|---|---|
| Coder | `ghcr.io/coder/coder:v2.39.9`（`v2.39.9+0c5f1ab`）。Stable のチャネル |
| DB | `postgres:17`。変えていない。`schema_migrations` は `634|f` |
| 切り戻し | `compose.override.yaml.bak.20261226-065428` を戻して `docker compose up -d coder`（手順書 §7）。DB の復元は不要。v2.39.7 のイメージはローカルにある |
| ghcr.io の認証情報 | まだ無効（U7）。次に ghcr.io のイメージ（Coder、VoxShelf）を取得する前に、運用者が `read:packages` のトークンで `docker login ghcr.io` し直す |
| 次の更新 | 2.39 系の新しいパッチは同じ手順。2.40（ESR）は、2.39 のサポートが終わる前に、新しく手順書を作って行う（手順書 §8） |
