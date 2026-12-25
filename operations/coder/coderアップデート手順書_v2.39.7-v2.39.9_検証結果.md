# Coder アップデート手順書（v2.39.7 → v2.39.9）ドライラン検証結果

- **検証日**：2026-12-26（06:37 から、JST）
- **対象**：[coderアップデート手順書_v2.39.7-v2.39.9.md](coderアップデート手順書_v2.39.7-v2.39.9.md)（§1 から §8）
- **方法**：前回の更新のドライラン（[検証結果](coderアップデート手順書_v2.39.6-v2.39.7_検証結果.md)）と同じ。**稼働中の Coder（`coder-coder-1`）と DB、`compose.override.yaml` は変えていない。運用者の Docker の設定（`/root/.docker/config.json`）も変えていない。**
  - **手順 1**：書かれたとおりに実行した。書き込む 2 つ（`compose.override.yaml` の控え、DB のバックアップ）は、作業用の一時フォルダ（700）に書いた。
  - **手順 2**：版の書き換えは `compose.override.yaml` の写しに当て、`docker compose config --images` と `docker compose pull` もその写しで実行した。U7（ghcr.io の認証情報）のため取得が失敗したので、認証情報の無い一時の設定（`DOCKER_CONFIG` に空のフォルダ）で取得した。ローカルにイメージが入るだけで、稼働中のコンテナは変わらない。
  - **起動と切り戻し**：手順 1 の DB のバックアップを使い捨ての `postgres:17` に戻し、外に出られない Docker のネットワーク（`--internal`）の中で v2.39.9 を起動した。次に、同じ DB で v2.39.7 を起動した。テレメトリとプロビジョナーは止めた。
  - **手順 3**：コマンドの部分を、いまの Coder（v2.39.7）に対して実行した（読み取りだけ）。4) の道具と CLI の確認は、試験の v2.39.9 に対しても実行した。
  - **全体**：コードブロックの構文（`bash -n`）とリンク先は、作成のときに確かめた。
  - **後片付け**：試験のコンテナ 2 つ、ネットワーク、PostgreSQL の名前のないボリューム、一時フォルダ（DB の写しを含む）を消した。
- **結論**：**U7 を済ませれば、手順は書かれたとおりに動く。** 次のことを確かめた。
  - v2.39.9 は、この環境の DB のまま、マイグレーションなしで起動する（約 1 秒）。
  - v2.39.9 で起動した後の DB で、v2.39.7 も起動する。イメージを戻すだけで切り戻せる。
  - v2.39.9 のイメージの中の道具（Alpine 3.25.0、Terraform 1.17.3、`wget`、`tar`）は v2.39.7 と同じ。
  - 作業用ユーザー `claude-operator` のトークンで、テンプレート、版、ワークスペースの一覧が読める。
  - §1.3 と §7 で触れた設定（`--dangerous-allow-cross-origin-app-requests` など）が、v2.39.9 にある。

  直すべき点が 1 つ（#1、ghcr.io の認証情報で取得が失敗する）、手順書に足すとよい点が 1 つ（#2）、実施の前に気を付ける点が 1 つ（#3）ある。
- **反映状況（2026-12-26）**：#1 と #2 を [手順書](coderアップデート手順書_v2.39.7-v2.39.9.md) に反映した。
  - #1：U7 に、VoxShelf の非公開のイメージがあるのでログアウトではなくログインし直すことを書いた。手順 1 の 2) と手順 2 の 2) に、U7 を済ませられないときの代わり（認証情報の無い一時の設定での確認と取得）と、イメージがローカルにあることの確認を足した。
  - #2：§1.3 に、アプリが 7 つで、すべて `owner` であることと、`personal-agent` の行を足した。
  - 冒頭の参照に本書を足した。U4 の、プッシュができないという記述を直した。
  - #3（コミット）は済んだ（`f9e992cc9a`）。

---

## 1. 指摘事項

| # | 重要度 | 箇所 | 内容 | 直し方 |
|---|---|---|---|---|
| 1 | 🟠 動かない | 手順 1 の 2)、手順 2 の 2)、U7 | **書かれたとおりでは、`docker manifest inspect` と `docker compose pull coder` が `denied` で失敗する**（U7 のとおり。前回の v2.39.7 のイメージも今は同じ）。認証情報の無い設定なら、どちらも通る。U7 を済ませれば直るが、運用者の対応を待たずに進める方法が手順書に無い | U7 を済ませるのを基本にする。済ませられないときの代わりとして、認証情報の無い一時の設定での確認と取得（`DOCKER_CONFIG=$(mktemp -d) docker pull …`）を書く。イメージがローカルにあれば、手順 2 の 3) の `docker compose up -d coder` は取得しないので、そのまま進める（2) の `docker compose pull` は飛ばす） |
| 2 | 🟡 補足 | §1.3 の表 | ワークスペースのアプリは 7 つで、すべて共有の水準が `owner`（非公開。#33978 の対象）。サブドメイン型は `dify` と `n8n`、ほかはパス型。§1.3 の表に `personal-agent` のアプリ（パス型）が無い | 表に `personal-agent` を足す（パス型で、画面は Coder と同じ host なので影響なし）。アプリの一覧（7 つ、すべて `owner`）を書く |
| 3 | 🟡 実施の前に | 手順 1 の 1)、U4 | `git status --short` に 1 件出る（この手順書。まだコミットしていない） | 実施の前に、この手順書と本書をコミットしておく（プッシュはできなくてよい） |

