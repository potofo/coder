# レビュー: coder-public_handoff.md（Coder を coder.<公開ドメイン> で公開する構成案）

- **レビュー日**: 2026-11-15
- **対象**: [coder-public_handoff.md](coder-public_handoff.md)（Coder 担当エージェント作成、2026-11-15）。このレビューの対象は構成案の初版。構成案は 2026-11-19 に適用後の現状に合わせて書き直したので、引用している節番号や記述は初版のもの
- **確認方法**: <自宅サーバー> の実機（`/docker/coder`・稼働中のコンテナ・Coder の API・Coder のソース）、Lightsail の nginx 設定、AWS / Entra の現況（docs/（非公開））と突き合わせた。変更は一切していない
- **結論**: 構成の方向性（CloudFront → Lightsail nginx → WireGuard → `:7080`、Coder 自身の OIDC で Entra 認証、TLS は CloudFront で終端）は妥当で、既存の hermes・T3 Code と同じ型に収まっている。
  ただし、**そのまま実施すると失敗するか、意図と違う結果になる箇所が 6 つ** あり、さらに **案に書かれていない現在の公開状態**（下の #1）がある。
  これらを直した手順書を [coder構築手順書.md](coder構築手順書.md) として作り直した

## 1. 指摘事項

| # | 重要度 | 対象 | 内容 | 手順書での扱い |
|---|---|---|---|---|
| 1 | 🔴 緊急 | （案に記載なし） | **Coder はいま、Coder 社の開発用トンネルでインターネットに公開されている。** `CODER_ACCESS_URL` が空のため `https://<開発用トンネルID>.pit-1.try.coder.app` が有効で、外から `healthz` が 200 を返す（2026-11-15 実測）。ログイン方法はパスワードと GitHub が有効で、トークンの上限は試験用の 100 年のまま。監査ログに不審なログインはなかった（接続元は LAN・試験用 nginx・ホストの CLI のみ） | **手順 0** として、公開作業とは切り離して先に止める |
| 2 | 🔴 高 | §7 手順 6 | **既存の `<管理者ユーザー名>` を OIDC に切り替える手順は、このままでは失敗する。** Coder の切り替え（`convert-login`）は、Entra から来るメールと Coder のユーザーのメールが一致しないと拒否する（`coderd/userauth.go` の `convertUserToOauth`）。`<管理者ユーザー名>` のメールは `<管理者メール(ISP)>` で、Entra のこのアドレスのユーザー（ゲスト「<利用者A(管理者)>(<ISP名>)」）は **招待を承諾していない（PendingAcceptance）** ため、サインインできない | §2 の判断事項 D1 で、A（ゲストに招待を承諾してもらい切り替える）と B（`<管理者メール(Microsoftアカウント)>` 用の OIDC ユーザーを先に作って Owner にする）から選ぶ |
| 3 | 🟠 中 | §3.1 | **GitHub ログインが残る。** Coder は既定で「Coder 社が管理する GitHub OAuth」を有効にしており、`/api/v2/users/authmethods` で `github.enabled: true` になっている。`CODER_DISABLE_PASSWORD_AUTH` だけでは消えない | `CODER_OAUTH2_GITHUB_DEFAULT_PROVIDER_ENABLE: "false"` を追加 |
| 4 | 🟠 中 | §4 nginx、§5 確認 3 | **監査ログの IP は、案の設定では利用者の IP にならない。** Coder は `X-Forwarded-For` を **右から** 読み、信頼する送信元（`<WireGuard通信IP(Lightsail)>`）以外の最初のアドレスを採る（`coderd/httpmw/realip.go`）。案の「接続元で上書き（`$remote_addr`）」も既存 vhost の `$proxy_add_x_forwarded_for` も、右端が **CloudFront のエッジの IP** になる | nginx で `proxy_set_header X-Forwarded-For $http_x_forwarded_for;`（CloudFront が右端に付けた利用者の IP をそのまま渡す）。nginx は `X-Origin-Verify` で CloudFront 以外を拒否しているので、右端は偽装できない |
| 5 | 🟠 中 | §3.4 | **IPv6 が素通りする。** compose の `"7080:7080"` は IPv4 と IPv6（`[::]:7080`）の両方に公開される（実測）。案のファイアウォールは `iptables`（IPv4）だけで、`ip6tables` の `DOCKER-USER` は空。<自宅サーバー> には IPv6 のグローバルアドレスがあり、LAN の IPv6 端末からは 7080 に直接届く。また、override の `ports:` は compose.yaml の値に **追加** されるだけで置き換わらない | override で `ports: !override ["0.0.0.0:7080:7080"]` にして IPv4 だけに公開する（Compose 5.5.1 で置き換わることを `docker compose config` で確認済み）。そのうえで IPv4 のファイアウォールを入れる |
| 6 | 🟠 中 | §4 nginx | **Lightsail の nginx の反映方法が書かれていない。** `nginx.conf` は `nginx.conf.template` の `__ORIGIN_SECRET__` を置き換えて作っている。またコンテナは `nginx.conf` を **ファイル単位で bind マウント** しているので、`mv` で置き換えるとコンテナ側は古い inode を見続け、reload しても反映されない | テンプレートの編集 → 秘密値を表示せずに生成 → **`cat > nginx.conf` で上書き（inode を保つ）** → `nginx -t` → reload の手順を明記 |
| 7 | 🟡 低 | §3.1 | **`CODER_OIDC_EMAIL_DOMAIN` を 1 つに決められない。** テナントのユーザーのメールは `outlook.jp`・`<ISPメールドメイン>`・`gmail.com` に分かれる。一方で `CODER_OIDC_ALLOW_SIGNUPS` は既定で `true` なので、Entra を通った人は自動でユーザーが作られる | `CODER_OIDC_EMAIL_DOMAIN` は設定しない。代わりに `CODER_OIDC_ALLOW_SIGNUPS: "false"` にして、Coder のユーザーは管理者が作る。入口は Entra の「割り当てが必要」で絞る（二重の制限） |
| 8 | 🟡 低 | §10 | **版の固定を「公開後」にしている。** 公開と同時に `latest` から外さないと、`pull` のたびに版が変わる | override で `image: ghcr.io/coder/coder:v2.39.1` に固定（いま動いている版） |
| 9 | 🟡 低 | §3.2 | **`secrets/` の権限が緩い。** ディレクトリが `755`、`coder-token.txt`（管理者トークン、上限 100 年）が `644` で、ホストのほかのユーザー（`t3code` など）が読める | 手順 0 で `700` / `600` に直し、手順の最後でトークンを無効化して削除 |
| 10 | 🟡 低 | §4 Route53・CloudFront・Entra | 作業の具体的なコマンドがない。Route 53 は **A と AAAA の両方** が要る（既存の 8 ホストと同じ）。CloudFront の設定取得結果には `X-Origin-Verify` の秘密値が含まれる。Entra の委任アクセス許可の管理者同意は、サービスプリンシパル `claude-cli` ではできない | AWS CLI / Azure CLI のコマンドと、秘密値を表示しない扱い、同意の代わりの方法（初回サインイン時の利用者の同意、またはポータル）を手順書に書いた |

