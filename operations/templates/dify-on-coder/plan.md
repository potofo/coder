# Dify on Coder 実装計画

[構成案（README）](README.md) と [フィジビリティ調査](research/feasibility.md) を前提に、次の 3 段階で検証と実装を進める。

1. **フェーズ 1：素の Dify（最新リリース）を Coder のテンプレートで動かす。** Dify は改造しない。
2. **フェーズ 2：SSO モジュールを差し込む。** Coder のログイン（Entra ID の OIDC）で得た JWT の UPN を引き継ぎ、Dify へのサインインを追加の入力なしで済ませる。
3. **フェーズ 3：Dify のデータストアを Weaviate から Elasticsearch（日本語向け、kuromoji）に変える。** 日本語の文書の全文検索とハイブリッド検索で、形態素解析を効かせる。

APIM 連携（README の「認証プロキシ」）と 2 人分の容量測定は、この計画の後に行う。

**ステータス：フェーズ 1 から 3 を 2026-12-05 に実施し、合格。APIM 連携と 2 人分の容量測定は未着手。**

2026-12-12：検証用のワークスペースを整理した。`dify-p2`（フェーズ 2、Weaviate）は削除し、`dify-p3`（フェーズ 3、Elasticsearch）は `dify` に名前を変えて使い続けている（データは引き継いだ）。手順書と記録は、当時の名前（`dify-p1`、`dify-p2`、`dify-p3`）のまま。

## 前提（2026-12-05 時点で確認したこと）

| 項目 | 内容 | 根拠 |
|---|---|---|
| ホスト | メモリ 62 GiB（空き約 43 GiB）、16 コア。README の「約 16 GB」は見込みで、実機はこれより大きい | `free -g`、`nproc` |
| Coder のログイン | Entra ID の OIDC だけ。スコープは `openid,profile,email,offline_access` | [`compose.override.yaml`](../../../compose.override.yaml) |
| ワイルドカード URL | 未設定（`CODER_WILDCARD_ACCESS_URL` なし）。サブドメイン型の Coder App は使えず、使えるのはパス型だけ | [`coder-public_handoff.md`](../../coder/coder-public_handoff.md) |
| ワークスペース内の Docker | 既存テンプレート `coderserver-with-ai` は、特権の `docker:dind` サイドカーをワークスペースのネットワーク名前空間で動かしている。ホストの Docker ソケットは渡さない | [`templates-backup/coderserver-with-ai/main.tf`](../../../templates-backup/coderserver-with-ai/main.tf) |
| App プロキシ | Coder は App へのリクエストに利用者を示すヘッダーを付けない。`share = "owner"` で入口を本人に限定できるだけ | `coderd/workspaceapps/` |
| App プロキシが取り除く Coder のトークン | Cookie は以前から取り除く。`Coder-Session-Token` ヘッダーと `coder_session_token` クエリパラメーターも、coder/coder#31633 から取り除く（破壊的変更）。`Authorization` ヘッダーと `access_token` は引き続き App に届く。稼働中の v2.39.1 には未収録で、v2.40.0 には収録済み。v2.39 系へは `release/2.39` に 2026-12-03 にバックポート済み（未リリース） | coder/coder#31633、`git merge-base` で確認 |
| テンプレートで使える本人情報 | `data.coder_workspace_owner` の `email`、`name`、`oidc_access_token`（ビルド時の Entra のアクセストークン）、`session_token`（ビルドごとに発行される本人の Coder トークン） | `provisioner/terraform/provision.go` |
| Coder が保存している OIDC クレーム | `GET /api/v2/users/oidc-claims` が、本人のトークンで、ログイン時の ID トークンと userinfo のクレームを返す | `coderd/users.go` の `userOIDCClaims` |
| Dify CE の SSO | 既存のログインとセッション発行を差し替える公開の拡張点はない。公式 SSO は Enterprise 版だけ | [feasibility.md §1](research/feasibility.md) |

## 成果物の置き場所

