# 05. frontstack（Lightsail 上の nginx / oauth2-proxy / redis）

調査日: 2026-11-15（SSH で `/home/ubuntu/frontstack/` と稼働中のコンテナを確認）

CloudFront から届いたリクエストを **ホスト名で振り分け**、**Entra ID のログインを確かめ**、
WireGuard の向こうの <自宅サーバー>（`<WireGuard通信IP(自宅サーバー)>`）へ流す Docker Compose スタックです。

> 秘密値（CloudFront との共有値、OAuth クライアントシークレット、Cookie シークレット）はここに書きません。
> 実体は Lightsail の `/home/ubuntu/frontstack/oauth2.env` にあります（`secrets/` には置いていません）。

## 1. 構成

| 項目 | 値 |
|---|---|
| 場所 | `/home/ubuntu/frontstack/compose.yaml`（プロジェクト名 `frontstack`） |
| ネットワーク | `front`（`<Lightsail Dockerネットワーク>/16`） |
| 再起動ポリシー | 3 つとも `unless-stopped` |

| コンテナ | イメージ（指定） | 実際の版 | 起動日時（UTC） | 公開ポート |
|---|---|---|---|---|
| `frontstack-nginx-1` | `nginx:1.27-alpine` | **nginx 1.27.5** | 2026-10-03 | `80→8080`, `443→8443`（IPv4/IPv6） |
| `frontstack-oauth2-proxy-1` | `quay.io/oauth2-proxy/oauth2-proxy:v7.6.0` | **v7.6.0** | 2026-09-25 | なし（`front` 内 `:4180`） |
| `frontstack-redis-1` | `redis:7-alpine` | **Redis 7.4.10** | 2026-08-22 | なし（`front` 内 `:6379`） |

nginx の起動は 2026-10-03 ですが、2026-11-07 の設定変更は `nginx -s reload` で反映済みです。

### 1.1 nginx のマウント

| ホスト | コンテナ | 用途 |
|---|---|---|
| `./nginx.conf` | `/etc/nginx/nginx.conf`（ro） | 設定本体 |
| `./acme` | `/var/www/acme`（ro） | Let's Encrypt の webroot |
| `/etc/letsencrypt` | `/etc/letsencrypt`（ro） | オリジン証明書 |

### 1.2 設定ファイルの作り方

```
nginx.conf.template  ──（__ORIGIN_SECRET__ を oauth2.env の ORIGIN_SECRET で置換）──▶  nginx.conf
```

`nginx.conf` と `nginx.conf.template` の差は、この 1 行（秘密値）だけであることを確認しました。
**`nginx.conf` は権限 664 で、秘密値が平文で入っています。**

## 2. oauth2-proxy（認証）

| 項目 | 値 |
|---|---|
| プロバイダ | `oidc` — **Microsoft Entra ID**（`https://login.microsoftonline.com/<EntraテナントID先頭>-…/v2.0`、シングルテナント） |
| クライアント ID | `<AppID:potofo-frontend先頭>-…`（全体は `compose.yaml` を参照） |
| クライアントシークレット / Cookie シークレット | `oauth2.env`（値は記載しない） |
| コールバック | `https://auth.<公開ドメイン>/oauth2/callback` |
| Cookie ドメイン / 戻り先許可 | `.<公開ドメイン>` / `.<公開ドメイン>` |
| Cookie | `Secure`、`SameSite=None`、CSRF Cookie はリクエストごと（有効 15 分） |
| 許可するメール | `*`（**テナントにログインできる人は全員通る**。人を絞るなら Entra のエンタープライズアプリ側の「割り当て必須」で行う） |
| セッション保存先 | Redis（`redis://redis:6379`） |
| その他 | `SET_XAUTHREQUEST` / `SET_AUTHORIZATION_HEADER`（ID トークンを `Authorization` で返す）/ `SKIP_PROVIDER_BUTTON` |

ログインの流れ: サービスのホスト（例 `dify.<公開ドメイン>`）で `auth_request` が 401 → `@signin` で
`/oauth2/sign_in?rd=<元の絶対 URL>` へ 302 → Entra → `auth.<公開ドメイン>/oauth2/callback` → `.<公開ドメイン>` Cookie を付けて元の URL へ戻る。

## 3. nginx の共通設定（http ブロック）

