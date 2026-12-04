# フェーズ 2 実装手順書：SSO モジュールで Dify にシングルサインオンする

- **作成日**：2026-12-05
- **元にした計画**：[plan.md](plan.md) の「フェーズ 2」（手順 2-1 から 2-8）
- **状態**：2026-12-05 に実施済み。結果は [phase2-手順書_実行結果.md](phase2-手順書_実行結果.md)。ドライランの指摘（[検証結果](phase2-手順書_検証結果.md) の #1 から #6）と、実施で見つかった不具合 2 つ（付録 B、付録 C、手順 3 に反映済み）を反映した
- **作業者**：<自宅サーバー> の root（Claude Code を含む）と、運用者（`potofo`、ワークスペースの作成とブラウザでの確認）
- **所要時間の目安**：1.5〜2 時間
- **前提**：[フェーズ 1](phase1-手順書.md) と [Coder ワイルドカード URL 手順書](../../coder/coderワイルドカードURL手順書.md) を実施済み（テンプレート `dify` の版 `p1-dify-1.20.0-app` が Active、`*.coder.<公開ドメイン>` で「Dify」ボタンが開く）

---

## 1. 概要

### 1.1 目的

Coder に Entra でサインインした利用者が、ワークスペースの「Dify」ボタンを押すだけで、自分の UPN を Email とする Dify のアカウントでサインインした状態になるようにする。Dify 本体は改造しない。

SSO の部分は、テンプレートとは別に持ち運べる**モジュール**（`templates/dify-on-coder/sso/`）にまとめる。テンプレートはモジュールを読み込んで使い、モジュール単体でも zip にして配れる。

### 1.2 方針（plan.md の判断点の決定）

| 判断点 | 決定 | 理由 |
|---|---|---|
| **D2：SSO の方式** | **A：ログインの代行（Dify は無改造）** | Dify 1.20.0 のログイン API（パスワードを Base64 で送り、Cookie を返す）をソースで確かめた。CSRF の検査はログインが必要な要求すべて（GET も）に掛かるので、既存のセッションは調べず、ボタンを押すたびに新しくサインインする |
| **UPN の取り出し方** | **U1：Coder が渡す OIDC アクセストークンのクレームを Terraform で読む**。`upn` → `preferred_username` → `email` → Coder のメールアドレスの順 | plan.md の推奨は U2（`/api/v2/users/oidc-claims`）だったが、U2 は `http` プロバイダーを足し、持ち主のセッショントークンを要求のヘッダーに入れる（Terraform の状態に残る）。U1 はプロバイダーも通信も増やさない。どのクレームから取ったかを記録し、Entra の UPN と照合する（手順 6） |
| **D3：Coder の Owner がほかの人の Dify に入れること** | 手順 9 で、ソースと実機で確かめて記録し、対処は運用者が決める | |

### 1.3 SSO の仕組み

```
ブラウザ ─ Coder のアプリ「Dify」（share = "owner"）
            └ ワークスペースの 127.0.0.1:8080  sso_gateway（nginx:1.27.5）
                ├ /          → 302 /sso/login
                ├ /sso/*     → sso（python:3.12-alpine、標準ライブラリだけ）
                │               持ち主の UPN と ~/dify-sso/secret/admin.json のパスワードで
                │               Dify の /console/api/login を呼び、返った Cookie を渡して /apps へ
                └ それ以外   → Dify の nginx（公開はやめる）
```

- 持ち主の UPN は、ワークスペースのビルドのときに Terraform が決め、エージェントの環境変数 `DIFY_SSO_UPN` と Dify の `.env` に入る。リクエストから ID を受け取ることはない。
- Dify の管理者は、初回起動時に `install.sh bootstrap` が UPN で作る。パスワードはランダムに生成し、`~/dify-sso/secret/admin.json`（600、フォルダは 700）にだけ置く。
- Dify でサインアウトすると `/signin` に止まる（自動で入り直さない）。「Dify」ボタンを押せばサインインし直す。

### 1.4 持ち主の UPN について（2026-12-05 に確認）

- Coder の Owner（`potofo`）は、外部の Microsoft アカウントをテナントに迎えたメンバーで、UPN は `…_<ドメイン>#EXT#@<テナント>.onmicrosoft.com` の形（`az ad user list` で確認）。
- この形のアドレスは、Dify 1.20.0 のメールアドレスの検査（`email-validator` 2.3.0）を通る（`dify-api:1.20.0` のコンテナで確認）。
- ただし、外部アカウントのメンバーのアクセストークンには `upn` クレームが入らないことがある。その場合、UPN ではなくメールアドレス（`email` か Coder のメールアドレス）が使われる。手順 6 で、どのクレームから取れたかを確かめて記録する。本当の UPN が必要なら、Entra のアプリ `potofo-coder` に `upn` の任意クレームを足す（Entra の変更なので、この手順書の範囲外。運用者が決める）。

### 1.5 変更する場所

| 場所 | 変更 | 手順 |
|---|---|---|
| `templates/dify-on-coder/sso/` | モジュール（新規 5 ファイル、付録 B） | 2 |
| `templates/dify-on-coder/main.tf` | 変数 `sso_enabled`、UPN の取り出し、エージェントの環境変数、メタデータ、起動スクリプト（付録 C） | 2 |
| `secrets/dify-on-coder.variables.yaml`、`secrets.example/…` | `sso_enabled: true` | 2、4 |
| Coder のテンプレート `dify` | 版 `p2-dify-1.20.0-sso` | 4 |
| Coder のワークスペース | `potofo/dify-p2`（新規）。`dify-p1` は Update しない | 5 |
| `templates/dify-on-coder/dist/` | テンプレートの zip を作り直し、モジュールの zip を追加 | 11 |

Coder 本体、前段（CloudFront など）、Entra は変えない。

### 1.6 注意

