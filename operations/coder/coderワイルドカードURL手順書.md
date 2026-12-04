# Coder ワイルドカード URL 手順書（`*.coder.<公開ドメイン>` を別の CloudFront 配信で公開する）

- **作成日**：2026-12-05
- **元にした決定**：[dify-on-coder の plan.md](../templates/dify-on-coder/plan.md) の D1 を **A1-a** に決定（2026-12-05）
- **状態**：2026-12-05 に実施済み（手順 1 から 8）。結果は [coderワイルドカードURL手順書_実行結果.md](coderワイルドカードURL手順書_実行結果.md)。実施で見つかった 2 点（手順 2）を反映済み
- **作業者**：<自宅サーバー> の root（Claude Code を含む）。AWS は `~/.aws` の `default`（IAM ユーザー `potofo`、Administrators）、Lightsail は SSH の鍵で操作する。ブラウザでの確認は運用者（`potofo`）
- **所要時間の目安**：1〜1.5 時間（証明書の検証と CloudFront の展開の待ちを含む）

---

## 1. 概要

### 1.1 目的

Coder のワークスペースのアプリを、サブドメイン型（`<アプリ>--<エージェント>--<ワークスペース>--<ユーザー>.coder.<公開ドメイン>`）で開けるようにする。最初の利用先は、テンプレート `dify` の「Dify」ボタン（変数 `dify_app_enabled`）。

### 1.2 方針

| 項目 | 方針 |
|---|---|
| ホスト名 | `*.coder.<公開ドメイン>`。Coder の `CODER_WILDCARD_ACCESS_URL` に同じ値を設定する |
| CloudFront | **既存の配信（9 ホスト）には触れず、新しい配信を 1 つ作る。** オリジン（`origin.<公開ドメイン>`）、`X-Origin-Verify` ヘッダー、キャッシュの方針（Managed-CachingDisabled、Managed-AllViewer）は既存の配信と同じにする |
| 証明書 | ACM（us-east-1）に `*.coder.<公開ドメイン>` の証明書を新しく作る。検証は Route 53 の DNS。既存の `*.<公開ドメイン>` の証明書には触れない |
| DNS | Route 53 に `*.coder.<公開ドメイン>` の A と AAAA（新しい配信へのエイリアス）を足す。`coder.<公開ドメイン>` 自体はワイルドカードに一致しないので、今の配信のまま |
| Lightsail の nginx | `server_name *.coder.<公開ドメイン>` の server ブロックを足す。中身は既存の coder ブロックと同じ（Hermes の OIDC の location は除く） |
| Coder | `secrets/compose.env` と `compose.override.yaml` に `CODER_WILDCARD_ACCESS_URL` を足し、コンテナを作り直す（数十秒止まる） |
| Entra | 変えない。サインインとコールバックは今の `coder.<公開ドメイン>` のまま |

### 1.3 変更する場所

| 場所 | 変更 | 手順 |
|---|---|---|
| ACM（us-east-1） | 証明書 `*.coder.<公開ドメイン>`（新規） | 2 |
| Route 53 `<公開ドメイン>` | 証明書の検証用の CNAME（新規）、`*.coder.<公開ドメイン>` の A と AAAA（新規） | 2、5 |
| Lightsail `/home/ubuntu/frontstack/` | `nginx.conf.template` と `nginx.conf` に server ブロックを追加 | 3 |
| CloudFront | 配信（新規、`<CloudFront配信ID(coderアプリ)>`） | 4 |
| <自宅サーバー> `/docker/coder` | `compose.override.yaml`、`secrets/compose.env`、`secrets.example/compose.env` に 1 行ずつ | 6 |
| Coder のテンプレート `dify` | `dify_app_enabled = true` の版を push | 8 |

既存の CloudFront の配信、既存の証明書、既存の 9 ホストの DNS と nginx のブロック、Entra には触れない。

### 1.4 注意

