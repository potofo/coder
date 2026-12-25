# hermes-agent テンプレート（現状）

Coder のテンプレート `hermes-agent`（表示名「Hermes Agent (Personal)」）の構成と、いまの稼働状態をまとめた文書。2026-12-12 に、Coder の Active の版と、それを使うワークスペース `potofo/hermes` で確かめた。同じ日に、ブラウザの画面を Web Dashboard から gateway の Webapp に切り替えた（版 `webapp`）。

| 項目 | 内容 |
|---|---|
| Coder 上の名前 | `hermes-agent` |
| 表示名と説明 | 「Hermes Agent (Personal)」、「個人用 Hermes Agent を Docker で起動。再起動するだけで最新版にアップデート」 |
| Active の版 | `repo-ms365-home`（2026-12-13） |
| 版の数 | 19（[§13](#13-版の履歴)） |
| マスタ | **このリポジトリの [`templates-backup/hermes-agent/`](../../../templates-backup/hermes-agent/)**（2026-12-12 に運用者の PC から移した）。このサーバーから push する |
| ファイル | `main.tf`、`README.md`、`dashboard-proxy.py`。ホスト固有の値は変数にし、値は `secrets/hermes-agent.variables.yaml`（Git の対象外）に置く |
| 使っているワークスペース | `potofo/hermes` の 1 つ（版 `repo-master`） |
| 関係する文書 | [Web の移行手順書（Web Dashboard → Webapp）](hermes-webapp移行手順書.md)、[その検証結果](hermes-webapp移行手順書_検証結果.md)、[実行結果](hermes-webapp移行手順書_実行結果.md)、[Hermes のアップデート手順書（v1.0.6 → v1.1.1）](hermes-agent_v1.0.6-v1.1.1アップデート手順書.md)、ホストの Hermes の手順書（`/docker/hermes-agent/operations/`、非公開） |

---

## 1. 全体像

公式イメージ `nousresearch/hermes-agent` を 1 つのコンテナでそのまま動かし、Coder のエージェントを、イメージの s6（プロセスの監視）のサービスとして相乗りさせる。独自のイメージは作らない。

```
ブラウザ ─ Coder（https://coder.<公開ドメイン>、Entra ID でサインイン）
   ├ アプリ「Hermes Webapp」（パス方式、owner 限定）
   │     /@<owner>/<ws>.main/apps/dashboard/ ─(Coder が接頭辞を外す)→ 中継 127.0.0.1:9120 → gateway の Webapp 127.0.0.1:9119（Entra の OIDC）
   ├ アプリ「code-server」（ブラウザの VS Code、13337）
   ├ アプリ「tmux」（セッション main）
   └ VS Code Desktop、Web ターミナル、SSH

コンテナ coder-<owner>-<ws>（nousresearch/hermes-agent:<タグ>）
   PID 1: s6-overlay の /init（イメージのまま）
   CMD:   gateway run            ← Hermes の gateway（LINE などのボット、Webapp）
   初期化: /etc/cont-init.d/90-coder-webapp（テンプレートが追加。gateway の前に webapp.* を config.yaml に書く）
   s6 のサービス: dashboard（HERMES_DASHBOARD が無いので起動しない）、dashboard-proxy（テンプレートが追加）、
                  coder-agent（テンプレートが追加）、main-hermes、profile-gateways
   /opt/data  ← Docker のボリューム coder-<ワークスペースの ID>-hermes-data（Hermes の設定、記憶、ログイン情報）
   /opt/data/workspace ← potofo のワークスペースだけ、ホストの共有の作業フォルダを重ねる
```

---

## 2. 変数（push のときに渡す）

| 変数 | 既定 | 内容 |
|---|---|---|
| `docker_socket` | `""` | Docker のソケット。空なら既定 |
| `oidc_issuer` | `""` | ダッシュボードの OIDC の Issuer URL（パラメーター `oidc_issuer` の既定値になる） |
| `oidc_client_id` | `""` | OIDC の Client ID（同上） |
| `oidc_client_secret` | `""`（sensitive） | OIDC の Client Secret（同上） |
| `shared_workspace_host_path` | `""` | 共有の作業フォルダのホストのパス（§6） |
| `shared_workspace_owner_id` | `""` | 共有の作業フォルダを重ねるワークスペースの持ち主の Coder ユーザー ID（§6）。`shared_workspace_*` のどちらかが空なら重ねない |

値は `secrets/hermes-agent.variables.yaml`（Git の対象外）から `--variables-file` で渡す。見本は [`secrets.example/hermes-agent.variables.yaml`](../../../secrets.example/hermes-agent.variables.yaml)。OIDC は Coder サーバーと同じ Entra ID のアプリ登録を使う。

`shared_workspace_*` は、2026-12-12 にマスタをこのリポジトリに移したときに変数にした。それまでは `main.tf` の `locals` に直接書いていた（版 `webapp` まで）。PC で使っていた `secrets/hermes-oidc.tfvars.yaml`（OIDC の 3 つだけ）は使わない。

---

## 3. パラメーター（ワークスペースごと、作成後も変えられる）

| パラメーター | 表示名 | 既定 | 内容 | `potofo/hermes` の値 |
|---|---|---|---|---|
| `hermes_version` | Hermes Agent のイメージタグ | `latest` | `latest`/`stable`（安定版）、`main`（開発版）、`2026.9.14` のような版で固定（ロールバック用）。英数字と `. _ -` だけ | `latest` |
| `memory_gb` | メモリ上限 (GB) | `4` | 1 から 16。ブラウザのツールを使うなら 2 以上 | `4` |
| `oidc_issuer` | ダッシュボード認証: OIDC Issuer URL | 変数の値 | 空にするとダッシュボードの認証が無効になり、Coder 経由では開けなくなる | 設定あり |
| `oidc_client_id` | ダッシュボード認証: OIDC Client ID | 変数の値 | IdP にリダイレクト URI `<Coder の URL>/hermes-oidc/auth/callback` の登録が要る（全ワークスペースで 1 件） | 設定あり |
| `oidc_client_secret` | ダッシュボード認証: OIDC Client Secret | 変数の値 | 空ならパブリッククライアント（PKCE だけ）。入力はマスクされる | 設定あり |

---

## 4. リソース

| リソース | 内容 |
|---|---|
| `coder_agent.main` | Linux。最初に開くフォルダは `/opt/data/workspace`。表示するアプリは VS Code Desktop、Web ターミナル、SSH（VS Code Insiders は出さない）。メタデータ 3 つ（§11） |
| `coder_app.dashboard` | 「Hermes Webapp」（slug は `dashboard` のまま）。`http://127.0.0.1:9120`（中継）。パス方式（`subdomain = false`）、`share = "owner"`。ヘルスチェックは `/api/status`（15 秒ごと、20 回） |
| `module.code-server` | `registry.coder.com/coder/code-server/coder` 1.5.0。フォルダ `/opt/data/workspace`、`--locale ja`、拡張機能は日本語の言語パックと Claude Code |
| `coder_script.code_server_ja` | 言語パックが入り code-server が起動した後に `languagepacks.json` を作り、UI を日本語で開く |
| `coder_app.tmux` | `env SHELL=/bin/bash tmux new-session -A -s main`（セッション `main` に接続、無ければ作る） |
| `data.docker_registry_image.hermes` | タグのいまの digest をレジストリに問い合わせる（§10） |
| `docker_image.hermes` | digest まで指定して pull する（`keep_locally = true`） |
| `docker_volume.hermes_data` | `coder-<ワークスペースの ID>-hermes-data`。`ignore_changes = all` |
| `docker_container.hermes` | 起動中だけある（`count = start_count`）。§5 |
| `coder_metadata.image` | ワークスペースの画面に、イメージのタグと digest の先頭を出す |

---

## 5. コンテナ

### 5.1 基本

| 項目 | 内容 |
|---|---|
| 名前 | `coder-<owner>-<ワークスペース名（小文字）>`（例 `coder-potofo-hermes`）。ホスト名はワークスペース名 |
| イメージ | `nousresearch/hermes-agent:<hermes_version>` を digest で固定したもの |
| ENTRYPOINT | イメージのまま（s6-overlay の `/init` が PID 1） |
| CMD | `gateway run`（Hermes の gateway が、s6 の「main program」として動く） |
| メモリ | `memory_gb` × 1024 MiB。共有メモリは 1 GiB（Chromium のため） |
| ホスト | `host.docker.internal` を `host-gateway` に向ける（エージェントが Coder に接続するため） |
| ラベル | `coder.owner`、`coder.workspace_id` |

### 5.2 環境変数

| 変数 | 値 | 用途 |
|---|---|---|
| `CODER_AGENT_TOKEN` | エージェントのトークン | Coder のエージェント |
| `PROXY_LISTEN`、`PROXY_UPSTREAM`、`PROXY_PREFIX` | `127.0.0.1:9120`、`http://127.0.0.1:9119`、`/@<owner>/<ws>.main/apps/dashboard` | 中継（§8） |
| `CLAUDE_CONFIG_DIR` | `/opt/data/.claude` | Claude Code CLI のログイン情報の置き場所（ターミナルと gateway で共有、ボリュームに残る） |
| `HERMES_DASHBOARD_PUBLIC_URL` | `https://coder.<公開ドメイン>/hermes-oidc` | OIDC のとき。Webapp には効かない（同じ値を初期化スクリプトが `webapp.public_url` に書く）。害はないので残している |
| `PROXY_OIDC_ROUTE_PATH` | `/hermes-oidc` | OIDC のとき。中継が戻り先のクッキーを付ける |
| `HERMES_DASHBOARD_OIDC_ISSUER`、`_CLIENT_ID`、`_CLIENT_SECRET` | パラメーターの値 | OIDC のとき。Hermes の `self-hosted` のサインイン |

`HERMES_DASHBOARD=1`、`HERMES_DASHBOARD_HOST`、`HERMES_DASHBOARD_PORT` は、版 `webapp`（2026-12-12）で外した（非推奨の Web Dashboard を起動しないため）。OIDC の 5 つは、パラメーター `oidc_issuer` と `oidc_client_id` が両方入っているときだけ入る。イメージ自体の環境変数（`HERMES_HOME=/opt/data` など）はイメージのまま。

### 5.3 テンプレートがコンテナに置くファイル

| ファイル | 内容 |
|---|---|
| `/etc/cont-init.d/90-coder-webapp` | 起動のたびに、gateway より前に `hermes config set` で `webapp.enabled true`、`webapp.host 127.0.0.1`、`webapp.port 9119`、`webapp.public_url`（OIDC のときだけ）を書く |
| `/opt/coder/init.sh` | Coder のエージェントの起動スクリプト（`localhost` と `127.0.0.1` を `host.docker.internal` に置き換えたもの） |
| `/etc/services.d/coder-agent/run` | エージェントを s6 のサービスとして `hermes` ユーザーで起動する。`HOME=/opt/data/home`。`/opt/data/home` と、無ければ `/opt/data/workspace` を作る。`\r` を除く（PC で CRLF になっても動くように） |
| `/etc/profile.d/hermes-path.sh` | ログインシェルで `PATH` を戻す（`/opt/hermes/bin`、`/opt/hermes/.venv/bin`、`/opt/data/.local/bin`）。Coder の端末は `/etc/profile` が `PATH` を既定に戻すため |
| `/opt/coder/dashboard-proxy.py` | Webapp（旧ダッシュボード）の前の中継（§8） |
| `/etc/services.d/dashboard-proxy/run` | 中継を s6 のサービスとして `hermes` ユーザーで起動する |

### 5.4 ユーザーと HOME

| 動くもの | ユーザー | HOME |
|---|---|---|
| gateway（CMD） | `hermes`（イメージの仕組み） | `/opt/data` |
| Webapp | gateway と同じプロセス | `/opt/data` |
| Coder のエージェント、ターミナル、code-server | `hermes` | `/opt/data/home` |

HOME が違うので、両方から使うもの（Claude Code CLI のログイン）は `CLAUDE_CONFIG_DIR` で場所をそろえている。Hermes 自身の設定は `HERMES_HOME=/opt/data` で共通。

---

## 6. データと永続化

| 場所 | 中身 | 残るか |
|---|---|---|
| `/opt/data`（ボリューム） | Hermes の設定（`config.yaml`）、記憶、スキル、会話、ログイン情報（`auth.json`、`.claude/`）、プラグイン、`/opt/data/home`（端末の HOME、code-server の拡張機能と設定）、`/opt/data/.local`（npm で入れた Claude Code CLI など） | 停止、Update、イメージの更新で残る。**ワークスペースを削除すると消える**（`ignore_changes = all` は変更を無視するだけで、削除は止めない） |
| `/opt/data/workspace` | Hermes の作業フォルダ。VS Code と端末で最初に開く | potofo のワークスペースでは、ホストの共有の作業フォルダ（`<共有の作業フォルダ(ホスト)>`）を重ねる（ホストの Hermes と同じフォルダ）。ほかの利用者はボリュームの中のフォルダ |
| コンテナのそのほか | イメージの中身 | 起動のたびに作り直すので、残らない |

共有の作業フォルダを重ねるかどうかは、持ち主のユーザー名ではなく **Coder のユーザー ID**（`<CoderユーザーID(potofo)>`）で決める（ユーザー名は変えられるため）。ホストのパスはテンプレートで固定。ワークスペースを削除しても、外れるのはマウントだけで、ホストのフォルダは消えない。

---

## 7. アプリと開き方

| 開き方 | 内容 |
|---|---|
| 「Hermes Webapp」 | gateway が配信する Webapp（Hermes Desktop と同じ画面。Chats、Agents、Connections、Library、Routines など）。Entra ID でサインインする（§8）。2026-12-12 に、非推奨の Web Dashboard から切り替えた（[移行手順書](hermes-webapp移行手順書.md)、[実行結果](hermes-webapp移行手順書_実行結果.md)） |
| 「code-server」 | ブラウザの VS Code（日本語、Claude Code の拡張機能入り）。本体は起動のたびに `/tmp/code-server` に入れ直し、拡張機能と設定は HOME（ボリューム）に置く |
| 「tmux」 | セッション `main`。ブラウザを閉じても中の処理は続く |
| VS Code Desktop | Coder の拡張機能で接続。Claude Code の拡張機能は利用者が入れる |
| Web ターミナル、SSH | `hermes` ユーザー、`HOME=/opt/data/home`。`hermes`、`claude` などがそのまま使える |

---

## 8. Webapp（旧ダッシュボード）の経路と OIDC

Webapp は、Web Dashboard と同じ Web アプリを gateway が配信するもので、接頭辞、サインインの経路（`/auth/...`）、OIDC の扱いは同じ。そのため、中継と前段の振り分けは、ダッシュボードのときのまま使っている。

### 8.1 中継（`dashboard-proxy.py`）

Coder のパス方式のアプリは、接頭辞（`/@<owner>/<ws>.main/apps/dashboard`）を外して転送するが、`X-Forwarded-Prefix` を付けない。Hermes のダッシュボードは `X-Forwarded-Prefix` からしかサブパスを知れない（無いと `/assets/...` を参照して画面が真っ白になる）。そこで、コンテナの中に小さな中継（Python、aiohttp）を置いている。

| 中継がすること | 理由 |
|---|---|
| `X-Forwarded-Prefix` を付ける | 上のとおり |
| JS の中の Vite のプリロードの関数を書き換え、`window.__HERMES_BASE_PATH__` を前に付ける | Hermes は `index.html` と CSS の `/assets/` は書き換えるが、JS の中のプリロード（`base="/"` 固定）は書き換えないため、遅れて読むページ（Chat など）が真っ白になる |
| WebSocket を中継する | Webapp の会話など |
| ログインの開始（`/auth/login`、Hermes Desktop の `/auth/native/authorize`）の応答に、クッキー `hermes_oidc_return=<接頭辞>`（`Path=/hermes-oidc`、600 秒）を付ける | 下の 8.2 |
| `Host` はそのまま通す | Hermes は `public_url` のホストとして検証する |

### 8.2 OIDC のコールバックを 1 つにまとめる仕組み

IdP（Entra）に登録するリダイレクト URI を、ワークスペースごとに増やさないための仕組み。

1. Hermes の公開 URL（`HERMES_DASHBOARD_PUBLIC_URL`）は、全ワークスペース共通の `https://coder.<公開ドメイン>/hermes-oidc`。そのため、リダイレクト URI は `https://coder.<公開ドメイン>/hermes-oidc/auth/callback` の 1 つだけ。
2. ログインの開始のときに、中継がクッキー `hermes_oidc_return` に、そのワークスペースの接頭辞を入れる。
3. Entra でのサインインの後、ブラウザは共通のコールバックに戻る。前段の nginx（Lightsail の `frontstack`）が、クッキーを見て、そのワークスペースの `<接頭辞>/auth/callback` に 302 で振り分ける。

2026-12-12 に、前段の振り分けを確かめた（このリポジトリには前段の nginx の設定の写しがないため、動きで確かめた）。

| 要求 | 応答 |
|---|---|
| `/hermes-oidc/auth/callback?...` に `hermes_oidc_return=/@example/ws.main/apps/dashboard` のクッキー付き | `302` で `https://coder.<公開ドメイン>/@example/ws.main/apps/dashboard/auth/callback?...`（クエリはそのまま） |
| 同じ URL にクッキーなし | `400` |

---

## 9. Claude と ChatGPT のサブスクリプション

テンプレートの README に手順がある（2026-12-05 の版 `readme-subscriptions` で追加）。

| 項目 | 内容 |
|---|---|
| Claude | プラグイン `claude-subscription-directsdk` と、Claude Code CLI（`/opt/data/.local/bin/claude`、npm で入れる）。ログインは `claude auth login`。ログイン情報は `/opt/data/.claude`（`CLAUDE_CONFIG_DIR`） |
| ChatGPT（Codex） | プロバイダー `openai-codex`。ログインは `hermes auth add openai-codex`（デバイスコード）。Hermes 自身が `/opt/data/auth.json` に持つ |

---

## 10. 版の更新（イメージ）

- **ワークスペースを再起動するだけで、Hermes が更新される。** ビルドのたびに、`data.docker_registry_image` がタグ（`hermes_version`、既定 `latest`）のいまの digest をレジストリに問い合わせ、変わっていれば `docker_image` が新しい digest で pull する。
- タグ名だけで pull すると、同じタグの古いイメージがローカルに残っているとき、provider が pull せずそれを使ってしまう。そのため digest で指定している。
- 版を固定、または戻すときは、パラメーター `hermes_version` を `2026.9.14` のような版にして再起動する。
- コンテナの中の `hermes update` は使わない（公式も、イメージの差し替えを勧めている）。
- ビルドのたびにプロビジョナーが Docker Hub に問い合わせるので、Docker Hub に届かないとビルドが失敗する。

---

## 11. ワークスペースの画面のメタデータ

| 表示名 | 中身 | 間隔 |
|---|---|---|
| Hermes バージョン | `hermes --version` の 1 行目 | 600 秒 |
| Gateway | `hermes gateway status` の 1 行目 | 30 秒 |
| データ使用量 | `du -sh /opt/data` | 600 秒 |
| image、digest（リソースのメタデータ） | イメージのタグと、digest の先頭 19 文字 | ビルドのとき |

---

## 12. いまの稼働状態（2026-12-12）

| 項目 | 状態 |
|---|---|
| ワークスペース | `potofo/hermes`、版 `repo-master`。2026-12-12 06:44（JST）に Update で作り直された（その前は 06:15 に `webapp` で）。共有の作業フォルダのマウントは、変数にした後も同じホストのフォルダ。Coder のエージェントは v2.39.7（2026-12-26 の Restart で） |
| Hermes | **v1.1.1**（upstream `4f198968`）。2026-12-26 の Restart で、タグ `latest` が v1.0.6 から上がった（[手順書](hermes-agent_v1.0.6-v1.1.1アップデート手順書.md)、[実行結果](hermes-agent_v1.0.6-v1.1.1アップデート手順書_実行結果.md)）。その前は 2026-12-12 の Update で v1.0.2、2026-12-18 の Restart で v1.0.6。設定のバージョンは 61。`Install method: docker` |
| イメージ | `nousresearch/hermes-agent:latest`（`sha256:ddd4943c…`、v1.1.1） |
| パラメーター | `hermes_version = latest`、`memory_gb = 4`、OIDC の 3 つは設定あり |
| メモリ | 上限 4 GiB、使用 約 0.7 GiB（作り直しの直後） |
| データ | `/opt/data` は約 5.3 GB |
| Webapp | `Serving at http://127.0.0.1:9119`。`webapp.public_url` は `https://coder.<公開ドメイン>/hermes-oidc` |
| s6 のサービス | `coder-agent`、`dashboard`（起動していない）、`dashboard-proxy`、`main-hermes`、`profile-gateways` |
| gateway | 動いている。プロファイルは `default` だけ |
| 主のモデル | `openai-codex` の `gpt-6.2-sol`（ChatGPT のサブスクリプション）。予備（フォールバック）はなし |
| ログイン | ChatGPT（Codex）が 1 件（デバイスコード）。Claude Code CLI は 2026-12-05 時点でログイン済み（Team プラン） |
| プラグイン | `claude-subscription-directsdk` を導入済み。Webapp の認証は `self-hosted`（Entra の OIDC） |
| 自動停止 | テンプレートの既定の TTL は 0（自動停止しない）。ワークスペースにも TTL の設定はない。LINE などのボットとして常時動かすため |

---

## 13. 版の履歴

| 期間 | 版 | 作成者 | 内容 |
|---|---|---|---|
| 2026-11-27 | 11 版（`inquiring_powell53` から `impromptu_baker02`。名前は Coder が自動で付けたもの） | `potofo` | テンプレートの作成と調整（PC から push） |
| 2026-12-01 | `terrible_waters51` | `claude-operator` | （このリポジトリに記録なし） |
| 2026-12-03 | `good_gray14`、`successful_gray96` | `claude-operator` | （このリポジトリに記録なし） |
| 2026-12-03 | `shared-workspace-mount` | `claude-operator` | 共有の作業フォルダを `/opt/data/workspace` に重ねる |
| 2026-12-03 | `open-workspace-folder` | `claude-operator` | VS Code、code-server、端末で最初に作業フォルダを開く |
| 2026-12-05 | `readme-subscriptions` | `claude-operator` | README に Claude と ChatGPT のサブスクリプションの使い方を追加 |
| 2026-12-12 | `webapp` | `claude-operator` | 画面を Web Dashboard から gateway の Webapp に切り替え（[実行結果](hermes-webapp移行手順書_実行結果.md)） |
| 2026-12-12 | `repo-master` | `claude-operator` | このリポジトリのマスタ（`templates-backup/hermes-agent/`）を初めて push。共有の作業フォルダの値を変数にし、README の push の手順を直した。動作は `webapp` と同じ（Active） |
| 2026-12-12 | `repo-ms365` | `claude-operator` | Microsoft 365 の MCP サーバー `ms365` を足した（変数 `m365_client_id`、`m365_mcp_package`。起動のたびに `/etc/cont-init.d/91-coder-ms365` が `config.yaml` の `mcp_servers.ms365` を設定し、`/usr/local/bin/ms365-login` でサインインする）。[m365 の手順書](../../m365/m365個人アカウント連携アプリ作成手順書.md) |
| 2026-12-13 | `repo-ms365-chmod` | `claude-operator` | `ms365-login` が Terminal（hermes ユーザー）で `Permission denied` になった（`upload` の `executable` は所有者の root だけの実行権 744）。`91-coder-ms365` で `chmod 755` するようにした |
| 2026-12-13 | `repo-ms365-home` | `claude-operator` | ホストから `docker exec … ms365-login`（root）で実行すると、hermes ユーザーに切り替えても `HOME=/root` のままで、npm が `/root/.npm` に書けず `EACCES` になった。切り替えるときに `HOME=/opt/data` にした（Active） |

2026-12-05 までの `claude-operator` の版と `webapp` は、Coder から取り出した写しを直して push したもの。2026-12-12 にマスタをこのリポジトリに移したので、PC の写しは使わない（PC から push すると、ここでの変更が消える）。

---

## 14. 運用

| 作業 | 方法 |
|---|---|
| テンプレートを変える | このリポジトリの `templates-backup/hermes-agent/` を直し、`secrets/hermes-agent.variables.yaml` を渡して push する（[`templates-backup/README.md`](../../../templates-backup/README.md) の「hermes-agent」） |
| 変えた後 | ワークスペースの画面で **Update**（`coder restart` ではテンプレートの変更が入らない）。変更をコミットする |
| Hermes を更新する | ワークスペースを再起動する（§10） |
| 自動停止 | オフのまま（ボットを常時動かすため） |
| 注意 | 同じデータのボリュームで gateway を 2 つ動かさない（公式の注意） |

---

## 15. 気を付けること、課題

| # | 内容 | 対応 |
|---|---|---|
| 1 | Web Dashboard が非推奨になった（Hermes v1.0.0） | **2026-12-12 に gateway の Webapp に切り替えた**（[実行結果](hermes-webapp移行手順書_実行結果.md)） |
| 2 | **`hermes_version = latest` なので、再起動だけで大きな版にも上がる。** 2026-12-10 の作り直しで v0.23.6 から v1.0.0 に、2026-12-12 の Update で v1.0.2 に上がった | 大きな変更を避けたいときは、パラメーターで版を固定し、リリースノートを見てから上げる |
| 3 | OIDC の Client Secret を、ワークスペースのパラメーター（`oidc_client_secret`）で持っている。入力はマスクされるが、パラメーターの値はビルドの記録として Coder の DB に残り、持ち主と管理者は API で読める | テンプレートの変数（sensitive）だけで渡し、パラメーターにしない形にすると、ワークスペースの持ち主にも見えなくなる |
| 4 | マスタが PC にあり、`claude-operator` が Coder 側で直した版があった | **2026-12-12 に、マスタをこのリポジトリに移して解消した**（`templates-backup/hermes-agent/`）。PC の写しと `do_push_coder.ps1` は使わない |
| 5 | 前段の nginx の振り分け（`/hermes-oidc`）の設定の写しが、このリポジトリにない | 動きは 2026-12-12 に確かめた（§8.2）。設定の写しを [reference/aws/05-lightsail-frontstack.md](../../reference/aws/05-lightsail-frontstack.md) に足すとよい |
