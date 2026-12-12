---
display_name: n8n
description: 利用者ごとの n8n（3.5.6）。OpenRouter の資格情報と Assistant の設定入り。「n8n」ボタンで開く
icon: /icon/widgets.svg
tags: [n8n, automation, ai, docker]
---

# n8n on Coder

ワークスペースごとに、自分専用の n8n（3.5.6）が動きます。

- 「n8n」ボタンで開きます（Coder にサインインしている本人だけが開けます）。
- 初めて開いたときに、n8n の Owner（メールアドレスとパスワード）を作ります。
- OpenRouter の資格情報「OpenRouter (Coder)」が最初から入っています。「OpenRouter Chat Model」のノードで選んで使います。
- Microsoft Outlook と OneDrive の資格情報「Microsoft Outlook (Coder)」「Microsoft OneDrive (Coder)」も最初から入っています（個人の Microsoft アカウント用）。初めて使うときに、それぞれの資格情報を開いて「Connect my account」で 1 回サインインします。サインインはワークスペースのボリュームに残ります。
- n8n Assistant も、最初から OpenRouter のモデル（Claude Sonnet）と Code sandbox が設定されています。Web search は使わない設定で始まるので、「Assistant」を開けばすぐに使えます（Web search は Assistant の設定で後から変えられます）。
- ワークフローと資格情報は、ワークスペースのボリュームに残ります。ワークスペースを削除すると消えます。

## 管理者向け

- テンプレートのマスタは、リポジトリ `potofo/coder`（ブランチ `potofo/selfhost-deployment`）の `templates-backup/n8n-on-coder/`。
- 変数：`n8n_image`（タグと digest で固定）、`openrouter_api_key`（sensitive。空なら資格情報を取り込まず、Assistant も設定しない）、`instance_ai_model`（n8n Assistant のモデル。既定 `openrouter/anthropic/claude-sonnet-4.6`）、`sandbox_network`、`sandbox_service_url`、`sandbox_service_api_key`（Assistant の Code sandbox。ホストの n8n の Sandbox Service を共有する。空なら使わない）、`timezone`。値は `secrets/n8n-on-coder.variables.yaml`。
- OpenRouter のキーと Sandbox Service のキーは、n8n の環境変数にも入ります。ワークスペースの持ち主は n8n の中から読めます。サンドボックスを使うときは、ワークスペースがホストの n8n のネットワーク（`n8n_default`）にもつながります。
- `m365_client_id`、`m365_client_secret`（sensitive）：Entra のアプリ `n8n-m365-personal` の値（`secrets/m365/n8n-m365-personal.env`）。どちらかが空なら Outlook と OneDrive の資格情報を取り込まない。資格情報（id `coderM365Outlook1`、`coderM365OneDrive1`）は、それぞれ **DB に無いときだけ** 取り込む（サインインのトークンを上書きしないため）。消すと次の起動でまた入る。テナントは `consumers`、Outlook は Custom Scopes で `openid offline_access User.Read Mail.ReadWrite Mail.Send MailboxSettings.ReadWrite Calendars.ReadWrite Contacts.ReadWrite`、OneDrive も Custom Scopes で `openid offline_access User.Read Files.ReadWrite.All`（既定のままだと openid しか許可されない）。
- Microsoft のサインインの戻り先は `https://n8n--<ワークスペース名>--<ユーザー名>.coder.<公開ドメイン>/rest/oauth2-credential/callback`。アプリ `n8n-m365-personal` のリダイレクト URI に入っているワークスペースだけがサインインできる（2026-12-12 の時点で `n8n--n8n--potofo` と本番の `n8n.<公開ドメイン>`）。ほかのワークスペースで使うときは URI を足す。
- 外部のサービスからの Webhook は、アプリが本人限定なので届きません。