- **別の作業と同じファイルを変える。** `operations/coder/coderアップグレード手順書_v2.39.1-v2.40.0.md`（未実施）も `compose.override.yaml` を変える。変える行は違う（あちらは `image:`、こちらは `environment:` に 1 行）ので、どちらを先に行ってもよい。ただし、同時には行わない（コンテナの作り直しが重なる）。
- **サブドメインのアプリは、Coder の認証を通る。** 未ログインなら Coder のサインインに回され、権限のない利用者には「Application Not Found」（404）が返る（v2.39.1 の `coderd/workspaceapps/db.go`）。ただし、Coder の Owner はほかの人のワークスペースのアプリも開ける（[plan.md](../templates/dify-on-coder/plan.md) の D3）。
- **費用。** ACM の公開証明書は無料。CloudFront の配信は、配信を作るだけでは課金されず、転送量とリクエスト数に応じて課金される。

### 1.5 公開方式の選択肢（D1）

この手順書は A1-a を実施する。会社などほかの環境では、証明書や DNS の決まりによって A1-a を使えないことがあるので、検討した 5 案を残す。どの案でも、Coder の認証（Entra）は変わらない。

| 案 | Dify の URL の形 | 必要なもの | 利点 | 欠点 |
|---|---|---|---|---|
| **A1-a：`*.coder.<ドメイン>` を別の CloudFront 配信で公開（この手順書）** | `dify--main--<ワークスペース>--<ユーザー>.coder.<ドメイン>` | `*.coder.<ドメイン>` のワイルドカード証明書（新規）、ワイルドカードの DNS レコード、新しい配信、リバースプロキシの server ブロック、`CODER_WILDCARD_ACCESS_URL` | Coder の標準の形。アプリごとに別オリジンになる。既存の配信と証明書に触れない | ワイルドカード証明書を新しく発行する必要がある。配信が 1 つ増える |
| **A1-b：`*.coder.<ドメイン>` を既存の配信に載せる** | A1-a と同じ | `*.<ドメイン>` と `*.coder.<ドメイン>` の両方を含む証明書（新規）、既存の配信の証明書の差し替え、DNS、server ブロック、`CODER_WILDCARD_ACCESS_URL` | 配信を増やさない | 既存の配信に載っているすべてのホストの TLS に関わる。証明書の作り直しも要る |
| **A2：`*--coder.<ドメイン>` を使う** | `dify--main--<ワークスペース>--<ユーザー>--coder.<ドメイン>` | 既存の `*.<ドメイン>` の証明書（新規の証明書は不要）、`*.<ドメイン>` のワイルドカードの DNS と配信の代替ドメイン、リバースプロキシで `--coder` で終わる名前だけを Coder に回す設定、`CODER_WILDCARD_ACCESS_URL=*--coder.<ドメイン>` | 新しい証明書が要らない（Coder は末尾を固定したワイルドカードを受け付ける。`coderd/workspaceapps/appurl/appurl.go`） | 未定義のサブドメインがすべて前段に届くようになる。既存の `*.<ドメイン>` の証明書が前提 |
| **B：パス型の Coder App** | `https://coder.<ドメイン>/@<ユーザー>/<ワークスペース>/apps/dify/` | 前段の変更はない。Dify の Web をサブパス用にビルドし直した独自イメージ | 証明書も DNS も変えない | Dify の画面がルートで動く前提と合わない。Coder と同じオリジンになり、Dify の画面から利用者の権限で Coder を操作できてしまう。同じ人の Dify 同士で Cookie が衝突する |
| **C：Coder App を作らない（ポート転送）** | `http://127.0.0.1:<PC のポート>`（各自の PC） | 前段の変更はない。利用者の PC に VS Code（Coder 拡張）か `coder` CLI | 何も変えずに使える。2026-12-05 に VS Code のポート転送で動作を確認した（[フェーズ 1 手順書](../templates/dify-on-coder/phase1-手順書.md) §8.2） | 利用者ごとにツールとポート転送の操作が要る。一般の利用者向けではない |

選び方の目安：

