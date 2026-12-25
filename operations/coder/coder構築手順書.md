# Coder 構築手順書（coder.<公開ドメイン> を Entra ID 認証で公開する）

- **作成日**: 2026-11-15
- **元にした案**: [coder-public_handoff.md](coder-public_handoff.md)（Coder 担当エージェント作成）。レビュー結果は [coder-handoff-review.md](coder-handoff-review.md)
- **状態**: ✅ 2026-11-15 に実施（手順 0〜10）。結果と、運用者の確認が残っている項目は [coder構築手順書_実行結果.md](coder構築手順書_実行結果.md)。実施前のドライラン検証は [coder構築手順書_検証結果.md](coder構築手順書_検証結果.md)
- **作業者**: <自宅サーバー> の root（Claude Code を含む）。Entra・AWS は `secrets/` の認証情報で CLI から操作する
- **所要時間の目安**: 手順 0 は 10 分。手順 1〜9 は 2〜3 時間（CloudFront の反映待ちを含む）

![coder.<公開ドメイン> 構成図](images/coder-architecture.svg)

---

## 1. 概要

### 1.1 目的

`/docker/coder` の Coder（v2.39.1）を `https://coder.<公開ドメイン>` でインターネットに公開し、ログインを Entra ID だけにする。
自宅 LAN からも同じ URL で使う。ブラウザ（code-server を含む）、VS Code Desktop、coder CLI から使う。

### 1.2 方針

| 項目 | 方針 |
|---|---|
| 経路 | 既存の hermes・T3 Code と同じ。CloudFront（TLS 終端）→ Lightsail nginx → WireGuard → `<WireGuard通信IP(自宅サーバー)>:7080` |
| 認証 | Coder 自身の OIDC で Entra ID（新しいアプリ `potofo-coder`）。oauth2-proxy は通さない。パスワードと GitHub のログインは止める |
| 利用者の制限 | ① Entra の「割り当てが必要」をオン ② Coder のサインアップを無効にし、ユーザーは管理者が作る（二重） |
| ポート | 7080 は **IPv4 だけ** に公開し、`DOCKER-USER` で `<WireGuard通信IP(Lightsail)>`（Lightsail）からだけ許可。LAN からも直接は使えなくなる |
| 版 | `ghcr.io/coder/coder:v2.39.1` に固定（`latest` をやめる） |
| 撤去 | 開発用トンネル（`*.try.coder.app`）、7443 番の試験用 nginx とローカル CA、試験用の 100 年トークン |

### 1.3 変更する場所

| 場所 | 変更 | 手順 |
|---|---|---|
| <自宅サーバー> `/docker/coder` | `compose.override.yaml` の作り直し、`compose.yaml` を元に戻す、`secrets/coder-oidc.env` 追加 | 0, 6, 8 |
| <自宅サーバー> `/docker/coder/ops/` | `firewall.sh` と `coder-firewall.service`（新規） | 6 |
| Entra ID | アプリ `potofo-coder`（新規）、利用者の割り当て | 2 |
| Lightsail `/home/ubuntu/frontstack/` | `nginx.conf.template` に `coder.<公開ドメイン>` の server ブロック | 3 |
| CloudFront `<CloudFrontディストリビューションID>` | 代替ドメイン名に `coder.<公開ドメイン>` を追加 | 4 |
| Route 53 `<公開ドメイン>` | `coder.<公開ドメイン>` の A / AAAA エイリアス | 4 |

---

## 2. 実施前に決めること

| # | 事項 | 推奨（本書の既定） | ほかの選択肢 |
|---|---|---|---|
| **D1** | **Owner（`<管理者ユーザー名>`）を Entra に移す方法** | **B に決定（2026-11-15）: `<管理者メール(Microsoftアカウント)>` で使う。** Coder の切り替え（`convert-login`）はメールが一致しないと拒否されるので、OIDC ユーザーを新しく作って Owner にする。ワークスペース `development` は `<管理者ユーザー名>` の持ち物のまま残るので、新しいユーザーで作り直す | ~~A: ゲスト「<利用者A(管理者)>(<ISP名>)」（`<管理者メール(ISP)>`）に招待を承諾してもらい、`<管理者ユーザー名>` を切り替える~~ **実現できない**。`<管理者メール(ISP)>` は `<管理者メール(Microsoftアカウント)>` と同じ Microsoft アカウントのエイリアスで、そのアカウントはすでに Member としてテナントに入っている。そのため、このアドレスでは招待を承諾できない。ゲストは 2026-11-15 に削除した（[docs/azure/03](../reference/azure/03-entra-tenant.md)） |
| D2 | VS Code 用キーの既定の有効期限 | 168h（7 日ごとに Entra でサインインし直す） | 短くすると安全だが手間が増える |
| D3 | インターネット側からの直接接続（UDP） | 許可（既定） | 全部 CloudFront 経由にするなら `CODER_BLOCK_DIRECT=true`（遅くなる） |
| D4 | 回線断のとき LAN から使えなくてよいか | よい | 必要なら別途設計（引き継ぎ書 §6 の案 B） |
| D5 | Entra のクライアントシークレットの期限 | 1 年 | 期限の 1 か月前に更新する |

