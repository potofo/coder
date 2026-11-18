# Coder 構築手順書 ドライラン検証結果

- **検証日**: 2026-11-15
- **対象**: [coder構築手順書.md](coder構築手順書.md)（手順 0〜10、切り戻し、運用）
- **方法**: 手順書のコマンドと前提を、実機の現況と突き合わせた。**変更は一切していない**（読み取りだけ）。
  - **<自宅サーバー>**: `/docker/coder` の設定・コンテナ・iptables・WireGuard を読んだ。Coder の API は GET だけを使った。CLI は `--help` だけを実行した。
  - **compose**: 手順書の `compose.override.yaml` は、作業用ディレクトリのコピーで `docker compose config` にかけて確かめた。
  - **Coder の動き**: いま動いている v2.39.1（コミット `6e6ab22`）のソースで確かめた。
  - **Lightsail**: `/home/ubuntu/frontstack` を SSH で読んだ。`nginx -t` を実行した。テンプレートからの再生成は標準出力上でだけ行い、ファイルには書いていない。
  - **AWS**: CloudFront・ACM・Route 53 を Get / List だけで読んだ。CloudFront の設定は権限 700 の作業ディレクトリに取り、`jq` での書き換えを試したあと削除した。
  - **Entra**: Microsoft Graph を GET だけで読んだ。`az` のオプションは `--help` で確かめた。
- **結論**: 手順の流れと前提（ホスト名・ID・パス・コンテナ名・版・ネットワーク）は、ほぼ実機と一致している。
  ただし、**そのまま実行すると失敗する箇所が 2 つ**（#1・#2）、**直さないと意図と違う結果になる箇所が 1 つ**（#3）ある。ほかに軽微な指摘が 6 つある。#1〜#3 を直してから実施すること。
- **反映状況（2026-11-15）**: #1〜#8 を [coder構築手順書.md](coder構築手順書.md) に反映した（#9 は参考のため対応なし）。
  §8.2 の `ops/firewall.sh` の全文は、手順書から取り出して `bash -n` で構文を確かめた。実行はしていない。

---

## 1. 指摘事項

