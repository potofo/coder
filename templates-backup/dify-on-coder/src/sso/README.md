# dify-sso：Coder ワークスペースの Dify のシングルサインオン

Coder のワークスペースのアプリ（本人限定）として開いた Dify Community Edition に、ワークスペースの持ち主のアカウントで自動的にサインインさせるモジュールです。Dify 本体は改造しません。

## 仕組み

```
ブラウザ ─ Coder のアプリ（share = "owner"、Entra でサインイン済みの本人だけが届く）
            └ 127.0.0.1:8080  sso_gateway（nginx）
                ├ /            → 302 /sso/login
                ├ /sso/*       → sso（Python、標準ライブラリだけ）
                └ それ以外     → Dify の nginx（今までどおり）
```

- `/sso/login` は、ワークスペースを作ったときに決まった持ち主の ID（`SSO_UPN`）で Dify のログイン API を呼び、Dify が返した Cookie をそのままブラウザに渡して `/apps` に進めます。ID をリクエストから受け取ることはありません。
- 持ち主の ID は、Coder テンプレートが Entra の OIDC アクセストークンのクレーム（`upn`、なければ `preferred_username`、`email`、最後に Coder のメールアドレス）から決めます。
- Dify の管理者は、初回起動時に `install.sh bootstrap` が持ち主の ID で作ります。パスワードはランダムに生成し、`~/dify-sso/secret/admin.json`（600）にだけ置きます。表示も記録もしません。
- Dify でサインアウトすると `/signin` に止まります。もう一度 Coder の「Dify」ボタンを押せば、サインインし直します。

## ファイル

| ファイル | 内容 |
|---|---|
| `sso.py` | SSO の補助サービス（`/sso/login`、`/sso/healthz`） |
| `gateway.conf` | Dify の前に置く nginx の設定 |
| `compose.sso.yaml` | Dify の Compose に足すサービス（`sso_gateway`、`sso`）。Dify の nginx の公開をやめる |
| `install.sh` | `configure`（`.env` の `COMPOSE_FILE` と `DIFY_SSO_UPN`）、`bootstrap`（管理者の作成と確認）、`disable` |

## 使い方

Coder テンプレート `dify-on-coder` では、変数 `sso_enabled = true` にすると、起動スクリプトがこのフォルダを `~/dify-sso` に書き出して `configure` と `bootstrap` を実行します。

単体で使う場合（Dify が `~/dify` にあるワークスペースで）：

```sh
export DIFY_SSO_UPN=<持ち主の UPN> DIFY_SSO_NAME=<表示名>
cp -r dify-sso ~/dify-sso
bash ~/dify-sso/install.sh configure
(cd ~/dify && docker compose -p dify up -d --remove-orphans)
bash ~/dify-sso/install.sh bootstrap
```

## 制約

- Dify の初回セットアップより前に有効にする必要があります。すでに別のアカウントで管理者を作った Dify では、SSO は無効のままです（`bootstrap` が警告を出し、`/sso/login` は説明のページを返します）。
- 持ち主以外の人がアプリに届けば、その人も持ち主としてサインインされます。Coder のアプリの共有を `owner` にし、Coder の Owner（管理者）がほかの人のワークスペースのアプリを開けることも考慮してください。
- Dify のパスワードによるサインインは残ります（パスワードはワークスペースの中にだけあります）。
- Dify 1.20.0 のログイン API（パスワードを Base64 で送る、Cookie と CSRF トークン）に合わせています。Dify の版を上げるときは、動作を確かめ直してください。