- **SSO は、Dify の初回セットアップより前に有効にしたワークスペースだけで働く。** `dify-p1` は管理者が `dify-p1@example.com` なので、Update しても SSO は無効のまま（`bootstrap` が警告を出し、`/sso/login` は説明のページを返す。パスワードでのサインインは今までどおり）。検証は新しいワークスペース `dify-p2` で行う。
- 新しいワークスペースを作るので、ホストの資源を 1 人分（メモリ約 3.2 GiB、ディスク約 11.4 GB）使う。
- テンプレートの版を Active にした後に作るワークスペースは、すべて SSO が有効になる。
- OIDC のトークンを持たない利用者（`claude-operator` など）では、ID は Coder のメールアドレスになる。それが `.invalid` などの予約ドメインだと、Dify の初回セットアップが 422 で失敗し、`install.sh bootstrap` が失敗して、起動スクリプトが失敗として表示される（ドライランの #5）。
- ハッシュで照合するときは、どの値も末尾の改行を除いてから取る（`printf %s` か `tr -d '\n'`）。改行の有無が違うと、同じ値でも一致しない（ドライランの #2）。

---

## 2. 手順 1：事前の確認（plan 2-1）

```sh
cd /docker/coder
O=$(cat secrets/coder-operator-token.txt)
c() { docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder "$@"; }

# 1) テンプレートとワークスペース
c templates versions list dify | awk 'NR==1 || /Active/'     # p1-dify-1.20.0-app が Active
c list --all | grep -E 'WORKSPACE|dify'                         # dify-p2 はまだない

# 2) 持ち主の Entra の UPN（照合のため、値ではなくハッシュを控える）
E=$(c users show potofo -o json | jq -r .email)
UPN=$(az ad user list --filter "mail eq '$E' or otherMails/any(m:m eq '$E')" --query '[0].userPrincipalName' -o tsv)
echo "upn sha256: $(printf %s "$UPN" | tr '[:upper:]' '[:lower:]' | sha256sum | cut -c1-16)"
echo "email sha256: $(printf %s "$E" | tr '[:upper:]' '[:lower:]' | sha256sum | cut -c1-16)"
unset UPN E

# 3) ホストの余力
free -g | sed -n 2p
df -h "$(docker info --format '{{.DockerRootDir}}')" | tail -1
```

合格：`p1-dify-1.20.0-app` が Active、`dify-p2` がない、2 つのハッシュを控えた、`free` の `available` が 8 GiB 以上。

---

## 3. 手順 2：モジュールとテンプレートのファイルを作る（plan 2-2、2-5）

1. `templates/dify-on-coder/sso/` に、付録 B の 5 ファイルを作る。`install.sh` は実行権限を付ける（`chmod 755`）。**`python -m py_compile` をこのフォルダの中で実行しない**（`__pycache__` ができ、テンプレートと一緒に push される）。
2. `templates/dify-on-coder/main.tf` に付録 C の差分を当てる。
3. 変数の値に `sso_enabled` を足す。

```sh
cd /docker/coder
grep -q '^sso_enabled:' secrets/dify-on-coder.variables.yaml || echo 'sso_enabled: true' >> secrets/dify-on-coder.variables.yaml
grep -q '^sso_enabled:' secrets.example/dify-on-coder.variables.yaml || echo 'sso_enabled: false   # true: sign in to Dify as the workspace owner (sso/)' >> secrets.example/dify-on-coder.variables.yaml
grep -E '^(dify_app_enabled|sso_enabled):' secrets/dify-on-coder.variables.yaml   # dify_app_enabled: true、sso_enabled: true
```

4. `templates/dify-on-coder/README.md` の変数の表に `sso_enabled` を、ファイルの表に `sso/` を足す。

---

## 4. 手順 3：構文の確認

```sh
cd /docker/coder
D=templates/dify-on-coder
ls -A $D/sso                                           # README.md compose.sso.yaml gateway.conf install.sh sso.py（__pycache__ がないこと）
bash -n $D/sso/install.sh && echo "install.sh ok"
python3 -I -c "import ast,sys; ast.parse(open('$D/sso/sso.py').read()); print('sso.py ok')"
docker run --rm -v "$PWD/$D/sso/gateway.conf:/etc/nginx/conf.d/default.conf:ro" nginx:1.27.5 nginx -t

# Terraform（sso/ も一緒に入れる。filebase64 が読むため）
docker exec coder-coder-1 mkdir -p /tmp/dify-tpl-check/sso
for f in main.tf .terraform.lock.hcl sso/sso.py sso/gateway.conf sso/compose.sso.yaml sso/install.sh sso/README.md; do
  docker exec -i coder-coder-1 sh -c "cat > /tmp/dify-tpl-check/$f" < $D/$f
done
docker exec -w /tmp/dify-tpl-check coder-coder-1 sh -c \
  'terraform init -backend=false -input=false -no-color >/dev/null && terraform validate -no-color && terraform fmt -check -diff -no-color && echo fmt-ok'
docker exec coder-coder-1 cat /tmp/dify-tpl-check/.terraform.lock.hcl | cmp - $D/.terraform.lock.hcl && echo "lock unchanged"
docker exec -u 0 coder-coder-1 rm -r /tmp/dify-tpl-check
```

合格：すべて ok、`Success! The configuration is valid.`、`fmt-ok`、`lock unchanged`（プロバイダーは増やさない）。

**起動スクリプトの展開の確認（必須）**：`terraform validate` は、ヒアドキュメントの中の bash の構文を調べない。`main.tf` の `coder_script.dify` の `script` を、Terraform 自身に展開させて `bash -n` にかける。字下げの扱い（`<<-` は、補間の行も含めて最も浅い字下げの分だけを取り除く）は、Terraform に展開させないと正しく確かめられない（実施で見つかった 1 つ目の不具合）。展開用の構成は [phase2-render-check.py](phase2-render-check.py) が作る。

```sh
cd /docker/coder
D=templates/dify-on-coder; T=$(mktemp -d)
python3 -I operations/templates/dify-on-coder/phase2-render-check.py $D/main.tf $T/test.tf
docker exec coder-coder-1 mkdir -p /tmp/tfrender/sso
docker exec -i coder-coder-1 sh -c 'cat > /tmp/tfrender/test.tf' < $T/test.tf
for f in sso.py gateway.conf compose.sso.yaml install.sh; do docker exec -i coder-coder-1 sh -c "cat > /tmp/tfrender/sso/$f" < $D/sso/$f; done
docker exec -w /tmp/tfrender coder-coder-1 sh -c 'echo "local.script" | terraform console' | sed '1s/^<<EOT$//; $s/^EOT$//' > $T/rendered.sh
docker exec -u 0 coder-coder-1 rm -r /tmp/tfrender
bash -n $T/rendered.sh && echo "rendered script ok"
grep -c '^EOF$' $T/rendered.sh          # 2（内側のヒアドキュメントの終わりが行頭にある）
rm -r "$T"
```