## 2. 確認して問題なかったこと

| 案の記述 | 確認結果 |
|---|---|
| CloudFront の応答タイムアウト（30 秒）で WebSocket・SSE が切れないか（§5 の 7） | Coder は WebSocket と SSE の両方で **15 秒ごとに heartbeat** を送る（`coderd/httpapi/websocket.go`・`httpapi.go` の `HeartbeatInterval`）。30 秒の無通信切断にはかからない。運用確認として 30 分放置の確認は残す |
| DERP を WebSocket に寄せる（`CODER_DERP_FORCE_WEBSOCKETS`） | CloudFront は `Upgrade: websocket` 以外を通さないので必要。妥当 |
| `CODER_PROXY_TRUSTED_ORIGINS: <WireGuard通信IP(Lightsail)>/32` | WireGuard 経由の接続は Docker の DNAT で送信元が保たれる（hermes が `trusted_proxies = <WireGuard通信IP(Lightsail)>` で同じ前提で動いている）。妥当。ただし #4 の nginx 側の修正が必要 |
| `*.<公開ドメイン>` の ACM 証明書で足りる | `coder.<公開ドメイン>` は 1 階層なので含まれる。正しい |
| `group_add: "983"` を override へ移す | ホストの `docker` グループは GID 983（実測）。`compose.yaml` の差分はこの 2 行だけ（`git diff` で確認）。妥当 |
| 7443 番の試験用 nginx とローカル CA の撤去 | 妥当。CA の秘密鍵 `nginx/certs/ca.key` は 600 だった |
| パスワードログインを最後に止める順番、緊急時に `127.0.0.1:7080` を使う設計、`CODER_REDIRECT_TO_ACCESS_URL` を使わない判断 | 妥当 |
| LAN からも公開 URL を使う（案 A） | 妥当。<自宅サーバー> の 443 番は SoftEther が使っており、LAN 内で TLS を終端する案 B は手間が大きい |
| ホストの OS | `/etc/os-release` は **Ubuntu 24.04.5 LTS**（案の §9-7 のとおり。26.04 ではない） |

## 3. 判断が必要な事項（手順書 §2 に集約）

案の §9 の未決事項を、上の指摘を反映して整理し直した。推奨を付けてある。

| # | 事項 | 推奨 |
|---|---|---|
| D1 | Owner を Entra に移す方法（指摘 #2） | **A**: ゲスト「<利用者A(管理者)>(<ISP名>)」に招待を承諾してもらい、`<管理者ユーザー名>` を切り替える（Owner とワークスペース `development` をそのまま引き継げる） |

> **追記（2026-11-15）: D1 は B に決定した。**
> A は実現できないことが分かった。`<管理者メール(ISP)>` は `<管理者メール(Microsoftアカウント)>` と同じ Microsoft アカウントのエイリアスで、そのアカウントはすでに Member としてテナントに入っている。そのため、ゲストの招待を承諾できない。
> 未承諾のゲスト「<利用者A(管理者)>(<ISP名>)」は削除した。手順書は B を前提に書き直してある。
| D2 | VS Code 用キーの既定の有効期限 | 168h（案どおり） |
| D3 | インターネット側からの直接接続（UDP） | 許可（案どおり。`CODER_BLOCK_DIRECT` は設定しない） |
| D4 | 回線断のとき LAN から使えなくてよいか | よい（案 A どおり） |
| D5 | Entra のクライアントシークレットの期限 | 1 年（期限をカレンダーに登録し、1 か月前に更新） |