| 場所 | 内容 |
|---|---|
| `templates-backup/dify-on-coder/src/` | テンプレートのマスタ（`main.tf`、`.terraform.lock.hcl`）。`templates-backup/coderserver-with-ai/` と同じ扱いにする。2026-12-05 に `templates/dify-on-coder/` の直下から `src/` に移し、2026-12-10 にフォルダの名前を `templates/` から `templates-backup/` に変えた。フェーズ 1 から 3 の手順書と記録は移す前の場所で書いているので、`templates-backup/dify-on-coder/src/` に読み替える |
| `templates-backup/dify-on-coder/src/sso/` | フェーズ 2 の SSO モジュール（ゲートウェイの設定とコード） |
| `templates-backup/dify-on-coder/dist/` | 配布用の zip（画面から読み込む zip と、別のマシンへ持ち運ぶ zip）。`src/` から作る |
| `secrets.example/dify-on-coder.variables.yaml` | テンプレート変数の見本。実値は `secrets/`（Git の対象外） |
| `operations/templates/dify-on-coder/` | この計画、検証記録（`results/phase1.md`、`results/phase2.md`）、README の更新 |
| `templates-backup/README.md` | テンプレート一覧に `dify-on-coder` を追記 |

Coder 上のテンプレート名は `dify` とする。既存の `docker` テンプレートとそのワークスペースには手を入れない。

## 判断が必要な点

実装中に決める。先に決めてもらえれば、その方針で進める。

| # | 論点 | 選択肢 | 推奨 |
|---|---|---|---|
| D1 | Dify の画面の公開方式 | A1-a、A1-b、A2、B、C の 5 案。各案の内容、必要なもの、選び方の目安は [Coder ワイルドカード URL 手順書](../../coder/coderワイルドカードURL手順書.md) の §1.5 | **A1-a に決定し、実施済み（2026-12-05）**：`*.coder.<公開ドメイン>` を別の CloudFront 配信で公開する。会社などの環境でワイルドカード証明書を発行できない場合は、§1.5 の目安で A2 か C を選ぶ |
| D2 | SSO モジュールの方式 | A：Dify を改造せず、ゲートウェイが Dify のログイン API を代行する。B：Dify の API をフォークし、信頼するヘッダーでセッションを発行するエンドポイントを足す。C：Dify の OAuth ログインに Entra の OIDC プロバイダーを足す | **A に決定し、実施済み（2026-12-05）**。SSO モジュール（`templates-backup/dify-on-coder/sso/`）として実装し、Dify は改造していない。UPN の取り出しは U1（アクセストークンのクレーム）。結果は [phase2-手順書_実行結果.md](phase2-手順書_実行結果.md) |
| D3 | 管理者が他人の Dify に入れることの扱い | Coder の Owner はほかの人のワークスペースの App も開ける。SSO を入れると、開いた Owner がその人の Dify アカウントとしてサインインされる | フェーズ 2 で実際の挙動を確かめ、`CODER_DISABLE_OWNER_WORKSPACE_ACCESS` を使うか、Coder の OAuth2 プロバイダーでゲートウェイが開いた人を確かめるか（フェーズ 2 の「#31633 との関係」）を決める。**2026-12-05：受け入れる**（Owner は管理者として信頼する。今の利用者は Owner 自身だけ。利用者が増えるときに見直す） |

## フェーズ 1：素の Dify をテンプレートで動かす

実装手順は [phase1-手順書.md](phase1-手順書.md)。

### 構成

```
ブラウザ ── Coder（App, share = "owner"）── ワークスペース（Ubuntu コンテナ）
                                               └ localhost:8080 ── Dify の nginx
                                                                    └ api / worker / web / db / redis /
                                                                      sandbox / plugin_daemon / ベクトル DB …
                                               （Dify のコンテナはワークスペース専用の dockerd で動く）
```

