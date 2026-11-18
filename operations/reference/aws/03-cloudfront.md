# 03. CloudFront

調査日: 2026-11-15

ディストリビューションは **1 つだけ** で、8 つの公開ホストすべてを同じオリジン（Lightsail）へ流しています。
ホストごとの振り分けや認証は CloudFront ではなく、**Lightsail の nginx** が担います（[05](05-lightsail-frontstack.md)）。

## 1. ディストリビューション

| 項目 | 値 |
|---|---|
| ID | `<CloudFrontディストリビューションID>` |
| ドメイン | `d38aq3riq70mlz.cloudfront.net` |
| コメント | `<Lightsailインスタンス> front (Plan1)` |
| 状態 | `Deployed` / 有効 |
| 最終更新 | 2026-11-15 06:3x JST（`coder.<公開ドメイン>` の追加。[Coder 構築の実行結果](../../coder/coder構築手順書_実行結果.md)） |
| 代替ドメイン名（9） | `auth` `dify` `librechat` `n8n` `s` `books` `hermes` `t3` `coder`（いずれも `.<公開ドメイン>`） |
| 証明書 | ACM `*.<公開ドメイン>`（us-east-1）→ 02（非公開） |
| SSL 方式 / 最低 TLS | `sni-only` / `TLSv1.2_2021` |
| HTTP バージョン | **`http1.1` のみ**（HTTP/2・HTTP/3 は無効） |
| IPv6 | 有効 |
| 価格クラス | `PriceClass_200`（実測で東京の `NRT57` エッジに着信） |
| 地域制限 | なし |
| WAF | なし（`WebACLId` 空。CLOUDFRONT スコープの Web ACL も 0 件） |
| 標準ログ | **無効** |
| 追加メトリクス（モニタリングサブスクリプション） | なし |
| CloudFront Functions / Lambda@Edge | なし |
| カスタムエラー応答 / オリジングループ | なし |
| デフォルトルートオブジェクト | なし |

## 2. オリジン

| 項目 | 値 |
|---|---|
| オリジン ID | `lightsail-origin` |
| ドメイン | `origin.<公開ドメイン>`（→ `<Lightsail公開IP>`、[01 §3.2](01-route53.md#32-オリジンlightsail-直結)） |
| プロトコル | **`https-only`**（443）。TLSv1.2 |
| 応答タイムアウト（`OriginReadTimeout`） | **30 秒**（既定値） |
| キープアライブ | 5 秒 |
| 接続試行 / 接続タイムアウト | 3 回 / 10 秒 |
| Origin Shield | 無効 |
| カスタムヘッダ | **`X-Origin-Verify: <秘密値>`** |

### 2.1 `X-Origin-Verify`（CloudFront を迂回したアクセスの遮断）

CloudFront はオリジンへのすべてのリクエストに `X-Origin-Verify` ヘッダを付けます。
Lightsail の nginx は値が一致しないと **403** を返します（`auth` 以下 9 ホストすべて。default server は 404）。

- 実測（2026-11-15）: `--resolve dify.<公開ドメイン>:443:<Lightsail公開IP>` で直接叩くと **403**、CloudFront 経由では **302**（ログインへ）
- **秘密値の所在**: CloudFront のオリジン設定と、Lightsail の `/home/ubuntu/frontstack/oauth2.env` の `ORIGIN_SECRET`
  （`nginx.conf.template` の `__ORIGIN_SECRET__` を置換して `nginx.conf` を作っている）。`secrets/` には置いていない。
- **ローテーションするときは両方を同時に変える**こと。CloudFront の設定反映には数分かかるため、
  一時的に新旧両方の値を nginx の `map` で許可してから切り替えると無停止で済む。

## 3. キャッシュ動作

ビヘイビアは **デフォルトの 1 つだけ** です（パス別のビヘイビアなし）。

| 項目 | 値 |
|---|---|
| ビューワープロトコル | `redirect-to-https`（実測: `http://dify.<公開ドメイン>/` → 301） |
| 許可メソッド | GET, HEAD, OPTIONS, PUT, POST, PATCH, DELETE |
| キャッシュするメソッド | GET, HEAD |
| キャッシュポリシー | **`Managed-CachingDisabled`**（`4135ea2d-…`。TTL 0 / 0 / 0） |
| オリジンリクエストポリシー | **`Managed-AllViewer`**（`216adef6-…`。ヘッダ・Cookie・クエリをすべて転送） |
| レスポンスヘッダポリシー | なし |
| 圧縮 | 有効 |
| gRPC | 無効 |

**つまり CloudFront は「キャッシュしない TLS 終端＋リバースプロキシ」として動いています。**
`Host` ヘッダもそのまま転送されるため、nginx は `server_name` でホストを振り分けられます。
カスタムのキャッシュ／オリジンリクエスト／レスポンスヘッダポリシーと OAC はアカウントに 1 つもありません。

## 4. 利用状況（CloudWatch, us-east-1）

| 指標 | 値 |
|---|---|
| リクエスト数（直近 7 日） | 20,044 |
| 4xx エラー率（直近 7 日平均） | 0.49 % |
| 5xx エラー率（直近 7 日平均） | 0.12 % |
| ダウンロード量（直近 30 日） | 約 368 MB |

## 5. 運用上の注意

- **30 秒の応答タイムアウト**: オリジンが 30 秒以内に最初のバイトを返さないと CloudFront は 504 を返す。
  ストリーミング系（dify / hermes / t3）は nginx 側の `proxy_buffering off` で逐次返して回避している
  （2026-11-07 対応。経緯は issues/（非公開） とメモリ記録）。
  **ストリーミングしない処理で 30 秒を超えるもの**は、引き続き 504 になる。上限は既定で 60 秒まで上げられる（それ以上はクォータ申請）。
- **WebSocket**: CloudFront はキャッシュ設定に関係なく WebSocket を通す。Dify の `/socket.io/`、n8n の push、Hermes、T3 Code が利用。
- **ホスト追加の手順**: ① 代替ドメイン名に追加 → ② Route53 に A/AAAA エイリアス → ③ nginx に `server` ブロック。証明書の追加は不要。

## 6. 再調査コマンド

```bash
aws cloudfront list-distributions \
  | jq -r '.DistributionList.Items[]|[.Id,.DomainName,(.Aliases.Items|join(","))]|@tsv'
# 秘密値を伏せて設定を見る
aws cloudfront get-distribution-config --id <CloudFrontディストリビューションID> \
  | jq '(.DistributionConfig.Origins.Items[].CustomHeaders.Items[]?.HeaderValue) |= "***"'
```