- **ワイルドカード証明書を新しく発行できる**：A1-a。既存の配信や証明書を変えにくい環境ほど、A1-a が向く。
- **新しい証明書は発行できないが、`*.<ドメイン>` の証明書がすでにある**：A2。DNS と前段で、未定義のサブドメインを受けてよいかを先に確かめる。
- **ワイルドカード証明書を使えない**：Coder のサブドメイン型のアプリは、ワークスペースごとにホスト名が変わるので、ワイルドカード（証明書と DNS）が前提になる。使えない場合は C で運用し、B は Dify の改造とセキュリティの欠点を受け入れられる場合に限る。
- **検証だけなら**：C で足りる。フェーズ 2 の SSO の検証も、C で進められる（ポート転送も Coder の認証を通る）。

---

## 2. 手順 1：事前の確認とバックアップ

```sh
cd /docker/coder
D=<公開ドメイン>

# 1) AWS の認証と権限
aws sts get-caller-identity --query Arn --output text                    # .../user/potofo
aws iam list-groups-for-user --user-name potofo --query 'Groups[].GroupName' --output text   # Administrators

# 2) 既存の配信と証明書（変えないものの記録）
aws cloudfront list-distributions --query 'DistributionList.Items[].{Id:Id,Aliases:Aliases.Items,Cert:ViewerCertificate.ACMCertificateArn}' --output json
aws acm list-certificates --region us-east-1 --query 'CertificateSummaryList[].{D:DomainName,S:Status}' --output table

# 3) まだ何もないこと
aws route53 list-resource-record-sets --hosted-zone-id <Route53ホストゾーンID> \
  --query "ResourceRecordSets[?contains(Name, 'coder.$D')].{N:Name,T:Type}" --output table   # coder.<公開ドメイン> の A と AAAA だけ
docker exec coder-coder-1 sh -c 'env | grep -c "^CODER_WILDCARD_ACCESS_URL="'   # 0

# 4) Coder の動作
curl -s -m 10 https://coder.$D/healthz; echo                                      # OK

# 5) バックアップ（秘密値を含むので 600）
ts=$(date +%Y%m%d-%H%M%S)
( umask 077; cp -p compose.override.yaml compose.override.yaml.bak.$ts; cp -p secrets/compose.env secrets/compose.env.bak.$ts )
```

合格：1 から 4 がすべてコメントのとおり。

---

## 3. 手順 2：ACM の証明書

```sh
D=<公開ドメイン>
CERT=$(aws acm request-certificate --region us-east-1 --domain-name "*.coder.$D" \
  --validation-method DNS --key-algorithm RSA_2048 \
  --tags Key=purpose,Value=coder-workspace-apps --query CertificateArn --output text)
echo "$CERT"                       # arn:aws:acm:us-east-1:...:certificate/...。手順 4 で使う

# 検証用の CNAME。要求の直後は ResourceRecord がまだ無い（null）ので、出るまで待つ
# （2026-12-05 の実施では、要求から 10 秒後でもまだ null だった）
for i in $(seq 1 30); do
  aws acm describe-certificate --region us-east-1 --certificate-arn "$CERT" \
    --query 'Certificate.DomainValidationOptions[0].ResourceRecord' --output json > /tmp/acm-rr.json
  jq -e .Name /tmp/acm-rr.json >/dev/null 2>&1 && break
  sleep 5
done
cat /tmp/acm-rr.json               # Name、Type（CNAME）、Value。null のままなら先に進まない

jq '{Comment:"ACM validation for *.coder", Changes:[{Action:"UPSERT", ResourceRecordSet:{Name:.Name, Type:.Type, TTL:300, ResourceRecords:[{Value:.Value}]}}]}' \
  /tmp/acm-rr.json > /tmp/acm-r53.json
CH=$(aws route53 change-resource-record-sets --hosted-zone-id <Route53ホストゾーンID> \
  --change-batch file:///tmp/acm-r53.json --query 'ChangeInfo.Id' --output text)
echo "change=$CH"                  # 空なら登録に失敗している
aws route53 wait resource-record-sets-changed --id "$CH"
aws acm wait certificate-validated --region us-east-1 --certificate-arn "$CERT"   # 数分
# wait はドメインの検証が済んだ時点で戻り、状態がまだ PENDING_VALIDATION のことがある。ISSUED になるまで待つ
for i in $(seq 1 60); do
  [ "$(aws acm describe-certificate --region us-east-1 --certificate-arn "$CERT" --query 'Certificate.Status' --output text)" = ISSUED ] && break
  sleep 5
done
aws acm describe-certificate --region us-east-1 --certificate-arn "$CERT" --query 'Certificate.Status' --output text   # ISSUED
rm /tmp/acm-rr.json /tmp/acm-r53.json
```

