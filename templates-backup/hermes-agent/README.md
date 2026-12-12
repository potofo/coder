---
display_name: Hermes Agent (Personal)
description: 個人用 Hermes Agent を Docker で起動。再起動するだけで最新版にアップデート
icon: /icon/widgets.svg
tags: [docker, ai, hermes]
---

# 個人用 Hermes Agent テンプレート

公式イメージ `nousresearch/hermes-agent` をそのまま 1 コンテナで動かし、
Coder の Web ターミナルと Webapp（gateway が配信する画面）からいじれるようにするテンプレートです。

## 構成

| 項目 | 内容 |
|---|---|
| イメージ | `nousresearch/hermes-agent:<タグ>`（パラメーターで指定、既定 `latest`） |
| 起動コマンド | `gateway run`（公式 ENTRYPOINT / s6 監視はそのまま） |
| Coder agent | `/etc/services.d/coder-agent/run` に置いて s6 サービスとして `hermes` ユーザーで起動 |
| データ | Docker ボリューム `coder-<workspace_id>-hermes-data` → `/opt/data` |
| 共有の作業フォルダ | 変数 `shared_workspace_host_path` のホストのフォルダ → `/opt/data/workspace`（読み書き）。持ち主が変数 `shared_workspace_owner_id` の Coder ユーザー（ユーザー ID で判定）のワークスペースだけ。ほかのユーザーはボリューム内の `workspace` のまま |
| Webapp | gateway がコンテナ内 `127.0.0.1:9119` だけで配信する（`webapp.*` は `/etc/cont-init.d/90-coder-webapp` が起動のたびに書く）。Coder のアプリ「Hermes Webapp」（owner 限定）→ 中継 `127.0.0.1:9120` 経由。非推奨の Web Dashboard（`HERMES_DASHBOARD=1`）は使わない |
| エディター | VS Code Desktop（SSH 経由）と code-server（モジュール `code-server`）。どちらも `/opt/data/workspace` を開く（日本語 UI、拡張機能 Claude Code 入り） |
| tmux | アプリ「tmux」でセッション `main` に接続（無ければ作る）。ブラウザを閉じても処理は続く |

### ダッシュボードの認証（OIDC）

Coder のパス方式アプリ経由だと Host が Coder のホスト名になるため、Hermes は
`dashboard.public_url`（= `HERMES_DASHBOARD_PUBLIC_URL`）の設定を求め、その場合は
**Hermes 側の認証が必須**になります。そこで Coder サーバーと同じ OIDC クライアント
（Entra ID）で Hermes の `self-hosted` OIDC 認証を有効にしています。

- パラメーター `oidc_issuer` / `oidc_client_id` / `oidc_client_secret`（既定値はテンプレート変数）
- Issuer と Client ID が両方入っているときだけ public_url と OIDC を設定（Webapp では `dashboard.public_url` は効かないので、初期化スクリプトが同じ値を `webapp.public_url` に書く）
- IdP（Entra のアプリ登録 → 認証 → Web）にリダイレクト URI を **1 件だけ**追加（全ワークスペース共通）:
  `<Coder の URL>/hermes-oidc/auth/callback`
  - Hermes の public_url は `<Coder の URL>/hermes-oidc`（Host 検証はホスト名だけ見る）
  - ログイン開始時に中継がクッキー `hermes_oidc_return=<ワークスペースのパス>`
    （`Path=/hermes-oidc`, 10 分）を付け、フロントの nginx（Lightsail `frontstack`）が
    `/hermes-oidc/auth/callback` をそのワークスペースの `/auth/callback` へ 302 で振り分ける
- `dashboard-proxy.py`: Coder は prefix を剥がすが `X-Forwarded-Prefix` を付けないため、
  これを付与するだけの中継（無いと SPA が `/assets/...` を参照して真っ白になる）

## 使い方

テンプレートのマスタは、リポジトリ `potofo/coder`（ブランチ `potofo/selfhost-deployment`）の `templates-backup/hermes-agent/`。push の手順はリポジトリの `templates-backup/README.md` にある。

