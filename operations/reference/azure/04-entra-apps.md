# 04. Entra ID アプリ登録

調査日: 2026-11-15

テナントで登録したアプリは **8 つ** です（テナント内のサービスプリンシパルは Microsoft のファーストパーティを含めて 229 件）。
シークレットの **値** は Graph から読めない仕組みなので、取得していません。ここに書くのは名前と有効期限だけです。

## 1. 一覧と用途

| アプリ | appId | 作成 | 使っているところ（実機で照合） | 状態 |
|---|---|---|---|---|
| **`potofo-frontend`** | `<AppID:potofo-frontend>` | 2026-07-17 | **Lightsail の oauth2-proxy**（[aws/05](../aws/05-lightsail-frontstack.md)）、<自宅サーバー> の **voxshelf**（api / worker が ID トークンの検証に使用） | ✅ 稼働中・最重要 |
| **`potofo-hermes`** | `<AppID:potofo-hermes>` | 2026-10-03 | <自宅サーバー> の **Hermes**（`hermes.<公開ドメイン>` のログイン） | ✅ 稼働中 |
| **`potofo-coder`** | `<AppID:potofo-coder>` | 2026-11-15 | <自宅サーバー> の **Coder**（`coder.<公開ドメイン>` のログイン） | ✅ 稼働中 |
| **`Dify-M365-Connector`** | `<AppID:Dify-M365-Connector>` | 2026-11-07 | **Dify のプラグイン**（Outlook トリガー・Outlook・OneDrive） | ✅ 稼働中 |
| `claude-cli` | `<AppID:claude-cli>` | 2026-11-14 | Claude Code の Azure CLI（`secrets/azure-claude-cli.json`） | ✅ 稼働中 |
| `oauth2-proxy-local` | `<AppID:oauth2-proxy-local>` | 2025-09-27 | **どこからも参照されていない**（Lightsail は `potofo-frontend` を使う） | ⚠ 旧構成の名残 |
| `n8n-teams-app` | `<AppID:n8n-teams-app>` | 2025-06-29 | **n8n に該当する資格情報なし** | ⚠ 未使用 |
| `n8n-outlook-app` | `<AppID:n8n-outlook-app>` | 2025-10-26 | **n8n に該当する資格情報なし** | ⚠ 未使用・シークレット失効済み |
| `ptf-principal-test` | `<AppID:ptf-principal-test>` | 2026-08-05 | なし（名前のとおり試験用） | ⚠ 未使用 |

照合方法: <自宅サーバー> で稼働中のコンテナの環境変数と、各 Docker スタックの設定ファイル・n8n の資格情報の種類・Dify のモデルプロバイダを確認し、appId が出てくるかを見た（値そのものは表示していない）。

## 2. シークレットの有効期限

| アプリ | シークレット名 | 期限 | 影響 |
|---|---|---|---|
| **`potofo-frontend`** | `potofo-frontend oauth2-proxy` | **2027-01-13** | **切れると oauth2-proxy で認証している全サービス（dify / librechat / n8n / s / books）にログインできなくなる** |
| `Dify-M365-Connector` | `Dify` | 2027-05-06 | Dify の Outlook / OneDrive 連携が止まる |
| `n8n-teams-app` | `20251026` | **2026-04-24（失効済み）** | — |
| `n8n-teams-app` | `n8n-teams-250629` | 2027-06-29 | — |
| `oauth2-proxy-local` | `oauth2-proxy-local` | 2027-09-27 | — |
| `potofo-hermes` | `hermes-dashboard` | 2027-10-03 | Hermes にログインできなくなる |
| `claude-cli` | `rbac` | 2027-11-14 | Claude Code から Azure を操作できなくなる |
| `n8n-outlook-app` | `20251026` | **2026-04-24（失効済み）** | — |
| `ptf-principal-test` | なし | — | — |

証明書（keyCredentials）を使っているアプリはありません。

## 3. 各アプリの詳細

### 3.1 `potofo-frontend`（oauth2-proxy 用）

| 項目 | 値 |
|---|---|
| 対象アカウント | このテナントのみ（`AzureADMyOrg`） |
| リダイレクト URI（Web） | `https://auth.<公開ドメイン>/oauth2/callback`、`https://www.<公開ドメイン>/oauth2/callback` |
| ID トークンの任意クレーム | `email`、`preferred_username` |
| API 権限（委任） | Microsoft Graph `User.Read`、`email` |
| 同意 | ユーザーごとの同意（`openid email profile`）が 2 件 |
| **割り当てが必要か** | **いいえ**（`appRoleAssignmentRequired: false`） |
| 割り当て済みのユーザー | <利用者A(管理者)>、<利用者C>（<利用者A(管理者)>（<ISP名>）は 2026-11-15 にゲストごと削除） |

