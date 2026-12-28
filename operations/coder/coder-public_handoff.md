# Coder を coder.<公開ドメイン> で公開し Entra ID 認証にする構成（現状）

- **初版**: 2026-11-15（構成案として作成）
- **改訂**: 2026-11-19（適用後の現状に合わせて書き直した）
- **宛先**: <自宅サーバー> 上の Coder（`/docker/coder`）と、前段（AWS CloudFront / Route53 / ACM / Lightsail nginx / WireGuard / Entra ID）をまとめて引き継ぐ AI エージェント
- **目的**: Coder を `https://coder.<公開ドメイン>` でインターネットに公開し、ログインを Microsoft Entra ID（OIDC）にする。自宅 LAN からも同じ URL で使う。ブラウザ（code-server を含む）と VS Code Desktop の両方から使う
- **状態**: ✅ 適用済み（2026-11-15）。適用の手順は [coder構築手順書.md](coder構築手順書.md)、結果は [coder構築手順書_実行結果.md](coder構築手順書_実行結果.md)、この案へのレビューは [coder-handoff-review.md](coder-handoff-review.md)
- **この文書の置き場所**: 公開フォーク `potofo/coder` のブランチ `potofo/selfhost-deployment` の `operations/coder/`。秘匿値は `<…>` のプレースホルダーにしてある（§9）

---

## 1. 要点

1. **アクセス URL は `https://coder.<公開ドメイン>` の 1 つだけ。** Coder はアクセス URL を 1 つしか持てず、OIDC のコールバック、Cookie、VS Code 拡張機能が保存する接続先、ワークスペースのエージェントの接続先が、すべてこの URL に依存する。
2. **自宅 LAN からも、インターネット側と同じ URL（CloudFront 経由）で使う。** LAN 専用の URL は作らない（§6）。VS Code Desktop の通信は、条件が合えば LAN 内で直接つながる（§2.3）。
3. **ログインは Entra ID の OIDC だけ。** パスワードログイン、Coder 社が管理する GitHub ログイン、OIDC での新規登録は止めてある。ユーザーは管理者が Coder で作り、Entra のエンタープライズアプリで「割り当てが必要」にした人だけが入れる。
4. **TLS は CloudFront（ACM の `*.<公開ドメイン>`）で終端する。** Lightsail から <自宅サーバー> までは WireGuard の中を HTTP で通す。CloudFront を迂回した Lightsail への直接アクセスは、`X-Origin-Verify` ヘッダーの検査で 403 にしている。
5. **7080 番は IPv4 だけに公開し、Lightsail（`<WireGuard通信IP(Lightsail)>`）からだけ受け付ける。** `DOCKER-USER` の `CODER` チェーン（`ops/firewall.sh`、`coder-firewall.service`）で絞る。IPv6 には公開しない。
6. **Coder の版は `v2.39.9` に固定**（`latest` をやめた。2026-12-10 に v2.39.1 から v2.39.6 に更新（[手順書](coderアップデート手順書_v2.39.1-v2.39.6.md)）、2026-12-18 に v2.39.7 に更新（[手順書](coderアップデート手順書_v2.39.6-v2.39.7.md)）、2026-12-26 に v2.39.9 に更新（[手順書](coderアップデート手順書_v2.39.7-v2.39.9.md)））。
7. **Owner は Entra の OIDC ユーザー `potofo`。** パスワードの旧ユーザー `<管理者ユーザー名>` は OIDC に切り替えられなかったため（§7）、新しいユーザーを作り、ワークスペースを `potofo/development` として作り直した。
8. コミュニティ版（ライセンスなし）で運用する。Group Sync、Role Sync、SCIM は Premium のため使えない。ユーザーの停止は Coder 側で手動で行う（§8）。

---

## 2. 全体の構成

### 2.1 経路