| # | 重要度 | 手順 | 内容 | 直し方 |
|---|---|---|---|---|
| 1 | 🔴 失敗する | 手順 4（§7） | **AWS CLI は `-o` を受け付けない。** `aws-cli/2.40.3` で `--query … -o text` を実行すると `Unknown options: -o, text` で止まる（実測）。`update-distribution` は引数の解析で失敗して**実行されない**。Route 53 の `change-resource-record-sets` も同じで、`CH` が空になり、次の `wait` も失敗する | `aws` の行の `-o text` をすべて `--output text` にする（2 か所: `update-distribution` と `change-resource-record-sets`）。`az` は `-o` を受け付けるので、手順 2 はそのままでよい |
| 2 | 🔴 失敗する | 手順 2 の 5)（§5） | **利用者の割り当て（`appRoleAssignedTo` への POST）は `claude-cli` では必ず失敗する。** `claude-cli` の Graph の権限は `Application.ReadWrite.All`・`Application.Read.All`・`Directory.Read.All`・`AuditLog.Read.All`・`Policy.Read.All` だけで、割り当てに要る `AppRoleAssignment.ReadWrite.All` がない。4) で「割り当てが必要」をオンにしているので、割り当てがないまま進むと、手順 7 のサインインが Entra で拒否される（AADSTS50105） | 「失敗した場合は」の注記ではなく、**ポータルでの割り当てを本手順にする**。Entra 管理センター → エンタープライズアプリ → `potofo-coder` →「ユーザーとグループ」→ <利用者A(管理者)>を追加。もう 1 つの方法として、`claude-cli` に `AppRoleAssignment.ReadWrite.All` を足す方法もある。ただし権限が増えるので、運用者の判断が必要 |
| 3 | 🟠 意図と違う | 手順 5 §8.2 | **写し元の `/docker/voxshelf/ops/firewall.sh` は、手順書の「次の点だけ変える」では済まない。** voxshelf の版は次の作りになっている。<br>・2 つのポート（`FRONTEND_PORT`・`API_PORT`）をループで扱う<br>・`LAN_CIDR`（既定 `<LAN既定値の例>/16`）と `WIREGUARD_CIDR`（既定 `<WireGuard既定値の例>/24`）を**許可する**<br>この 3 点を変えるだけでは、LAN と `<WireGuard既定値の例>/24` からの 7080 番が通ってしまう。一方、ルールの形が手順書に近い `/docker/hermes-agent/ops/firewall.sh` には、`--install-service` がない（hermes のユニットは手で作られている） | `ops/firewall.sh` は **hermes の版を元にする**（ポート 1 つ、`<WireGuard通信IP(Lightsail)>/32` だけ許可）。そこに、voxshelf の版から `install_service`（`--install-service`）だけを移す。§8.2 には、写すのではなく完成したスクリプトの全文を載せる。あわせて、hermes・voxshelf と同じく `-i br+ -j RETURN` も入れる（今の手順書のルールには `docker0` しかない） |
| 4 | 🟡 低 | 手順 5 §8.3・手順 7 | **コンテナの中の `coder` CLI はログインしていない。** `coder whoami` は「You are signed out」になった（`~/.config/coderv2/url` は `http://127.0.0.1:7080` で、セッションがない）。そのため、§8.3 の `coder restart <管理者ユーザー名>/development` は必ず「画面から Restart する」に落ちる。手順 7 の `coder users create` も、先に `coder login` が要る | 手順 1 で、パスワードがまだ使えるうちに `docker exec -it coder-coder-1 coder login http://127.0.0.1:7080` を実行しておく、と明記する。手順 8 で 100 年トークンを消すまでは、このログインが残っていても問題ない |
| 5 | 🟡 低 | 手順 5 | **Windows の `coder` CLI と VS Code は、いま 7443 番の試験用 nginx 経由でつないでいる。** Coder の接続ログでは、Windows の `coder ssh` / `coder ping` の接続元が `<Coderコンテナ内部IP>`（`coder-nginx-1`）になっている。手順 5 で `coder-nginx-1` を消すと、これらはつながらなくなる。手順書には、つなぎ直す手順がない | 手順 9 の #6 の前に、「運用者の Windows で `coder login https://coder.<公開ドメイン>` を実行し直す（VS Code の Coder 拡張も URL を変える）」を加える |
| 6 | 🟡 低 | 手順 7（§10） | **拒否されたときのメッセージが実際と違う。** v2.39.1 では次のようになる。<br>・Entra のメールが Coder のユーザーと一致しない場合: サインアップが無効なので **「Signups are disabled」**（403）<br>・`email` クレームも、メール形式の `preferred_username` もない場合: **「No email found in OIDC payload!」**<br>手順書の「email … not found」というメッセージは出ない | 2 つのメッセージに書き換える。Coder は `email` クレームがないと `preferred_username` を代わりに使い（`coderd/userauth.go`）、userinfo のクレームも合わせて見る。このことも書き添える |
| 7 | 🟡 低 | 手順 0（§3） | **確認の `grep` の説明が実際の出力と合わない。** トンネルを張るときのログは「Opening tunnel so workspaces can connect to your deployment. For production scenarios, specify an external access URL」で、`devtunnel` という語は含まない（`access URL` に当たって表示される）。張らないときは、どちらの語も出ない | `grep -E 'Opening tunnel\|View the Web UI' -A2` にして、「`Opening tunnel` が出ず、Web UI が `http://<自宅サーバーLAN_IP>:7080` であること」を確認条件にする。後半の `curl` による確認（200 以外）はそのままでよい |
| 8 | 🟡 低 | 手順 3（§6） | **Lightsail の `nginx.conf` は、いま `664`（グループと他人が読める）。** `X-Origin-Verify` の値を含む。手順の `chmod 600 nginx.conf` で本体は直るが、同じ内容を写したバックアップ `nginx.conf.bak.20261107-*`（4 個）と `nginx.conf.running.bak.20261107-213143` も `664` のまま残る（`root` 所有の `running.bak` 3 個は `644`） | 手順 3 で、`chmod 600 nginx.conf.bak.* nginx.conf.running.bak.*` もあわせて行う（`root` 所有のものは `sudo`）。不要な古いバックアップは消す |
| 9 | ℹ️ 参考 | 手順 5 | 今は `CODER_WILDCARD_ACCESS_URL` に、トンネルが自動で設定した `*--<開発用トンネルID>.pit-1.try.coder.app` が入っている。アクセス URL を変えると空になり、サブドメイン形式のアプリとポート転送の URL は使えなくなる。code-server のアプリは `subdomain: false`（パス形式）なので影響しない | 対応は不要。サブドメイン形式が要るようになったら、`*.<公開ドメイン>` の証明書・DNS・CloudFront の別名と合わせて別途設計する |