---

## 5. 手順 4：Coder に登録する

[フェーズ 1 手順書](phase1-手順書.md) の手順 4 と同じ。ただし `sso/` も入れる。

```sh
cd /docker/coder
O=$(cat secrets/coder-operator-token.txt)
c() { docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder "$@"; }
D=templates/dify-on-coder

docker exec coder-coder-1 mkdir -p /tmp/dify-push/sso
for f in main.tf .terraform.lock.hcl sso/sso.py sso/gateway.conf sso/compose.sso.yaml sso/install.sh sso/README.md; do
  docker exec -i coder-coder-1 sh -c "cat > /tmp/dify-push/$f" < $D/$f
done
docker exec -i coder-coder-1 sh -c 'umask 077; cat > /tmp/dify-vars.yaml' < secrets/dify-on-coder.variables.yaml

c templates push dify -d /tmp/dify-push --variables-file /tmp/dify-vars.yaml \
  --name p2-dify-1.20.0-sso --message "Single sign-on module (phase 2)" --yes > /tmp/push-p2.log 2>&1; echo "rc=$?"
docker exec -u 0 coder-coder-1 rm -r /tmp/dify-push /tmp/dify-vars.yaml
grep -c -i 'lock.hcl' /tmp/push-p2.log; rm /tmp/push-p2.log            # 0
c templates versions list dify | awk 'NR==1 || /Active/'                # p2-dify-1.20.0-sso が Active

# 登録した版に sso/ が入っていること
c templates pull dify /tmp/dify-pull --yes >/dev/null 2>&1
docker exec coder-coder-1 ls -A /tmp/dify-pull /tmp/dify-pull/sso
docker exec -u 0 coder-coder-1 rm -r /tmp/dify-pull
```

- `dify-p1` は Update しない（§1.6）。

---

## 6. 手順 5：検証用のワークスペースを作る

運用者が `https://coder.<公開ドメイン>/templates/dify` から、名前を `dify-p2` にしてワークスペースを作る。ホストで起動を待つ。

```sh
WS=coder-potofo-dify-p2
docker exec -u coder $WS sh -c 'L=$(grep -l "waiting for the inner Docker" /tmp/coder-script-*.log | head -1); tail -f "$L"'
# 最後が「dify-sso: ready (the module can sign in as the workspace owner)」と「dify-sso: helper health HTTP 200」なら完了
```

---

## 7. 手順 6：起動と ID の確認（plan 2-1、2-2、2-4）

```sh
WS=coder-potofo-dify-p2
w() { docker exec -u coder -e DOCKER_HOST=unix:///run/dind/docker.sock -w /home/coder/dify $WS "$@"; }

# 1) サービス：常駐 17 個（Dify の 15 個と sso_gateway、sso）が running、init_permissions は Exited (0)
w docker compose -p dify ps --all --format '{{.State}}' | sort | uniq -c        # 17 running、1 exited

# 2) モジュールのファイルがテンプレートと同じ
for f in sso.py gateway.conf compose.sso.yaml install.sh; do
  a=$(docker exec $WS sha256sum /home/coder/dify-sso/$f | cut -c1-64); b=$(sha256sum /docker/coder/templates/dify-on-coder/sso/$f | cut -c1-64)
  [ "$a" = "$b" ] && echo "$f same" || echo "$f DIFFERENT"
done

# 3) 秘密のファイルの権限と、ログに秘密がないこと
docker exec $WS stat -c '%a %U %n' /home/coder/dify-sso/secret /home/coder/dify-sso/secret/admin.json   # 700 coder、600 coder
PW=$(docker exec $WS jq -r .password /home/coder/dify-sso/secret/admin.json)
docker exec $WS sh -c 'cat /tmp/coder-script-*.log' | grep -c -F "$PW"                                   # 0
w sh -c 'docker compose -p dify logs sso sso_gateway' | grep -c -F "$PW"                                  # 0
unset PW

# 4) ID：どのクレームから取ったかと、手順 1 のハッシュとの照合（値は出さない）
#    エージェントの環境変数（DIFY_SSO_UPN など）は docker exec からは見えないので、install.sh が書いた .env から読む。
#    ハッシュは改行を除いてから取る（手順 1 と同じ）
w sh -c 'grep "^DIFY_SSO_UPN_SOURCE=" .env'                                                                  # upn、preferred_username、email、coder_email のどれか
w sh -c 'grep "^DIFY_SSO_UPN=" .env | cut -d= -f2- | tr -d "\n" | sha256sum | cut -c1-16'
docker exec $WS sh -c 'jq -r .email /home/coder/dify-sso/secret/admin.json | tr -d "\n" | sha256sum | cut -c1-16'   # 上と同じ

# 5) 待ち受け：127.0.0.1:8080 だけ（ゲートウェイ）。Dify の nginx は公開されていない
w sh -c 'ss -ltn | grep -E ":(8080|8090|5003|443|80)\b"'
w docker compose -p dify port nginx 80                                   # :0（公開されていない。エラーにはならない）

# 6) ゲートウェイの振り分け
w curl -s -o /dev/null -w '/ -> %{http_code} %{redirect_url}\n' http://127.0.0.1:8080/              # 302 .../sso/login
w curl -s -o /dev/null -w 'healthz -> %{http_code}\n' http://127.0.0.1:8080/sso/healthz               # 200
w curl -s http://127.0.0.1:8080/console/api/setup; echo                                                # {"step":"finished",...}
```

合格：1 から 6 がすべてコメントのとおり。4 は、2 つのハッシュが同じで、`DIFY_SSO_UPN_SOURCE` が `upn` なら手順 1 の UPN のハッシュ、それ以外ならメールのハッシュと一致すること。`DIFY_SSO_UPN_SOURCE` を記録する（§1.4）。