```
[ブラウザ / VS Code Desktop]（インターネット、自宅 LAN のどちらからでも）
        │ https://coder.<公開ドメイン>（TLS は CloudFront が終端。ACM の *.<公開ドメイン>）
        ▼
[CloudFront] ──https──▶ [Lightsail nginx（<Lightsailインスタンス>）] ──http（WireGuard）──▶ [<自宅サーバー> <WireGuard通信IP(自宅サーバー)>:7080]
  ・キャッシュ無効            ・X-Origin-Verify が一致しなければ 403                   └ コンテナ coder-coder-1（coderd v2.39.1）
  ・WebSocket を通す          ・Host: coder.<公開ドメイン> を転送                          ├ PostgreSQL（coder-database-1）
  ・X-Origin-Verify を付ける  ・X-Forwarded-Proto: https                                 └ Docker で各ワークスペースを起動
                              ・X-Forwarded-For は CloudFront の値をそのまま渡す
                              ・WebSocket の Upgrade を転送

[ワークスペースのコンテナ]（<自宅サーバー> 上の Docker）
  └ Coder エージェント ──https──▶ coder.<公開ドメイン>（上と同じ経路で coderd に接続する）
```

- Lightsail から <自宅サーバー> への接続元は、常に `<WireGuard通信IP(Lightsail)>`（WireGuard の Lightsail 側アドレス）。
- Lightsail の WireGuard のエンドポイントは `<Lightsail公開IP>:51820`、<自宅サーバー> 側は `wg0` の `<WireGuard通信IP(自宅サーバー)>`。
- Coder は `X-Forwarded-For` を右から読み、信頼する送信元（`CODER_PROXY_TRUSTED_ORIGINS`）以外の最初のアドレスを利用者の IP とする（`coderd/httpmw/realip.go`）。そのため Lightsail nginx は `X-Forwarded-For` を上書きせず、CloudFront が右端に付けた利用者の IP を残す（[05-lightsail-frontstack.md](../reference/aws/05-lightsail-frontstack.md)）。監査ログのログイン元が利用者のグローバル IP になることを確認済み。
- ワークスペースのエージェントもアクセス URL（CloudFront）経由で coderd につなぐ。**インターネット回線が切れると、ワークスペースは coderd から切断される**（LAN 内でも同じ）。

### 2.2 ログインの流れ

1. `https://coder.<公開ドメイン>/` を開くと、ログイン画面に Entra のボタン（「Microsoft Entra ID でサインイン」）だけが出る。
2. Entra でサインインする（多要素認証と条件付きアクセスはここで効く）。割り当てのない Entra ユーザーは Entra 側で拒否される（AADSTS50105）。
3. `https://coder.<公開ドメイン>/api/v2/users/oidc/callback` に戻り、Coder が ID トークンを検証してセッションを作る。Coder にユーザーがいなければ、新規登録は止めてあるのでログインできない。
4. ブラウザのセッションは、Entra のトークンが切れると、Coder がリフレッシュトークンで更新を試みる。Entra でアカウントが無効になっていれば、そこで切れる（`coderd/httpmw/apikey.go` の OIDC リフレッシュ処理）。そのため、スコープに `offline_access` を入れている。

### 2.3 VS Code Desktop の接続とセキュリティ

1. ブラウザで Entra にサインインした後、ワークスペース画面の「VS Code Desktop」ボタンを押すと、Coder が VS Code 用の API キーを新しく発行し、`vscode://` のリンクで VS Code に渡す（`site/src/modules/resources/VSCodeDesktopButton/VSCodeDesktopButton.tsx`）。
2. VS Code の Coder 拡張機能は、このキーで coderd に認証し、ワークスペースとの間に **WireGuard（Tailscale の技術）** のトンネルを張る。中継（DERP）は coderd 経由の WebSocket、条件が合えば UDP で直接つながる。
3. SSH はトンネルの中で通信の形式として使っているだけで、エージェントの SSH サーバーはクライアント認証をしない（`agent/agentssh/agentssh.go` の `NoClientAuth: true`）。**SSH の公開鍵認証ではない。** 守りの要は、Coder の API キーと Coder の権限判定。
4. **VS Code 用のキーは Entra と連動しない。** ログインの種類が `password` として発行され（`coderd/apikey.go` の `postAPIKey`）、Entra への確認をしない。そこで、使っても有効期限を延ばさない設定（`CODER_DISABLE_SESSION_EXPIRY_REFRESH=true`）にし、既定の有効期限を 168h にした。Entra でアカウントを無効にしたときは、Coder でも Suspend する（§8）。
5. 自宅 LAN の PC からは、NAT 越えがうまくいけば UDP で直接つながり、CloudFront を通らない。うまくいかなければ CloudFront 経由の中継になる（どちらでも WireGuard で暗号化される）。インターネット側のクライアントも直接接続を試みる。`CODER_BLOCK_DIRECT` は設定していない（D3）。
6. CloudFront の応答タイムアウト（30 秒）で切れないかは、Coder が WebSocket と SSE の両方で 15 秒ごとに heartbeat を送るので問題ない（[coder-handoff-review.md](coder-handoff-review.md) §2）。