```sh
coder templates push hermes-agent -d templates-backup/hermes-agent \
  --variables-file secrets/hermes-agent.variables.yaml
```

1. ワークスペースを作成して起動
2. Web ターミナルで初期設定（初回のみ）
   ```sh
   hermes setup
   ```
3. ワークスペースを再起動（設定を読み込んで gateway が起動）
4. 「Hermes Webapp」ボタンから Webapp を開く

## Claude / ChatGPT（Codex）のサブスクリプションで使う

Hermes のモデルを、API キーではなく、自分の Claude か ChatGPT のサブスクリプションで動かせます。どちらも、Hermes が使う前に **ターミナルでのログインが必要** です。操作は、ワークスペースの Web ターミナル（または code-server のターミナル）で行います。

| サブスクリプション | Hermes での選び方 | ログインする相手 |
|---|---|---|
| Claude（Pro、Max など） | プラグイン `claude-subscription-directsdk`（表示名「Claude Subscription DirectSDK (Experimental)」） | **Claude Code CLI**（`claude auth login`）。Hermes は Claude の認証情報を持たず、推論のたびに公式の `claude` を起動する |
| ChatGPT（Plus、Pro、Team など）の Codex | プロバイダー `openai-codex`（表示名「ChatGPT or Codex Subscription」） | **Hermes 自身**（`hermes auth add openai-codex`）。Codex CLI は不要 |

確認した版：Hermes Agent v0.23.6、プラグイン 0.5.0、Claude Code 2.1.332（2026-12-05）。画面の表示は版によって変わることがあります。

### このテンプレートでの置き場所

| もの | 場所 | 理由 |
|---|---|---|
| Claude Code CLI | `/opt/data/.local/bin/claude`（npm で入れる） | ボリュームの中なので、イメージの更新やコンテナの作り直しでも残る。ターミナルと gateway の両方の `PATH` に入っている |
| Claude のログイン情報 | `/opt/data/.claude`（環境変数 `CLAUDE_CONFIG_DIR`） | ターミナル（`HOME=/opt/data/home`）と gateway（`HOME=/opt/data`）で `HOME` が違うので、テンプレートが同じ場所を指定している |
| Hermes の設定とログイン情報 | `/opt/data`（`HERMES_HOME`）。ChatGPT のログインは `/opt/data/auth.json` | ボリュームの中 |

### 1. Claude のサブスクリプションで使う

#### 1.1 Claude Code CLI を入れる（初回だけ）

```sh
command -v claude && claude --version    # /opt/data/.local/bin/claude と版が出れば入っている
```

入っていなければ、ボリュームの中に npm で入れます。

```sh
npm install -g --prefix /opt/data/.local @anthropic-ai/claude-code
claude --version
```

- `claude --version` が `exec format error` になるときは、Linux 用の本体への置き換えが動いていません。次を実行してから、もう一度確かめます。

  ```sh
  (cd /opt/data/.local/lib/node_modules/@anthropic-ai/claude-code && node install.cjs)
  ```

- 公式のインストーラー（`curl -fsSL https://claude.ai/install.sh | bash`）は使わないでください。ターミナルの `HOME`（`/opt/data/home`）の下に入り、gateway からは見つかりません。
- モデルごとに必要な版があります（Sonnet 5.5 は 2.1.284 以上、Opus 5.5 は 2.1.280 以上、Haiku 5.5 は 2.1.293 以上）。更新は、同じ `npm install -g --prefix /opt/data/.local @anthropic-ai/claude-code` で行います。

#### 1.2 Claude Code CLI にログインする

```sh
claude auth status      # "loggedIn": true ならログイン済み
claude auth login       # 未ログインのとき
```

1. ログインの方法を聞かれたら、**Claude のアカウント（サブスクリプション）** を選びます（Anthropic Console の API キーではありません）。
2. 表示された URL を PC のブラウザで開き、自分の Claude のアカウントでログインして許可します。
3. ブラウザに表示されたコードをコピーし、ターミナルに貼り付けて Enter を押します。