以下の手順は D1 = B を前提に書く。

---

## 3. 手順 0（至急）: 開発用トンネルを止める

**公開作業とは切り離して、先に実施する。** いまの Coder は `CODER_ACCESS_URL` が空のため、Coder 社の開発用トンネル
`https://<開発用トンネルID>.pit-1.try.coder.app` でインターネットに出ている（パスワード・GitHub ログインが有効、トークン上限 100 年）。

```sh
cd /docker/coder
ts=$(date +%Y%m%d-%H%M%S)
cp -p compose.override.yaml compose.override.yaml.bak.$ts

# 1) secrets の権限を直す
chmod 700 secrets; chmod 600 secrets/*

# 2) アクセス URL を LAN のアドレスにしてトンネルを止める（公開作業までのつなぎ）
#    compose.override.yaml の coder.environment に 1 行足す:
#      CODER_ACCESS_URL: "http://<自宅サーバーLAN_IP>:7080"
docker compose up -d coder

# 3) 確認
docker logs --since 2m coder-coder-1 2>&1 | grep -E 'Opening tunnel|View the Web UI' -A2
#   「Opening tunnel …」が出ず、View the Web UI が http://<自宅サーバーLAN_IP>:7080 であること
curl -s -m 15 -o /dev/null -w '%{http_code}\n' https://<開発用トンネルID>.pit-1.try.coder.app/healthz   # 200 以外になること
```

- ワークスペース `<管理者ユーザー名>/development` は、次の Restart から `http://<自宅サーバーLAN_IP>:7080` につなぐ。LAN からはブラウザの code-server の Webview（Claude Code のパネル）が HTTPS でないため空白になるが、公開作業までの一時的な制約として受け入れる。
- **切り戻し**: `cp -p compose.override.yaml.bak.$ts compose.override.yaml && docker compose up -d coder`

---

## 4. 手順 1: 事前の確認とバックアップ

```sh
cd /docker/coder
ts=$(date +%Y%m%d-%H%M%S); echo $ts      # 以後の手順でも同じ ts を使う
mkdir -p /docker/backup/coder

# 1) 設定ファイル
cp -p compose.override.yaml compose.override.yaml.bak.$ts
git diff compose.yaml > /docker/backup/coder/compose.yaml.diff.$ts

# 2) データベース（ユーザー・テンプレート・ワークスペースの定義）
docker exec coder-database-1 pg_dump -U username coder | gzip > /docker/backup/coder/coder-$ts.sql.gz
chmod 600 /docker/backup/coder/coder-$ts.sql.gz
ls -la /docker/backup/coder/

# 3) 現況（記録用）
curl -s http://127.0.0.1:7080/api/v2/buildinfo | jq -r .version     # v2.39.1+6e6ab22
docker port coder-coder-1

# 4) コンテナの中の coder CLI に <管理者ユーザー名> でログインしておく（手順 5 の Restart・手順 7 のユーザー作成で使う）
#    パスワードログインが使えるうちに行う。メールとパスワードを対話で入力する
docker exec -it coder-coder-1 coder login http://127.0.0.1:7080
docker exec coder-coder-1 coder whoami          # <管理者ユーザー名> と表示されること
```

- Entra で使うのは Member の「<利用者A(管理者)>」（`<管理者メール(Microsoftアカウント)>`、Microsoft アカウント）。Entra でのメールは `mail` ではなく `otherMails` に入っている（`mail` は null）。ID トークンの `email` クレームに `<管理者メール(Microsoftアカウント)>` が入ることを、手順 7 の最初のサインインで確かめる

---

## 5. 手順 2: Entra のアプリ `potofo-coder` を作る

Azure CLI（サービスプリンシパル `claude-cli`）で作る。**シークレットは画面に出さず、直接ファイルに書く。**