---

## 3. <自宅サーバー> 側の設定（現状）

### 3.1 `compose.override.yaml`

このブランチの [`compose.override.yaml`](../../compose.override.yaml) が、実際に使っているファイルそのもの。要点は次のとおり。

| 設定 | 値 | 理由 |
|---|---|---|
| `image` | `ghcr.io/coder/coder:v2.39.9` | 版の固定 |
| `group_add` | `"983"` | Docker ソケットを使うため（ホストの docker グループ）。upstream の `compose.yaml` は変えない |
| `ports: !override` | `"0.0.0.0:7080:7080"` | IPv4 だけに公開する（IPv6 の素通りを防ぐ） |
| `CODER_ACCESS_URL` | `https://coder.<公開ドメイン>`（`secrets/compose.env`） | |
| `CODER_WILDCARD_ACCESS_URL` | `*.coder.<公開ドメイン>`（`secrets/compose.env`、2026-12-05） | サブドメイン型のワークスペースのアプリ（テンプレート `dify` の「Dify」など）。[coderワイルドカードURL手順書.md](coderワイルドカードURL手順書.md) |
| `CODER_PROXY_TRUSTED_HEADERS` / `_ORIGINS` | `X-Forwarded-For` / `<WireGuard通信IP(Lightsail)>/32`（`secrets/compose.env`） | Lightsail からの `X-Forwarded-For` だけを信用する |
| `CODER_SECURE_AUTH_COOKIE` / `CODER_STRICT_TRANSPORT_SECURITY` | `true` / `31536000` | |
| `CODER_DERP_FORCE_WEBSOCKETS` | `true` | CloudFront は WebSocket 以外の Upgrade を通さない |
| `CODER_OIDC_ISSUER_URL` | `https://login.microsoftonline.com/<EntraテナントID>/v2.0`（`secrets/compose.env`） | |
| `CODER_OIDC_CLIENT_ID` / `_SECRET` | `secrets/coder-oidc.env`（`env_file`） | |
| `CODER_OIDC_SCOPES` | `openid,profile,email,offline_access` | `offline_access` はブラウザのセッションを Entra と連動させるため |
| `CODER_OIDC_IGNORE_EMAIL_VERIFIED` | `true` | Entra の ID トークンには `email_verified` が無い |
| `CODER_OIDC_ALLOW_SIGNUPS` | `false` | ユーザーは管理者が作る。テナントのメールのドメインが複数あり、`CODER_OIDC_EMAIL_DOMAIN` では絞れないため |
| `CODER_OAUTH2_GITHUB_DEFAULT_PROVIDER_ENABLE` | `false` | Coder 社が管理する GitHub ログインを止める |
| `CODER_DISABLE_PASSWORD_AUTH` | `true` | |
| `CODER_DISABLE_SESSION_EXPIRY_REFRESH` | `true` | 使っても有効期限を延ばさない |
| `CODER_SESSION_DURATION` | `24h` | ブラウザのセッション |
| `CODER_DEFAULT_TOKEN_LIFETIME` | `168h` | VS Code 用のキーの既定（D2） |
| `CODER_MAX_TOKEN_LIFETIME` / `CODER_MAX_ADMIN_TOKEN_LIFETIME` | `720h` / `168h` | |