- `coderserver-with-ai` の土台（ホームのボリューム、`docker:dind` サイドカー、ソケットのボリューム、ラベル）を流用し、code-server や Claude Code などの開発用ツールは載せない。
- Dify は公式の `docker/` ディレクトリ（`docker-compose.yaml` と `.env.example`）をそのまま使う。リリースタグは実装時の最新を確認して固定し、変数 `dify_version` にする（調査時点の最新は 1.20.0）。`main` や `latest` タグは追わない。
- Dify の nginx の公開ポートは `EXPOSE_NGINX_PORT=8080`、`EXPOSE_NGINX_SSL_PORT` は無効にする。dind はワークスペースのネットワーク名前空間を共有するので、`localhost:8080` が Coder エージェントから見える。そのほかのポート公開（プラグインのデバッグ用の 5003 など）は外す。

### 永続化

| データ | 置き場所 | 残る範囲 |
|---|---|---|
| Dify の compose 一式、`.env`、`volumes/`（DB、ベクトル DB、アップロード、プラグイン） | `~/dify`（ホームのボリューム） | 停止、再起動、テンプレートの更新 |
| Dify の `SECRET_KEY` と DB のパスワード | 初回起動時に生成し、`~/dify/.env` に書く（0600） | 同上。テンプレートやログには出さない |
| Docker のイメージ | dind のボリューム（`/var/lib/docker`） | 同上。再起動のたびに pull しない |

ワークスペースを削除すると、両方のボリュームが消える（既存テンプレートと同じく `ignore_changes = all` で属性変更による作り直しだけを防ぐ）。削除時にバックアップを残すかは、フェーズ 1 の後に決める。

### 起動処理

`coder_script`（`run_on_start = true`）で次を行う。各手順はやり直しても結果が変わらないように書く。

1. `/run/dind/docker.sock` が応答するまで待つ。
2. `~/dify` がなければ、固定したタグの `docker/` を取得し、`.env.example` から `.env` を作って秘匿値を生成する。タグが変わっていれば、`.env` の差分を記録し、上書きはしない（アップグレード手順はフェーズ 1 の範囲外。記録だけ残す）。
3. `docker compose up -d` を実行し、`http://localhost:8080/console/api/setup` が応答するまで待つ。
4. ログはワークスペースの `~/dify/startup.log` に出し、秘匿値を含めない。

### 公開方式（D1）

パス型の App には、Dify では次の問題がある。

- **Dify の Web がルートで動く前提。** 画面と API は `/apps`、`/console/api` などの絶対パスを使う。サブパスで動かすには、Web のベースパスを指定して Next.js をビルドし直す必要がある見込み（実装時にソースで確認する）。
- **Coder のダッシュボードと同じオリジンになる。** パス型の App は Coder と同じオリジンで動くので、Dify の画面のスクリプトが利用者の権限で Coder の API を呼べる。Coder の文書もパス型の App を XSS の点で危険としている。
- **Cookie の衝突。** Dify のログイン用 Cookie が Coder のドメインの `/` に置かれ、同じ人が Dify のワークスペースを 2 つ持つと衝突する。

そのため推奨は A（ワイルドカード URL）。変更範囲は、ワイルドカードの DNS と証明書、CloudFront の代替ドメイン、Lightsail の nginx の `server_name`、`CODER_WILDCARD_ACCESS_URL`。前段の変更なので、手順書を別に作ってから行う。

決まるまでは C（`coder port-forward <ws> --tcp 8080:8080`）で Dify 自体の動作を検証し、App の検証は D1 が決まってから行う。

### 手順

- [x] 1-1 Dify の最新リリースタグを確認し、`docker compose config --services` で既定プロファイルのサービス一覧を記録する。
- [x] 1-2 `templates-backup/dify-on-coder/main.tf` を作る（ワークスペース、dind、ボリューム、起動スクリプト、メタデータ）。`terraform validate` を Coder のコンテナで通す。
- [x] 1-3 `coder templates push dify` で載せ、検証用ワークスペースを作る（手順書では持ち主を `potofo` にした）。
- [x] 1-4 `coder port-forward` で Dify を開き、初回セットアップ（管理者の作成）、モデルなしでのアプリ作成、ナレッジへの文書アップロード（埋め込みなしで保存できる範囲）を行う。
- [x] 1-5 ワークスペースの停止と起動、テンプレートの版の更新の後に、管理者アカウント、アプリ、アップロードした文書が残ることを確かめる。
- [x] 1-6 D1 に沿って `coder_app`（`share = "owner"`、ヘルスチェック付き）を加え、本人だけが開けること、別ユーザーと未ログインでは開けないことを確かめる。（2026-12-05。[Coder ワイルドカード URL 手順書](../../coder/coderワイルドカードURL手順書.md) の手順 8 で実施）
- [x] 1-7 ワークスペース 1 つ分のメモリと CPU（起動直後と、アプリ実行中）、コールドスタートの時間を記録する。
- [x] 1-8 結果を [phase1-手順書_実行結果.md](phase1-手順書_実行結果.md) に記録し、README の「検証の順番」と前提（ホストの容量）を更新する。