- 「割り当てが必要」が **オフ** で、oauth2-proxy も `EMAIL_DOMAINS="*"` なので、**テナントの 3 人全員がログインできます**。
  割り当て一覧に入っていない「<利用者B>」もログインできる状態です。
- `www.<公開ドメイン>` は Route53 にレコードがなく（[aws/01](../aws/01-route53.md)）、使われていない URI です。

### 3.2 `potofo-hermes`

| 項目 | 値 |
|---|---|
| 対象アカウント | このテナントのみ |
| リダイレクト URI | `https://hermes.<公開ドメイン>/auth/callback` |
| API 権限（委任） | `openid` `profile` `email` `offline_access`（管理者が全員分を同意済み） |
| **割り当てが必要か** | **はい** |
| 割り当て済みのユーザー | <利用者A(管理者)> のみ |

テナントの中で、割り当て必須で利用者を絞っているのは、このアプリと `potofo-coder` です。

### 3.2.1 `potofo-coder`（2026-11-15 作成）

| 項目 | 値 |
|---|---|
| 対象アカウント | このテナントのみ |
| リダイレクト URI | `https://coder.<公開ドメイン>/api/v2/users/oidc/callback` |
| ID トークンの任意クレーム | `email`、`preferred_username` |
| API 権限（委任） | `openid` `profile` `email` `offline_access`（初回サインインで利用者が同意） |
| **割り当てが必要か** | **はい** |
| 割り当て済みのユーザー | <利用者A(管理者)> のみ |
| シークレット | `coder-oidc`、期限 **2027-11-14**。<自宅サーバー> の `/docker/coder/secrets/coder-oidc.env`（600） |

### 3.3 `Dify-M365-Connector`

| 項目 | 値 |
|---|---|
| 対象アカウント | **組織アカウントと個人の Microsoft アカウントの両方**（`AzureADandPersonalMicrosoftAccount`） |
| リダイレクト URI | `https://dify.<公開ドメイン>/console/api/oauth/plugin/langgenius/{outlook_trigger,onedrive,outlook}/…/callback`（3 件） |
| API 権限（委任） | `Mail.Read` `Mail.ReadWrite` `Mail.Send` `Calendars.ReadWrite` `Calendars.Read.Shared` `Files.Read.All` `Files.ReadWrite` `Files.ReadWrite.All` `offline_access` `User.Read` |
| 同意 | ユーザーの同意は `offline_access Mail.Read` のみ（1 件） |
| 割り当てが必要か | いいえ |

要求している権限は広いですが、実際に同意されているのは `Mail.Read` と `offline_access` だけです。
Outlook のメール受信トリガー（2026-11-07 構築）に必要な分だけが使われている状態です。

### 3.4 `claude-cli`（Claude Code 用）

| 項目 | 値 |
|---|---|
| 種類 | サービスプリンシパル（クライアントシークレット認証） |
| Graph（アプリケーションの許可） | `Application.ReadWrite.All` `Application.Read.All` `Directory.Read.All` `Policy.Read.All` `AuditLog.Read.All` |
| Azure RBAC | サブスクリプションの Reader ＋ Contributor |
| 認証情報の所在 | `secrets/azure-claude-cli.json` |

### 3.5 使われていないアプリ

| アプリ | 内容 | 気になる点 |
|---|---|---|
| `oauth2-proxy-local` | リダイレクト URI が 9 件: `s` / `n8n` / `dify` / `<公開ドメイン>` の `/oauth2/callback` と `/oauth/openid/callback`、**`http://localhost:8000/oauth2/callback`**。ID トークンの暗黙的フロー有効 | Azure Container Apps 時代（2025-09〜2026-07）の oauth2-proxy 用と見られる。**有効なシークレットが 2027-09 まで残っている** |
| `n8n-teams-app` | 個人アカウントも可。`ChannelMessage.Read.All` **`Chat.ReadWrite.All`** `Subscription.Read.All` `Team.ReadBasic.All`。リダイレクト先 `n8n.<公開ドメイン>` と `<公開ドメイン>` | n8n に資格情報がない。**強い権限を要求するアプリに有効なシークレット（2027-06 まで）が残っている** |
| `n8n-outlook-app` | `User.Read` のみ。シークレットは失効済み | 実害なし |
| `ptf-principal-test` | `User.Read` のみ。シークレットなし | 実害なし |

## 4. 所有者

**どのアプリにも所有者が設定されていません。** Global Administrator しか管理できない状態です（いまは管理者が 1 人なので実務上の問題はありません）。

## 5. 再調査コマンド

```bash
export AZURE_CONFIG_DIR=/root/.azure-claude-sp
az ad app list --query '[].{name:displayName,appId:appId,created:createdDateTime}' -o table
az ad app credential list --id <appId> --query '[].{name:displayName,end:endDateTime}' -o table
az ad app show --id <appId> --query '{web:web.redirectUris,audience:signInAudience}'
az ad sp show --id <appId> --query appRoleAssignmentRequired
```