- **秘匿値の渡し方:** `secrets/compose.env` の値は、`/docker/coder/.env`（`secrets/compose.env` へのシンボリックリンク）経由で、docker compose の変数展開で渡す。upstream の `compose.yaml` が `environment` に `CODER_ACCESS_URL: "${CODER_ACCESS_URL}"` を持ち、`environment` は `env_file` より優先されるため、`env_file` では上書きできない。`.env` が無いと、docker compose は `:?` のエラーで止まる（空の値で起動しない）。
- 2026-11-19 にこの形に変えたとき、`docker compose config --hash coder` が稼働中のコンテナと同じ（作り直しなし）であることを確かめた。
- 使わない設定: `CODER_REDIRECT_TO_ACCESS_URL`（ホストから `http://127.0.0.1:7080` で行う緊急時の操作まで公開 URL に転送されるため）、`CODER_OIDC_EMAIL_DOMAIN`（上記）、`CODER_BLOCK_DIRECT`（D3）。

### 3.2 `secrets/`（Git の対象外。`700`、中身は `600`）

| ファイル | 中身 | 使うもの |
|---|---|---|
| `compose.env` | `CODER_ACCESS_URL`、`CODER_PROXY_TRUSTED_ORIGINS`、`CODER_OIDC_ISSUER_URL` | `compose.override.yaml`（`.env` 経由） |
| `coder-oidc.env` | `CODER_OIDC_CLIENT_ID`、`CODER_OIDC_CLIENT_SECRET` | `compose.override.yaml`（`env_file`） |
| `firewall.env` | `CODER_FW_PORT`、`CODER_FW_ALLOW` | `ops/firewall.sh` |
| `coderserver-with-ai.variables.yaml` | テンプレートの変数（§3.5） | `coder templates push --variables-file` |
| `placeholders.tsv` | 文書の実値とプレースホルダーの対応表（§9） | `ops/render-secrets.sh` |

見本（値は空）は [`secrets.example/`](../../secrets.example/)。client secret の期限は 1 年（D5。期限の 1 か月前に更新する）。

### 3.3 試験用 nginx（7443 番）

撤去済み（`coder-nginx-1`、`nginx/`、ローカル CA の秘密鍵）。運用者の Windows に登録した試験用ローカル CA（拇印 `<試験用ローカルCAの拇印>`）の削除は、運用者の残作業（[実行結果](coder構築手順書_実行結果.md) §4）。

### 3.4 ファイアウォール（[`ops/firewall.sh`](../../ops/firewall.sh)、`coder-firewall.service`）

```
-A CODER -i docker0 -j RETURN                       # ワークスペースのコンテナからの通信は対象外
-A CODER -i br+ -j RETURN                           # compose のネットワーク内の通信は対象外
-A CODER -s <WireGuard通信IP(Lightsail)>/32 -p tcp -m conntrack --ctorigdstport 7080 --ctdir ORIGINAL -j RETURN
-A CODER -p tcp -m conntrack --ctorigdstport 7080 --ctdir ORIGINAL -j DROP
-A CODER -j RETURN
-A DOCKER-USER -j CODER                              # 先頭に入れる
```

- 値は `secrets/firewall.env` から読む。読めないときは、今のルールに触れる前にエラーで止まる（7080 番を開けたままにしない）。
- ホスト自身からの `http://127.0.0.1:7080` は `DOCKER-USER` を通らないので、緊急時の操作（§8）はそのまま使える。
- LAN（`<自宅LANネットワーク>/24`）や SoftEther（`<SoftEtherネットワーク>/24`）からの `http://<自宅サーバーLAN_IP>:7080` は使えない。

### 3.5 テンプレート