---

## 8. 手順 7：SSO の動作（plan 2-6、合格条件 1 と 2）

### 8.1 ワークスペースの中で（ホストから）

```sh
WS=coder-potofo-dify-p2
docker exec -i -u coder $WS bash -s <<'EOF'
J=$(mktemp -d); CJ=$J/c; B=http://127.0.0.1:8080
curl -s -c "$CJ" -o /dev/null -w 'sso/login -> %{http_code} %{redirect_url}\n' "$B/sso/login"       # 302 .../apps
awk '$6 ~ /^(access_token|refresh_token|csrf_token)$/ {print "cookie:", $6}' "$CJ" | sort -u          # 3 つ
CSRF=$(awk '$6=="csrf_token"{print $7}' "$CJ" | tail -1)
curl -s -b "$CJ" -H "X-CSRF-Token: $CSRF" "$B/console/api/account/profile" | jq -r .email | tr -d '\n' | sha256sum | cut -c1-16   # 手順 6 の 4 と同じ
curl -s -o /dev/null -w 'next=/explore -> %{redirect_url}\n' "$B/sso/login?next=/explore"             # .../explore
curl -s -o /dev/null -w 'next=//evil -> %{redirect_url}\n' "$B/sso/login?next=//evil.example"         # .../apps（外へは飛ばさない）
rm -r "$J"
EOF
```

### 8.2 ブラウザで（運用者）

| # | 操作 | 合格 |
|---|---|---|
| 7-1 | 新しいブラウザ（またはシークレットウィンドウ）で Coder に Entra でサインインし、`dify-p2` の「Dify」ボタンを押す | Dify のサインイン画面を出さずに、アプリ一覧（`/apps`）が出る |
| 7-2 | Dify の右上のアカウント →「アカウント」 | Email が、手順 6 の 4 で使われた ID（UPN かメールアドレス）と同じ |
| 7-3 | ブラウザの開発者ツールで、Dify のサイトの Cookie を消し、ワークスペースの画面の「Dify」ボタンをもう一度押す | 再びサインインした状態で `/apps` が出る |
| 7-4 | Dify でサインアウトする | `/signin` の画面で止まる（自動で入り直さない、画面が行き来しない） |
| 7-5 | そのまま「Dify」ボタンを押す | サインインした状態で `/apps` が出る |
| 7-6 | ワークフローを作り、「コード実行」ノードでテスト実行する（フェーズ 1 の 7-2 と同じ） | 実行が成功する（ゲートウェイを通っても、編集と実行の画面が動く） |

---

## 9. 手順 8：隔離と秘密の確認（plan 2-6、合格条件 3 と 4）

```sh
cd /docker/coder
D=<公開ドメイン>
APP=https://dify--main--dify-p2--potofo.coder.$D
O=$(cat secrets/coder-operator-token.txt)

# 1) 未ログインは /sso/login にも届かず、Coder の認証に回される
for p in / /sso/login /sso/healthz; do curl -s -o /dev/null -w "$p -> %{http_code} %{redirect_url}\n" -m 10 "$APP$p" | sed -E "s/(redirect_uri=)[^ ]*/\1…/"; done   # 303 .../api/v2/applications/auth-redirect…
# 2) 別ユーザー（claude-operator）は 404
for p in / /sso/login; do curl -s -o /dev/null -w "$p -> %{http_code}\n" -m 10 -H "Coder-Session-Token: $O" "$APP$p"; done   # 404
# 3) ホストからワークスペースの IP の 8080、8090 に届かない
WS=coder-potofo-dify-p2; IP=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' $WS)
for port in 8080 8090; do curl -s -m 3 -o /dev/null http://$IP:$port/ && echo "$port reachable!" || echo "$port unreachable: ok"; done
# 4) Coder のビルドログに秘密がない（パスワードは admin.json にだけある）
docker exec $WS sh -c 'grep -c "S-[0-9a-f]\{32\}" /tmp/coder-*.log' | awk -F: '{s+=$2} END {print "password-like strings in agent logs:", s+0}'   # 0
```

合格：1 から 4 がすべてコメントのとおり。

**合格条件 5（Entra で無効にした人は入れない）** は、実機では確かめない。アプリに届くには Coder のセッションが要り、Coder のブラウザのセッションは Entra のリフレッシュトークンで更新する（[coder-public_handoff.md](../../coder/coder-public_handoff.md) §2.2）。Entra でアカウントを無効にすると、次の更新で Coder のセッションが切れ、アプリにも届かなくなる。

---

## 10. 手順 9：D3（Owner がほかの人の Dify に入れること）の確認

1. ソースでの確認は、ドライランで済んでいる（[検証結果](phase2-手順書_検証結果.md) §2.4）：v2.39.1 の Owner の役割は、全ワークスペースへのアプリの接続（`ActionApplicationConnect`）と SSH を持つ。`CODER_DISABLE_OWNER_WORKSPACE_ACCESS` を設定すると、その 2 つが外れる（Owner 自身のワークスペースには、ユーザーとしての権限で入れる）。
2. 結果を記録し、運用者に次のどちらにするかを決めてもらう。
   - 受け入れる：Owner は管理者として信頼する（今の運用は Owner が 1 人）。
   - 防ぐ：`CODER_DISABLE_OWNER_WORKSPACE_ACCESS=true` を Coder に設定する（Coder 全体の挙動が変わるので、別の手順書で行う）。

ほかの人のワークスペースを作って実際に開く確認は、Dify をもう 1 つ立てる必要があるので行わない。

---

## 11. 手順 10：記録とパッケージ（plan 2-8）

1. 結果を `phase2-手順書_実行結果.md` に書く。§1.4 の `source` の結果を必ず書く。
2. `secrets/placeholders.tsv` に、持ち主の UPN（`<UPN(potofo)>`）を足す（ドキュメントに値を書かない）。
3. [plan.md](plan.md) のフェーズ 2 の手順にチェックを付け、D2、UPN の取り出し方、D3 の結果を書く。README と `templates/README.md` を更新する。
4. パッケージを作る：テンプレートの zip（`sso/` を含む）を作り直し、モジュール単体の zip を `templates/dify-on-coder/dist/` に置く。

