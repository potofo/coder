# 01. Route53（ドメイン・DNS）

調査日: 2026-11-15（AWS CLI `aws-cli/2.40.3` で取得）

## 1. ドメイン登録（Route53 Domains）

| 項目 | 値 |
|---|---|
| ドメイン | `<公開ドメイン>` |
| レジストラ | Amazon Registrar, Inc. |
| 登録日 | 2025-06-14 |
| 有効期限 | **2027-06-14** |
| 自動更新 | **有効**（`AutoRenew: true`） |
| 移管ロック | **無効**（`TransferLock: false`）→ README の指摘 #6（非公開） |
| WHOIS プライバシー | 有効（Admin / Registrant / Tech / Billing すべて） |
| DNSSEC | 未設定（`DnssecKeys: []`、ホストゾーン側も `NOT_SIGNING`） |
| ネームサーバ | 下記ホストゾーンの 4 台と一致（`dig NS <公開ドメイン> @8.8.8.8` で確認済み） |

## 2. ホストゾーン

| 項目 | 値 |
|---|---|
| ゾーン ID | `<Route53ホストゾーンID>` |
| 名前 | `<公開ドメイン>.`（パブリック） |
| 作成元 | Route53 Registrar（ドメイン登録時に自動作成） |
| レコード数 | 21 |
| ネームサーバ | `ns-123.awsdns-15.com` / `ns-906.awsdns-49.net` / `ns-1406.awsdns-47.org` / `ns-1882.awsdns-43.co.uk` |
| ヘルスチェック | なし（0 件） |
| クエリログ | なし（0 件） |

ホストゾーンはこの 1 つだけです。

## 3. レコード一覧

### 3.1 公開サービス（すべて CloudFront へのエイリアス）

9 ホストすべてに **A と AAAA の両方** のエイリアスがあり、向き先は
CloudFront `d38aq3riq70mlz.cloudfront.net`（[03-cloudfront.md](03-cloudfront.md)）です。

| ホスト | A | AAAA | 用途（[05](05-lightsail-frontstack.md) の nginx 設定より） |
|---|---|---|---|
| `auth.<公開ドメイン>` | Alias → CF | Alias → CF | oauth2-proxy のコールバック着地点 |
| `dify.<公開ドメイン>` | Alias → CF | Alias → CF | Dify |
| `librechat.<公開ドメイン>` | Alias → CF | Alias → CF | LibreChat |
| `n8n.<公開ドメイン>` | Alias → CF | Alias → CF | n8n |
| `s.<公開ドメイン>` | Alias → CF | Alias → CF | YOURLS（短縮 URL） |
| `books.<公開ドメイン>` | Alias → CF | Alias → CF | voxshelf（電子書籍） |
| `hermes.<公開ドメイン>` | Alias → CF | Alias → CF | Hermes |
| `t3.<公開ドメイン>` | Alias → CF | Alias → CF | T3 Code |
| `coder.<公開ドメイン>` | Alias → CF | Alias → CF | Coder（2026-11-15 追加） |

### 3.2 オリジン（Lightsail 直結）

| ホスト | 型 | TTL | 値 | 用途 |
|---|---|---|---|---|
| `origin.<公開ドメイン>` | A | 300 | `<Lightsail公開IP>` | CloudFront のオリジン名。Let's Encrypt（HTTP-01）の検証もこの名前で Lightsail に直接届く |

`origin.<公開ドメイン>` に AAAA はありません。インスタンスは IPv6 アドレスを持っていますが、オリジンへの接続は IPv4 だけで行われます。

### 3.3 その他

| ホスト | 型 | TTL | 値 | 用途 |
|---|---|---|---|---|
| `<公開ドメイン>` | NS | 172800 | 上記 4 台 | 委任 |
| `<公開ドメイン>` | SOA | 900 | `ns-123.awsdns-15.com. awsdns-hostmaster.amazon.com. 1 7200 900 1209600 86400` | — |
| `<公開ドメイン>` | TXT | 300 | `google-site-verification=…` | Google のサイト所有権確認 |
| `_df8dba2f7dcc95df39a34d6d0fc857ea.<公開ドメイン>` | CNAME | 300 | `_75677604….acm-validations.aws.` | **ACM の DNS 検証レコード。削除すると `*.<公開ドメイン>` 証明書の自動更新が止まる**（02（非公開）） |

**存在しないもの**: Apex（`<公開ドメイン>`）の A/AAAA、`www`、MX、SPF/DMARC、CAA。
メールは送受信していない前提です。CAA が無いため、どの CA でも証明書を発行できる状態です（ACM と Let's Encrypt の両方を使っているので、追加するなら両方を許可する必要があります）。

## 4. 再調査コマンド

```bash
aws route53domains get-domain-detail --domain-name <公開ドメイン> --region us-east-1 \
  | jq 'del(.AdminContact,.RegistrantContact,.TechContact,.BillingContact)'
aws route53 list-resource-record-sets --hosted-zone-id <Route53ホストゾーンID> \
  | jq -r '.ResourceRecordSets[]|[.Name,.Type,(.TTL//"-"),((.ResourceRecords//[])|map(.Value)|join(" | ")),(.AliasTarget.DNSName//"")]|@tsv'
```