| 設定 | 内容 |
|---|---|
| `map $http_x_origin_verify $origin_block` | CloudFront が付ける秘密ヘッダと一致しなければ `1`（各 server で `return 403`）→ [03 §2.1](03-cloudfront.md#21-x-origin-verifycloudfront-を迂回したアクセスの遮断) |
| `ssl_protocols` | TLSv1.2 / TLSv1.3 |
| WebSocket | `map $http_upgrade $connection_upgrade` ＋ `proxy_http_version 1.1` |
| 転送ヘッダ | `X-Real-IP` / `X-Forwarded-For` / `X-Forwarded-Proto https` |
| `proxy_buffer_size 16k` / `proxy_buffers 8 16k` | `auth_request` の応答に ID トークンが載るため拡張（既定 4k だと 502） |
| リッスン | 全 server で `8080`（HTTP）と `8443 ssl`（HTTPS）。証明書は全 server 共通で `origin.<公開ドメイン>` |

> `location` の中で `proxy_set_header` を 1 つでも書くと http ブロックの設定が継承されなくなるため、
> 各 `location` で Upgrade / Connection / X-Forwarded-* を書き直しています（設定内のコメントにも記載あり）。

## 4. ホストごとの振り分け

バックエンドはすべて **`<WireGuard通信IP(自宅サーバー)>`（<自宅サーバー> の WireGuard アドレス）** です。

| ホスト | バックエンド | 認証 | 認証の除外 | 本文上限 | タイムアウト / バッファ |
|---|---|---|---|---|---|
| `origin.<公開ドメイン>`（default） | — | — | — | — | `/.well-known/acme-challenge/` を返し、ほかは 404。**`X-Origin-Verify` の検査なし**（404 しか返さないため） |
| `auth.<公開ドメイン>` | oauth2-proxy | — | — | 既定 1 MB | `/` は 204、`/oauth2/` を oauth2-proxy へ |
| `dify.<公開ドメイン>` | `:80` | oauth2-proxy | **`/triggers/`**（Dify プラグインの Webhook。Microsoft Graph の検証が 200 を要求するため。2026-11-07） | **100 MB** | **`proxy_buffering off`、read/send 3600 秒**（SSE 対策、2026-11-07） |
| `librechat.<公開ドメイン>` | `:3080` | oauth2-proxy | — | 既定 1 MB | 既定（60 秒） |
| `n8n.<公開ドメイン>` | `:5678` | oauth2-proxy | **`/webhook/` `/webhook-test/` `/webhook-waiting/`**（LINE などの外部 Webhook。保護は n8n 側の署名検証） | 既定 1 MB | 既定 |
| `s.<公開ドメイン>`（YOURLS） | `:8081` | oauth2-proxy | — | 既定 1 MB | 既定 |
| `books.<公開ドメイン>`（voxshelf） | `:8082` | oauth2-proxy | — | **400 MB** | 既定。`/api/` は未ログイン時に 302 ではなく **401 JSON**。`Authorization`（ID トークン）・`X-Auth-Request-Email` 等を転送。`rd` が相対 URL のときに絶対 URL へ直す処理あり |
| `hermes.<公開ドメイン>` | `:9119` | **Hermes 自身の OIDC（Entra）** | `/api/cron/fire` は外から **403** | 100 MB | `proxy_buffering off`、3600 秒。`X-Forwarded-For` を `$remote_addr` で上書き（Hermes は先頭値を信用するため） |
| `t3.<公開ドメイン>`（T3 Code） | `:3773` | **T3 Code のデバイスペアリング** | — | 100 MB | `proxy_buffering off`、3600 秒（2026-11-08 追加） |
| `coder.<公開ドメイン>`（Coder） | `:7080` | **Coder 自身の OIDC（Entra `potofo-coder`）** | — | 無制限（`0`） | `proxy_buffering off`、3600 秒。`X-Forwarded-For` は **`$http_x_forwarded_for`**（CloudFront が右端に付けた利用者の IP を渡す。Coder は右から読み、`<WireGuard通信IP(Lightsail)>` 以外の最初の値を採る）（2026-11-15 追加） |

> **注意**: `librechat` / `n8n` / `s` / `books` には `proxy_buffering off` が無く、`proxy_read_timeout` も既定（60 秒）です。
> 応答の最初のバイトまでに 30 秒以上かかると CloudFront 側で 504 になります（[03 §5](03-cloudfront.md#5-運用上の注意)）。
> LibreChat の応答は SSE なので、遅延やタイムアウトが出たら dify と同じ設定を入れるのが第一候補です。

## 5. 実測（2026-11-15、CloudFront 経由）

| URL | 応答 | 意味 |
|---|---|---|
| `https://auth.<公開ドメイン>/` | 204 | 正常 |
| `https://dify.<公開ドメイン>/` | 302 | Entra ログインへ |
| `https://n8n.<公開ドメイン>/` | 302 | 同上 |
| `https://books.<公開ドメイン>/` | 302 | 同上 |
| `https://hermes.<公開ドメイン>/` | 302 | Hermes 自身のログインへ |
| `https://t3.<公開ドメイン>/` | 200 | T3 Code（ペアリング画面） |
| `https://coder.<公開ドメイン>/healthz` | 200 | Coder（2026-11-15 追加。ログインは Entra だけ） |
| `https://origin.<公開ドメイン>/`（直接） | 404 | default server |
| `https://dify.<公開ドメイン>/` を Lightsail へ直接 | **403** | `X-Origin-Verify` が機能している |

## 6. ファイルの整理状況

`/home/ubuntu/frontstack/` には、`nginx.conf`・`nginx.conf.template`・`nginx.conf.running` それぞれの
日付付き `.bak` が 30 個ほどあります（2026-08-13 〜 2026-11-07）。
**設定の正本が Lightsail 上にしかなく、履歴管理も手作業のコピーだけ**です。→ README の指摘 #2（非公開）

## 7. 再調査コマンド（Lightsail 上で）

```bash
cd /home/ubuntu/frontstack
sudo docker compose ps
sudo docker exec frontstack-nginx-1 nginx -T 2>/dev/null | grep -nE 'server_name|proxy_pass|client_max_body_size|proxy_read_timeout|proxy_buffering'
#   ↑ nginx -T の全文には X-Origin-Verify の秘密値が含まれる。全文を文書やチャットに貼らないこと
sed -E 's/=.*/=***/' oauth2.env   # キー名だけ確認
```