- Coder 上のテンプレート名は `coder-server`（以前は `docker`）、有効な版は `ja-locale-26-tmux-button`（2026-12-29。ワークスペースの画面に「tmux」ボタンを追加）。その前の `ja-locale-25-antigravity-cli`（2026-12-29）で Gemini CLI の後継の Antigravity CLI を追加した。その前の `ja-locale-24-grok-cli`（2026-12-29）で Grok CLI を追加した。以前の `ja-locale-21-guide-kiro-vscode`（2026-11-28。チュートリアルに Kiro for VS Code の手順を追加）。その前の `ja-locale-20-kiro-ext` で Kiro for VS Code を追加した。その前の `ja-locale-19-workspace-mount`（2026-11-22）で §3.6 のマウントを追加した。それより前の版の履歴は [実行結果](coder構築手順書_実行結果.md) §7。
- このブランチの [`templates-backup/coderserver-with-ai/`](../../templates-backup/coderserver-with-ai/) は、その版を写し、ホスト固有の値（ワークスペースの中の Docker のネットワーク、ホスト名）を Terraform の変数にしたもの。変数に実値を入れると Coder 上の版と同じ内容になる。Coder 上の版は変数化していない（[templates-backup/README.md](../../templates-backup/README.md)）。
- 主な中身:
  - code-server（日本語、`--reconnection-grace-time 2592000`、最初はフォルダーを開かない、ダイアログと Git のクローン先は `~/projects`）
  - Claude Code（VS Code 拡張機能と CLI）、Kiro for VS Code（code-server の拡張機能。Open VSX の `kiro.kiro-for-vscode`）、Kiro CLI、Grok CLI、Antigravity CLI（`agy`）、Node.js、Python、`tmux`（`claude-tmux` で切断しても動かし続ける。ワークスペースの画面の「tmux」ボタンでも開ける）
  - ワークスペースごとの Docker（dind。unix ソケットだけで待ち受け、TCP の 2375 番は開けない）
  - 「ようこそ」画面のチュートリアル（拡張機能 `potofo.workspace-guide`）
- code-server の Webview（Claude Code のパネルなど）は Service Worker を使うため HTTPS が必須。`https://coder.<公開ドメイン>` で表示されることを確認する（手順書 手順 9 の #5）。

### 3.6 共有の作業フォルダ（`~/workspace`、2026-11-22）

hermes の作業フォルダ（ホストの `<共有の作業フォルダ(ホスト)>`）を、ワークスペースの `~/workspace` に読み書きできる形でマウントできるようにした。

| 項目 | 内容 |
|---|---|
| 切り替え | テンプレートのパラメーター `mount_workspace_folder`（bool、既定はオフ、後から変更できる）。ワークスペースの Settings → Parameters でオンにし、「Update and restart」で反映する。`potofo/development` はオン |
| 方式 | テンプレートの `docker_container` の `volumes`（バインドマウント）。ワークスペースを削除しても、外れるのはマウントだけで、ホストのフォルダは消えない |
| ホストのパス | テンプレートで固定。ワークスペースごとに自由に入力させない（ホストの任意のパスをマウントできてしまうため） |
| 権限 | ホストのフォルダに ACL を付けた。UID 1000（ワークスペースの `coder`。ホストでは `tsutomu`）に `rwX`、既定の ACL に UID 1000 と `hermes`（UID 10000）の `rwX`。どちらが作ったファイルも、もう一方が書き換えられる。変更前の ACL は `secrets/backup-acl-20261122-012551.txt`（`setfacl --restore` で戻せる） |
| Claude Code | 起動スクリプトで `~/workspace` も信頼済みにしている（確認のダイアログを出さない） |

採らなかった方法: ホスト側で `mount --bind` をホームのボリュームの中に重ねる方法は、ワークスペースを削除したときに Docker がボリュームを中身ごと消し、重ねたフォルダの中身まで消す危険があるため採らなかった。シンボリックリンクは、コンテナの中からホストのパスが見えないため使えない。

---

## 4. 前段の設定（現状）