### フェーズ 1 の合格条件

1. Coder の画面からワークスペースを作ると、手作業なしで Dify が起動し、初回セットアップの画面まで進む。
2. 1-5 の後もデータが残る。
3. Dify の画面へ、本人以外と未ログインの利用者が到達できない。ホストにも LAN にも Dify のポートが出ていない。
4. Sandbox（コード実行ノード）と plugin_daemon が dind の中で正常に動く。

## フェーズ 2：SSO モジュールを差し込む

実装手順は [phase2-手順書.md](phase2-手順書.md)。SSO の部分は、持ち運べるモジュール（`templates-backup/dify-on-coder/sso/`）にまとめる。

### 目指す動作

1. 利用者が Entra でサインインして Coder に入る（いまと同じ）。
2. ワークスペースの「Dify」を開くと、Dify のログイン画面を出さずに、UPN を Email とする本人の Dify アカウントでサインインした状態になる。
3. Dify 側のアカウントの Email が UPN と一致する。別の UPN でサインインした状態にはならない。

### UPN をどこから取るか

Coder の App プロキシは利用者の情報を渡さず、Coder のトークンも取り除く（下の「#31633 との関係」）ので、リクエストごとに JWT やトークンを受け取ることはできない。そこで、**ワークスペースの持ち主の UPN をビルド時に確定**し、`share = "owner"` で入口を持ち主に限定することで、「App を開いた人 = その UPN の人」とする。

| 候補 | 方法 | 注意 |
|---|---|---|
| U1 | Terraform で `oidc_access_token`（JWT）のペイロードをデコードし、`upn`（なければ `preferred_username`）を取る | Entra の Graph 向けアクセストークンは、受け取った側で署名を検証できない。Coder サーバーから内部の経路で受け取った値として扱う |
| U2 | Terraform の `http` データソースで、`session_token` を使って `GET /api/v2/users/oidc-claims` を呼び、ID トークンのクレームから取る | ID トークンは Coder がログイン時に署名を検証済み。プロビジョナーから Coder の URL に届くこと、`http` プロバイダーを使えることを確認する |
| U3 | `data.coder_workspace_owner.me.email` を使う | Entra の `email` と UPN が一致しない利用者がいる（テナントのメールのドメインが複数ある） |

推奨は **U2、取れなければ U1**。U3 はどちらも使えない場合の最後の手段とする。Entra の v2 の ID トークンには `upn` が既定で入らないので、2-1 で実際のクレームを確認し、必要ならアプリ `potofo-coder` のオプション要求に `upn` を加える（加えた後は再ログインが要る）。

`session_token` はワークスペースのコンテナに渡さない。Terraform の中だけで使う。

### #31633 との関係

coder/coder#31633 は、App プロキシが Coder のセッショントークン（`Coder-Session-Token` ヘッダーと `coder_session_token` クエリパラメーター）を App に渡さなくなる変更。**この計画には影響しない。** 計画はもともと、App 経由で Coder のトークンを受け取る前提にしていない。

| 計画の箇所 | 関係 |
|---|---|
| フェーズ 1 | Dify は Coder のトークンを使わない。App と `coder port-forward` は入口の認証だけに使う |
| UPN の取得（U1、U2） | Terraform の中で、ビルド時に取得する。App プロキシを通らない |
| ブラウザから Dify を開く経路 | Coder のトークンは Cookie で送られ、以前から取り除かれている |
| Dify 自身の認証 | Dify の API キーなどは `Authorization` ヘッダーで送る。このヘッダーは引き続き届く |