---

## 2. 確認して問題なかったこと

### 2.1 手順 1：事前の確認とバックアップ

| 確認 | 結果 |
|---|---|
| 1) 現況 | `v2.39.7+10ead11`。`coder-coder-1`（Up 8 days）と `coder-database-1`（Up 6 weeks、healthy）。`schema_migrations` は `634|f` |
| 2) イメージ | 書かれたとおりでは `denied`（#1）。認証情報なしで `OK` |
| 3) 設定ファイルの控え | `cp -p` で控えが作れた（一時フォルダに） |
| 4) DB のバックアップ | `pg_dump` は約 1 秒、圧縮後 9.1 MB。`gunzip -t` を通った。`/docker` の空きは 751 GB |
| 5) 起動を止める設定 | 何も出ない |

### 2.2 手順 2：版の書き換えとイメージの取得

| 確認 | 結果 |
|---|---|
| 1) `sed` | 写しの `image:` の 1 行だけが `v2.39.9` に変わる（`diff` で 1 行） |
| 1) `docker compose config --images` | `ghcr.io/coder/coder:v2.39.9` と `postgres:17` |
| 2) `docker compose pull coder` | `error from registry: denied`（#1） |
| 2) 認証情報なしでの取得 | 約 18 秒で取得できた。**イメージはローカルに入ったので、実施のときの取得はすぐ終わる** |

### 2.3 起動と切り戻し（DB の写しで）

手順 1 のバックアップを戻した DB は `634|f` で、ワークスペースは 5 つ（削除済みを除く）。

| 確認 | v2.39.9 で起動 | その DB で v2.39.7 を起動（切り戻し） |
|---|---|---|
| 起動 | 約 1 秒。`Started HTTP listener` と `View the Web UI`。**マイグレーションの行は出なかった** | 約 1 秒。マイグレーションの行は出なかった |
| `/healthz` | `OK` | `OK` |
| `/api/v2/buildinfo` | `v2.39.9+0c5f1ab` | `v2.39.7+10ead11` |
| `schema_migrations` | `634|f` のまま | `634|f` のまま |
| 警告とエラー | NATS の `[erro]`（手順書の「問題ではない行」）と、テレメトリを止めたことの `[warn]` だけ | 同じ |
| 道具 | `3.25.0`、`Terraform v1.17.3`、`/usr/bin/wget`、`/bin/tar` | （確かめていない） |
| 新しい設定 | `coder server --help` に `--dangerous-allow-cross-origin-app-requests`（`CODER_DANGEROUS_ALLOW_CROSS_ORIGIN_APP_REQUESTS`）と `--dangerous-allow-template-admin-state-pull` がある | — |
| CLI | `claude-operator` のトークンで `coder version` は `v2.39.9+0c5f1ab`。`coder templates list` は 5 つ、`coder templates versions list hermes-agent` と `coder list --all`（5 つ）が読める | （確かめていない） |

### 2.4 手順 3：動作の確認（いまの v2.39.7 に対して）

| 確認 | 結果 |
|---|---|
| 1) `/healthz` | `OK` |
| 2) 公開 URL | `/healthz` は `200`。OIDC のコールバックは `307` で `login.microsoftonline.com` へ |
| 3) ファイアウォール | `coder-firewall.service` は active。`DOCKER-USER` に規則がある（6 行） |
| 4) CLI | `coder templates versions list hermes-agent` が読める |
| §1.3 のアプリ | `development/code-server`、`hermes/dashboard`、`hermes/code-server`、`hermes/tmux`、`personal-agent/personal-agent` はパス型、`dify/dify` と `n8n/n8n` はサブドメイン型。7 つとも `owner`（#2） |

---

## 3. 実施のときにしか確かめられないこと

| 項目 | 理由 |
|---|---|
| **#33978 の後に、アプリの中の POST と WebSocket が通ること**（手順 3 の表の 3 から 6） | 試験の Coder には、ワークスペースのエージェントがつながっていない。運用者のサインインとブラウザが要る |
| 公開の設定（OIDC、ワイルドカード URL、前段）のままでの起動 | 試験の Coder には設定していない（外に出られないネットワークのため） |
| 実際の停止時間 | 前回の実施は約 2 秒、試験の起動は約 1 秒 |
| ワークスペースのエージェントの更新 | ワークスペースの再起動が要る |

---

## 4. 実施前に手順書へ反映すること（まとめ）

1. **#1**：U7 を済ませられないときの代わり（認証情報の無い一時の設定での確認と取得、手順 2 の 2) を飛ばす）を書く。
2. **#2**：§1.3 の表に `personal-agent` を足し、アプリが 7 つで、すべて `owner` であることを書く。

実施の前に行うこと:

3. **#3**：この手順書と本書をコミットしておく。
4. **U7**：運用者が `docker logout ghcr.io`（または有効なトークンで `docker login ghcr.io`）を行う。
