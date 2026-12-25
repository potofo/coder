# Hermes Agent アップデート手順書（Coder のワークスペース、v1.0.6 → v1.1.1）実行結果

- **実施日**：2026-12-26（06:07 から、JST）
- **対象**：[hermes-agent_v1.0.6-v1.1.1アップデート手順書.md](hermes-agent_v1.0.6-v1.1.1アップデート手順書.md)（ドライランの指摘を反映した版。[検証結果](hermes-agent_v1.0.6-v1.1.1アップデート手順書_検証結果.md)）
- **作業者**：事前の確認、バックアップ、確認は `<自宅サーバー>` の root（Claude Code）。Restart と画面での確認は運用者（`potofo`）
- **決めたこと**：H1 はタグ `latest` のまま（実施のときに v1.1.1 と同じダイジェスト）。H2 は新しい既定（次の入力の候補、定期の作業の提案）を有効のまま使う。H3 は早朝。H4 は全体のバックアップを取る。
- **結論**：**ワークスペース `potofo/hermes` の Hermes は v1.1.1 で動いている。** 設定は 59 から 61 に移行し、テンプレートが入れるもの（Webapp、中継、ms365）はそのまま動いている。ms365、Google、ChatGPT のサインインも v1.0.6 のときのまま使える。コマンドでの確認（§5.1）はすべて合格。画面での確認（§5.2）は、運用者の Restart のときの画面で v1.1.1 と Gateway の稼働を確かめた。残りは運用者の確認待ち。
- **手順書との違い**：なし。

---

## 1. 経過

| 時刻（JST） | 手順 | 内容 |
|---|---|---|
| 06:07:39 | 1 | 事前の確認とバックアップ（`ts=20261226-060739`） |
| 06:07:41〜06:11:08 | 1 | ボリューム全体の tar（約 3 分 30 秒） |
| 06:13:39 | 2 | 運用者が Restart。コンテナが v1.1.1 のイメージで作り直された |
| 06:14:03 | 2 | ゲートウェイの起動（Webapp の認証の準備） |
| 06:15:06 | 2 | code-server が healthy（起動のときの入れ直しが終わった） |
| 06:16〜 | 3 | コマンドでの確認。すべて合格 |

---

## 2. 手順ごとの結果

### 2.1 手順 1：事前の確認とバックアップ

| 確認 | 結果 |
|---|---|
| 1) 現況 | `Hermes Agent v1.0.6`（upstream `bfc3c81c`）、イメージ `sha256:31757ca2…`、`_config_version: 59` |
| 2) タグ | `latest` と `v1.1.1` はどちらも `sha256:ddd4943c…` |
| 3) 控え | `/opt/data/backups/upgrade-20261226-060739/` に `config.yaml`（640）、`auth.json`（600）、`state.db`（SQLite のバックアップ）。フォルダは 700。控えの `state.db` は `schema (35,) ('ok',)` |
| 4) ボリューム全体 | `/docker/backup/coder-hermes/hermes-data-20261226-060739.tar.gz`（600、3.0 GB）。`gzip -t` を通った。tar の終了コードは 1 で、ソケット 3 つを無視した旨と「読み込んだファイルが変更されています」が出た（手順書の想定どおり。ドライランより 1 つ多いソケットは code-server のもの） |
| 5) 今の動作 | ms365 は `Connected`、ツール 203。Google は `AUTHENTICATED` |

### 2.2 手順 2：作り直し（運用者）

- 運用者がワークスペース `hermes` の Restart を押した。イメージタグは `latest` のまま。
- 画面で、エージェントが Connected、Gateway が `Gateway is running`、Hermes のバージョンが `Hermes Agent v1.1.1` になったことを確かめた。

### 2.3 手順 3：動作の確認（コマンド）