- 検証用の CNAME は、ACM が証明書を自動で更新するために残しておく。
- **切り戻し**：`aws acm delete-certificate --region us-east-1 --certificate-arn "$CERT"`（配信が使っていない場合だけ消せる）。検証用の CNAME は、同じ JSON の `UPSERT` を `DELETE` にして消す。

---

## 4. 手順 3：Lightsail の nginx に `*.coder.<公開ドメイン>` を足す

手順は、[Coder 構築手順書](coder構築手順書.md) の手順 3 と同じ（テンプレートから `nginx.conf` を作り、inode を保ったまま上書きする）。

```sh
ssh -i /root/workspace/subsystem-configuration/secrets/LightsailDefaultKey-ap-northeast-1.pem ubuntu@<Lightsail公開IP>
cd /home/ubuntu/frontstack
ts=$(date +%Y%m%d-%H%M%S)
cp -p nginx.conf.template nginx.conf.template.bak.$ts
cp -p nginx.conf nginx.conf.bak.$ts && chmod 600 nginx.conf.bak.$ts
```

`nginx.conf.template` の最後の `}`（http ブロックの閉じ）の直前、coder ブロックの後に次を追加する。

```nginx
  # ---- coder のワークスペースのアプリ（*.coder）-> <WireGuard通信IP(自宅サーバー)>:7080 ----
  # CloudFront の *.coder 用の配信から来る。認証は Coder がアプリごとに行う
  server {
    listen 8080; listen 8443 ssl;
    server_name *.coder.<公開ドメイン>;
    ssl_certificate     /etc/letsencrypt/live/origin.<公開ドメイン>/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/origin.<公開ドメイン>/privkey.pem;
    if ($origin_block) { return 403; }            # CloudFront 経由だけ受け付ける
    client_max_body_size 0;                         # アプリへのアップロード（Dify の文書など）
    location / {
      # location 内で proxy_set_header を書くと http ブロックの継承が切れるため、すべてここで明示する
      proxy_http_version 1.1; proxy_set_header Upgrade $http_upgrade; proxy_set_header Connection $connection_upgrade;
      proxy_set_header Host $host;
      proxy_set_header X-Forwarded-Host $host;
      proxy_set_header X-Forwarded-Proto https;
      proxy_set_header X-Forwarded-For $http_x_forwarded_for;
      proxy_set_header X-Real-IP $remote_addr;
      proxy_read_timeout 3600s; proxy_send_timeout 3600s;   # WebSocket
      proxy_buffering off;                                   # ストリーミング（Dify の逐次表示）
      proxy_pass http://<WireGuard通信IP(自宅サーバー)>:7080;
    }
  }
```

生成と反映（秘密値は表示しない）：

```sh
set -a; . ./oauth2.env; set +a
sed "s|__ORIGIN_SECRET__|${ORIGIN_SECRET}|" nginx.conf.template > nginx.conf.new
unset ORIGIN_SECRET OAUTH2_PROXY_CLIENT_SECRET OAUTH2_PROXY_COOKIE_SECRET
chmod 600 nginx.conf.new

# 差分は追加したブロックだけであること（秘密値は伏せて比較）
diff <(sed -E 's/[A-Za-z0-9_-]{24,}/X/g' nginx.conf) <(sed -E 's/[A-Za-z0-9_-]{24,}/X/g' nginx.conf.new)

cat nginx.conf.new > nginx.conf && rm nginx.conf.new      # inode を保ったまま上書き
sudo docker exec frontstack-nginx-1 nginx -t && sudo docker exec frontstack-nginx-1 nginx -s reload

# 確認：CloudFront を通らない直接の要求は 403（$origin_block）
curl -s -o /dev/null -w '%{http_code}\n' -m 5 -k -H "Host: x.coder.<公開ドメイン>" https://127.0.0.1/     # 403
curl -s -o /dev/null -w '%{http_code}\n' -m 5 -k -H "Host: coder.<公開ドメイン>" https://127.0.0.1/     # 403（既存のブロックも変わらない）
```