この変更が入ると、CLI や IDE 拡張から Dify の URL を開いても、Coder のトークンが Dify やゲートウェイに漏れなくなる。ゲートウェイは、リクエストに Coder のトークンが付いていても使わない。

#31633 は、App から訪問者として Coder の API を呼ぶ手段に、Coder の OAuth2 プロバイダーを挙げている。これを使えば、ゲートウェイがリクエストのたびに開いた人を確かめられるので、D3 の対処の候補になる。設定は `CODER_OAUTH2_PROVIDER_ENABLE`（既定はオフ）。稼働中の版で使えるかと、使うのに有償プランが要るかは未確認（2-7）。

### SSO モジュールの方式（D2）

ワークスペースの中で、Dify の nginx の手前に小さなゲートウェイ（`dify-sso`）を置き、Coder App はゲートウェイを向く。

```
Coder App ── dify-sso（localhost:8080）── Dify の nginx（dind の中、localhost:8081）
               ├ /sso/login：本人のセッションを発行して /apps へ
               ├ /signin：/sso/login に転送
               └ それ以外：そのまま転送
```

| 方式 | セッションの発行方法 | 利点 | 欠点 |
|---|---|---|---|
| **A：ログイン代行（無改造）** | 初回起動時、UPN を Email とする管理者を Dify のセットアップ API で作り、ランダムなパスワードをワークスペースだけに保存する。`/sso/login` でゲートウェイがそのパスワードで Dify のログイン API を呼び、返った Cookie をブラウザに渡す | Dify を改造しない。アップグレードの負担が小さい | ログイン API の形（パスワードの送り方、CSRF、Cookie の属性）が版で変わると壊れる。パスワードによるログインが残る |
| B：信頼ヘッダー（フォーク） | Dify の API に、ゲートウェイだけが知る共有秘密と UPN のヘッダーを受けてセッションを発行するエンドポイントを足す | Dify 内部の正式なセッション発行を使える。パスワードが要らない | Dify のフォークと版ごとの回帰試験が要る |
| C：Dify に OIDC プロバイダーを追加（フォーク） | Dify の OAuth ログインに Entra を足し、Entra のセッションで SSO する | IdP で本人を確かめられる | Entra のリダイレクト URI がワークスペースの数だけ要る（ワイルドカード不可）。フォークも要る |

A を先に試し、ログイン API の都合で成立しない、またはパスワードログインを残せないと判断したら B に切り替える。C は採らない。

### 守ること

- ゲートウェイは、`/sso/login` で、ビルド時に確定した UPN のアカウントにしかサインインさせない。UPN をリクエストから受け付けない。
- ゲートウェイが Dify の手前の唯一の入口になるよう、Dify の nginx は dind の中の `localhost` だけで待ち受ける。
- 自動作成したアカウントのパスワード（方式 A）と共有秘密（方式 B）は `~/dify-sso/`（0600）に置き、テンプレート、ログ、Coder のパラメーターに出さない。
- Dify のサインアウトの後に、意図せず再サインインされるループにならないこと（サインアウト後はゲートウェイの案内画面に止める）。
- ライセンス：Enterprise の有償機能を解除するものではないことを確認する（[feasibility.md §1](research/feasibility.md) の「ライセンスは技術可否と別に確認」）。

### 手順