---

## 2. 確認して問題なかったこと

### 2.1 <自宅サーバー>（`/docker/coder`）

| 手順書の前提 | 実機 |
|---|---|
| Coder の版 `v2.39.1+6e6ab22` | `buildinfo` は `v2.39.1+6e6ab22`。`ghcr.io/coder/coder:v2.39.1` のダイジェストは、いま動いている `latest` と同じ `sha256:77500de6…` |
| コンテナ名 `coder-coder-1`・`coder-database-1`・`coder-nginx-1` | すべて存在する。ワークスペースのコンテナ `coder-<管理者ユーザー名>-development` には compose のラベルがないので、`--remove-orphans` で消されない |
| `pg_dump -U username coder` | DB のユーザーは `username`、DB は `coder`（`.env` はなく、既定値のまま） |
| `compose.yaml` の差分は `group_add` だけ | `git diff` は `#group_add: "998"` → `group_add: "983"` の 2 行だけ。ホストの `docker` グループは GID 983 |
| 手順 5 の `compose.override.yaml` | 作業用のコピーで `docker compose config` が通った。結果は次のとおり。<br>・`ports` は `0.0.0.0:7080` の 1 つだけ（`!override` が効き、IPv6 には公開しない）<br>・`group_add` は `983`<br>・`image` は `v2.39.1`<br>・`CODER_ACCESS_URL` は `https://coder.<公開ドメイン>`<br>・`env_file` のシークレットが読み込まれる<br>・`nginx` サービスは消える |
| 手順 0 の 1 行追加 | 今の override に `CODER_ACCESS_URL: "http://<自宅サーバーLAN_IP>:7080"` を足すと、`compose.yaml` の `${CODER_ACCESS_URL}`（空）より優先される（`config` で確認） |
| 手順 0 でトンネルが止まる | v2.39.1 の `cli/server.go:614` で、`AccessURL` が空のときだけ `devtunnel.New` を呼ぶ。いまはコンテナの中で `CODER_ACCESS_URL=` が空で、外から `healthz` が 200 を返す |
| アクセス URL を変えたあと、ワークスペースがつなぎ直す | テンプレート `docker` は、ビルドのたびにエージェントの init スクリプトをコンテナに入れ直す（`localhost` だけを `host.docker.internal` に置き換える）。Restart で新しい URL になる。ワークスペースは `docker0`（`172.17.0.0/16`）にあり、ファイアウォールの `-i docker0 -j RETURN` で対象外になる |
| Coder の環境変数 | 手順書の 18 個すべてが v2.39.1 の `codersdk/deployment.go` にある |
| CLI のサブコマンド | `users create --login-type/--email/--username/--full-name`、`users edit-roles --roles`、`restart --yes`、`tokens remove`（別名 `rm`）、`server create-admin-user` が、すべて v2.39.1 にある |
| `.git/info/exclude` に `ops/` | 登録済み（`secrets/`・`nginx/`・`compose.override.yaml` も） |
| `secrets/` の権限が緩い（手順 0 で直す） | `secrets` は `755`、`coder-token.txt` は `644`（指摘どおり） |
| 100 年トークン | `claude-operator`（所有者 `<管理者ユーザー名>`、期限 2126-11-14） |
| 試験用ローカル CA の拇印（手順 8 の PowerShell） | `nginx/certs/ca.crt` の SHA-1 は `<試験用ローカルCAの拇印>`（`CN = <自宅サーバー> Local CA`）で、手順書の値と一致 |
| WireGuard | `wg0` が `<WireGuard通信IP(自宅サーバー)>/24`。相手は `<Lightsail公開IP>:51820` で、許可は `<WireGuard通信IP(Lightsail)>/32`。ハンドシェイクは数十秒前 |
| IPv6 の素通り（手順 5 で塞ぐ） | グローバルアドレス `<自宅IPv6プレフィックス>:…` があり、`ip6tables` の `DOCKER-USER` は空。今は `[::]:7080` に公開されている |
| `DOCKER-USER` | 今は `HERMES` と `VOXSHELF` だけ。`CODER` という名前は使われていない |
| 監視 `/usr/local/sbin/check-services` | 「7) 公開 URL」のループ（`dify`・`s`）に URL を足す形で、手順 10 の追加ができる |

