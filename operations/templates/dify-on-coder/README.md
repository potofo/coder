# Dify on Coder

Coderから利用者ごとにUbuntuワークスペースを払い出し、その中で各自のDifyを動かす。モデルはワークスペース内で動かさず、各自のAzure API Management（APIM）経由で呼び出す。

**ステータス：フェーズ 1（素の Dify を 1 人分起動）を 2026-12-05 に実施し、合格。2026-12-05 に `*.coder.<公開ドメイン>` を開通し、ワークスペースの画面の「Dify」ボタンで開けるようになった。フェーズ 2（SSO モジュール）も 2026-12-05 に実施し、合格：「Dify」ボタンで、持ち主のアカウントにサインインした状態で開く（[phase2-手順書_実行結果.md](phase2-手順書_実行結果.md)）。フェーズ 3（ベクトルストアを Elasticsearch と kuromoji に変更）も 2026-12-05 に実施し、合格：新しいワークスペースは Elasticsearch を使い、日本語の全文検索で活用形や全角を吸収する（[phase3-手順書_実行結果.md](phase3-手順書_実行結果.md)）。** 計画は [plan.md](plan.md)、結果は [phase1-手順書_実行結果.md](phase1-手順書_実行結果.md)。

## 全体構成

![共有Coderホスト上で、利用者AとBがそれぞれ専用のUbuntu、Dify、永続データ領域、APIMを使う構成図](docs/images/architecture.svg)

利用者はCoderから自分のDifyを開く。共有するのはCoderホストで、Dify本体・保存データ・モデルAPIの接続先は利用者ごとに分ける。

## 会話で確認した前提

- CoderはUbuntuを仮想マシンではなくコンテナとして払い出す。複数人が同時に、各自のDifyを利用したい。
- Difyは公式Docker Composeを使う。1.20.0の既定プロファイルでは16サービス（常駐15と、初回に終了する`init_permissions`）。
- Coderホストのメモリは62 GiB、16コア（2026-12-05に確認）。Dify 1人分は、dind全体で起動直後約3.2 GiB、イメージ11.2 GB。
- モデルはローカルで動かさず、利用者ごとに払い出されたAzure API Management（APIM）のAPIを呼ぶ。サブスクリプションキーは使わず、期限付きBearerアクセストークンで認証する。
- CoderへのログインにはすでにOAuth 2.0を利用している。

## 構成案

1. **ワークスペースごとにDifyを分離する。** Ubuntuコンテナごとに専用のDockerエンジンを動かし、その中でDifyをCompose起動する。Docker in Dockerの実行方式は要検証。ホストのDockerソケットをワークスペースには渡さず、Sysboxはホストが対応している場合の候補とする。[6]
2. **データと公開範囲を分離する。** データベースやアップロード済みデータなどをワークスペースごとの永続領域に置く。Difyの画面はCoder経由で当該利用者のみに公開し、ホストに直接公開しない。停止・再起動後のデータ保持と、ワークスペース削除時の扱いは別々に確認する。
3. **認証をDifyから分離する。** `Dify → ワークスペース内の認証プロキシ → 利用者専用のAPIM API` を候補とする。Difyは固定のプロキシURLを呼び、プロキシはAPIM用のアクセストークンを期限に応じて取得・更新し、Bearer認証で転送する。APIMがOpenAI互換なら、Dify側はOpenAI API Compatibleプロバイダーを接続候補にする。[5]

## OAuth連携で確認すること

![Difyは内部の認証プロキシを呼び、プロキシがAPIM用トークンを取得して本人専用のAPIMへ転送する](docs/images/token-flow.svg)

図の実線はモデル呼び出し、破線はトークンの取得・更新を表す。Difyの設定に短命トークンを直接入力し続ける運用は避ける。

- 引き継ぎたいのは**本人の認証**であって、Coderのログイン用トークンそのものではない。APIM向けには、APIMの認証設定が受け付ける発行元・宛先（audience）・権限を持つアクセストークンが必要。[4]
- CoderのExternal Authを使って、本人にAPIM向けの権限を認可してもらう案を検証する。別途の同意が必要か、目的の宛先・スコープを指定できるか、失効後に無人で再取得できるかは、認証基盤の設定次第。いずれも未確認。[3][4]
- トークンを共通テンプレートやログに含めない。認証プロキシはDifyから到達できる内部経路に限定し、転送先は当該利用者向けのAPIMに固定する。

## 検証の順番

- [x] **1人分を起動する。** CoderからUbuntuとDifyを起動し、対象サービスが動作すること、画面を本人だけが開けること、停止・再起動後もデータが残ることを確認する。（2026-12-05。画面はport-forward経由の到達制限とAPIで確認。Coder Appは公開方式の決定後）
- [ ] **認証を通す。** 本人向けAPIMでモデル呼び出しに成功すること、期限切れ後に手作業なしで再取得できること、別ユーザーのAPIを使えないことを確認する。
- [ ] **2人分で容量を測る。** 同時起動に加え、文書取り込みとワークフローを同時実行し、ホストと各ワークスペースのピークメモリ、CPU、異常終了の有無を記録する。Dify公式の最低要件はメモリ4 GiBだが、専用環境を何人分載せられるかは実測で決める。余裕があれば3人目を検証する。[2]

## Sources

[2] https://github.com/langgenius/dify — Dify: 公式リポジトリとクイックスタート
[3] https://coder.com/docs/admin/external-auth — Coder: External authentication
[4] https://learn.microsoft.com/en-us/azure/api-management/authentication-authorization-overview — Microsoft Learn: API Management の認証と認可
[5] https://github.com/langgenius/dify-official-plugins/blob/main/models/openai_api_compatible/README.md — Dify: OpenAI API Compatible プラグイン
[6] https://coder.com/docs/admin/templates/extending-templates/docker-in-workspaces — Coder: Docker in workspaces（Sysbox）