- この時点では DNS も配信もないので、インターネットからは届かない。
- **切り戻し**：`cat nginx.conf.bak.$ts > nginx.conf && cp -p nginx.conf.template.bak.$ts nginx.conf.template && sudo docker exec frontstack-nginx-1 nginx -s reload`

---

## 5. 手順 4：CloudFront の配信を作る

<自宅サーバー> から行う。**作業ファイルには `X-Origin-Verify` の秘密値が入るので、権限 700 の一時ディレクトリに置き、終わったら消す。** 既存の配信は読むだけで、更新しない。

```sh
D=<公開ドメイン>
CERT=<手順 2 の証明書の ARN>
W=$(mktemp -d); chmod 700 $W; cd $W

# 既存の配信から、オリジン（秘密のヘッダーを含む）と既定の動作を写す
aws cloudfront get-distribution-config --id <CloudFrontディストリビューションID> --output json > cur.json
jq --arg d "$D" --arg cert "$CERT" --arg ref "coder-apps-$(date +%s)" '.DistributionConfig | {
  CallerReference: $ref,
  Comment: ("coder workspace apps (*.coder." + $d + ")"),
  Enabled: true,
  Aliases: {Quantity: 1, Items: [("*.coder." + $d)]},
  Origins: .Origins,
  DefaultCacheBehavior: .DefaultCacheBehavior,
  PriceClass: .PriceClass,
  HttpVersion: .HttpVersion,
  IsIPV6Enabled: .IsIPV6Enabled,
  DefaultRootObject: "",
  ViewerCertificate: {ACMCertificateArn: $cert, SSLSupportMethod: "sni-only", MinimumProtocolVersion: "TLSv1.2_2021", CloudFrontDefaultCertificate: false},
  Restrictions: .Restrictions
}' cur.json > new.json
chmod 600 cur.json new.json

# 中身の確認（秘密のヘッダーの値は出さない）
jq '{Aliases, origin: .Origins.Items[0].DomainName, headers: [.Origins.Items[0].CustomHeaders.Items[].HeaderName],
     cache: .DefaultCacheBehavior.CachePolicyId, req: .DefaultCacheBehavior.OriginRequestPolicyId,
     viewer: .DefaultCacheBehavior.ViewerProtocolPolicy, cert: .ViewerCertificate.ACMCertificateArn}' new.json
# Aliases は *.coder.<公開ドメイン> だけ、origin は origin.<公開ドメイン>、headers は X-Origin-Verify、
# cache は 4135ea2d-…（Managed-CachingDisabled）、req は 216adef6-…（Managed-AllViewer）、viewer は redirect-to-https

aws cloudfront create-distribution --distribution-config file://new.json \
  --query 'Distribution.{Id:Id,Domain:DomainName,Status:Status}' --output json > created.json
cat created.json                     # Id と Domain（xxxx.cloudfront.net）を控える。Status は InProgress
NEWID=$(jq -r .Id created.json); NEWDOMAIN=$(jq -r .Domain created.json)
aws cloudfront wait distribution-deployed --id "$NEWID"     # 数分〜15 分

cd /; rm -rf "$W"
echo "$NEWID $NEWDOMAIN"
```

- 配信 ID は `secrets/placeholders.tsv` に `<CloudFront配信ID(coderアプリ)>` として足す（手順 9）。
- **切り戻し**：配信を無効にしてから消す（`get-distribution-config` で ETag と設定を取り、`Enabled` を false にして `update-distribution`、展開を待って `delete-distribution --if-match <新しい ETag>`）。

---

## 6. 手順 5：Route 53 に `*.coder.<公開ドメイン>` を足す