- [x] 2-1 本人のトークンで `GET /api/v2/users/oidc-claims` を呼び、`upn`、`preferred_username`、`email` の有無と値を記録する。`oidc_access_token` のペイロードも同様に確認する。必要なら Entra に `upn` のオプション要求を加える。
- [x] 2-2 U2（だめなら U1）で UPN を取り出し、ワークスペースの環境変数 `DIFY_SSO_UPN` に渡すところまでをテンプレートに実装する。
- [x] 2-3 フェーズ 1 で固定した版の Dify のソースで、セットアップ API とログイン API の入出力（パスワードの形式、Cookie の名前と属性、CSRF トークン）を確認し、記録する。
- [x] 2-4 起動処理に、UPN を Email とする管理者の自動作成を加える（初回だけ。既存の管理者がいるワークスペースは作り直さない）。
- [x] 2-5 `dify-sso`（方式 A）を実装する。言語とイメージは、ワークスペースに追加の言語処理系を入れずに済むもの（nginx と小さな Go か Python のプログラム、または OpenResty）から、2-3 の結果に合わせて選ぶ。
- [x] 2-6 下の合格条件を確かめる。成立しなければ方式 B に切り替え、2-5 からやり直す。
- [x] 2-7 D3（Owner が他人の App を開いた場合）の挙動を確かめ、対処を決める。Coder の OAuth2 プロバイダーを使う案は、その時点の Coder の版で使えるか、有償プランが要るかを先に確かめる。
- [x] 2-8 結果を `results/phase2.md` に記録し、README と feasibility.md の SSO の記述を更新する。

### フェーズ 2 の合格条件

1. 新しいブラウザで Coder に Entra でサインインし、Dify の App を開くと、追加の入力なしで Dify のコンソールに入れる。Dify の「アカウント」画面の Email が本人の UPN と一致する。
2. Dify の Cookie を消しても、App を開き直せば再びサインインされる。Dify でサインアウトした後は、再サインインのループにならない。
3. 別ユーザーと未ログインの利用者は、`/sso/login` を含め Dify に到達できない。
4. 自動作成のパスワードや共有秘密が、テンプレート、Coder のビルドログ、ワークスペースの起動ログに出ていない。
5. Entra でアカウントを無効にした利用者は、Coder のセッションが切れた時点で Dify にも入れなくなる。

## フェーズ 3：データストアを Elasticsearch（日本語、kuromoji）に変える

実装手順は [phase3-手順書.md](phase3-手順書.md)。D4 から D6 は、手順書の §1.2 のとおり決めて進める（D4 は運用者が手順の中で埋め込み API を用意する）。

### 目指す動作

1. 新しいワークスペースの Dify は、ナレッジのベクトルストアに Weaviate ではなく Elasticsearch を使う。
2. Elasticsearch には日本語の解析器（kuromoji の形態素解析と ICU の正規化）が入り、ナレッジの本文はその解析器で索引される。日本語の全文検索とハイブリッド検索で、語の活用（「走った」と「走る」）や表記の揺れ（全角と半角）を吸収してヒットする。
3. Elasticsearch のポートはワークスペースの外に出ず、パスワードはワークスペースごとに生成する。
4. ワークスペースの停止と起動、テンプレートの更新の後も、索引が残る。

### 前提（2026-12-05 に Dify 1.20.0 のソースとホストで確認）

