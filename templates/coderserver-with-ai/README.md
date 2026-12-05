---
display_name: Docker コンテナ（code-server と AI ツール）
description: Docker コンテナを Coder のワークスペースとして作る。code-server、Claude Code、Kiro、ワークスペース専用の Docker 入り
icon: ../../../site/static/icon/docker.png
maintainer_github: coder
verified: true
tags: [docker, container]
---

# Docker コンテナのワークスペース（code-server と AI ツール）

Docker コンテナを [Coder のワークスペース](https://coder.com/docs/user-guides/workspace-management) として作るテンプレートです。Coder の公式の例（Docker Containers）を元に、日本語の code-server、AI のツール、ワークスペース専用の Docker を足しています。Coder 上の名前は `docker` です。変数、パラメーター、Coder への反映の手順は [`../README.md`](../README.md) の「coderserver-with-ai」の節にあります。

## ワークスペースに入っているもの

| 種類 | 内容 |
|---|---|
| エディター | code-server（日本語の言語パック、Claude Code と Kiro for VS Code の拡張機能）。VS Code Desktop から接続したときも、Claude Code の拡張機能を入れる |
| AI のツール | Claude Code CLI（`claude`）、Kiro CLI（`kiro-cli`）、tmux（`claude-tmux` で、接続を切っても Claude Code CLI を動かし続けられる） |
| 言語 | Python（`python`、`pip`）、Node.js の LTS（`node`、`npm`、`npx`） |
| Docker | ワークスペース専用の Docker（特権の `docker:29.9.3-dind`）。ワークスペースと同じネットワークを使うので、`docker run -p` で出したポートにワークスペースの `localhost` で届く |
| 案内 | code-server の「ようこそ」画面の「チュートリアル」に、ワークスペースの使い方の案内を入れる |
| 共有の作業フォルダ | パラメーター `mount_workspace_folder` をオンにすると、ホストの共有の作業フォルダを `~/workspace` にマウントする（既定はオフ） |

## 前提

### ワークスペースのイメージ

イメージは [`codercom/example-base:ubuntu`](https://github.com/coder/images/tree/main/images/base) をそのまま使います（Dockerfile はありません）。ツールは、ワークスペースを起動するたびに、足りないものだけをホームの下に入れます。

ほかのイメージにするときは `main.tf` の `docker_container.workspace` の `image` を変えます。言語ごとのイメージは [coder/images](https://github.com/coder/images) や [devcontainers/images](https://github.com/devcontainers/images) にあります。イメージの管理の考え方は [Coder の文書](https://coder.com/docs/admin/templates/managing-templates/image-management) を参照してください。

### Coder を動かすホスト

Coder のサーバーが、ホストの Docker のソケットを使えることが前提です。このホストでは、Coder のコンテナにホストの `/var/run/docker.sock` を渡し、ソケットのグループを `group_add` で足しています（`compose.yaml`、`compose.override.yaml`）。ワークスペース専用の Docker は特権のコンテナとして動きます。

## 構成

このテンプレートは、ワークスペースごとに次のものを作ります。

| リソース | 内容 |
|---|---|
| ワークスペースのコンテナ | 停止で消え、起動で作り直す |
| Docker のコンテナ（dind） | ワークスペース専用の Docker。停止で消え、起動で作り直す |
| ホームのボリューム | `/home/coder`。ワークスペースを削除するまで残る |
| Docker のデータのボリューム | dind の `/var/lib/docker`（イメージ、コンテナ、ボリューム）。ワークスペースを削除するまで残る |
| Docker のソケットのボリューム | ワークスペースと dind で `/run/dind/docker.sock` を共有する |

**ホーム以外は、ワークスペースを起動するたびに元に戻ります。** `sudo apt install` で入れたものは、次の起動で消えます。ツールはホームの下に入れてください（例: `npm install -g`、`pip install --user`、Python の仮想環境）。利用者ごとの設定は [dotfiles](https://coder.com/docs/user-guides/workspace-dotfiles) でも入れられます。

> **Note**
> このテンプレートは出発点です。用途に合わせて Terraform を書き換えてください。変えたら `coder templates push` で Coder に反映します（手順は [`../README.md`](../README.md)）。

## Hermes Agent を Claude / ChatGPT（Codex）のサブスクリプションで使う

このテンプレートには [Hermes Agent](https://hermes-agent.nousresearch.com/docs)（Nous Research）は入っていません。ワークスペースの利用者が、自分のターミナルで入れてログインします。API キーは使いません。

| 使うサブスクリプション | Hermes での選び方 | ログインする相手 |
|---|---|---|
| Claude（Pro、Max など） | プラグイン `claude-subscription-directsdk`（表示名「Claude Subscription DirectSDK (Experimental)」） | **Claude Code CLI**（`claude auth login`）。Hermes は Claude の認証情報を持たず、推論のたびに `claude` を起動する |
| ChatGPT（Plus、Pro、Team など）の Codex | プロバイダー `openai-codex`（表示名「ChatGPT or Codex Subscription」） | **Hermes 自身**（`hermes auth add openai-codex`）。Codex CLI は不要 |

どちらも、ログインしないと Hermes は応答しません。手順は、code-server のメニューの「ターミナル」→「新しいターミナル」で開いたターミナルで行います。

> **Note**
> 確認した版：Hermes Agent v0.23.6、プラグイン `claude-subscription-directsdk` 0.5.0、Claude Code 2.1.325（2026-12-05）。画面の表示は版によって変わることがあります。

### 1. Hermes を入れる（初回だけ）

```sh
curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash -s -- --non-interactive --skip-browser --skip-computer-use
source ~/.bashrc
hermes --version
```

- 本体は `~/.hermes/hermes-agent/`、設定とログイン情報は `~/.hermes/`、コマンドは `~/.local/bin/hermes` に入ります。どれもホームの下なので、ワークスペースを再起動しても残ります。
- `--non-interactive` は、インストーラーの対話の設定を飛ばします。プロバイダーは下の 2、3 で選びます。

### 2. Claude のサブスクリプションで使う

#### 2.1 Claude Code CLI があることを確かめる

このプラグインには、**Claude Code CLI（`claude`）のインストールとログインが必要** です。Claude Code の VS Code 拡張機能だけでは足りません（拡張機能に同梱の `claude` は拡張機能のフォルダの中にあり、プラグインはそこを探さないため）。

Claude Code CLI は、このテンプレートが入れます。ワークスペースを起動するたびに、起動スクリプト「Claude Code CLI / Kiro CLI / Node.js / Python / tmux / Guide」が、無ければ公式のインストーラーで `~/.local/bin/claude` に入れます（ネイティブ版、自動で更新される）。そのため、通常は利用者が入れる必要はありません。

```sh
command -v claude       # /home/coder/.local/bin/claude と表示されること
```

何も表示されないときは、起動スクリプトがまだ終わっていないか、インストールに失敗しています。ワークスペースの画面で起動スクリプトのログを確かめ、終わっていれば、テンプレートと同じ公式のインストーラーで入れます。

```sh
curl -fsSL https://claude.ai/install.sh | bash
```

- プラグインの README には `npm install -g @anthropic-ai/claude-code` とありますが、**このテンプレートでは npm で入れないでください。** npm のグローバルのインストール先が `~/.local` なので、ネイティブ版の `~/.local/bin/claude` を npm の版で上書きしてしまいます。プラグインは `~/.local/bin` のネイティブ版をそのまま見つけます。

#### 2.2 Claude Code CLI にログインする

```sh
claude --version        # Sonnet 5.5 は 2.1.284 以上、Opus 5.5 は 2.1.280 以上、Haiku 5.5 は 2.1.293 以上
claude auth status      # ログイン済みか確かめる
claude auth login       # 未ログインのとき
```

`claude auth login` では、次のように操作します。

1. ログインの方法を聞かれたら、**Claude のアカウント（サブスクリプション）** を選びます（Anthropic Console の API キーではありません）。
2. 表示された URL を PC のブラウザで開き、自分の Claude のアカウントでログインして許可します。
3. ブラウザに表示されたコードをコピーし、ターミナルに貼り付けて Enter を押します。

最後に `claude auth status` で、ログイン済みであることと、プランを確かめます。古い版のときは `claude update` で更新します。

- ログイン情報は `~/.claude/.credentials.json` に保存され、Claude Code の VS Code 拡張機能と共通です。拡張機能でサインイン済みなら、`claude auth status` がログイン済みと表示することがあります。
- 環境変数 `ANTHROPIC_BASE_URL` や、Bedrock、Vertex、Foundry に切り替える変数を設定していると、プラグインは推論を断ります。このテンプレートは設定していません。

#### 2.3 プラグインを入れて選ぶ

```sh
hermes plugins install claude-subscription-directsdk --yes-deps
hermes model
```

1. `hermes model` の一覧で **Claude Subscription DirectSDK (Experimental)** を選びます。
2. `claude` が見つかり、ログイン済みであることが表示されます。未ログインと表示されたら 2.1、2.2 に戻ります。
3. モデルを選びます（`sonnet` が速さと品質のバランスがよい。`opus`、`haiku`、`fable` も選べる）。

- `hermes model` の一覧にある **「Anthropic」は選ばないでください。** Anthropic の API キーか、Claude Code のログイン情報を Hermes が直接使う経路で、サブスクリプションの範囲では使えません（Hermes の文書では Max と追加の利用クレジットが前提）。
- インストールの最後に「Plugin installed but not enabled.」と出ても、`enable` は不要です（モデルのプロバイダーのプラグインは自動で読み込まれる）。

`hermes` で会話を始めます。1 回だけ試すときは `hermes --provider claude-subscription-directsdk-experimental -m sonnet` でも使えます。

### 3. ChatGPT（Codex）のサブスクリプションで使う

Codex CLI のインストールとログインは不要です。Hermes が自分で ChatGPT にログインし、ログイン情報を `~/.hermes/auth.json` に保存します。

```sh
hermes auth add openai-codex --no-browser
```

1. ターミナルに URL（`https://auth.openai.com/codex/device`）とコードが表示されます。ターミナルは閉じずに待ちます。
2. URL を PC のブラウザで開き、コードを入力します。
3. ChatGPT のアカウントでログインし、使うワークスペース（個人、または Team など）を選んで許可します。
4. ターミナルに完了が表示されたら成功です。`hermes auth status openai-codex` で確かめます。

「Codex CLI のログインを取り込むか」と聞かれたら、**取り込まない** を選びます。更新用のトークンは使うたびに入れ替わるので、Codex CLI と同じログインを共有すると、先に更新した側がもう一方を無効にします。

その後、`hermes model` で **ChatGPT or Codex Subscription** を選ぶか、会話の中で `/model` で切り替えます。`hermes model` でこのプロバイダーを選んだときに、まだログインしていなければ、同じ手順のログインが始まります。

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

### 4. 注意

- **自分のアカウントだけでログインしてください。** ログイン情報（`~/.claude/.credentials.json`、`~/.hermes/auth.json`）はワークスペースのホームに保存されます。ほかの人とアカウントやログインを共有することは、各社の規約で認められていません。
- **利用枠**：Claude のプラグインは、公式の Claude Code CLI を通して、サブスクリプションの Agent SDK の利用枠を使います。Anthropic は、サブスクリプションの上限は通常の個人の利用を前提にしているとしています（[Claude Code の Legal and compliance](https://code.claude.com/docs/en/legal-and-compliance)）。Hermes はシステムプロンプトとツールの定義を毎回送るので、対話型の Claude Code より早く枠を使います。ChatGPT は、プランの Codex の利用枠を使います（会話の中の `/usage` で確かめられます）。
- **追加の料金**：アカウントで追加の利用（extra usage、利用クレジット）を有効にしていると、枠を超えた分が課金されることがあります。避けたいときは、各サービスのアカウントの設定で無効にしておきます。Hermes が表示する金額は API の定価に換算した目安で、請求額ではありません。
- **組織の契約**（Claude Team、ChatGPT Team など）でログインすると、Hermes の依頼はその組織の契約で処理され、管理者から利用状況が見える可能性があります。組織の規程で認められていることを確かめてから使ってください。
- **ログアウト**：`claude auth logout`（VS Code の拡張機能もログアウトされます）、`hermes auth logout openai-codex`。ワークスペースを削除すると、ホームのログイン情報も消えます。
- **ログインが切れたとき**：Claude は `claude auth login`、ChatGPT は `hermes auth add openai-codex` をやり直します。