```sh
cd /docker/coder
P=$(mktemp -d); mkdir -p $P/dify-on-coder/tools $P/dify-sso
cp templates/dify-on-coder/main.tf templates/dify-on-coder/.terraform.lock.hcl $P/dify-on-coder/
cp -r templates/dify-on-coder/sso $P/dify-on-coder/
cp operations/templates/dify-on-coder/phase1-api-check.sh $P/dify-on-coder/tools/
unzip -p templates/dify-on-coder/dist/dify-on-coder-template-p1-dify-1.20.0-app.zip dify-on-coder/INSTALL.md > $P/dify-on-coder/INSTALL.md
unzip -p templates/dify-on-coder/dist/dify-on-coder-template-p1-dify-1.20.0-app.zip dify-on-coder/variables.example.yaml > $P/dify-on-coder/variables.example.yaml
echo 'sso_enabled: false   # true: sign in to Dify as the workspace owner (sso/)' >> $P/dify-on-coder/variables.example.yaml
# INSTALL.md に sso_enabled と sso/ の説明を足す（手で編集）
cp templates/dify-on-coder/sso/* $P/dify-sso/
ops/render-secrets.sh check $P/dify-on-coder $P/dify-sso
(cd $P && zip -X -r -q /docker/coder/templates/dify-on-coder/dist/dify-on-coder-template-p2-dify-1.20.0-sso.zip dify-on-coder \
        && zip -X -r -q /docker/coder/templates/dify-on-coder/dist/dify-sso-module-p2.zip dify-sso)
(cd templates/dify-on-coder/dist && sha256sum dify-on-coder-template-p2-dify-1.20.0-sso.zip > dify-on-coder-template-p2-dify-1.20.0-sso.zip.sha256 \
        && sha256sum dify-sso-module-p2.zip > dify-sso-module-p2.zip.sha256)
rm -r "$P"
```

5. `ops/render-secrets.sh check` を実行してから、運用者の指示があればコミットする（`dist/` の zip は `git add -f`）。

---

## 12. 切り戻し

1. `secrets/dify-on-coder.variables.yaml` を `sso_enabled: false` にして、手順 4 のとおり新しい版を push する。
2. 運用者が `dify-p2` を Update する。起動スクリプトが `install.sh disable` を実行し、`docker compose up -d --remove-orphans` でゲートウェイと補助サービスが消え、Dify の nginx が `127.0.0.1:8080` に戻る。
3. Dify の管理者は UPN のアカウントのまま残る。画面からサインインするときは、`~/dify-sso/secret/admin.json` の Email とパスワードを使う。
4. 検証用のワークスペースが不要なら、運用者が `dify-p2` を削除する（Dify のデータとイメージも消える）。

---

## 付録 B：SSO モジュール（`templates/dify-on-coder/sso/`）

ドライランの前に、作業用ディレクトリで次を確かめた内容（2026-12-05）。
- `sso.py` の構文、`install.sh` の `bash -n`、`gateway.conf` の `nginx -t`（`nginx:1.27.5`）
- `compose.sso.yaml` を Dify 1.20.0 の Compose に足すと、Dify の nginx の公開がなくなり、ゲートウェイが `127.0.0.1:8080` を受け、3 つが同じネットワークにいる。`#` を含む UPN も `.env` から切れずに渡る
- 付録 C の `main.tf` が `terraform validate` と `terraform fmt -check` を通り、ロックファイルは変わらない
- UPN の取り出しの式が、架空のトークン 5 通り（`upn` あり、`email` だけ、`preferred_username` だけ、空、壊れた値）で意図どおりに働く
- 起動スクリプトを展開した形が `bash -n` を通り、埋め込んだ 4 ファイルが元と同一に戻る
- ドライラン（[検証結果](phase2-手順書_検証結果.md)）で、検証用のワークスペースの中で実際に Dify にサインインできた。`install.sh` は、その指摘 #1 を受けて `DIFY_SSO_UPN_SOURCE` を `.env` に書くようにし、`configure` と `disable` と埋め込みを確かめ直した

### `sso/sso.py`