```sh
export AZURE_CONFIG_DIR=/root/.azure-claude-sp
GRAPH=00000003-0000-0000-c000-000000000000
cd /docker/coder

# 1) アプリ登録（このテナントのみ、Web、リダイレクト URI は完全一致）
APP=$(az ad app create --display-name potofo-coder --sign-in-audience AzureADMyOrg \
      --web-redirect-uris https://coder.<公開ドメイン>/api/v2/users/oidc/callback \
      --query appId -o tsv); echo "appId=$APP"
# 作成直後は Entra の反映が遅れ、続きの操作が「does not exist」で失敗する。見えるようになるまで待つ
for i in $(seq 1 24); do az ad app show --id $APP --query appId -o tsv >/dev/null 2>&1 && break; sleep 5; done

# 2) ID トークンに email を入れる（potofo-frontend と同じ）
cat > /tmp/optclaims.json <<'EOF'
{"idToken":[{"name":"email","essential":false},{"name":"preferred_username","essential":false}],"accessToken":[],"saml2Token":[]}
EOF
az ad app update --id $APP --optional-claims @/tmp/optclaims.json && rm /tmp/optclaims.json

# 3) 委任のアクセス許可: openid / profile / email / offline_access
az ad app permission add --id $APP --api $GRAPH --api-permissions \
  37f7f235-527c-4136-accd-4a02d197296e=Scope 14dad69e-099b-42c9-810b-d002981feec1=Scope \
  64a6cdd6-aab1-4aaf-94b8-3cc8405e90d0=Scope 7427e0e9-2fba-42fe-b0c0-848c9e6a8182=Scope

# 4) サービスプリンシパル（エンタープライズアプリ）を作り、「割り当てが必要」をオン
az ad sp create --id $APP -o none
SP=$(az ad sp show --id $APP --query id -o tsv)
az rest --method patch --url "https://graph.microsoft.com/v1.0/servicePrincipals/$SP" \
  --headers Content-Type=application/json --body '{"appRoleAssignmentRequired":true}'

# 5) 利用者の割り当ては、下の「利用者を割り当てる」のとおりポータルで行う
#    （claude-cli には AppRoleAssignment.ReadWrite.All がなく、appRoleAssignedTo への POST は必ず失敗する）

# 6) クライアントシークレット（1 年）を、表示せずに secrets/coder-oidc.env へ
umask 077
SECRET=$(az ad app credential reset --id $APP --display-name coder-oidc --years 1 --append --query password -o tsv)
printf 'CODER_OIDC_CLIENT_ID=%s\nCODER_OIDC_CLIENT_SECRET=%s\n' "$APP" "$SECRET" > secrets/coder-oidc.env
unset SECRET
chmod 600 secrets/coder-oidc.env
az ad app credential list --id $APP --query '[].{name:displayName,end:endDateTime}' -o table   # 期限を記録
```

**利用者を割り当てる（運用者がポータルで行う）**: 4) で「割り当てが必要」をオンにしたので、割り当てがないと手順 7 のサインインが Entra で拒否される（AADSTS50105）。

1. Entra 管理センター → エンタープライズアプリ → `potofo-coder` →「ユーザーとグループ」→「ユーザーまたはグループの追加」。
2. 「<利用者A(管理者)>」（`<管理者メール(Microsoftアカウント)>`、オブジェクト ID `<ObjectID:利用者A>`）を選んで「割り当て」。
3. 割り当てを確認する:

```sh
az rest --method get --url "https://graph.microsoft.com/v1.0/servicePrincipals/$SP/appRoleAssignedTo" \
  --query 'value[].principalDisplayName' -o tsv       # <利用者A(管理者)>
```

- **管理者の同意**: `claude-cli` には委任のアクセス許可へ同意する権限がない。上の 4 つは利用者自身が同意できる低リスクの許可なので、初回サインインで同意画面が出たら承認する。画面を出したくなければ、Entra 管理センター → アプリの登録 → potofo-coder → API のアクセス許可 →「管理者の同意を与えます」を運用者が押す。
- シークレットの期限は、docs/01-overview.md §7（非公開） とカレンダーに登録する。

---

## 6. 手順 3: Lightsail nginx に `coder.<公開ドメイン>` を追加する

`nginx.conf` は `nginx.conf.template` の `__ORIGIN_SECRET__` を置き換えて作る。
**コンテナは `nginx.conf` をファイル単位で bind マウントしているので、`mv` で置き換えず `cat >` で上書きする**（`mv` だと inode が変わり、reload しても反映されない）。

```sh
ssh -i /root/workspace/subsystem-configuration/secrets/LightsailDefaultKey-ap-northeast-1.pem ubuntu@<Lightsail公開IP>
cd /home/ubuntu/frontstack
ts=$(date +%Y%m%d-%H%M%S)
cp -p nginx.conf.template nginx.conf.template.bak.$ts
cp -p nginx.conf nginx.conf.bak.$ts
```

`nginx.conf.template` の最後の `}`（http ブロックの閉じ）の直前、t3 ブロックの後に次を追加する:

```nginx
  # ---- coder -> <WireGuard通信IP(自宅サーバー)>:7080（認証は Coder 自身の OIDC + Entra。oauth2-proxy は通さない） ----
  server {
    listen 8080; listen 8443 ssl;
    server_name coder.<公開ドメイン>;
    ssl_certificate     /etc/letsencrypt/live/origin.<公開ドメイン>/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/origin.<公開ドメイン>/privkey.pem;
    if ($origin_block) { return 403; }            # CloudFront 経由だけ受け付ける
    client_max_body_size 0;                         # テンプレートや code-server のアップロード
    location / {
      # location 内で proxy_set_header を書くと http ブロックの継承が切れるため、すべてここで明示する
      proxy_http_version 1.1; proxy_set_header Upgrade $http_upgrade; proxy_set_header Connection $connection_upgrade;
      proxy_set_header Host $host;
      proxy_set_header X-Forwarded-Host $host;
      proxy_set_header X-Forwarded-Proto https;
      # CloudFront が右端に付けた利用者の IP をそのまま渡す。Coder は右から読み、<WireGuard通信IP(Lightsail)> 以外の最初の値を採る。
      # $proxy_add_x_forwarded_for や $remote_addr だと右端が CloudFront のエッジの IP になる
      proxy_set_header X-Forwarded-For $http_x_forwarded_for;
      proxy_set_header X-Real-IP $remote_addr;
      proxy_read_timeout 3600s; proxy_send_timeout 3600s;   # WebSocket（ターミナル・DERP・code-server）
      proxy_buffering off;
      proxy_pass http://<WireGuard通信IP(自宅サーバー)>:7080;
    }
  }
```

