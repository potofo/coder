# dify-on-coder

利用者ごとのワークスペースで、Dify Community Edition を公式の Docker Compose のまま動かすテンプレート。テンプレートのマスタは `src/`、配布用の zip は `dist/` に置く。計画と手順は [`../../operations/templates/dify-on-coder/`](../../operations/templates/dify-on-coder/)。

| 項目 | 内容 |
|---|---|
| Coder 上の名前 | `dify` |
| Dify の版 | 変数 `dify_version`（既定 `1.20.0`）。ワークスペースの初回起動時に、そのタグの `docker/` を `~/dify` に取得する |
| Docker | ワークスペース専用の dockerd（特権の `docker:29.9.3-dind`）。ワークスペースのネットワーク名前空間を共有し、ホームのボリュームを同じパス（`/home/coder`）でマウントする（Compose のバインドマウントは dockerd が解決するため） |
| 公開 | Dify の nginx をワークスペースの `127.0.0.1:8080` だけに出す。plugin_daemon のデバッグ用ポート、443 番、Elasticsearch の 9200 番は出さない |
| 秘匿値 | `SECRET_KEY`、DB と Redis のパスワード、各種 API キーは、初回起動時に生成して `~/dify/.env`（600）に置く |
| シングルサインオン | `src/sso/` のモジュール（変数 `sso_enabled`）。Coder の OIDC 認証を引き継ぎ、「Dify」ボタンで、ワークスペースの持ち主の UPN のアカウント（その Dify の Owner）にサインインする。下の「OIDC 認証とシングルサインオン」を参照。詳細は [`src/sso/README.md`](src/sso/README.md)、手順は [フェーズ 2 実装手順書](../../operations/templates/dify-on-coder/phase2-手順書.md) |

## OIDC 認証とシングルサインオン

`sso_enabled = true` のとき、このテンプレートの Dify は **Coder の OIDC 認証（Microsoft Entra ID）でのサインインを引き継ぎます。** 利用者は Dify のパスワードを知らなくても、Coder にサインインしていれば「Dify」ボタンで自分の Dify に入れます。Dify Community Edition 本体には OIDC のサインインがないので、`src/sso/` のモジュールが Dify の前に立ち、Dify のログインを代わりに行います（Dify は改造していません）。

### ワークスペースを作った利用者が Dify の Owner になる

1. 利用者が Coder にサインインし、テンプレート `dify` からワークスペースを作ります。
2. テンプレートは、その利用者の OIDC のアクセストークンのクレームから ID を決めます。順番は `upn`、`preferred_username`、`email` で、どれも無ければ Coder のアカウントのメールアドレスを使います。決まった ID と、どのクレームから取ったかは、ワークスペースの画面のメタデータ「Dify SSO account」に出ます。
3. ワークスペースの初回起動時に、`install.sh bootstrap` がその ID をメールアドレスにして、Dify の初回セットアップ（`/console/api/setup`）を行います。**この ID のアカウントが、その Dify の Owner（所有者）になります。** パスワードはランダムに作り、ワークスペースの中の `~/dify-sso/secret/admin.json`（600）にだけ置きます。
4. 以後、「Dify」ボタンを押すと、この Owner のアカウントで Dify に自動でサインインします。

- 2026-12-05 の実施では、Entra のゲスト（Microsoft アカウント）の利用者のトークンに `upn` がなく、`email` から ID を取りました（[phase2-手順書_実行結果.md](../../operations/templates/dify-on-coder/phase2-手順書_実行結果.md)）。Entra のメンバーの利用者は、通常 `upn` から取ります。
- Owner は初回起動時に 1 度だけ作ります。Dify の初回セットアップより後に `sso_enabled` を有効にしたワークスペースや、すでに別のアカウントで Owner を作った Dify では、SSO は働きません。

### Coder にサインインできる利用者の使い方

- **Coder にサインインできる利用者は、だれでも自分専用の Dify を持てます。** このホストの Coder は、Entra の OIDC でだけサインインできます（パスワードのサインインは無効、`CODER_DISABLE_PASSWORD_AUTH=true`）。自分でアカウントを作ることもできません（`CODER_OIDC_ALLOW_SIGNUPS=false`）。そのため、使えるのは、Entra のエンタープライズ アプリケーションに割り当てられ、Coder の管理者がアカウントを作った利用者だけです。
- 利用者ごとにワークスペースを作り、ワークスペースごとに別の Dify（データ、Owner、ナレッジ、API キー）が動きます。Dify のデータが利用者の間で共有されることはありません。
- 「Dify」ボタンのアプリは本人限定（`share = "owner"`）です。Coder にサインインしていなければ Coder のサインインの画面に回され、ほかの利用者が URL を開いても「Application Not Found」（404）になります。
- ただし、**Coder の Owner（管理者）の役割の利用者は、ほかの人のワークスペースのアプリも開けます。** そのときは、ワークスペースの持ち主の Dify に、持ち主としてサインインされます。避けたいときは、Coder のサーバーに `CODER_DISABLE_OWNER_WORKSPACE_ACCESS=true` を設定します。
- 1 つの Dify をほかの人と共有する（Dify のメンバーとして招待する）使い方は想定していません。アプリが本人限定なので、招待された人は Dify の画面に届きません。チームで共有するときは、別の構成が要ります。
- Dify でサインアウトすると、Dify のサインインの画面に止まります。もう一度 Coder の「Dify」ボタンを押せば、サインインし直します。