```sh
D=<公開ドメイン>
NEWDOMAIN=<手順 4 の xxxx.cloudfront.net>
cat > /tmp/r53-wild.json <<EOF
{"Comment":"*.coder.$D -> CloudFront (coder workspace apps)","Changes":[
 {"Action":"CREATE","ResourceRecordSet":{"Name":"*.coder.$D","Type":"A",
  "AliasTarget":{"HostedZoneId":"Z2FDTNDATAQYW2","DNSName":"$NEWDOMAIN","EvaluateTargetHealth":false}}},
 {"Action":"CREATE","ResourceRecordSet":{"Name":"*.coder.$D","Type":"AAAA",
  "AliasTarget":{"HostedZoneId":"Z2FDTNDATAQYW2","DNSName":"$NEWDOMAIN","EvaluateTargetHealth":false}}}]}
EOF
CH=$(aws route53 change-resource-record-sets --hosted-zone-id <Route53ホストゾーンID> \
  --change-batch file:///tmp/r53-wild.json --query 'ChangeInfo.Id' --output text)
echo "change=$CH"                    # 空なら登録に失敗している
aws route53 wait resource-record-sets-changed --id "$CH"
rm /tmp/r53-wild.json

# 確認
dig +short x--y--z--w.coder.$D A @8.8.8.8          # CloudFront の IP
dig +short coder.$D A @8.8.8.8                     # 既存の配信の IP（変わらない）
curl -s -m 10 https://coder.$D/healthz; echo       # OK（既存の経路は変わらない）
curl -s -o /dev/null -w '%{http_code}\n' -m 10 https://x--y--z--w.coder.$D/   # 200（Coder のダッシュボードとして応答する。502、503、403 ではない）
```

- この時点では Coder にワイルドカードの設定がないので、`*.coder` への要求は Coder のダッシュボードとして扱われる。手順 6 は続けて行う。
- `Z2FDTNDATAQYW2` は CloudFront のエイリアス先として決まっているホストゾーン ID（全配信で共通）。
- **切り戻し**：同じ JSON の `CREATE` を `DELETE` にして実行する。

---

## 7. 手順 6：Coder にワイルドカード URL を設定する

```sh
cd /docker/coder
D=<公開ドメイン>

# 1) 値（秘匿値の扱い。secrets/compose.env は Git の対象外）
grep -q '^CODER_WILDCARD_ACCESS_URL=' secrets/compose.env || echo "CODER_WILDCARD_ACCESS_URL=*.coder.$D" >> secrets/compose.env
grep -q '^CODER_WILDCARD_ACCESS_URL=' secrets.example/compose.env || echo 'CODER_WILDCARD_ACCESS_URL=*.coder.<public domain>' >> secrets.example/compose.env
```

2) `compose.override.yaml` の `CODER_ACCESS_URL` の行の下に、次の 1 行を足す。

```yaml
      CODER_WILDCARD_ACCESS_URL: "${CODER_WILDCARD_ACCESS_URL:?set CODER_WILDCARD_ACCESS_URL in secrets/compose.env}"   # サブドメイン型のアプリ（*.coder、別の CloudFront 配信）
```

3) 反映と確認：

```sh
docker compose config --format json | jq -r '.services.coder.environment.CODER_WILDCARD_ACCESS_URL'   # *.coder.<公開ドメイン>
docker compose up -d coder                       # coder だけを作り直す（数十秒止まる）
for i in $(seq 1 60); do curl -fs -m 3 http://127.0.0.1:7080/healthz >/dev/null && break; sleep 2; done
curl -s http://127.0.0.1:7080/healthz; echo     # OK
O=$(cat secrets/coder-operator-token.txt)       # このエンドポイントは認証が要る
curl -s -H "Coder-Session-Token: $O" http://127.0.0.1:7080/api/v2/applications/host | jq -r .host   # *.coder.<公開ドメイン>（設定前は空）
docker ps --format '{{.Names}} {{.Status}}' | grep -E '^coder-(coder|database)-1'
```

- ワークスペースのエージェントは、Coder が戻ると自動でつなぎ直す。
- **切り戻し**：`compose.override.yaml` と `secrets/compose.env` を手順 1 のバックアップに戻して `docker compose up -d coder`。

---

## 8. 手順 7：ワイルドカードの経路の確認