生成と反映（秘密値は表示しない）:

```sh
set -a; . ./oauth2.env; set +a
sed "s|__ORIGIN_SECRET__|${ORIGIN_SECRET}|" nginx.conf.template > nginx.conf.new
unset ORIGIN_SECRET OAUTH2_PROXY_CLIENT_SECRET OAUTH2_PROXY_COOKIE_SECRET

# 差分は追加したブロックだけであること（秘密値は伏せて比較）
diff <(sed -E 's/[A-Za-z0-9_-]{24,}/X/g' nginx.conf) <(sed -E 's/[A-Za-z0-9_-]{24,}/X/g' nginx.conf.new)

cat nginx.conf.new > nginx.conf && rm nginx.conf.new      # inode を保ったまま上書き
chmod 600 nginx.conf                                       # 秘密値を含むので本人のみ（コンテナは root で読む）
# nginx.conf のバックアップも秘密値を含む。664 / 644 のものが残っているので、あわせて 600 にする
chmod 600 nginx.conf.bak.* nginx.conf.running.bak.* 2>/dev/null
sudo chmod 600 nginx.conf.running.bak.*                    # root 所有のもの
ls -l nginx.conf nginx.conf.bak.* nginx.conf.running.bak.* | awk '$1 != "-rw-------"'   # 何も出ないこと
sudo docker exec frontstack-nginx-1 nginx -t && sudo docker exec frontstack-nginx-1 nginx -s reload

# 確認（Lightsail から <自宅サーバー> へ。手順 0 の状態の Coder が応答する）
curl -s -m 5 http://<WireGuard通信IP(自宅サーバー)>:7080/healthz; echo           # OK
```

- **切り戻し**: `cat nginx.conf.bak.$ts > nginx.conf && cp -p nginx.conf.template.bak.$ts nginx.conf.template && sudo docker exec frontstack-nginx-1 nginx -s reload`

---

## 7. 手順 4: CloudFront と Route 53

<自宅サーバー> から AWS CLI で行う。**CloudFront の設定には `X-Origin-Verify` の秘密値が含まれるので、作業ファイルは権限 600 の一時ディレクトリに置き、終わったら消す。**

```sh
W=$(mktemp -d); chmod 700 $W; cd $W

# 1) CloudFront: 代替ドメイン名に coder.<公開ドメイン> を追加
aws cloudfront get-distribution-config --id <CloudFrontディストリビューションID> > cf.json
ETAG=$(jq -r .ETag cf.json)
jq '.DistributionConfig | .Aliases.Items += ["coder.<公開ドメイン>"] | .Aliases.Quantity = (.Aliases.Items | length)' cf.json > cf-new.json
jq -r '.Aliases.Items | join(" ")' cf-new.json        # 9 ホストになっていること
# aws CLI は -o を受け付けない（Unknown options: -o）。必ず --output と書く
aws cloudfront update-distribution --id <CloudFrontディストリビューションID> --if-match "$ETAG" \
  --distribution-config file://cf-new.json --query 'Distribution.Status' --output text
aws cloudfront wait distribution-deployed --id <CloudFrontディストリビューションID>     # 数分〜15 分

# 2) Route 53: A と AAAA のエイリアス（既存の 8 ホストと同じ）
cat > r53.json <<'EOF'
{"Comment":"coder.<公開ドメイン> -> CloudFront","Changes":[
 {"Action":"CREATE","ResourceRecordSet":{"Name":"coder.<公開ドメイン>","Type":"A",
  "AliasTarget":{"HostedZoneId":"Z2FDTNDATAQYW2","DNSName":"d38aq3riq70mlz.cloudfront.net","EvaluateTargetHealth":false}}},
 {"Action":"CREATE","ResourceRecordSet":{"Name":"coder.<公開ドメイン>","Type":"AAAA",
  "AliasTarget":{"HostedZoneId":"Z2FDTNDATAQYW2","DNSName":"d38aq3riq70mlz.cloudfront.net","EvaluateTargetHealth":false}}}]}
EOF
CH=$(aws route53 change-resource-record-sets --hosted-zone-id <Route53ホストゾーンID> --change-batch file://r53.json --query 'ChangeInfo.Id' --output text)
echo "change=$CH"                                    # 空なら登録に失敗している。wait に進まない
aws route53 wait resource-record-sets-changed --id "$CH"

cd /; rm -rf "$W"

# 3) 確認（この時点では手順 0 の状態の Coder が応答する）
dig +short coder.<公開ドメイン> A @8.8.8.8
curl -s -m 10 https://coder.<公開ドメイン>/healthz; echo        # OK
```