| 項目 | 値 | 詳細 |
|---|---|---|
| Entra のアプリ | `potofo-coder`（appId `<AppID:potofo-coder>`） | [04-entra-apps.md](../reference/azure/04-entra-apps.md) |
| リダイレクト URI | `https://coder.<公開ドメイン>/api/v2/users/oidc/callback` | |
| issuer | `https://login.microsoftonline.com/<EntraテナントID>/v2.0` | [03-entra-tenant.md](../reference/azure/03-entra-tenant.md) |
| 委任のアクセス許可 | `openid profile email offline_access`（管理者の同意済み） | |
| ID トークンの任意クレーム | `email`、`preferred_username` | |
| ログインできる人 | エンタープライズアプリで「割り当てが必要」をオンにし、割り当てた人だけ | |
| client secret | 1 年。期限は `potofo-coder`（2027-11-14） | |
| Route53 | `coder.<公開ドメイン>` の A と AAAA（CloudFront へのエイリアス） | [01-route53.md](../reference/aws/01-route53.md) |
| CloudFront | 代替ドメイン名に `coder.<公開ドメイン>`。`Managed-CachingDisabled`、`Managed-AllViewer`。`X-Origin-Verify` を付ける | [03-cloudfront.md](../reference/aws/03-cloudfront.md) |
| Lightsail nginx | `coder.<公開ドメイン>` → `http://<WireGuard通信IP(自宅サーバー)>:7080`。`proxy_buffering off`、タイムアウト 3600 秒、`client_max_body_size 0`、WebSocket 対応、`X-Forwarded-For` は上書きしない | [05-lightsail-frontstack.md](../reference/aws/05-lightsail-frontstack.md) |
| ワークスペースのアプリ（`*.coder`、2026-12-05） | ACM（us-east-1）の証明書 `*.coder.<公開ドメイン>`（ID `<ACM証明書ID(coderアプリ)>`、DNS 検証の CNAME は自動更新のため残す）。CloudFront の**別の配信** `<CloudFront配信ID(coderアプリ)>`（`<CloudFront配信ドメイン(coderアプリ)>.cloudfront.net`。オリジン、`X-Origin-Verify`、ポリシーは上の配信と同じ）。Route53 の `*.coder.<公開ドメイン>` の A と AAAA。Lightsail nginx の `server_name *.coder.<公開ドメイン>` のブロック（中身は coder と同じ、Hermes の location はなし）。既存の配信と証明書は変えていない | [coderワイルドカードURL手順書.md](coderワイルドカードURL手順書.md)、[実行結果](coderワイルドカードURL手順書_実行結果.md) |

---

## 5. 確認方法

```sh
cd /docker/coder

# 1. 設定の反映（値そのものは表示しない）
docker compose config --hash coder                                # 稼働中のコンテナのラベル com.docker.compose.config-hash と同じ
docker exec coder-coder-1 sh -c 'test -n "$CODER_OIDC_CLIENT_SECRET" && echo "secret: set"'

# 2. 公開 URL
curl -s https://coder.<公開ドメイン>/healthz                      # OK
curl -s https://coder.<公開ドメイン>/api/v2/users/authmethods     # password と github が false、oidc が true
curl -s -o /dev/null -w "%{http_code} %{redirect_url}\n" https://coder.<公開ドメイン>/api/v2/users/oidc/callback
# 合格: 307 で login.microsoftonline.com/<EntraテナントID>/oauth2/v2.0/authorize へ

# 3. ファイアウォール
iptables -S CODER                                                  # §3.4 のとおり
# LAN の別の端末から: curl -m5 http://<自宅サーバーLAN_IP>:7080/healthz → タイムアウトすること

# 4. 文書に実値が残っていないか（コミットの前に）
ops/render-secrets.sh check
```

ブラウザと VS Code での確認項目は、手順書の手順 9。2026-11-15 時点の残りは [実行結果](coder構築手順書_実行結果.md) §4。

---

## 6. 自宅 LAN からのアクセスについての判断

LAN 内では `coder.<公開ドメイン>` を `<自宅サーバーLAN_IP>` に向ける（スプリット DNS）案も検討したが、採らなかった（D4）。

| 案 | 内容 | 判断 |
|---|---|---|
| A（採用） | LAN からも CloudFront 経由で `https://coder.<公開ドメイン>` を使う | URL、証明書、OIDC が 1 通りで済む。VS Code の通信は直接接続が使えれば LAN 内で完結する。欠点は、ダッシュボードの通信がインターネットを往復することと、回線断のときに使えないこと |
| B | LAN の DNS（ルーター `<自宅ルーターIP>`）で `coder.<公開ドメイン>` を `<自宅サーバーLAN_IP>` に向け、<自宅サーバー> で TLS を終端する | **<自宅サーバー> の 443 番は SoftEther（`vpnserver`）が使っている。** インターネット側と LAN 側でポートが変わると URL が 1 つにならない。証明書も、ACM の証明書はエクスポートできないため、Let's Encrypt（Route53 の DNS-01）で別に取る必要がある |
| C | LAN 用に別の URL を用意する | Coder のアクセス URL は 1 つなので、OIDC のコールバックが公開 URL に戻り、LAN 用の URL ではログインできない |