## 変数

| 変数 | 内容 |
|---|---|
| `dind_bridge_ip` | ワークスペースの中の Docker のブリッジ（`dockerd --bip`） |
| `dind_address_pool` | ワークスペースの中の Docker のアドレスプール（`dockerd --default-address-pool base=…,size=24`） |
| `dify_version` | 取得する Dify のリリースタグ |
| `dify_app_enabled` | サブドメイン型の Coder App「Dify」を出す（既定 `false`）。`CODER_WILDCARD_ACCESS_URL` が前提（このホストでは 2026-12-05 に設定し、`true` で運用）。`false` のときは VS Code のポート転送か `coder port-forward <ワークスペース> --tcp 18080:8080` で開く |
| `vector_store` | ナレッジのベクトルストア。`elasticsearch-ja`（既定。Elasticsearch と kuromoji の日本語の解析器）か `weaviate`。ワークスペースが初めて `~/dify/.env` を作るときだけ使う（既存のワークスペースは変わらない）。Elasticsearch は 1 人分のメモリを約 1.5 GiB 増やす（上限 2 GiB）。kuromoji のプラグインは、Elasticsearch のコンテナを作るときにインターネットから取得する |
| `sso_enabled` | シングルサインオンのモジュール（`src/sso/`）を使う（既定 `false`）。Dify の初回セットアップより前に有効にしたワークスペースだけで働く |

値は `secrets/dify-on-coder.variables.yaml`（Git の対象外）に置く。見本は [`../../secrets.example/dify-on-coder.variables.yaml`](../../secrets.example/dify-on-coder.variables.yaml)。

## ファイル

| 場所 | 内容 |
|---|---|
| `src/main.tf` | テンプレート本体 |
| `src/.terraform.lock.hcl` | プロバイダーの版の固定。`.gitignore` の `*.lock.hcl` に当たるので `git add -f` で入れる |
| `src/sso/` | SSO モジュール。`main.tf` が `${path.module}/sso/` から読む |
| `dist/` | 配布用の zip と `.sha256`（`git add -f` で入れる） |

テンプレートを変えるときは `src/` を直し、`dist/` の zip は `src/` から作り直す。フェーズ 1 から 3 の手順書と記録は、移す前の場所（`templates/dify-on-coder/main.tf`、`templates/dify-on-coder/sso/`）で書いている。2026-12-05 に `src/` に移し、2026-12-10 にフォルダの名前を `templates/` から `templates-backup/` に変えた。読み替えるときは `templates-backup/dify-on-coder/src/` にする。

## Coder に反映する

`src/` をそのまま push する（`.terraform.lock.hcl` と `sso/` も一緒に入る）。

```sh
coder templates push dify -d templates-backup/dify-on-coder/src --variables-file secrets/dify-on-coder.variables.yaml
```

このホストでの push の手順（Coder のコンテナの中で実行する）は [フェーズ 1 実装手順書](../../operations/templates/dify-on-coder/phase1-手順書.md) の手順 3 と手順 4。

画面から入れるときは、`dist/dify-on-coder-coder-upload-p3-dify-1.20.0-es.zip`（`src/` の中身とこの README を zip の直下に置いたもの）を「Create template」の「Upload template」に渡す。`dind_bridge_ip` と `dind_address_pool` には既定がないので、作成の画面で入れる。`dify_app_enabled` と `sso_enabled` は既定が `false` なので、使うときは `true` にする。`dist/` のほかの `dify-on-coder-template-*.zip` は別のマシンへ持ち運ぶためのもので（`INSTALL.md` と確認用のスクリプト入り）、そのままでは画面から読み込めない。

画面用の zip は、次のように `src/` から作る（`PKG` は版に合わせる）。

```sh
cd templates-backup/dify-on-coder
PKG=dify-on-coder-coder-upload-p3-dify-1.20.0-es.zip
rm -f dist/$PKG
(cd src && zip -X -r -q ../dist/$PKG main.tf .terraform.lock.hcl sso) && zip -X -q dist/$PKG README.md
(cd dist && sha256sum $PKG > $PKG.sha256)
```

## 既知の制約

- `dify_version` を上げても、既存のワークスペースの Dify は上がらない（起動時に警告を出すだけ）。
- ワークスペースを削除すると、Dify のデータ（`~/dify`）とイメージ（dind のボリューム）も消える。