- `Z2FDTNDATAQYW2` は CloudFront のエイリアス先として決まっているホストゾーン ID（全ディストリビューション共通）。
- **この時点で `coder.<公開ドメイン>` はインターネットから届き、まだパスワードログインが有効。** 手順 5〜7 は間を空けずに続けて行う。
- **切り戻し**: Route 53 は同じ JSON の `CREATE` を `DELETE` にして実行。CloudFront は `Aliases` から `coder.<公開ドメイン>` を外して同様に更新する。

---

## 8. 手順 5: <自宅サーバー> の Coder を公開用の設定にする

### 8.1 `compose.yaml` を元に戻し、`compose.override.yaml` を作り直す

```sh
cd /docker/coder
git checkout compose.yaml        # group_add の変更を戻す（override に移す）
git status --short               # 何も出ないこと
```

`compose.override.yaml` を次の内容で置き換える（手順 0 で足した `CODER_ACCESS_URL` の行も、この内容に含まれる）:

```yaml
# このホスト固有の設定（docker compose が compose.yaml に自動でマージする）
# - 公開: https://coder.<公開ドメイン>（CloudFront → Lightsail nginx → WireGuard → :7080）
# - 7080 は IPv4 だけに公開し、ops/firewall.sh（coder-firewall.service）で <WireGuard通信IP(Lightsail)> からだけ受け付ける
# - ログインは Entra ID の OIDC だけ。秘密の値は secrets/coder-oidc.env（600）
# - 手順書: subsystem-configuration/operations/coder/coder構築手順書.md
services:
  coder:
    image: ghcr.io/coder/coder:v2.39.1           # latest をやめて固定
    group_add:
      - "983"                                     # ホストの docker グループ（Docker ソケット用）
    ports: !override                              # compose.yaml の "7080:7080"（IPv4 と IPv6）を置き換える
      - "0.0.0.0:7080:7080"
    env_file:
      - ./secrets/coder-oidc.env                  # CODER_OIDC_CLIENT_ID / CODER_OIDC_CLIENT_SECRET
    environment:
      # ---- 公開 URL ----
      CODER_ACCESS_URL: "https://coder.<公開ドメイン>"
      CODER_PROXY_TRUSTED_HEADERS: "X-Forwarded-For"
      CODER_PROXY_TRUSTED_ORIGINS: "<WireGuard通信IP(Lightsail)>/32"
      CODER_SECURE_AUTH_COOKIE: "true"
      CODER_STRICT_TRANSPORT_SECURITY: "31536000"
      CODER_DERP_FORCE_WEBSOCKETS: "true"         # CloudFront は websocket 以外の Upgrade を通さない

      # ---- ログイン ----
      CODER_OIDC_ISSUER_URL: "https://login.microsoftonline.com/<EntraテナントID>/v2.0"
      CODER_OIDC_SCOPES: "openid,profile,email,offline_access"
      CODER_OIDC_IGNORE_EMAIL_VERIFIED: "true"    # Entra の ID トークンには email_verified が無い
      CODER_OIDC_ALLOW_SIGNUPS: "false"           # ユーザーは管理者が作る。入口は Entra の「割り当てが必要」
      CODER_OIDC_SIGN_IN_TEXT: "Microsoft Entra ID でサインイン"
      CODER_OAUTH2_GITHUB_DEFAULT_PROVIDER_ENABLE: "false"   # Coder 社管理の GitHub ログインを止める
      CODER_DISABLE_PASSWORD_AUTH: "false"        # 手順 7 で true にする（Entra の Owner を確かめてから）

      # ---- セッションとトークン ----
      CODER_DISABLE_SESSION_EXPIRY_REFRESH: "true"
      CODER_SESSION_DURATION: "24h"
      CODER_DEFAULT_TOKEN_LIFETIME: "168h"        # D2
      CODER_MAX_TOKEN_LIFETIME: "720h"
      CODER_MAX_ADMIN_TOKEN_LIFETIME: "168h"
```

`nginx` サービス（7443 番）はこの内容から消える。

### 8.2 ファイアウォール（`ops/firewall.sh` と `coder-firewall.service`）

hermes（`/docker/hermes-agent/ops/firewall.sh`）と同じ型で、ポートは 1 つ、許可するのは `<WireGuard通信IP(Lightsail)>/32` だけ。
hermes の版には `--install-service` がないので、voxshelf の版（`/docker/voxshelf/ops/firewall.sh`）の `install_service` だけを移す。
**voxshelf の版をそのまま写さないこと。** voxshelf の版は 2 つのポートを扱い、`LAN_CIDR`（既定 `<LAN既定値の例>/16`）と `WIREGUARD_CIDR`（既定 `<WireGuard既定値の例>/24`）からの接続を許可する作りになっている。

次の内容で `/docker/coder/ops/firewall.sh` を作る:

```sh
mkdir -p /docker/coder/ops
cat > /docker/coder/ops/firewall.sh <<'EOF'
#!/bin/bash
# coder: 公開ポート 7080 を Lightsail（WireGuard <WireGuard通信IP(Lightsail)>）からだけ受け付ける
# Docker の公開ポートは ufw を通らないため DOCKER-USER に入れる（hermes の HERMES チェーンと同じ型）
# 使い方: firewall.sh（適用） / firewall.sh --remove（解除） / firewall.sh --install-service（起動時に適用する systemd ユニットを登録）
# 手順書: subsystem-configuration/operations/coder/coder構築手順書.md
set -eu
CH=CODER
PORT=7080
ALLOW=<WireGuard通信IP(Lightsail)>/32
SERVICE=coder-firewall.service
SCRIPT="$(readlink -f "$0")"

remove() {
  while iptables -D DOCKER-USER -j "$CH" 2>/dev/null; do :; done
  iptables -F "$CH" 2>/dev/null || true
  iptables -X "$CH" 2>/dev/null || true
}

apply() {
  remove
  iptables -N "$CH"
  iptables -A "$CH" -i docker0 -j RETURN          # コンテナ間の通信は対象外（ワークスペースは docker0）
  iptables -A "$CH" -i br+ -j RETURN
  iptables -A "$CH" -s "$ALLOW" -p tcp -m conntrack --ctorigdstport "$PORT" --ctdir ORIGINAL -j RETURN
  iptables -A "$CH" -p tcp -m conntrack --ctorigdstport "$PORT" --ctdir ORIGINAL -j DROP
  iptables -A "$CH" -j RETURN
  iptables -I DOCKER-USER -j "$CH"
  iptables -S "$CH"
}

install_service() {
  cat > "/etc/systemd/system/${SERVICE}" <<UNIT
[Unit]
Description=coder: restrict published port ${PORT} to Lightsail (WireGuard)
After=docker.service
PartOf=docker.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/bash ${SCRIPT}
ExecStop=/bin/bash ${SCRIPT} --remove

[Install]
WantedBy=docker.service
UNIT
  systemctl daemon-reload
  systemctl enable --now "${SERVICE}"
  systemctl --no-pager status "${SERVICE}" | head -5
}

case "${1:-}" in
  "") apply ;;
  --remove) remove ;;
  --install-service) install_service ;;
  *) echo "不明なオプション: $1" >&2; exit 1 ;;
esac
EOF
chmod 755 /docker/coder/ops/firewall.sh
bash -n /docker/coder/ops/firewall.sh && echo "syntax OK"
```

適用されるルール（`iptables -S CODER`）は次のとおりになる:

```
-N CODER
-A CODER -i docker0 -j RETURN
-A CODER -i br+ -j RETURN
-A CODER -s <WireGuard通信IP(Lightsail)>/32 -p tcp -m conntrack --ctorigdstport 7080 --ctdir ORIGINAL -j RETURN
-A CODER -p tcp -m conntrack --ctorigdstport 7080 --ctdir ORIGINAL -j DROP
-A CODER -j RETURN
```

`.git/info/exclude` に `ops/` があることを確認する（登録済み）。

### 8.3 反映

```sh
cd /docker/coder
docker compose config --quiet && docker compose config | grep -A6 -E '^\s+ports:' | head -8   # 0.0.0.0:7080 の 1 つだけ
docker compose pull coder                      # v2.39.1 を取得（いまの latest と同じ内容）
docker compose up -d --remove-orphans          # coder を作り直し、coder-nginx-1 を削除
sudo bash ops/firewall.sh --install-service    # 適用し、起動時にも適用されるよう登録

# 確認
docker port coder-coder-1                      # 7080/tcp -> 0.0.0.0:7080 のみ
iptables -S CODER
curl -s http://127.0.0.1:7080/healthz; echo    # OK（ホストからは使える）
curl -s https://coder.<公開ドメイン>/api/v2/users/authmethods | jq -c   # password: true / github: false / oidc: true
docker exec coder-coder-1 sh -c 'test -n "$CODER_OIDC_CLIENT_SECRET" && echo "secret: set"'
```

最後に、ワークスペース `<管理者ユーザー名>/development` を Restart する（エージェントが `https://coder.<公開ドメイン>` に接続し直す）。

```sh
docker exec coder-coder-1 coder restart <管理者ユーザー名>/development --yes   # 手順 1 の 4) でログイン済みであること。失敗したら画面から Restart する
```

- **試験用 nginx（7443 番）が消えるので、運用者の端末をつなぎ直す。** 今の Windows の `coder` CLI と VS Code の Coder 拡張は、7443 番の試験用 nginx 経由でつないでいる（Coder の接続ログで、接続元が `coder-nginx-1` の `<Coderコンテナ内部IP>`）。この手順のあとは、次のとおりつなぎ直す。
  - Windows の CLI: `coder login https://coder.<公開ドメイン>` を実行し直す。
  - VS Code の Coder 拡張: 接続先の URL を `https://coder.<公開ドメイン>` に変える。
  - パスワードログインは手順 7 まで使えるので、ここでは `<管理者ユーザー名>` のままでよい。手順 7 のあとに、Entra でもう一度ログインし直す。

- **切り戻し**: §10 を参照。

---

## 9. 手順 6: 動作を確認する（パスワードログインがまだ有効な状態で）