| 項目 | 内容 | 根拠 |
|---|---|---|
| 公式の対応 | `VECTOR_STORE=elasticsearch-ja` と、Compose のプロファイル `elasticsearch-ja` が標準で用意されている。プロファイルで起動するのは `elasticsearch` だけ（Kibana は `elasticsearch` のプロファイルだけで起動し、`-ja` では起動しない） | `docker/docker-compose.yaml`、`envs/vectorstores/elasticsearch-ja.defaults` |
| 版とイメージ | `docker.elastic.co/elasticsearch/elasticsearch:8.14.3`。単一ノード、セキュリティ有効（ユーザー `elastic`）、HTTP の TLS なし | 同上 |
| 日本語の解析器 | コンテナの起動時に、エントリポイントが `analysis-icu` と `analysis-kuromoji` のプラグインを入れる（入っていなければ。インターネットに出る）。索引は `ja_analyzer`（文字の正規化 `icu_normalizer`、`kuromoji_iteration_mark`、トークナイザー `kuromoji_tokenizer`、フィルター `kuromoji_baseform`、`kuromoji_part_of_speech`、`kuromoji_number`、`kuromoji_stemmer` など）で、本文の索引と検索の両方に使う | `docker/elasticsearch/docker-entrypoint.sh`、`api/providers/vdb/vdb-elasticsearch/.../elasticsearch_ja_vector.py` |
| メモリ | Compose で上限 2 GiB（`deploy.resources.limits.memory: 2g`）。Weaviate（待機中 40 MiB）より大幅に増える | `docker-compose.yaml`、[リソースのレポート](reports/dify-p2_リソース使用量_2026-12-05.md) |
| 公開ポート | 既定で `9200` を公開する（`${ELASTICSEARCH_PORT:-9200}:9200`）。ワークスペースの名前空間で `0.0.0.0` に出るので、テンプレートの上書きで外す必要がある（フェーズ 1 の plugin_daemon の 5003 と同じ扱い） | `docker-compose.yaml` |
| パスワード | 既定は `elastic`（`ELASTICSEARCH_PASSWORD`）。ワークスペースごとに生成して `.env` に書く必要がある | `envs/vectorstores/elasticsearch.defaults` |
| ホストのカーネル | Elasticsearch は `vm.max_map_count` 262144 以上を求める。このホストは 1048576 で満たしている（dind はホストのカーネルを共有する） | `sysctl vm.max_map_count` |
| ベクトルストアを使う索引 | ベクトルストアを使うのは、インデックス方法「高品質」（埋め込みモデルが要る）のナレッジだけ。「経済的」はキーワードの表（jieba）で、Elasticsearch を使わない | フェーズ 1 の 7-3 の確認 |
| 既存のナレッジ | `VECTOR_STORE` を変えても、既存のナレッジは作ったときのストアを使い続ける。移すには `flask vdb-migrate --scope knowledge`（埋め込みを作り直す） | `docker/README.md`、`api/commands/vector.py` |

### 判断が必要な点

| # | 論点 | 選択肢 | 推奨 |
|---|---|---|---|
| D4 | 検証に使う埋め込みモデル | A：APIM 経由の埋め込みモデル（APIM 連携を先に行う）。B：検証用に、別の OpenAI 互換の埋め込み API の鍵を一時的に使う。C：ワークスペースの中で埋め込みモデルを動かす（Ollama など。CPU とメモリを使う） | **2026-12-05：B 相当で実施**（運用者が OpenRouter 経由の `openai/text-embedding-3-large` を登録した）。APIM 連携の後に A に切り替える。当初の推奨：**A**。ただし APIM 連携が先に要る。急ぐなら B で検証し、APIM に切り替える |
| D5 | Weaviate の扱い | A：新しいワークスペースでは Weaviate を起動しない（プロファイルから外す）。B：両方を起動する（既存のナレッジのため） | **A に決定し、実施済み（2026-12-05）**。既存のワークスペース（`dify-p2`、Weaviate）は移さず、2026-12-12 に削除した |
| D6 | kuromoji のプラグインの入れ方 | A：Dify の公式のとおり、コンテナの起動時に入れる。B：プラグインを入れたイメージを作る | **A に決定し、実施済み（2026-12-05）**。作り直しで 24 秒（プラグインを取り直す）、ワークスペースの停止と起動では取り直さない。問題がないので A のまま。コンテナを作り直すたび（設定の変更、版の更新）に取得し直すので、インターネットへの依存は残る |

### テンプレートの変更（案）

- 変数 `vector_store`（`weaviate` か `elasticsearch-ja`、既定は `elasticsearch-ja`）。起動スクリプトが `.env` を初めて作るときに使う。既存のワークスペースの `.env` は書き換えない（ナレッジのストアが変わってしまうため）。
- `.env` に `VECTOR_STORE=elasticsearch-ja`、`COMPOSE_PROFILES=elasticsearch-ja,postgresql,collaboration`、生成した `ELASTICSEARCH_PASSWORD` を書く。
- `docker-compose.override.yaml` に `elasticsearch: ports: !reset []` を足す。
- フェーズ 1 の手順 6 の「既定のパスワードが使われていない」の確認に、`elastic` を足す。

### 手順