| 確認 | 結果 |
|---|---|
| 1) 版とイメージ | `Hermes Agent v1.1.1 (2026.9.24) · upstream 4f198968`。イメージ `sha256:ddd4943c…`、running |
| 2) 設定の移行 | `[config-migrate] Migrating config schema 59 -> 61`。`_config_version: 61`。移行の前の写しは `/opt/data/backups/config/config.yaml.pre-docker-migrate.20261225-211339`（UTC）。`webapp.port: 9119` と `webapp.public_url`（OIDC）は残っている |
| 3) テンプレートが入れるもの | `90-coder-webapp`、`91-coder-ms365`、`ms365-login`（755）が置き直された。`gateway run`、`dashboard-proxy.py`、s6 の `coder-agent` と `dashboard-proxy` が動いている |
| 4) ms365、Google、ChatGPT | ms365 は `Connected`、ツール 203。Google は `AUTHENTICATED: Token valid`。`openai-codex: logged in` |
| 4) 会話の記録 | `state.db` は `(35,) ('ok',)` |
| 5) 既定のサービス（サービスを指定せずに頼んだ） | メール：ms365 の `mcp__ms365__list_mail_folder_messages` が使われ、受信トレイの件数が返った。予定表：Google Calendar が使われた（今日から 7 日間は 0 件。年末のため主の予定表に予定が無いと見られる。件数は 2026-12-18 の 11 件と比べられない） |
| 6b) Webapp | `302` で `/auth/login?provider=self-hosted` へ（ゲートウェイの準備ができている） |
| 7) Coder のエージェント | `connected`、`v2.39.7+10ead11`（v2.39.6 から上がった）。テンプレートの版は `repo-ms365-home` のまま |

起動のログ（6）で絞り込みに当たった行の判断。

| ログ | 判断 |
|---|---|
| `[config-migrate] Migrating config schema 59 -> 61` | 想定どおりの設定の移行 |
| `WARNING hermes_cli.web_server: Dashboard sign-in through self-hosted can admit more than one account` | 手順書の「問題ではない行」。v1.0.6 でも出ていた |
| `WARNING gateway.lifecycle_ledger: Previous gateway life ... exited UNCLEANLY` | 手順書の「問題ではない行」。Restart で前のコンテナが止められた記録 |
| `apphealth: error checking app health ... slug=code-server`（`now_unhealthy=true` を含む） | 起動のときに code-server を入れ直している間の一時的なもの。06:15:06 から `workspace app healthy`、`/healthz` は `200`。運用者の画面の code-server のボタンの警告の印も、このときのもの |
| `GET ... 409: Workspace is not a prebuilt workspace waiting to be claimed` | Coder のエージェントが、プレビルドのワークスペースかを確かめる問い合わせの応答。プレビルドを使っていないので想定どおり |
| `magicsock: failed to force-set UDP read/write buffer size`、`fakeRouter ... not implemented` | Coder のエージェントのデバッグの行。前からのもの |
| `[stage2] Warning: default plugins not settled` | 今回は出なかった（ドライランで出たのはネットワークが無かったためと見られる） |

### 2.4 手順 3：画面での確認（運用者）

| # | 確認 | 期待 | 結果 |
|---|---|---|---|
| 1 | 「Hermes Webapp」ボタン | Entra ID のサインインの後に会話の一覧 | 確認待ち |
| 2 | Webapp で短い会話 | 応答が返る | 確認待ち（コマンドの `hermes -z` では応答が返った） |
| 3 | 「code-server」「tmux」、Web ターミナル | 開ける。`hermes --version` が v1.1.1 | 画面で Hermes のバージョンが v1.1.1 であることを確かめた。code-server は 06:15 から healthy。開けることは確認待ち |
| 4 | LINE などのボット | 応答が返る | 確認待ち |
| 5 | 次の入力の候補 | 出る | 確認待ち |

### 2.5 手順 4：後処理

| 作業 | 結果 |
|---|---|
| 1. 新しい既定の設定 | 行っていない（H2 で、まず既定のまま使うことにした） |
| 2. テンプレートの現状 | [README.md](README.md) の稼働状態（Hermes の版、イメージ）を v1.1.1 に直した。テンプレートの版は変えていない |
| 3. コミット | 未実施（運用者の指示を待つ） |
| 4. 控えの削除 | 1 週間ほど使えたら、`/opt/data/backups/upgrade-20261226-060739/` と `/docker/backup/coder-hermes/hermes-data-20261226-060739.tar.gz` を消す |

---

## 3. いまの状態

| 対象 | 状態 |
|---|---|
| Hermes | `v1.1.1`（upstream `4f198968`）、イメージ `nousresearch/hermes-agent:latest`（`sha256:ddd4943c…`）。設定のバージョン 61 |
| テンプレート | `hermes-agent` の版 `repo-ms365-home` のまま。パラメーター `hermes_version = latest` |
| Coder のエージェント | `v2.39.7+10ead11` |
| 切り戻し | 手順書 §7。移行の前の `config.yaml` は `/opt/data/backups/upgrade-20261226-060739/config.yaml`。イメージタグを `v1.0.6` にして Restart |
| 次の更新 | 同じ手順（控えを取ってから Restart）。§1 の 1.1 の表は毎回確かめる |