```sh
# 公開 URL
curl -s https://coder.<公開ドメイン>/healthz; echo                                     # OK
curl -s -o /dev/null -w '%{http_code} %{redirect_url}\n' https://coder.<公開ドメイン>/api/v2/users/oidc/callback
#   307 で login.microsoftonline.com/<EntraテナントID先頭>-…/oauth2/v2.0/authorize へ

# 直接の接続が拒否されること（Lightsail 以外から）
#   LAN の別の端末: curl -m 5 http://<自宅サーバーLAN_IP>:7080/healthz   → タイムアウト
#   IPv6:           curl -m 5 "http://[<自宅サーバー> の IPv6]:7080/healthz" → 接続できない
```

---

## 10. 手順 7: Owner を Entra に移し、パスワードログインを止める

### `<管理者メール(Microsoftアカウント)>` 用のユーザーを新しく作る（D1 = B）

```sh
docker exec -it coder-coder-1 coder users create --login-type oidc \
  --email <管理者メール(Microsoftアカウント)> --username potofo --full-name "<利用者A(管理者)>"
docker exec -it coder-coder-1 coder users edit-roles potofo --roles owner
```

（`coder` コマンドは、手順 1 の 4) でコンテナの中で `<管理者ユーザー名>` としてログイン済みであること。`edit-roles` は確認を求めるので、`-it` を付けて実行する。）
Entra の割り当ては、手順 2 の「利用者を割り当てる」で「<利用者A(管理者)>」にしておく。

1. `https://coder.<公開ドメイン>` を開き、「Microsoft Entra ID でサインイン」から `<管理者メール(Microsoftアカウント)>` でサインインする。
2. `potofo` としてログインでき、Users 画面で Login Type が `oidc`、ロールが Owner であることを確認する。
   拒否された場合は、**パスワードログインを止めずに**原因を調べる。v2.39.1 での表示と意味は次のとおり:
   - **「Signups are disabled」（403）**: Entra から来たメールが、Coder のユーザー `potofo` のメール `<管理者メール(Microsoftアカウント)>` と一致しない。サインアップを無効にしているので、新しいユーザーも作られない。
   - **「No email found in OIDC payload!」**: `email` クレームがなく、`preferred_username` もメールの形になっていない。
   - Entra の画面で **AADSTS50105**: `potofo-coder` に割り当てられていない（手順 2 の「利用者を割り当てる」）。

   Coder は ID トークンと userinfo のクレームを合わせて見る。`email` がなければ、メールの形の `preferred_username` を代わりに使う（`coderd/userauth.go`）。

ログインを確かめた後、`<管理者ユーザー名>` のワークスペース `development` の扱い（残す・作り直す）を決め、`<管理者ユーザー名>` は Suspend する。

### パスワードログインを止める

**Entra でログインした Owner がいることを確かめてから** 行う。

```sh
cd /docker/coder
sed -i 's/CODER_DISABLE_PASSWORD_AUTH: "false"/CODER_DISABLE_PASSWORD_AUTH: "true"/' compose.override.yaml
docker compose up -d coder
curl -s https://coder.<公開ドメイン>/api/v2/users/authmethods | jq -c   # password: false / github: false / oidc: true
```

---

## 11. 手順 8: 後片付け

```sh
cd /docker/coder

# 1) 試験用の 100 年トークンを無効化して削除
#    画面: Account → Tokens で該当トークンを削除（またはコンテナ内で coder tokens list / coder tokens rm）
shred -u secrets/coder-token.txt

# 2) 試験用 nginx（7443 番）の残り
rm -rf nginx/                              # coder.conf と certs/（ローカル CA の秘密鍵を含む）

# 3) 手順 0 以前のバックアップのうち、100 年トークン設定を含むものは不要になったら削除
ls compose.override.yaml.bak.*
```

運用者の Windows から、試験用のローカル CA を削除してもらう（PowerShell）:

```powershell
Get-ChildItem Cert:\CurrentUser\Root | Where-Object Thumbprint -eq <試験用ローカルCAの拇印> | Remove-Item
```

---

## 12. 手順 9: 最終確認（運用者と）

| # | 確認 | 合格の条件 |
|---|---|---|
| 1 | インターネット側（スマートフォンの回線など）と自宅 LAN の両方から `https://coder.<公開ドメイン>` に Entra でサインイン | ログインでき、パスワード欄・GitHub ボタンが出ない |
| 2 | Cookie | `coder_session_token` に `Secure` が付いている |
| 3 | 監査ログ（Deployment → Audit） | ログインの IP が利用者の実際のグローバル IP（`<WireGuard通信IP(Lightsail)>`・CloudFront の IP・Docker のゲートウェイではない） |
| 4 | ワークスペース | Restart 後にエージェントが `Connected` |
| 5 | code-server | 日本語で開き、Claude Code のパネルが表示される（HTTPS の Webview） |
| 6 | VS Code Desktop・Windows の CLI | `https://coder.<公開ドメイン>` に Entra でログインし直してある（手順 5 のつなぎ直し）。ボタンから接続でき、ターミナルが使える。拡張機能の表示で Direct / DERP を記録する |
| 7 | 長時間の接続 | 30 分放置しても、ターミナルと code-server が切れない |
| 8 | 割り当てのない Entra ユーザー | Entra の段階でサインインを拒否される（AADSTS50105） |
| 9 | 7080 番への直接接続 | LAN（IPv4・IPv6）から届かない |
| 10 | 開発用トンネル | `https://<開発用トンネルID>.pit-1.try.coder.app` が応答しない |

