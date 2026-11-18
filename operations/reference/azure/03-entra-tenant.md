# 03. Entra ID テナント

調査日: 2026-11-15（Microsoft Graph、サービスプリンシパル `claude-cli` で取得）

## 1. テナント

| 項目 | 値 |
|---|---|
| 表示名 | 既定のディレクトリ |
| テナント ID | `<EntraテナントID>` |
| 作成日 | 2023-09-02 |
| 種類 | Entra ID（AAD）。オンプレミス同期なし |
| 国 / 言語 | JP / en |
| ドメイン | `<Entra初期ドメイン>`（初期ドメインのみ。**カスタムドメインなし**。`<公開ドメイン>` は未登録） |
| ライセンス（subscribedSkus） | **なし**（Entra ID Free） |

Free なので、**条件付きアクセス・サインインログ・Identity Protection は使えません**。
サインインログ API は `Authentication_RequestFromNonPremiumTenantOrB2CTenant` で拒否されました。

## 2. ユーザー

| 表示名 | 種別 | アカウントの元 | 作成日 | 招待の状態 |
|---|---|---|---|---|
| <利用者A(管理者)> | Member | Microsoft アカウント（outlook.jp）。**テナントを作った本人** | 2023-09-02 | — |
| <利用者B> | Member | Gmail | 2023-09-08 | Accepted |
| <利用者C> | Guest | <ISPドメイン> | 2026-09-24 | Accepted |

3 人とも有効（`accountEnabled: true`）です。

> **2026-11-15 にゲスト「<利用者A(管理者)>(<ISP名>)」（`<管理者メール(ISP)>`）を削除しました。**
> 2025-09-27 に招待してから、ずっと `PendingAcceptance`（未承諾）のままでした。
> `<管理者メール(ISP)>` は `<管理者メール(Microsoftアカウント)>` と同じ Microsoft アカウントのエイリアスです。
> そのアカウントはすでに Member「<利用者A(管理者)>」としてテナントに入っているので、このアドレスでは招待を承諾できません（1 つの Microsoft アカウントは、1 つのテナントに 1 人のユーザーとしてしか入れない）。
> ゲストが持っていた割り当て（`webauth`・`oauth2-proxy-local`・`potofo-frontend`）は、Member の「<利用者A(管理者)>」にも付いています。そのため、削除による影響はありません。
> 削除済みユーザーとして 30 日間（2026-12-14 ごろまで）残り、その間は復元できます。

## 3. グループとロール

| 種類 | 名前 | 内容 |
|---|---|---|
| グループ | `webauth` | Microsoft 365 グループ（セキュリティ・メール有効）、2023-09-02 作成 |
| ディレクトリロール | **Global Administrator** | <利用者A(管理者)>（outlook.jp）**1 人だけ** |

ほかに割り当てのあるディレクトリロールはありません。

## 4. セキュリティ設定

| 項目 | 値 | 意味 |
|---|---|---|
| **セキュリティの既定値** | **有効** | 全員に MFA 登録を要求、管理者は毎回 MFA、レガシー認証をブロック |
| 条件付きアクセス | なし（Free のため使えない） | |
| 認証方法ポリシー | `Email` だけ enabled。Authenticator・FIDO2・SMS・TAP などは disabled | セキュリティの既定値の MFA（Authenticator）はこのポリシーとは別に動く |
| 招待できる人（`allowInvitesFrom`） | **everyone** | ゲストも含め誰でもゲストを招待できる |
| 一般ユーザーのアプリ登録 | **許可** | |
| 一般ユーザーのテナント作成 | **許可** | |
| メールでのセルフサインアップ | **許可**（`allowEmailVerifiedUsersToJoinOrganization: true`） | |
| ゲストの権限 | 既定（`10dae51f-…` = Guest User） | |

## 5. 監査ログ（直近 30 日、アプリ・SP 関連）

| 日時（UTC） | 内容 |
|---|---|
| 2026-11-14 19:42〜19:48 | `claude-cli-readonly` の作成、Graph 権限の追加と同意、`claude-cli` への改名（本作業） |
| 2026-11-10 05:59 | `Azure SRE Agent Id Application` のサービスプリンシパルが追加された（Microsoft のファーストパーティ。Azure ポータルの機能利用で自動追加されたもの） |

## 6. 再調査コマンド

```bash
export AZURE_CONFIG_DIR=/root/.azure-claude-sp
G(){ az rest --method get --url "https://graph.microsoft.com/v1.0/$1"; }
G 'organization?$select=displayName,createdDateTime,verifiedDomains'
G 'users?$select=displayName,userType,accountEnabled,externalUserState'
G 'directoryRoles?$expand=members($select=displayName)'
G 'policies/identitySecurityDefaultsEnforcementPolicy'
G 'policies/authorizationPolicy'
```