回線断のときも LAN から使いたい、という要件が出たら、B を改めて設計する。そのときは、ワークスペースのエージェントもアクセス URL を使うため、Docker のコンテナからも `coder.<公開ドメイン>` が LAN 側に解決されるようにする必要がある（テンプレートの `docker_container` に `host` ブロックを足すなど）。

---

## 7. 構成案からの変更点（適用時に決めたこと）

| # | 構成案（初版） | 現状 | 理由 |
|---|---|---|---|
| 1 | 既存の `<管理者ユーザー名>` を OIDC に切り替える | 新しい OIDC ユーザー `potofo` を Owner にし、ワークスペースを `potofo/development` として作り直した（ホームは丸ごと複製）。旧ワークスペースは停止して残してある | 切り替えには Entra から来るメールと Coder のメールの一致が必要。旧ユーザーのメール `<管理者メール(ISP)>` は Microsoft アカウント `<管理者メール(Microsoftアカウント)>` のエイリアスで、ゲストとして招待できなかった（D1 = B） |
| 2 | 開発用トンネルは公開と同時に止める | 公開作業の前に、手順 0 として先に止めた | `CODER_ACCESS_URL` が空だったため、トンネルでインターネットに出ていた |
| 3 | `CODER_OIDC_EMAIL_DOMAIN` で絞る | 新規登録を止め（`CODER_OIDC_ALLOW_SIGNUPS=false`）、Entra の「割り当てが必要」で絞る | テナントのメールのドメインが複数ある |
| 4 | パスワードログインだけ止める | GitHub の既定のログインも止めた | Coder は既定で Coder 社管理の GitHub ログインを有効にしている |
| 5 | Lightsail nginx は `X-Forwarded-For` を接続元で上書きする | 上書きしない | Coder は `X-Forwarded-For` を右から読むため、上書きすると監査ログの IP が Lightsail になる |
| 6 | `compose.yaml` の `"7080:7080"` のまま | IPv4 だけに公開（`ports: !override`） | `ip6tables` 側に絞りがなく、IPv6 で素通りしていた |
| 7 | 版の固定は公開後 | 公開と同時に `v2.39.1` に固定 | |
| 8 | ファイアウォールは Lightsail だけ許可 | `docker0` と `br+` からの通信も対象外にした | ワークスペースのコンテナとの通信を止めないため |
| 9 | 秘匿値を `compose.override.yaml` に直接書く | `secrets/` から読む（2026-11-19） | 公開フォークで管理するため |

---

## 8. 運用と緊急時の手順

### 8.1 ユーザーを追加するとき

1. Entra のエンタープライズアプリ `potofo-coder` で、その人を割り当てる。
2. Coder でユーザーを作る（ログインの種類は OIDC、メールは Entra の ID トークンの `email` と同じ）。

### 8.2 ユーザーをやめさせるとき

1. Entra でアカウントを無効にする（またはアプリの割り当てを外す）。ブラウザのセッションは、次のトークン更新のときに切れる。
2. **Coder でもユーザーを Suspend する**（Deployment → Users）。Suspend すると、そのユーザーの VS Code 用のキーとトークンがすぐに使えなくなる。1 だけでは、VS Code からの接続が最長で `CODER_DEFAULT_TOKEN_LIFETIME`（168h）残る。

### 8.3 Entra にログインできなくなったとき（緊急時）

ホストに SSH で入り、ホストの中から操作する（7080 番は `127.0.0.1` からなら使える）。

```sh
docker exec -it coder-coder-1 coder server create-admin-user --help
# 一時的にパスワードログインを戻す場合は、compose.override.yaml の CODER_DISABLE_PASSWORD_AUTH を "false" にして docker compose up -d
```

### 8.4 作業用ユーザー `claude-operator` とトークン（2026-11-22）