---

## 13. 手順 10: 文書と監視を更新する

| 対象 | 更新内容 |
|---|---|
| [docs/aws/01-route53.md](../reference/aws/01-route53.md) | レコードに `coder.<公開ドメイン>` |
| [docs/aws/03-cloudfront.md](../reference/aws/03-cloudfront.md) | 代替ドメイン名 9 個 |
| [docs/aws/05-lightsail-frontstack.md](../reference/aws/05-lightsail-frontstack.md) | ホスト振り分け表に coder（認証は Coder 自身の OIDC、XFF の扱い） |
| [docs/azure/04-entra-apps.md](../reference/azure/04-entra-apps.md) | アプリ `potofo-coder`、シークレットの期限 |
| [docs/<自宅サーバー>/05-docker.md](../reference/host/05-docker.md) | Coder: 公開、版固定、7443 撤去、`CODER` チェーン |
| docs/01-overview.md（非公開） と構成図 | 公開ホスト一覧、期限、`system-architecture.svg` |
| `/usr/local/sbin/check-services` | 監視対象の URL に `https://coder.<公開ドメイン>/healthz` を追加 |

---

## 14. 切り戻し

| 範囲 | 方法 |
|---|---|
| <自宅サーバー>（手順 5〜7） | `cd /docker/coder && cp -p compose.override.yaml.bak.<ts> compose.override.yaml && docker compose up -d --remove-orphans`、`systemctl disable --now coder-firewall.service`。必要なら `git apply /docker/backup/coder/compose.yaml.diff.<ts>` |
| データベース | `gunzip -c /docker/backup/coder/coder-<ts>.sql.gz` を空の DB に流し込む（Coder を止めてから） |
| Lightsail（手順 3） | §6 の切り戻し |
| CloudFront・Route 53（手順 4） | §7 の切り戻し。**DNS を消せばインターネットからは届かなくなる**（最短の遮断方法） |
| Entra（手順 2） | `az ad app delete --id <appId>`、`secrets/coder-oidc.env` を削除 |

> `compose.override.yaml.bak.<ts>` には手順 0 より前の設定（トンネル有効・100 年トークン）が入っているものがある。切り戻すときは、手順 0 の後に取ったバックアップを使う。

---

## 15. 運用

### 15.1 利用者を追加する

1. Entra: エンタープライズアプリ `potofo-coder` →「ユーザーとグループ」に追加する。
2. Coder: `coder users create --login-type oidc --email <Entra のメール> --username <名前>`（サインアップが無効なので、先に作っておく）。

### 15.2 利用者をやめさせる

1. Entra でアプリの割り当てを外す（またはアカウントを無効にする）。ブラウザのセッションは次のトークン更新で切れる。
2. **Coder でもユーザーを Suspend する**（Deployment → Users）。VS Code 用のキーは Entra と連動しないため、1 だけでは最長 168h 使える。

### 15.3 Entra にログインできなくなったとき

ホストに入り、ホストの中から操作する（`127.0.0.1:7080` は `DOCKER-USER` を通らない）。

```sh
cd /docker/coder
# 一時的にパスワードログインを戻す
sed -i 's/CODER_DISABLE_PASSWORD_AUTH: "true"/CODER_DISABLE_PASSWORD_AUTH: "false"/' compose.override.yaml
docker compose up -d coder
# 作業後は "true" に戻す。パスワードのユーザーがいない場合は:
docker exec -it coder-coder-1 coder server create-admin-user --help
```

### 15.4 定期作業

| 周期 | 作業 |
|---|---|
| シークレット期限の 1 か月前 | `az ad app credential reset --id <appId> --append ...` で新しいシークレット → `secrets/coder-oidc.env` を更新 → `docker compose up -d coder` → 古いシークレットを削除 |
| 版の更新 | リリースノートを確認 → `compose.override.yaml` の `image:` を書き換え → 手順 1 のバックアップ → `docker compose pull && docker compose up -d`。例：[v2.39.1 → v2.39.6 の手順書](coderアップデート手順書_v2.39.1-v2.39.6.md)（2026-12-10 に実施）、[v2.39.6 → v2.39.7 の手順書](coderアップデート手順書_v2.39.6-v2.39.7.md)（2026-12-18 に実施）、[v2.39.7 → v2.39.9 の手順書](coderアップデート手順書_v2.39.7-v2.39.9.md)（2026-12-26 に実施） |

---

## 16. 守ること

- client secret、API キー、トークン、`X-Origin-Verify` の値を、画面・ログ・文書・Git に出さない。
- `/docker/coder` は Coder 本体（upstream）のリポジトリ。ホスト固有のものは `compose.override.yaml`・`secrets/`・`ops/` に置き、`compose.yaml` などは変えない（`.git/info/exclude` で Git の対象外）。
- 7080 番を Lightsail 以外に開けない。`CODER_DISABLE_PASSWORD_AUTH=true` を戻したままにしない。