最後に `claude auth status` で、`"loggedIn": true` と、プラン（`subscriptionType`）を確かめます。

#### 1.3 プラグインを入れて選ぶ

```sh
hermes plugins install claude-subscription-directsdk --yes-deps
hermes model
```

1. **Claude Subscription DirectSDK (Experimental)** を選びます。
2. `claude` が見つかり、ログイン済みであることが表示されます。未ログインと表示されたら 1.2 に戻ります。
3. モデルを選びます（`sonnet` が速さと品質のバランスがよい。`opus`、`haiku`、`fable` も選べる）。

- `hermes model` の一覧の **「Anthropic」は選ばないでください。** Anthropic の API キーか、Claude Code のログイン情報を Hermes が直接使う経路で、サブスクリプションの範囲では使えません。
- インストールの最後に「Plugin installed but not enabled.」と出ても、`enable` は不要です。
- `hermes config get model` で `provider: claude-subscription-directsdk-experimental` になっていることを確かめます。
- ターミナルの `hermes` には、すぐに反映されます。gateway（LINE や Slack などのボット）と Webapp に反映するには、ワークスペースを再起動します。

### 2. ChatGPT（Codex）のサブスクリプションで使う

Codex CLI のインストールとログインは不要です。Hermes が自分で ChatGPT にログインします。

```sh
hermes auth add openai-codex --no-browser
```

1. ターミナルに URL（`https://auth.openai.com/codex/device`）とコードが表示されます。ターミナルは閉じずに待ちます。
2. URL を PC のブラウザで開き、コードを入力します。
3. ChatGPT のアカウントでログインし、使うワークスペース（個人、または Team など）を選んで許可します。
4. ターミナルに完了が表示されたら成功です。`hermes auth status openai-codex` で確かめます。

「Codex CLI のログインを取り込むか」と聞かれたら、**取り込まない** を選びます。更新用のトークンは使うたびに入れ替わるので、Codex CLI と同じログインを共有すると、先に更新した側がもう一方を無効にします。

その後、`hermes model` で **ChatGPT or Codex Subscription** を選ぶか、会話の中で `/model` で切り替えます。gateway に反映するには、ワークスペースを再起動します。

#### デバイスコードでログインできないとき

組織の設定でデバイスコードの方式が無効になっていると、ブラウザに「許可されていない」などと表示されます。組織の管理者に、Codex のデバイスコード認証を有効にしてもらうか、次のブラウザの方式を使います。

```sh
hermes auth add openai-codex --browser --no-browser
```

1. 表示された URL を PC のブラウザで開き、ログインして許可します。
2. ブラウザは `http://localhost:1455/auth/callback?...` に戻り、「このサイトにアクセスできません」になります（PC の localhost にはつながらないため）。**このときのアドレス欄の URL をそのままコピーします。**
3. 2 つ目のターミナルを開き、コピーした URL をワークスペースの中から送ります。

   ```sh
   curl -s "<コピーした URL>" > /dev/null
   ```

4. 1 つ目のターミナルに完了が表示されれば成功です。待ち時間は既定で 300 秒です（`--timeout` で延ばせます）。

### 3. 切り替えと確認

| したいこと | 操作 |
|---|---|
| 主のモデルを変える | `hermes model`（gateway にはワークスペースの再起動で反映） |
| 会話の途中だけ変える | 会話の中で `/model` |
| いまの設定を見る | `hermes config get model` |
| 登録済みのログインを見る | `hermes auth list` |
| 利用状況を見る | 会話の中で `/usage` |

### 4. 注意