```python
#!/usr/bin/env python3
"""Single sign-on helper for Dify Community Edition running in a Coder workspace.

The workspace app is shared with its owner only, so whoever reaches this service
is the workspace owner. GET /sso/login signs in to Dify as the owner's account
(SSO_UPN) with the password kept in SSO_SECRET_FILE and hands the session
cookies that Dify returns to the browser. The identity is fixed when the
workspace is built and is never taken from the request.

Standard library only, so it runs on the stock python image.
"""

import base64
import html
import http.client
import http.server
import json
import os
import urllib.parse

DIFY_HOST = os.environ.get("SSO_DIFY_HOST", "nginx")
DIFY_PORT = int(os.environ.get("SSO_DIFY_PORT", "80"))
LISTEN_PORT = int(os.environ.get("SSO_LISTEN_PORT", "8090"))
SECRET_FILE = os.environ.get("SSO_SECRET_FILE", "/run/dify-sso/admin.json")
UPN = os.environ.get("SSO_UPN", "").strip().lower()
DEFAULT_NEXT = "/apps"


def dify_login(email: str, password: str):
    """Signs in to the Dify console API and returns (status, Set-Cookie values)."""
    body = json.dumps(
        {
            "email": email,
            # The console sends the password Base64-encoded (decrypt_password_field).
            "password": base64.b64encode(password.encode()).decode(),
            "remember_me": True,
        }
    )
    conn = http.client.HTTPConnection(DIFY_HOST, DIFY_PORT, timeout=20)
    try:
        conn.request("POST", "/console/api/login", body=body, headers={"Content-Type": "application/json"})
        resp = conn.getresponse()
        resp.read()
        cookies = [v for k, v in resp.getheaders() if k.lower() == "set-cookie"]
        return resp.status, cookies
    finally:
        conn.close()


def safe_next(query: str) -> str:
    """Returns a same-site path to continue to, or the default."""
    target = urllib.parse.parse_qs(query).get("next", [DEFAULT_NEXT])[0]
    if not target.startswith("/") or target.startswith("//") or "\\" in target:
        return DEFAULT_NEXT
    return target


class Handler(http.server.BaseHTTPRequestHandler):
    server_version = "dify-sso"
    sys_version = ""

    def do_GET(self):
        parts = urllib.parse.urlsplit(self.path)
        if parts.path == "/sso/healthz":
            self.page(200, "ok")
        elif parts.path == "/sso/login":
            self.login(safe_next(parts.query))
        else:
            self.page(404, "Not found.")

    def login(self, next_path: str):
        if not UPN:
            self.page(503, "Single sign-on is not configured for this workspace (no owner identity).")
            return
        try:
            with open(SECRET_FILE, encoding="utf-8") as f:
                secret = json.load(f)
        except (OSError, ValueError):
            self.page(503, "Single sign-on is not ready yet. Wait for the workspace to finish starting, then open Dify again.")
            return
        email = str(secret.get("email", "")).lower()
        if email != UPN:
            self.page(
                409,
                "The Dify account of this workspace does not belong to the workspace owner, "
                "so single sign-on is disabled. Sign in with the Dify account instead.",
            )
            return
        try:
            status, cookies = dify_login(email, str(secret.get("password", "")))
        except OSError:
            self.page(502, "Dify is not reachable. Wait for the workspace to finish starting, then open Dify again.")
            return
        if status != 200 or not cookies:
            self.page(502, f"Dify did not accept the single sign-on (HTTP {status}).")
            return
        self.send_response(302)
        self.send_header("Location", next_path)
        self.send_header("Cache-Control", "no-store")
        for cookie in cookies:
            self.send_header("Set-Cookie", cookie)
        self.end_headers()

    def page(self, code: int, message: str):
        body = (
            "<!doctype html><meta charset=utf-8><title>Dify sign-in</title>"
            f"<p>{html.escape(message)}</p><p><a href=/signin>Open the Dify sign-in page</a></p>"
        ).encode()
        self.send_response(code)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        # Log the path without the query string.
        path = urllib.parse.urlsplit(self.path).path if hasattr(self, "path") else "-"
        print(f"{self.command if hasattr(self, 'command') else '-'} {path} -> {args[1] if len(args) > 1 else '-'}", flush=True)


if __name__ == "__main__":
    print(f"dify-sso listening on :{LISTEN_PORT}, owner identity {'set' if UPN else 'missing'}", flush=True)
    http.server.ThreadingHTTPServer(("0.0.0.0", LISTEN_PORT), Handler).serve_forever()
```

### `sso/gateway.conf`

```nginx
# Front of Dify for single sign-on. Published on the workspace loopback in place
# of Dify's nginx: "/" goes to the SSO helper, everything else to Dify unchanged.
map $http_upgrade $sso_connection_upgrade {
  default upgrade;
  ''      close;
}

server {
  listen 80 default_server;
  server_name _;
  # Behind Coder's app proxy (https). Keep redirects relative so they do not point at http://...:80.
  absolute_redirect off;
  # Dify's nginx enforces the upload limit.
  client_max_body_size 0;
  # Docker's embedded DNS, so a recreated container's new address is picked up.
  resolver 127.0.0.11 valid=10s ipv6=off;

  # Opening the Coder app lands here: sign in as the workspace owner.
  location = / {
    return 302 /sso/login;
  }

  location /sso/ {
    set $sso_upstream http://sso:8090;
    proxy_pass $sso_upstream;
    proxy_set_header Host $http_host;
  }

  location / {
    set $dify_upstream http://nginx:80;
    proxy_pass $dify_upstream;
    proxy_http_version 1.1;
    proxy_set_header Host $http_host;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection $sso_connection_upgrade;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $http_x_forwarded_proto;
    # Streaming responses (chat, workflow runs) and WebSocket.
    proxy_buffering off;
    proxy_request_buffering off;
    proxy_read_timeout 3600s;
    proxy_send_timeout 3600s;
  }
}
```

### `sso/compose.sso.yaml`

```yaml
# Adds the single sign-on gateway and helper to Dify's Compose project.
# Listed last in COMPOSE_FILE (see install.sh). Paths are absolute because the
# workspace's dockerd resolves bind mounts and has the home volume at /home/coder.
services:
  # The gateway takes over the published port, so Dify's nginx is no longer published.
  nginx:
    ports: !reset []

  sso_gateway:
    image: nginx:1.27.5
    restart: always
    ports:
      - "127.0.0.1:${EXPOSE_NGINX_PORT:-8080}:80"
    volumes:
      - /home/coder/dify-sso/gateway.conf:/etc/nginx/conf.d/default.conf:ro
    depends_on:
      - nginx
      - sso

  sso:
    image: python:3.12-alpine
    restart: always
    command: ["python", "-u", "/app/sso.py"]
    environment:
      SSO_UPN: "${DIFY_SSO_UPN:?set DIFY_SSO_UPN in .env}"
      SSO_SECRET_FILE: /run/dify-sso/admin.json
    volumes:
      - /home/coder/dify-sso/sso.py:/app/sso.py:ro
      - /home/coder/dify-sso/secret:/run/dify-sso:ro
```

### `sso/install.sh`