### 2.2 Coder の動き（v2.39.1 のソース）

| 手順書の記述 | ソースでの確認 |
|---|---|
| XFF を右から読み、信頼する送信元以外の最初の値を採る | `coderd/httpmw/realip.go` の `extractForwardedAddress` が右から左へ読む。直前の接続元が `CODER_PROXY_TRUSTED_ORIGINS` に入っているときだけ、ヘッダーを使う |
| 手順 6: `GET /api/v2/users/oidc/callback` が 307 で Entra へ | `coderd/httpmw/oauth2.go` で、`code` がないと state の Cookie を付けて `AuthCodeURL` へリダイレクトする |
| `CODER_OIDC_IGNORE_EMAIL_VERIFIED` が要る | `email_verified` がないと「未確認」として扱い、このフラグがなければ 403 になる |
| 管理者が作った OIDC ユーザーに、初回サインインでつながる | `findLinkedUser` は、リンクがなければメールでユーザーを探す。ログイン方法が `oidc` で一致すれば、そのユーザーとしてログインする |

### 2.3 Lightsail（`/home/ubuntu/frontstack`）

| 手順書の前提 | 実機 |
|---|---|
| `nginx.conf` = テンプレートの `__ORIGIN_SECRET__` を置き換えたもの | テンプレートと `oauth2.env` から標準出力上で再生成したものが、今の `nginx.conf` と完全に一致。そのため、手順の `diff` には追加したブロックだけが出る |
| `sed "s\|__ORIGIN_SECRET__\|…\|"` が壊れない | `ORIGIN_SECRET`（48 文字）に、`sed` で問題になる `\|`・`&`・`\`・`/` は含まれない |
| `oauth2.env` の変数名 | `ORIGIN_SECRET`・`OAUTH2_PROXY_CLIENT_SECRET`・`OAUTH2_PROXY_COOKIE_SECRET`（手順の `unset` と一致） |
| ファイル単位の bind マウント（`cat >` で上書き） | `compose.yaml` は `./nginx.conf:/etc/nginx/nginx.conf:ro`。ホストとコンテナで inode が同じ（`262412`） |
| `chmod 600` でもコンテナが読める | nginx のマスタープロセスは root で動く |
| `$origin_block`・`$connection_upgrade`・証明書のパス | テンプレートの http ブロックに 2 つの `map` がある。`/etc/letsencrypt/live/origin.<公開ドメイン>/` がある。末尾の t3 ブロックの後が http の閉じ `}`（225 行目） |
| コンテナ名 `frontstack-nginx-1`、`sudo docker` | 存在し、`sudo -n` で実行できる。今の設定で `nginx -t` は成功 |
| Lightsail → `<WireGuard通信IP(自宅サーバー)>:7080` | `curl http://<WireGuard通信IP(自宅サーバー)>:7080/healthz` は `OK` |

### 2.4 AWS

