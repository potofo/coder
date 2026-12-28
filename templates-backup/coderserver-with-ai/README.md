---
display_name: Docker コンテナ（code-server と AI ツール）
description: Docker コンテナを Coder のワークスペースとして作る。code-server、Claude Code、Kiro、Grok、Antigravity、ワークスペース専用の Docker 入り
icon: ../../../site/static/icon/docker.png
maintainer_github: coder
verified: true
tags: [docker, container]
---

# Docker コンテナのワークスペース（code-server と AI ツール）

Docker コンテナを [Coder のワークスペース](https://coder.com/docs/user-guides/workspace-management) として作るテンプレートです。Coder の公式の例（Docker Containers）を元に、日本語の code-server、AI のツール、ワークスペース専用の Docker を足しています。Coder 上の名前は `coder-server` です。変数、パラメーター、Coder への反映の手順は [`../README.md`](../README.md) の「coderserver-with-ai」の節にあります。

## ワークスペースに入っているもの

| 種類 | 内容 |
|---|---|
| エディター | code-server（日本語の言語パック、Claude Code と Kiro for VS Code の拡張機能）。VS Code Desktop から接続したときも、Claude Code の拡張機能を入れる |
| AI のツール | Claude Code CLI（`claude`）、Kiro CLI（`kiro-cli`）、Grok CLI（`grok`）、Antigravity CLI（`agy`。Gemini CLI の後継）、tmux（`claude-tmux` で、接続を切っても Claude Code CLI を動かし続けられる） |
| tmux のボタン | ワークスペースの画面の「tmux」で、ブラウザのターミナルから tmux のセッション `main` に接続する（なければ作る）。タブを閉じても処理は続く |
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