```sh
D=<公開ドメイン>
# 1) 証明書と経路
curl -sv -o /dev/null -m 10 https://x--y--z--w.coder.$D/ 2>&1 | grep -E 'subject:|HTTP/'   # subject: CN=*.coder.<公開ドメイン>
# 2) 存在しないアプリは Coder の「Application Not Found」（404）
curl -s -m 10 https://x--main--nows--nouser.coder.$D/ | grep -o 'Application Not Found' | head -1
# 3) 既存の 9 ホストが変わらない
for h in coder dify n8n auth librechat s books hermes t3; do printf '%s ' $h; curl -s -o /dev/null -w '%{http_code}\n' -m 10 https://$h.$D/; done
```

合格：1 は `*.coder.<公開ドメイン>` の証明書、2 は「Application Not Found」、3 は手順 1 の前と同じ応答。2026-12-05 の応答は次のとおり（502、503 などが出ないこと）。

| ホスト | coder | dify | n8n | auth | librechat | s | books | hermes | t3 |
|---|---|---|---|---|---|---|---|---|---|
| 応答 | 200 | 302 | 302 | 204 | 302 | 302 | 302 | 302 | 200 |

---

## 9. 手順 8：テンプレート `dify` の「Dify」ボタンを有効にする

[フェーズ 1 手順書](../templates/dify-on-coder/phase1-手順書.md) の手順 10 に当たる。

```sh
cd /docker/coder
sed -i 's/^dify_app_enabled: false$/dify_app_enabled: true/' secrets/dify-on-coder.variables.yaml
grep -c '^dify_app_enabled: true$' secrets/dify-on-coder.variables.yaml     # 1
```

フェーズ 1 手順書の手順 4 のとおり、版 `p1-dify-1.20.0-app` として push する。運用者がワークスペース `dify-p1` を Update する。

確認：

```sh
D=<公開ドメイン>
APP=https://dify--main--dify-p1--potofo.coder.$D/
# 1) 未ログインは Coder のアプリ認証（coder.<公開ドメイン>/api/v2/applications/auth-redirect）に回される
curl -s -o /dev/null -w '%{http_code} %{redirect_url}\n' -m 10 "$APP"
# 2) 別ユーザー（claude-operator、Template Admin）は「Application Not Found」（404）
O=$(cat secrets/coder-operator-token.txt)
curl -s -m 10 -H "Coder-Session-Token: $O" "$APP" | grep -o 'Application Not Found' | head -1
```

3) 運用者がブラウザで、ワークスペースの画面の「Dify」ボタンを押し、Dify のサインイン画面が出ること、`~/dify-p1-admin.txt` の管理者でサインインでき、ワークフロー `p1-code` のテスト実行が成功することを確かめる。ワークスペースの画面で、アプリのヘルスチェックが healthy になっていることも確かめる。

---

## 10. 手順 9：記録

1. 実行結果を `coderワイルドカードURL手順書_実行結果.md` に書く（秘匿値はプレースホルダー）。
2. `secrets/placeholders.tsv` に、新しい配信 ID（`<CloudFront配信ID(coderアプリ)>`）、配信のドメイン、証明書の ARN を足す。
3. [coder-public_handoff.md](coder-public_handoff.md) の構成と設定の表に、`*.coder` の配信、証明書、DNS、nginx のブロック、`CODER_WILDCARD_ACCESS_URL` を足す。
4. [plan.md](../templates/dify-on-coder/plan.md) の D1 を「A1-a に決定、実施済み」にし、フェーズ 1 の 1-6 にチェックを付ける。
5. `ops/render-secrets.sh check` を実行してから、変更をコミットする（運用者の指示があれば）。

---

## 11. 切り戻し（全体）

逆の順で戻す。どの段階でも、既存の 9 ホストには影響しない。

1. テンプレート `dify` を `dify_app_enabled = false` の版で push する（ボタンが消える）。
2. Coder の設定を戻す（手順 6 の切り戻し）。
3. Route 53 の `*.coder` を消す（手順 5 の切り戻し）。
4. CloudFront の配信を無効にして消す（手順 4 の切り戻し）。
5. Lightsail の nginx を戻す（手順 3 の切り戻し）。
6. 証明書と検証用の CNAME を消す（手順 2 の切り戻し）。