テンプレートの更新などを CLI で行うための専用ユーザー。Owner のトークンを長く置かないために作った。

| 項目 | 内容 |
|---|---|
| ユーザー | `claude-operator`。役割は Template Admin だけ。ログインの種類は oidc、メールは実在しない `claude-operator@example.invalid`（Entra にこのユーザーはおらず、パスワードログインも止めてあるので、誰もログインできない。使えるのはトークンだけ） |
| サービスアカウントにしなかった理由 | ログインの種類 `none`（サービスアカウント）は Premium の機能（`coderd/users.go`） |
| トークン | 名前 `claude-operator-20261218`（2026-12-18 に作り直した。前の `claude-operator` は削除）、30 日（`CODER_MAX_TOKEN_LIFETIME` の上限）。`secrets/coder-operator-token.txt`（`600`）。期限 2027-01-17（JST） |
| できないこと | ほかのユーザーのワークスペースの Update や設定変更（利用者が画面で行う） |

使い方:

```sh
cd /docker/coder
O=$(cat secrets/coder-operator-token.txt)
docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder templates versions list coder-server
```

トークンの作り直し（期限の前に。名前はユーザーごとに重複できないので、日付を付けた新しい名前で作ってから古いものを消す）:

```sh
cd /docker/coder
O=$(cat secrets/coder-operator-token.txt)
c() { docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$1" coder-coder-1 coder "${@:2}"; }
( umask 077; c "$O" tokens create --name claude-operator-$(date +%Y%m%d) --lifetime 720h > secrets/coder-operator-token.txt.new )
N=$(tr -d '[:space:]' < secrets/coder-operator-token.txt.new)
c "$N" users show me -o json | jq -r .username                       # claude-operator と出ることを確かめる
mv secrets/coder-operator-token.txt.new secrets/coder-operator-token.txt
c "$N" tokens list                                                  # 古いトークンの名前を確かめて
c "$N" tokens rm <古いトークンの名前> --delete
```

期限が切れてしまったときは、Owner（`potofo`）が画面で一時的なトークンを作り、`coder tokens create --user claude-operator --name claude-operator --lifetime 720h` で作り直す。一時的なトークンは作業の後に削除する。

### 8.5 切り戻し

手順書の §14 のとおり。DNS（Route53 の `coder.<公開ドメイン>`）を消すのが、インターネットから遮断する最短の方法。

---

## 9. このブランチでの秘匿値の扱い

- 秘匿値（ドメイン、IP、メールアドレス、AWS と Entra の ID、ユーザー名、ホスト名、人名）は `<…>` のプレースホルダーにしてある。対応表は `secrets/placeholders.tsv`（Git の対象外）。
- 文書を手元で実値に戻すには `ops/render-secrets.sh render operations <リポジトリの外の出力先>`。新しく文書を取り込むときは `ops/render-secrets.sh sanitize <file>...` で伏せ字にし、コミットの前に `ops/render-secrets.sh check` で実値が残っていないことを確かめる。
- 公開されている定数（Microsoft Graph や `openid` などの権限の ID、CloudFront の管理ポリシーの ID）、`127.0.0.1`、`0.0.0.0`、Docker の既定の `172.17.0.0/16`、GitHub のアカウント名 `potofo` は、そのまま残している。
- リンク先のうち、このブランチにコピーしていない文書は「（非公開）」と書いてある。

---

## 10. 守ってほしいこと

- client secret、API キー、トークンを、画面、ログ、ドキュメント、Git に出さない。`secrets/` と `.env` は Git の対象外のまま。
- `/docker/coder` は稼働中のディレクトリで、ブランチ `potofo/selfhost-deployment` のまま使う。**`main` に切り替えない**（`compose.override.yaml` や `ops/firewall.sh` が作業フォルダから消える）。upstream の更新は、このブランチにマージして取り込む。
- upstream のファイル（`compose.yaml` など）は変えない。ホスト固有の変更は `compose.override.yaml`、`ops/`、`templates-backup/`、`operations/`、`secrets/` に置く。
- 7080 番を Lightsail 以外に開けない。`CODER_DISABLE_PASSWORD_AUTH=true` を外したままにしない。