```bash
#!/usr/bin/env bash
# Wires the single sign-on module into a Dify Compose project in a Coder workspace.
# The module files live in $SSO_DIR (default ~/dify-sso), Dify in $DIFY_DIR (default ~/dify).
#
#   install.sh configure   Before "docker compose up": add the module to COMPOSE_FILE and
#                          write the owner identity (DIFY_SSO_UPN) and the claim it came from
#                          (DIFY_SSO_UPN_SOURCE, for checks from outside the agent) into Dify's .env.
#   install.sh bootstrap   After Dify is up: create the owner's Dify admin on first start and
#                          check that the module can sign in. Never prints the password.
#   install.sh disable     Remove the module from Dify's .env (run "docker compose up -d
#                          --remove-orphans" afterwards).
#
# Requires DIFY_SSO_UPN (and optionally DIFY_SSO_NAME) in the environment. Safe to rerun.
set -euo pipefail

SSO_DIR=${SSO_DIR:-$HOME/dify-sso}
DIFY_DIR=${DIFY_DIR:-$HOME/dify}
DIFY_URL=${DIFY_URL:-http://127.0.0.1:8080}
SECRET=$SSO_DIR/secret/admin.json
ENVF=$DIFY_DIR/.env

set_env() { # key value: replace or append a line in Dify's .env
  local k=$1 v=$2
  if grep -q "^$k=" "$ENVF"; then
    sed -i "s|^$k=.*|$k=$v|" "$ENVF"
  else
    printf '%s=%s\n' "$k" "$v" >> "$ENVF"
  fi
}

upn() { printf %s "${DIFY_SSO_UPN:?DIFY_SSO_UPN is not set}" | tr '[:upper:]' '[:lower:]'; }

# The secret folder must exist before "docker compose up": otherwise the workspace's dockerd
# creates it for the sso container's bind mount, owned by root, and the admin file cannot be written.
secret_dir() {
  mkdir -p "$SSO_DIR/secret"
  if [ "$(stat -c %u "$SSO_DIR/secret")" != "$(id -u)" ]; then
    sudo -n chown "$(id -u):$(id -g)" "$SSO_DIR/secret"
  fi
  chmod 700 "$SSO_DIR/secret"
}

configure() {
  local u
  u=$(upn)
  case "$u" in *@*) ;; *) echo "dify-sso: DIFY_SSO_UPN is not an email-style name" >&2; exit 1 ;; esac
  secret_dir
  set_env COMPOSE_FILE "docker-compose.yaml:docker-compose.override.yaml:$SSO_DIR/compose.sso.yaml"
  set_env DIFY_SSO_UPN "$u"
  set_env DIFY_SSO_UPN_SOURCE "${DIFY_SSO_UPN_SOURCE:-unknown}"
  echo "dify-sso: configured"
}

disable() {
  sed -i -e '/^COMPOSE_FILE=/d' -e '/^DIFY_SSO_UPN=/d' -e '/^DIFY_SSO_UPN_SOURCE=/d' "$ENVF"
  echo "dify-sso: disabled"
}

bootstrap() {
  local u name step email code
  u=$(upn)
  name=${DIFY_SSO_NAME:-$u}
  name=${name:0:30} # Dify limits the account name to 30 characters
  secret_dir
  if [ ! -f "$SECRET" ]; then
    (umask 077; jq -n --arg e "$u" --arg p "S-$(openssl rand -hex 16)" '{email:$e,password:$p}' > "$SECRET")
  fi
  email=$(jq -r .email "$SECRET")

  step=$(curl -fsS "$DIFY_URL/console/api/setup" | jq -r .step)
  if [ "$step" = not_started ]; then
    jq -n --arg e "$email" --arg n "$name" --slurpfile s "$SECRET" '{email:$e,name:$n,password:$s[0].password,language:"ja-JP"}' \
      | curl -fsS -o /dev/null -H 'Content-Type: application/json' --data-binary @- "$DIFY_URL/console/api/setup"
    echo "dify-sso: created the Dify admin for the workspace owner"
  fi

  if [ "$email" != "$u" ]; then
    echo "dify-sso: WARNING: the stored account is not the workspace owner's identity; single sign-on is disabled" >&2
    return 0
  fi
  code=$(jq -n --arg e "$email" --slurpfile s "$SECRET" '{email:$e,password:($s[0].password|@base64),remember_me:false}' \
    | curl -s -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' --data-binary @- "$DIFY_URL/console/api/login")
  if [ "$code" = 200 ]; then
    echo "dify-sso: ready (the module can sign in as the workspace owner)"
  else
    echo "dify-sso: WARNING: sign-in as the workspace owner failed (HTTP $code). If this Dify was set up before single sign-on, its admin is a different account; single sign-on stays disabled" >&2
  fi
  code=$(curl -s -o /dev/null -w '%{http_code}' "$DIFY_URL/sso/healthz")
  echo "dify-sso: helper health HTTP $code"
}

case "${1:-}" in
  configure) configure ;;
  bootstrap) bootstrap ;;
  disable) disable ;;
  *) echo "usage: $0 configure|bootstrap|disable" >&2; exit 2 ;;
esac
```

### `sso/README.md`

````markdown
# dify-sso：Coder ワークスペースの Dify のシングルサインオン

Coder のワークスペースのアプリ（本人限定）として開いた Dify Community Edition に、ワークスペースの持ち主のアカウントで自動的にサインインさせるモジュールです。Dify 本体は改造しません。

## 仕組み

```
ブラウザ ─ Coder のアプリ（share = "owner"、Entra でサインイン済みの本人だけが届く）
            └ 127.0.0.1:8080  sso_gateway（nginx）
                ├ /            → 302 /sso/login
                ├ /sso/*       → sso（Python、標準ライブラリだけ）
                └ それ以外     → Dify の nginx（今までどおり）
```

- `/sso/login` は、ワークスペースを作ったときに決まった持ち主の ID（`SSO_UPN`）で Dify のログイン API を呼び、Dify が返した Cookie をそのままブラウザに渡して `/apps` に進めます。ID をリクエストから受け取ることはありません。
- 持ち主の ID は、Coder テンプレートが Entra の OIDC アクセストークンのクレーム（`upn`、なければ `preferred_username`、`email`、最後に Coder のメールアドレス）から決めます。
- Dify の管理者は、初回起動時に `install.sh bootstrap` が持ち主の ID で作ります。パスワードはランダムに生成し、`~/dify-sso/secret/admin.json`（600）にだけ置きます。表示も記録もしません。
- Dify でサインアウトすると `/signin` に止まります。もう一度 Coder の「Dify」ボタンを押せば、サインインし直します。

## ファイル

| ファイル | 内容 |
|---|---|
| `sso.py` | SSO の補助サービス（`/sso/login`、`/sso/healthz`） |
| `gateway.conf` | Dify の前に置く nginx の設定 |
| `compose.sso.yaml` | Dify の Compose に足すサービス（`sso_gateway`、`sso`）。Dify の nginx の公開をやめる |
| `install.sh` | `configure`（`.env` の `COMPOSE_FILE` と `DIFY_SSO_UPN`）、`bootstrap`（管理者の作成と確認）、`disable` |