- [x] 3-1 D4 から D6 を決める。D4 が A なら、APIM 連携を先に行う。
- [x] 3-2 検証用のワークスペースの中で、`elasticsearch-ja` のプロファイルを手で起動し、プラグインの導入、`_analyze` API での kuromoji の分割（例：「東京都に住んでいます」）、メモリ、起動時間を確かめる（テンプレートを変える前の下調べ）。
- [x] 3-3 テンプレートに上の変更を入れる（フェーズ 1 の付録 A と同じく手順書にまとめ、ドライランで検証してから実施する）。
- [x] 3-4 新しいワークスペースを作り、Elasticsearch が healthy、プラグインが 2 つ入っている、9200 番がワークスペースの外に出ていない、パスワードが既定でないことを確かめる。
- [x] 3-5 埋め込みモデルを設定し、「高品質」のナレッジに日本語の文書を取り込む。Elasticsearch の索引の設定（`ja_analyzer`）を確かめ、全文検索、ベクトル検索、ハイブリッド検索の検索テストで、活用形や表記の揺れを含む語がヒットすることを確かめる。比較のため、同じ文書を Weaviate のワークスペースでも検索する。
- [x] 3-6 停止と起動、テンプレートの更新の後に、索引が残ること。コンテナを作り直したときのプラグインの再取得の時間を記録する。
- [x] 3-7 リソースを測る（[リソースのレポート](reports/dify-p2_リソース使用量_2026-12-05.md) と同じ方法）。1 人分のメモリの増分を記録し、容量の見込みを更新する。
- [x] 3-8 既存のワークスペース（`dify-p2`）を移す場合は、`vdb-migrate` を試す（D5）。結果を記録し、README とテンプレートのパッケージを更新する。（2026-12-05：README とパッケージは更新した。2026-12-12：`dify-p2` は移さずに削除したので、移行は不要になった）

### フェーズ 3 の合格条件

1. 新しいワークスペースで、手作業なしに Elasticsearch（kuromoji と ICU 入り）で Dify が起動する。Weaviate は起動しない。
2. 日本語の文書の検索テストで、kuromoji の効果（活用形、表記の揺れ）が確かめられる。
3. Elasticsearch に、ワークスペースの外から届かない。パスワードはワークスペースごとに違う。
4. 停止と起動、更新の後も索引が残る。
5. 1 人分のメモリの増分が記録され、ホストの容量の見込みに反映されている。

## リスクと未確認事項

| 項目 | 影響 | 確かめる場所 |
|---|---|---|
| Dify のサービス数とメモリ | 1 人分の常駐メモリが大きいと、同時に載せられる人数が減る | 1-1、1-7 |
| 特権の dind | ワークスペースからホストへの隔離が弱い。feasibility は Sysbox を推奨 | フェーズ 1 は既存テンプレートと同じ方式で進め、Sysbox はホストの対応を確かめてから別途検討する |
| Dify の版の更新 | ログイン API や compose の変更で、起動処理や方式 A が壊れる | 版を固定し、上げるときは合格条件を再試験する |
| `oidc_access_token` と `oidc-claims` の鮮度 | ビルド時の値なので、Entra 側で UPN を変えても次のビルドまで反映されない | 2-1、2-2 |
| ワイルドカード URL の導入 | 前段（CloudFront、ACM、Route53、nginx）の変更が要る | D1 |
| Elasticsearch のメモリ | 上限 2 GiB。1 人分のメモリが最大で約 2 GiB 増え、ホストに載せられる人数が大きく減る（今の見込みは約 12 人分） | 3-2、3-7 |
| kuromoji のプラグインの取得 | コンテナを作り直すたびにインターネットから取得する。取得できないと Elasticsearch が起動せず、Dify のナレッジが使えない | 3-6（D6） |
| 埋め込みモデルへの依存 | Elasticsearch を使うのは「高品質」のナレッジだけで、埋め込みモデルが要る。フェーズ 3 の検証は、モデルの接続（APIM 連携など）に依存する | 3-1（D4） |
| 既存のナレッジの移行 | ストアを変えても既存のナレッジは移らない。`vdb-migrate` は埋め込みを作り直すので、時間とモデルの利用料がかかる | 3-8（D5） |