- **自分のアカウントだけでログインしてください。** ほかの人とアカウントやログインを共有することは、各社の規約で認められていません。
- **利用枠**：Claude のプラグインは、公式の Claude Code CLI を通して、サブスクリプションの Agent SDK の利用枠を使います。Anthropic は、サブスクリプションの上限は通常の個人の利用を前提にしているとしています（[Claude Code の Legal and compliance](https://code.claude.com/docs/en/legal-and-compliance)）。Hermes はシステムプロンプトとツールの定義を毎回送るので、対話型の Claude Code より早く枠を使います。LINE のグループなど複数人で使うと、さらに早くなります。ChatGPT は、プランの Codex の利用枠を使います。
- **追加の料金**：アカウントで追加の利用（extra usage、利用クレジット）を有効にしていると、枠を超えた分が課金されることがあります。避けたいときは、各サービスのアカウントの設定で無効にしておきます。Hermes が表示する金額は API の定価に換算した目安で、請求額ではありません。
- **組織の契約**（Claude Team、ChatGPT Team など）でログインすると、Hermes の依頼（Gmail やカレンダー、LINE のグループのメンバーの依頼を含む）はその組織の契約で処理され、管理者から利用状況が見える可能性があります。プラグインの README は Pro と Max を対象にしていて、Team での利用枠の扱いは書かれていません。組織の規程で認められていることを確かめてから使ってください。
- **ログアウト**：`claude auth logout`、`hermes auth logout openai-codex`。ワークスペースを削除すると、ボリュームの中のログイン情報も消えます。
- **ログインが切れたとき**：Claude は `claude auth login`、ChatGPT は `hermes auth add openai-codex` をやり直します。

## Microsoft 365（Outlook、OneDrive）を使う

テンプレートに、Microsoft 365 の個人契約（Outlook のメール、予定表、連絡先、To Do、OneDrive）を使う MCP サーバー `ms365`（`@softeria/ms-365-mcp-server`）が入っています。起動のたびに Hermes の `config.yaml` の `mcp_servers` に設定されます（あなたが足した設定は残ります）。

最初の 1 回だけ、Coder の Terminal でサインインします。

```sh
ms365-login                 # 表示された https://www.microsoft.com/link を開き、コードを入れて、個人の Microsoft アカウントでサインインし、同意する
ms365-login --verify-login  # サインインしたアカウントが出れば完了
hermes mcp test ms365       # ツールの一覧が出る
```

- サインインの情報は `/opt/data/ms365-mcp/` に残るので、Restart や Update の後もそのまま使えます。
- Hermes が新しいツールを読まないときは、ワークスペースを Restart します。
- Teams は個人契約では使えません（Microsoft の制限）。
- 管理者向け：テンプレートの変数 `m365_client_id`（Entra のアプリ `hermes-m365-personal`）が空なら、何も設定しません。

## アップデート

**ワークスペースを再起動するだけです。**

起動のたびにタグ（`latest` など）の最新 digest をレジストリに問い合わせ、
変わっていれば新しいイメージを pull してコンテナを作り直します。
`/opt/data` はボリュームなので設定・記憶・スキルはそのまま残ります。

- 現在のバージョンと digest はワークスペース画面のメタデータに表示されます
- 特定バージョンに固定・ロールバックしたいときは、
  ワークスペース設定でタグを `2026.9.14` のように変更して再起動
- コンテナ内の `hermes update` は使いません（公式でもイメージ差し替えが推奨）

## 注意

- **自動停止をオフに**: LINE / Slack 等のボットとして常時動かすなら、
  テンプレートかワークスペースの Autostop を無効にしてください。
  停止中は gateway も止まります。
- **レジストリへの到達性**: 起動時に Coder のプロビジョナーが Docker Hub に
  digest を問い合わせます。プロキシ配下の場合はプロビジョナーと Docker デーモンの
  両方がプロキシ経由で Docker Hub に出られる必要があります。
- 同じデータボリュームで gateway を 2 つ動かさないこと（公式の注意事項）。
- main.tf を CRLF で保存しても動くよう、s6 の run スクリプトは `\r` を除去しています。
- テンプレートを変えたら `coder restart` ではなく `coder update`（または UI の Update）で反映。