## 使い方

Coder テンプレート `dify-on-coder` では、変数 `sso_enabled = true` にすると、起動スクリプトがこのフォルダを `~/dify-sso` に書き出して `configure` と `bootstrap` を実行します。

単体で使う場合（Dify が `~/dify` にあるワークスペースで）：

```sh
export DIFY_SSO_UPN=<持ち主の UPN> DIFY_SSO_NAME=<表示名>
cp -r dify-sso ~/dify-sso
bash ~/dify-sso/install.sh configure
(cd ~/dify && docker compose -p dify up -d --remove-orphans)
bash ~/dify-sso/install.sh bootstrap
```

## 制約

- Dify の初回セットアップより前に有効にする必要があります。すでに別のアカウントで管理者を作った Dify では、SSO は無効のままです（`bootstrap` が警告を出し、`/sso/login` は説明のページを返します）。
- 持ち主以外の人がアプリに届けば、その人も持ち主としてサインインされます。Coder のアプリの共有を `owner` にし、Coder の Owner（管理者）がほかの人のワークスペースのアプリを開けることも考慮してください。
- Dify のパスワードによるサインインは残ります（パスワードはワークスペースの中にだけあります）。
- Dify 1.20.0 のログイン API（パスワードを Base64 で送る、Cookie と CSRF トークン）に合わせています。Dify の版を上げるときは、動作を確かめ直してください。
````

---

## 付録 C：`templates/dify-on-coder/main.tf` の差分

フェーズ 1 の版（`p1-dify-1.20.0-app`）からの差分。

```diff
@@ -39,9 +39,27 @@
   type        = bool
 }
 
+variable "sso_enabled" {
+  default     = false
+  description = "Sign in to Dify as the workspace owner through the single sign-on module in sso/. Takes effect for workspaces whose Dify is set up after it is enabled."
+  type        = bool
+}
+
 locals {
   dify_port   = 8080
   dind_socket = "unix:///run/dind/docker.sock"
+
+  # Owner identity for single sign-on, read from the claims of the owner's OIDC access token
+  # (Entra puts the UPN in "upn" for member users). Falls back to the Coder account's email.
+  # The token is only decoded, not verified: it comes from Coder over the provisioner channel.
+  oidc_payload  = replace(replace(try(split(".", data.coder_workspace_owner.me.oidc_access_token)[1], ""), "-", "+"), "_", "/")
+  oidc_claims   = try(jsondecode(base64decode("${local.oidc_payload}${substr("==", 0, (4 - length(local.oidc_payload) % 4) % 4)}")), {})
+  sso_upn_claim = try(local.oidc_claims.upn, "") != "" ? "upn" : (try(local.oidc_claims.preferred_username, "") != "" ? "preferred_username" : (try(local.oidc_claims.email, "") != "" ? "email" : "coder_email"))
+  sso_upn       = lower(local.sso_upn_claim == "coder_email" ? data.coder_workspace_owner.me.email : local.oidc_claims[local.sso_upn_claim])
+  sso_name      = substr(coalesce(data.coder_workspace_owner.me.full_name, data.coder_workspace_owner.me.name), 0, 30)
+  # The module files, written into the workspace by coder_script.dify.
+  sso_files = { for f in ["sso.py", "gateway.conf", "compose.sso.yaml", "install.sh"] : f => filebase64("${path.module}/sso/${f}") }
+  sso_write = join("\n", [for f, b64 in local.sso_files : "      echo '${b64}' | base64 -d > \"$SSO_DIR/${f}\""])
 }
 
 provider "docker" {
@@ -65,7 +83,11 @@
 
   # The inner Docker daemon (docker_container.dind) serves only this socket.
   env = {
-    DOCKER_HOST = local.dind_socket
+    DOCKER_HOST         = local.dind_socket
+    DIFY_SSO_ENABLED    = tostring(var.sso_enabled)
+    DIFY_SSO_UPN        = local.sso_upn
+    DIFY_SSO_UPN_SOURCE = local.sso_upn_claim
+    DIFY_SSO_NAME       = local.sso_name
   }
 
   metadata {
@@ -105,6 +127,14 @@
   }
 
   metadata {
+    display_name = "Dify SSO account"
+    key          = "35_dify_sso"
+    script       = var.sso_enabled ? "echo '${local.sso_upn} (${local.sso_upn_claim})'" : "echo off"
+    interval     = 600
+    timeout      = 1
+  }
+
+  metadata {
     display_name = "Memory Usage (Host)"
     key          = "4_mem_usage_host"
     script       = "coder stat mem --host"
@@ -182,9 +212,22 @@
         ports: !reset []
     EOF
 
+    # 3b) Single sign-on module (sso/ in the template). It puts a gateway in front of Dify's
+    #     nginx; opening the app signs in as the workspace owner. See sso/README.md.
+    SSO_DIR="$HOME/dify-sso"
+    export SSO_DIR DIFY_DIR="$DIR" DIFY_URL="http://127.0.0.1:$PORT"
+    if [ "${var.sso_enabled}" = true ]; then
+      mkdir -p "$SSO_DIR"
+      ${local.sso_write}
+      chmod +x "$SSO_DIR/install.sh"
+      bash "$SSO_DIR/install.sh" configure
+    elif [ -f "$SSO_DIR/install.sh" ]; then
+      bash "$SSO_DIR/install.sh" disable
+    fi
+
     # 4) Start (or reconcile) the stack and wait for the console API.
     cd "$DIR"
-    docker compose -p dify up -d
+    docker compose -p dify up -d --remove-orphans
     for _ in $(seq 1 120); do
       curl -fsS -o /dev/null "http://127.0.0.1:$PORT/console/api/setup" && break
       sleep 5
@@ -192,6 +235,9 @@
     curl -fsS "http://127.0.0.1:$PORT/console/api/setup"
     echo
     echo "Dify is up on 127.0.0.1:$PORT"
+    if [ "${var.sso_enabled}" = true ]; then
+      bash "$SSO_DIR/install.sh" bootstrap
+    fi
   EOT
 }
```