| 手順書の前提 | 実機 |
|---|---|
| CloudFront `<CloudFrontディストリビューションID>` の代替ドメイン名は 8 個 | `n8n`・`dify`・`auth`・`librechat`・`s`・`books`・`hermes`・`t3`。手順の `jq` で `coder.<公開ドメイン>` を足すと 9 個になり、差分は `Aliases` だけ |
| 証明書 | ACM `*.<公開ドメイン>`（`ISSUED`、期限 2027-02-27） |
| WebSocket・Cookie・全メソッドが通る | 既定の動作は次のとおり。<br>・キャッシュポリシー `CachingDisabled`<br>・オリジンリクエストポリシー `AllViewer`（Host・Cookie・全ヘッダー）<br>・許可メソッドは GET〜DELETE の 7 つ<br>・関数・Lambda の関連付けはなし |
| オリジンの応答タイムアウト 30 秒 | `OriginReadTimeout: 30`。Coder は 15 秒ごとに heartbeat を送るので、引っかからない |
| Route 53 | ゾーン `<Route53ホストゾーンID>` は `<公開ドメイン>.`。既存の `hermes`・`t3` は A と AAAA の両方が `d38aq3riq70mlz.cloudfront.net.`（`Z2FDTNDATAQYW2`、`EvaluateTargetHealth: false`）で、手順書の JSON と同じ形。`coder.<公開ドメイン>` のレコードはまだない（`dig` は空） |
| 操作するユーザー | `arn:aws:iam::<AWSアカウントID>:user/potofo` |

### 2.5 Entra

| 手順書の前提 | 実機 |
|---|---|
| 委任の許可の ID | `openid` = `37f7f235-…`、`profile` = `14dad69e-…`、`email` = `64a6cdd6-…`、`offline_access` = `7427e0e9-…`。4 つとも正しい |
| アプリ名 `potofo-coder` が空いている | 同じ名前のアプリはない |
| `az ad app update --optional-claims`、`credential reset --years/--append/--display-name` | `azure-cli 2.92.0` にある |
| 任意クレームを `potofo-frontend` と同じにする | `potofo-frontend` の ID トークンの任意クレームは `email`・`preferred_username` で、手順書の JSON と一致 |
| アプリ登録・サービスプリンシパル作成・`appRoleAssignmentRequired` の変更・シークレットの発行 | `Application.ReadWrite.All` でできる（割り当てだけはできない → 指摘 #2） |
| 割り当てる利用者 `<ObjectID:利用者A先頭>-…` | 「<利用者A(管理者)>」（Member）。`mail` は null で、`otherMails` が `<管理者メール(Microsoftアカウント)>` |

---

## 3. 実施のときにしか確かめられないこと

ドライランでは確かめられなかった。手順書の確認項目にあるとおり、実施のときに確かめる。

| 項目 | いつ確かめるか | 見るもの |
|---|---|---|
| ID トークンの `email` に `<管理者メール(Microsoftアカウント)>` が入るか | 手順 7 の最初のサインイン | Microsoft アカウント由来の Member で、`mail` が null。入らなくても、`preferred_username` がメール形式なら Coder はそれを使う（§2.2）。拒否されたら指摘 #6 のメッセージで原因を切り分ける |
| 同意画面 | 手順 7 | `claude-cli` では管理者の同意ができない。初回に利用者として同意するか、ポータルで同意を与える |
| CloudFront の反映時間 | 手順 4 | `wait distribution-deployed` |
| 割り当てのない利用者が拒否されるか | 手順 9 の #8 | AADSTS50105 |
| Direct / DERP、30 分放置、Cookie の `Secure`、監査ログの IP | 手順 9 | 手順書の合格条件のとおり |

---

## 4. 実施前に手順書へ反映すること（まとめ）

1. **#1**: 手順 4 の `aws … -o text` を `--output text` にする（2 か所）。
2. **#2**: 手順 2 の 5) をポータルでの割り当てに変える。
3. **#3**: §8.2 を、hermes の版を元にした `ops/firewall.sh` の全文に置き換える（`--install-service` 付き、`-i br+` も入れる）。
4. **#4・#5**: コンテナの中での `coder login`（手順 1）と、Windows の CLI・VS Code のつなぎ直し（手順 9 の前）を加える。
5. **#6・#7・#8**: メッセージ・`grep`・バックアップの権限を直す。
