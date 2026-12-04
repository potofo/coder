# フェーズ 1 実装手順書：素の Dify を Coder のテンプレートで動かす

- **作成日**：2026-12-05
- **元にした計画**：[plan.md](plan.md) の「フェーズ 1」（手順 1-1 から 1-8）
- **状態**：未実施。ドライランの指摘（[phase1-手順書_検証結果.md](phase1-手順書_検証結果.md) の #1 から #8）と、実施で見つかった指摘（[phase1-手順書_実行結果.md](phase1-手順書_実行結果.md) の #9 から #11）を反映済み
- **作業者**：<自宅サーバー> の root（Claude Code を含む）と、運用者（`potofo`、ブラウザでの確認）
- **所要時間の目安**：2〜3 時間（初回のイメージの取得 10〜20 分を含む）

---

## 1. 概要

### 1.1 目的

Dify Community Edition の最新リリースを改造せずに、Coder のテンプレート `dify` から利用者ごとのワークスペースとして起動できることを確かめる。SSO（フェーズ 2）と APIM 連携はこの手順の範囲外。

### 1.2 方針

| 項目 | 方針 |
|---|---|
| Dify の版 | **1.20.0** に固定する（2026-12-05 時点の最新の安定版。2.0.0 は beta なので使わない）。テンプレート変数 `dify_version` で指定する |
| Dify の構成 | 公式の `docker/` ディレクトリをそのまま使う。既定のプロファイル `weaviate,postgresql,collaboration` で、サービスは 16 個（常駐 15 個と、初回に権限を整えて終了する `init_permissions`） |
| Docker | 既存テンプレート `coderserver-with-ai` と同じく、ワークスペース専用の dockerd（特権の `docker:29.9.3-dind`）をワークスペースのネットワーク名前空間で動かす。ホストの Docker ソケットは渡さない |
| 公開 | Dify の nginx をワークスペースの `127.0.0.1:8080` だけに出す。plugin_daemon のデバッグ用ポート 5003 と、nginx の 443 番は出さない |
| 画面の開き方 | [plan.md](plan.md) の D1（公開方式）が決まるまでは、Coder App を作らず、`coder port-forward` で開く。テンプレート変数 `dify_app_enabled`（既定 `false`）で、サブドメイン型の App を後から有効にする |
| 秘匿値 | Dify の `SECRET_KEY`、DB と Redis のパスワード、各種 API キーは、ワークスペースの初回起動時に生成し、`~/dify/.env`（600）に置く。テンプレート、Coder のビルドログ、起動ログには出さない |
| 永続化 | Dify の一式とデータは `~/dify`（ホームのボリューム）、Docker のイメージとコンテナは dind のボリュームに置く |

### 1.3 変更する場所

| 場所 | 変更 | 手順 |
|---|---|---|
| `templates/dify-on-coder/` | `main.tf`、`README.md`（新規）、`.terraform.lock.hcl`（手順 3 で生成） | 2、3 |
| `secrets.example/dify-on-coder.variables.yaml` | 変数の見本（新規） | 2 |
| `secrets/dify-on-coder.variables.yaml` | 変数の実値（新規、Git の対象外） | 2 |
| Coder | テンプレート `dify`（新規）、検証用ワークスペース `potofo/dify-p1`（新規） | 4、5 |
| `templates/README.md`、`operations/templates/dify-on-coder/` | 一覧への追記、検証記録 `results/phase1.md`、README と plan.md の更新 | 11 |

既存のテンプレート `docker` とそのワークスペース、Coder 本体の設定（`compose.override.yaml`）、前段（CloudFront、Lightsail、Entra）には手を入れない。

### 1.4 作成前に確かめたこと（2026-12-05）

| 項目 | 結果 |
|---|---|
| Dify のタグ | 安定版の最新は `1.20.0`（`git ls-remote --tags`） |
| Compose の展開 | 1.20.0 の `docker/` で `docker compose config` を実行し、サービス 16 個、公開ポートが nginx の 80/443 と plugin_daemon の 5003 だけであることを確認した |
| 秘匿値の受け渡し | ルートの `.env` に置いた値が、全サービスの環境変数に届き、既定のパスワード（`difyai123456` など）が残らないことを `docker compose config` で確認した |
| ポートの上書き | 付録 A の `docker-compose.override.yaml` で、nginx が `127.0.0.1:8080` だけになり、plugin_daemon の公開がなくなることを確認した |
| ワークスペースのイメージ | `codercom/example-base:ubuntu` に Docker CLI 29.9.3、Docker Compose v5.7.1（Dify が求める v2.35.0 以上）、git、openssl、curl、jq がある |
| テンプレート | 付録 A の `main.tf` が、Coder のコンテナの Terraform 1.17.1 で `terraform validate` と `terraform fmt -check` を通る（coder プロバイダー 2.20.0、docker プロバイダー 4.7.0）。起動スクリプトを展開した形で `bash -n` を通る |
| ホスト | メモリ 62 GiB、16 コア。Docker のデータ領域（`/mnt/services/docker-data`）の空きは約 814 GB |

### 1.5 構成

```
ブラウザ（運用者の PC）
  └ coder port-forward（Coder の認証を通る）
      └ ワークスペース potofo/dify-p1（codercom/example-base:ubuntu, Coder エージェント）
          └ 127.0.0.1:8080 ── Dify の nginx
                               （以下はすべて、ワークスペース専用の dockerd の中）
                               api / api_websocket / worker / worker_beat / web /
                               db_postgres / redis / weaviate / sandbox / ssrf_proxy /
                               plugin_daemon / agent_backend / local_sandbox / agent_ssrf_proxy

ボリューム
  coder-<ws id>-home      → /home/coder（ワークスペースと dind の両方）。~/dify にデータ
  coder-<ws id>-dind      → dind の /var/lib/docker（イメージとコンテナ）
  coder-<ws id>-dindsock  → /run/dind（dockerd のソケット）
```

dind に**ホームのボリュームを同じパスでマウントする**点が `coderserver-with-ai` との違い。Compose のバインドマウント（`./volumes/db/data`、`./nginx/...` など）は dockerd が自分のファイルシステムで解決するので、dind に `/home/coder` がないと、設定ファイルが見つからず、データも dind のコンテナの中に作られて消える。

---

## 2. 手順 1：事前の確認（plan 1-1）

```sh
cd /docker/coder
O=$(cat secrets/coder-operator-token.txt)
c() { docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder "$@"; }

# 1) Coder と作業用トークン
c version | head -1                     # v2.39.1
c users show me -o json | jq -r .username   # claude-operator（期限は 2026-12-21）

# 2) テンプレート名 dify が未使用であること
c templates list | grep -w dify || echo "dify: not found"

# 3) ホストの余力
free -g | head -2
df -h "$(docker info --format '{{.DockerRootDir}}')" | tail -1

# 4) Dify の最新タグ（1.20.0 より新しい安定版が出ていれば、付録 A の dify_version を変え、§1.4 の確認をやり直す）
git ls-remote --tags https://github.com/langgenius/dify.git | grep -v '\^{}' \
  | awk -F/ '{print $3}' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -3
```

合格：トークンが有効、`dify` が未使用、最新の安定版が `1.20.0`。

---

## 3. 手順 2：テンプレートのファイルを作る（plan 1-2）

1. `templates/dify-on-coder/main.tf` を付録 A の内容で作る。
2. `templates/dify-on-coder/README.md` を作る。`templates/README.md` の `coderserver-with-ai` の節にならい、次を書く。
   - Coder 上の名前（`dify`）と、Dify の版（`dify_version`）
   - 変数の表（付録 A の 4 つ）
   - Coder への反映のコマンド（手順 4）
   - 既知の制約：版を上げても既存のワークスペースは上がらない、`dify_app_enabled` はワイルドカード URL が前提
3. 変数の見本と実値を作る。

```sh
cd /docker/coder

cat > secrets.example/dify-on-coder.variables.yaml <<'EOF'
# Copy to secrets/dify-on-coder.variables.yaml (chmod 600).
# coder templates push dify -d templates/dify-on-coder --variables-file secrets/dify-on-coder.variables.yaml
dind_bridge_ip: "<inner Docker bridge address, e.g. a /24 that does not overlap any host network>"
dind_address_pool: "<inner Docker address pool base, e.g. a /16>"
dify_version: "1.20.0"
dify_app_enabled: false
EOF

# 実値。dind のネットワークはワークスペースごとに閉じているので、coderserver-with-ai と同じ値でよい
( umask 077
  {
    echo "# Values for templates/dify-on-coder (coder templates push --variables-file). Not committed."
    grep -E '^(dind_bridge_ip|dind_address_pool):' secrets/coderserver-with-ai.variables.yaml
    echo 'dify_version: "1.20.0"'
    echo 'dify_app_enabled: false'
  } > secrets/dify-on-coder.variables.yaml )
ls -l secrets/dify-on-coder.variables.yaml      # -rw------- であること
```

---

## 4. 手順 3：構文の確認（plan 1-2）

Coder のコンテナの Terraform で確認する。コンテナの `/tmp` に、コンテナのユーザー（`coder`）が書ける形で置く（`docker cp` すると root の持ち物になり、`terraform init` が書き込めない）。

```sh
cd /docker/coder
docker exec coder-coder-1 mkdir -p /tmp/dify-tpl-check
docker exec -i coder-coder-1 sh -c 'cat > /tmp/dify-tpl-check/main.tf' < templates/dify-on-coder/main.tf

# 既存のロックファイルがあれば一緒に入れ、その版のまま検証する（初回はない）
[ -f templates/dify-on-coder/.terraform.lock.hcl ] && \
  docker exec -i coder-coder-1 sh -c 'cat > /tmp/dify-tpl-check/.terraform.lock.hcl' < templates/dify-on-coder/.terraform.lock.hcl

# プロバイダーの版を上げるときだけ UPGRADE=-upgrade にする
UPGRADE=
docker exec -w /tmp/dify-tpl-check coder-coder-1 sh -c \
  "terraform init $UPGRADE -backend=false -input=false -no-color >/dev/null && terraform validate -no-color && terraform fmt -check -diff -no-color && echo fmt-ok"

# プロバイダーの版を固定するため、ロックファイルをテンプレートに含める（初回は生成、2 回目以降は同じ内容）
docker exec coder-coder-1 cat /tmp/dify-tpl-check/.terraform.lock.hcl > templates/dify-on-coder/.terraform.lock.hcl
grep -E '^provider|^  version' templates/dify-on-coder/.terraform.lock.hcl
docker exec -u 0 coder-coder-1 rm -r /tmp/dify-tpl-check
```

合格：`Success! The configuration is valid.` と `fmt-ok`。ロックファイルに `coder/coder` と `kreuzwerker/docker` の版が入っている（ドライランの時点では 2.20.0 と 4.7.0）。

ロックファイルがないと、`templates push` は「No .terraform.lock.hcl file found」と警告し、Coder はビルドのたびにプロバイダーをインターネットから取得する。`main.tf` を直して手順 3 をやり直しても、既存のロックファイルを入れているので、プロバイダーの版は変わらない。版を上げるときだけ `UPGRADE=-upgrade` で実行し、ロックファイルの差分を確かめてからコミットする。

ロックファイルは、リポジトリの `.gitignore`（`*.lock.hcl`）に一致するので、`git add` では追加されない。手順 11 で `git add -f` で追加する。

---

## 5. 手順 4：Coder に登録する（plan 1-3）

```sh
cd /docker/coder
O=$(cat secrets/coder-operator-token.txt)
c() { docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder "$@"; }

# テンプレートと変数をコンテナに置く（変数ファイルは push の後に消す）
docker exec coder-coder-1 mkdir -p /tmp/dify-push
docker exec -i coder-coder-1 sh -c 'cat > /tmp/dify-push/main.tf' < templates/dify-on-coder/main.tf
docker exec -i coder-coder-1 sh -c 'cat > /tmp/dify-push/.terraform.lock.hcl' < templates/dify-on-coder/.terraform.lock.hcl
docker exec -i coder-coder-1 sh -c 'umask 077; cat > /tmp/dify-vars.yaml' < secrets/dify-on-coder.variables.yaml

c templates push dify -d /tmp/dify-push --variables-file /tmp/dify-vars.yaml \
  --name p1-dify-1.20.0 --message "Dify 1.20.0 (phase 1, port-forward only)" --yes
docker exec -u 0 coder-coder-1 rm -r /tmp/dify-push /tmp/dify-vars.yaml

c templates edit dify --display-name "Dify" \
  --description "利用者ごとの Dify（検証中）。画面は coder port-forward で開く。"
c templates versions list dify
```

合格：版 `p1-dify-1.20.0` が Active になる。「No .terraform.lock.hcl file found」の警告が出ない。

---

## 6. 手順 5：検証用ワークスペースを作る（plan 1-3）

ワークスペースは**運用者（`potofo`）の持ち物として作る**。`claude-operator`（Template Admin）は他人のワークスペースに接続できないので、手順 8 の「別ユーザーは入れない」の確認に使える。

1. 運用者が `https://coder.<公開ドメイン>/templates/dify` を開き、「Create Workspace」で名前を `dify-p1` にして作る。
2. ホストで、起動の進み具合を見る（初回はイメージの取得で 10〜20 分かかる）。ワークスペースの画面でエージェントが Connected になってから実行する。それより前だと、ログのファイルがまだなく、何も表示せずに終わる。そのときは数秒待って再実行する。同じ内容は、ワークスペースの画面のエージェントのログでも見られる。

```sh
WS=coder-potofo-dify-p1          # ワークスペースのコンテナ名（coder-<owner>-<workspace>）

# 起動スクリプト「Dify」のログ（Coder の画面のエージェントのログにも出る）
docker exec -u coder $WS sh -c 'tail -f $(grep -l "Dify is up\|waiting for the inner Docker" /tmp/coder-script-*.log | head -1)'
# 「Dify is up on 127.0.0.1:8080」の直前に {"step":"not_started"} が出れば起動完了
```

起動の開始と完了の時刻を、手順 9 のために控える。

---

## 7. 手順 6：起動の確認（plan 1-4、合格条件 1 と 4）

```sh
WS=coder-potofo-dify-p1
w() { docker exec -u coder -e DOCKER_HOST=unix:///run/dind/docker.sock -w /home/coder/dify $WS "$@"; }

# 1) サービス：常駐 15 個が running（healthcheck のあるものは healthy）、init_permissions は Exited (0)
w docker compose -p dify ps --all --format 'table {{.Service}}\t{{.State}}\t{{.Status}}'

# 2) 版と秘匿値の生成（値は表示しない）
w cat .dify-version                                    # 1.20.0
w stat -c '%a %U %n' .env                              # 600 coder .env
w sh -c 'grep -c -E "^(SECRET_KEY|DB_PASSWORD|REDIS_PASSWORD|PLUGIN_DAEMON_KEY)=.+" .env'   # 4

# 3) 既定のパスワードが使われていない
#    dify-sandbox は値としてだけ探す（イメージ名 langgenius/dify-sandbox に一致させない）
w sh -c 'docker compose -p dify config | grep -c -E "difyai123456|WVF5YThaHlkYwhGUSmCRgsX3tD5ngdN8pkih|lYkiYYT6owG|QaHbTe77Ct|: \"?dify-sandbox\"?$"'   # 0

# 4) 公開範囲：ワークスペースの中で 8080 は 127.0.0.1 だけ、5003 と 443 は待ち受けていない
w sh -c 'ss -ltn | grep -E ":(8080|5003|443|80)\b"'

# 5) コンソール API
w curl -fsS http://127.0.0.1:8080/console/api/setup   # {"step":"not_started"}
```

合格：1 から 5 がすべてコメントのとおり。

---

## 8. 手順 7：ブラウザでの動作確認（plan 1-4、合格条件 1 と 4）

運用者の PC で行う。`coder` CLI がなければ `https://coder.<公開ドメイン>/bin/` から取得する。PC で `coder port-forward` を使えない場合は、§8.1 の API での確認で代える。

```sh
coder login https://coder.<公開ドメイン>        # Entra でサインイン
coder port-forward dify-p1 --tcp 18080:8080     # 開いたままにする
```

ブラウザで `http://localhost:18080/install` を開き、次を行う。結果は画面の写しと一緒に `results/phase1.md` に記録する。

| # | 操作 | 合格 |
|---|---|---|
| 7-1 | 初回セットアップ。管理者の Email は検証用（例：`dify-p1@example.com`）、パスワードは運用者が決めて控える。`.invalid` などの予約されたドメインは、Dify の入力検査で拒否される（422） | セットアップが終わり、サインインできる。フェーズ 2 では別のワークスペースを UPN の管理者で作り直すので、このアカウントは使い捨て |
| 7-2 | 「ワークフロー」アプリを空から作り、「コード実行」ノードを置く。ノードの入力変数 `arg1` と `arg2`（値が空のままだと実行できない）を削除し、出力 `result`（String）は残す。コードを下の 2 行にして実行する<br>`def main() -> dict:`<br>`    return {"result": str(1 + 1)}`<br>出力は String 型なので、`str()` で文字列にして返す（整数を返すと `Output result must be a string` で失敗する） | 実行結果が `2`。sandbox が dind の中で動いている |
| 7-3 | 「ナレッジ」で、小さなテキストファイルを、インデックス方法「経済的」（埋め込みモデル不要）で取り込む。検索テストの語は、文書の主要な語にする（「経済的」は、チャンクごとに抽出したキーワード 10 個だけで照合するので、キーワードに選ばれなかった語ではヒットしない。キーワードはチャンクの詳細で見られる） | 取り込みが完了し、検索テストでヒットする。worker、weaviate、ストレージが動いている |
| 7-4 | 「プラグイン」で、マーケットプレイスから「OpenAI-API-compatible」をインストールする | インストールが完了する。plugin_daemon が動き、外に出られる（モデルの登録はしない） |
| 7-5 | アプリを 1 つ公開し、Web アプリの URL を `http://localhost:18080/...` で開く | 画面が出る（モデル未設定のため、会話は失敗してよい） |

検証が終わったら `coder port-forward` を止める。

### 8.1 PC で port-forward を使えない場合：API での確認

PC に VS Code があれば、先に §8.2 の方法で画面を開けるかを試す。開けない場合は、次の API での確認で代える。

画面と同じコンソール API を、ワークスペースの中から呼んで 7-1 から 7-5 を確かめる。スクリプトは [phase1-api-check.sh](phase1-api-check.sh)。ホストで実行する。

```sh
cd /docker/coder
docker exec -i -u coder coder-potofo-dify-p1 bash -s < operations/templates/dify-on-coder/phase1-api-check.sh
```

| # | スクリプトの操作 | 合格 |
|---|---|---|
| 7-1 | 管理者 `dify-p1@example.com` を作り（初回だけ）、サインインする。パスワードは生成して、ワークスペースの `~/dify-p1-admin.txt`（600）にだけ置く（表示しない） | `setup: finished`、`{"login":"success"}` |
| 7-2 | ワークフロー `p1-code`（開始、コード実行、終了）を作り（初回だけ）、コード実行ノードを単独で実行する | `{"status":"succeeded","outputs":{"result":"2"}, ...}` |
| 7-3 | ナレッジ `p1-knowledge`（経済的）に小さな文書を取り込み（初回だけ）、`secret word` で検索テストする | `indexing_status: completed`、`{"hits":1}` 以上 |
| 7-4 | マーケットプレイスから `langgenius/openai_api_compatible` をインストールする（未インストールのときだけ） | 一覧に `langgenius/openai_api_compatible` が出る |
| 7-5 | ワークフローを公開し、Web アプリのページとパスポートを取得する | `web app page: 200`、`{"passport":true}` |

2 回目以降は、既存の管理者、アプリ、ナレッジ、プラグインを使って確認だけする。手順 8 §9.1 の 4. のデータの確認にも使える。

この方法では、画面の表示そのもの（日本語の表記、ワークフロー編集画面や Web アプリの描画）は確かめられない。画面での確認は、Coder App で開けるようになってから（手順 10）行う。後から画面でサインインするときは、`~/dify-p1-admin.txt` の Email とパスワードを使う。

### 8.2 VS Code Desktop のポート転送で開く

`coder` CLI を別に入れなくても、ワークスペースの画面の「VS Code Desktop」で接続すれば、VS Code のポート転送で Dify を開ける（Coder の拡張機能が CLI を内蔵している。2026-12-05 に確認）。

1. ワークスペースの画面で「VS Code Desktop」を押して接続する。
2. VS Code の「ポート」タブで「ポートの追加」を押し、`8080` を入れる。**「ポート」列（ワークスペース側）は 8080 のままにする。** ここを変えると、転送先で何も待ち受けておらず、ブラウザは `ERR_EMPTY_RESPONSE` になる。
3. PC 側の 8080 番がほかのソフトに使われていると、ブラウザの要求が Dify に届かない。その場合は、行を右クリックして「**ローカル アドレス ポートの変更**」を選び、PC 側だけを `18080` などにする。
4. ブラウザで `http://127.0.0.1:18080/console/api/setup` を開き、`{"step":...}` が出ることを確かめてから、`http://127.0.0.1:18080/` を開く。Dify は開いたページのアドレスに合わせて API を呼ぶので、PC 側のポート番号は何でもよい。
5. サインインには、手順 7-1 で作った管理者を使う（§8.1 で作った場合は、VS Code のターミナルで `cat ~/dify-p1-admin.txt`）。

ブラウザの要求が Dify に届いているかは、ホストで `docker exec -u coder -e DOCKER_HOST=unix:///run/dind/docker.sock -w /home/coder/dify coder-potofo-dify-p1 docker compose -p dify logs --since 10m nginx | grep -v curl/` を実行して確かめる（ブラウザの要求があれば、ブラウザの User-Agent の行が出る）。

---

## 9. 手順 8：永続化と隔離の確認（plan 1-5、合格条件 2 と 3）

### 9.1 停止と起動、テンプレートの更新

```sh
cd /docker/coder
O=$(cat secrets/coder-operator-token.txt)
c() { docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder "$@"; }
WS=coder-potofo-dify-p1
w() { docker exec -u coder -e DOCKER_HOST=unix:///run/dind/docker.sock -w /home/coder/dify $WS "$@"; }

# 停止前の .env の指紋（値は出さない）
H1=$(w sha256sum .env)
```

1. 運用者が Coder の画面で `dify-p1` を **Stop** し、停止したら **Start** する。
2. ホストで次を確かめる。

```sh
w curl -fsS http://127.0.0.1:8080/console/api/setup   # {"step":"finished", ...}
[ "$(w sha256sum .env)" = "$H1" ] && echo ".env: unchanged"
w docker compose -p dify ps --all --format 'table {{.Service}}\t{{.State}}'
w docker image ls --format '{{.Repository}}:{{.Tag}}' | wc -l   # 起動時に pull し直していない（起動のログに Pulling が出ない）
# PostgreSQL が停止時に正常に止まっている（停止の猶予の中で終わっている）
w sh -c 'docker compose -p dify logs db_postgres | grep -c "not properly shut down"'   # 0
```

3. 同じ `main.tf` を版 `p1-dify-1.20.0-r2`（メッセージ「update test」）として手順 4 のとおり push し、運用者が画面で **Update** する。更新後に 2 と同じ確認をする。
4. 運用者がブラウザ（手順 7 の port-forward）で、7-1 のアカウントでサインインでき、7-2 のアプリ、7-3 のナレッジ、7-4 のプラグインが残っていることを確かめる。ブラウザを使えない場合は、§8.1 のスクリプトを再実行し、すべて合格することを確かめる。

### 9.2 隔離

```sh
WS=coder-potofo-dify-p1
IP=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' $WS)

# 1) ホストからワークスペースの IP の 8080 / 5003 に届かない（ほかのコンテナからも届かない）
curl -sS --max-time 3 -o /dev/null -w '%{http_code}\n' http://$IP:8080/ || echo "unreachable: ok"
curl -sS --max-time 3 -o /dev/null -w '%{http_code}\n' http://$IP:5003/ || echo "unreachable: ok"

# 2) ホストで新しい待ち受けが増えていない（dind のポートはワークスペースの名前空間の中だけ）
docker port $WS; docker port ${WS}-dind              # どちらも空

# 3) 別ユーザー（claude-operator, Template Admin）は port-forward できない
O=$(cat /docker/coder/secrets/coder-operator-token.txt)
docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 \
  timeout 20 coder port-forward potofo/dify-p1 --tcp 18080:8080
# 合格：404（Resource not found）などで接続できずに終了する。Template Admin はワークスペースを読めるが、
#       エージェントへの接続に要る ActionSSH を持たないので、拒否はエージェントにつなぐ段階で起きる。
#       接続できてしまったら、そこで止めて結果を記録する

# 4) ホストの Docker から見えるのは、ワークスペースと dind の 2 つだけ（Dify のコンテナはホストに出ていない）
docker ps --filter label=coder.workspace_id --format '{{.Names}}' | grep dify-p1
```

合格：1 から 4 がすべてコメントのとおり。未ログインの利用者は、Coder にサインインしないと port-forward できない（Coder の認証を通る経路しかない）ので、ここでは確認を省く。

---

## 10. 手順 9：リソースの記録（plan 1-7）

起動直後（手順 6 の完了時）と、手順 7 の 7-2、7-3 を実行している間に取る。

```sh
WS=coder-potofo-dify-p1
# dind のコンテナの値は、中の Dify のコンテナを含む
docker stats --no-stream --format 'table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}' $WS ${WS}-dind
docker exec -e DOCKER_HOST=unix:///run/dind/docker.sock $WS \
  docker stats --no-stream --format 'table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}'
free -m | head -2

# ディスク
docker exec -e DOCKER_HOST=unix:///run/dind/docker.sock $WS docker system df
docker exec $WS sudo du -sh /home/coder/dify/volumes   # DB などは dind の中のコンテナの UID の持ち物なので sudo が要る
docker system df -v | grep -E "coder-.*-(home|dind)\b"
```

記録する値：Dify が固定していないイメージ（`nginx`、`ubuntu/squid`、`busybox`）の実際の版、コールドスタートの時間（初回とイメージ取得済みの 2 回目）、起動直後とアプリ実行中のメモリ（dind のコンテナの合計とサービス別）、CPU、ディスク（イメージとデータ）。

---

## 11. 手順 10：Coder App（D1 が決まってから。plan 1-6）

D1 が A（ワイルドカード URL）に決まり、前段と `CODER_WILDCARD_ACCESS_URL` の準備が終わってから行う。前段の変更は別の手順書で行う。2026-12-05 に A1-a で準備し、この手順は [Coder ワイルドカード URL 手順書](../../coder/coderワイルドカードURL手順書.md) の手順 8 として実施した（版 `p1-dify-1.20.0-app`）。

1. `secrets/dify-on-coder.variables.yaml` の `dify_app_enabled` を `true` にし、手順 4 のとおり push する。
2. 運用者がワークスペースを Update し、ワークスペースの画面に「Dify」が出て、ヘルスチェックが healthy になることを確かめる。
3. 「Dify」を開いて手順 7 の 7-1 のアカウントでサインインできること（§8.1 で作った場合は `~/dify-p1-admin.txt` の値）、別ユーザーと未ログインでは開けないことを確かめる。別ユーザーは `claude-operator` のトークンで確かめられる（`curl -H "Coder-Session-Token: …"` で「Application Not Found」の 404）。未ログインは `coder.<公開ドメイン>/api/v2/applications/auth-redirect` への 303 になる。

D1 が B（パス型）になった場合は、Dify の Web のベースパス対応をソースで確かめてから、この手順を書き直す。

---

## 12. 手順 11：記録と反映（plan 1-8）

1. `operations/templates/dify-on-coder/results/phase1.md` に、手順ごとの結果、手順 9 の数値、つまずいた点と対処を書く。秘匿値はプレースホルダーにする。
2. `operations/templates/dify-on-coder/README.md` を更新する：ステータス、「会話で確認した前提」のホストのメモリ（約 16 GB を 62 GiB に）とコンテナ数（11 を 16 サービスに）、「検証の順番」の 1 人分のチェック。
3. `plan.md` のフェーズ 1 の手順にチェックを付ける。
4. `templates/README.md` に `dify-on-coder` の節を足す。
5. コミットの前に秘匿値の残りを検査する。
6. ロックファイルを強制で追加する。`.gitignore` の `*.lock.hcl` に一致するので、`git add` だけでは入らない。`.gitignore` は upstream のファイルなので、例外を足さずに `-f` で追加する。

```sh
cd /docker/coder
ops/render-secrets.sh check
git add -f templates/dify-on-coder/.terraform.lock.hcl
git status --short     # secrets/ が出ていないこと。templates/dify-on-coder/.terraform.lock.hcl が A で出ること
```

---

## 13. 片付けと切り戻し

- **検証用ワークスペースを消す**：運用者が画面で `dify-p1` を Delete する。3 つのボリューム（home、dind、dindsock）も消え、Dify のデータとイメージはすべてなくなる。
- **テンプレートを消す**：ワークスペースがなくなった後に `c templates delete dify --yes`。
- 既存のテンプレート `docker` と Coder 本体の設定は変えていないので、ほかに戻すものはない。

## 14. 想定されるつまずき

| 症状 | 確かめること |
|---|---|
| 起動スクリプトが `git clone` で失敗する | ワークスペースから GitHub に出られるか。失敗した場合は `~/dify/.dify-version` が作られないので、ワークスペースの再起動でやり直される |
| nginx が `nginx.conf.template` を見つけられない、DB のデータが再起動で消える | dind にホームのボリュームが `/home/coder` でマウントされているか（`docker inspect <ws>-dind`）。§1.5 を参照 |
| コード実行ノードが `operation not permitted` | Dify の `envs/core-services/sandbox.defaults` の注記（sandbox 0.2.15 は `SANDBOX_ENABLE_NETWORK=true` が前提）。既定のまま変えていないか |
| `docker compose` が `.env` の値を無視する | Compose の版（v2.35.0 以上が必要）。ワークスペースのイメージの Compose は v5.7.1 |
| 停止後に DB が破損したと出る | dind の停止が猶予（`destroy_grace_seconds = 60`、`--shutdown-timeout=30`）の中で終わっているか。ホストの `docker events` で dind の停止時刻を確かめる |
| `~/dify/volumes` を消せない | DB などのファイルは dind の中のコンテナの UID（root など）の持ち物。ワークスペースで `sudo` を使う |

---

## 付録 A：`templates/dify-on-coder/main.tf`

§1.4 の確認（`terraform validate`、`terraform fmt -check`、起動スクリプトの `bash -n`）を通した内容。

```hcl
terraform {
  required_providers {
    coder = {
      source = "coder/coder"
    }
    docker = {
      source = "kreuzwerker/docker"
    }
  }
}

variable "docker_socket" {
  default     = ""
  description = "(Optional) Docker socket URI"
  type        = string
}

# Host-specific values. They are kept out of Git and passed at push time with
# --variables-file secrets/dify-on-coder.variables.yaml.
variable "dind_bridge_ip" {
  description = "Address and prefix of the bridge of the workspace's inner Docker daemon (dockerd --bip). Must not overlap the workspace's eth0 or the host networks."
  type        = string
}

variable "dind_address_pool" {
  description = "Base network of the inner Docker daemon's default address pool (dockerd --default-address-pool base=...,size=24)."
  type        = string
}

variable "dify_version" {
  default     = "1.20.0"
  description = "Release tag of langgenius/dify whose docker/ directory is deployed. Changing it does not upgrade existing workspaces."
  type        = string
}

variable "dify_app_enabled" {
  default     = false
  description = "Show Dify as a subdomain Coder app. Requires CODER_WILDCARD_ACCESS_URL; until then, use coder port-forward."
  type        = bool
}

locals {
  dify_port   = 8080
  dind_socket = "unix:///run/dind/docker.sock"
}

provider "docker" {
  host = var.docker_socket != "" ? var.docker_socket : null
}

data "coder_provisioner" "me" {}
data "coder_workspace" "me" {}
data "coder_workspace_owner" "me" {}

resource "coder_agent" "main" {
  arch           = data.coder_provisioner.me.arch
  os             = "linux"
  startup_script = <<-EOT
    set -e
    if [ ! -f ~/.init_done ]; then
      cp -rT /etc/skel ~
      touch ~/.init_done
    fi
  EOT

  # The inner Docker daemon (docker_container.dind) serves only this socket.
  env = {
    DOCKER_HOST = local.dind_socket
  }

  metadata {
    display_name = "CPU Usage"
    key          = "0_cpu_usage"
    script       = "coder stat cpu"
    interval     = 10
    timeout      = 1
  }

  metadata {
    display_name = "RAM Usage"
    key          = "1_ram_usage"
    script       = "coder stat mem"
    interval     = 10
    timeout      = 1
  }

  metadata {
    display_name = "Home Disk"
    key          = "2_home_disk"
    script       = "coder stat disk --path $${HOME}"
    interval     = 60
    timeout      = 1
  }

  metadata {
    display_name = "Dify containers (running/all)"
    key          = "3_dify_containers"
    script       = <<-EOT
      r=$(docker ps -q --filter label=com.docker.compose.project=dify 2>/dev/null | wc -l)
      a=$(docker ps -aq --filter label=com.docker.compose.project=dify 2>/dev/null | wc -l)
      echo "$r/$a"
    EOT
    interval     = 15
    timeout      = 5
  }

  metadata {
    display_name = "Memory Usage (Host)"
    key          = "4_mem_usage_host"
    script       = "coder stat mem --host"
    interval     = 10
    timeout      = 1
  }
}

# Downloads the pinned Dify release into ~/dify on first start, writes per-workspace
# secrets, and starts the Compose project on the inner Docker daemon. Safe to rerun.
resource "coder_script" "dify" {
  agent_id     = coder_agent.main.id
  display_name = "Dify"
  icon         = "/icon/container.svg"
  run_on_start = true
  script       = <<-EOT
    #!/usr/bin/env bash
    set -euo pipefail
    export DOCKER_HOST="${local.dind_socket}"
    VERSION="${var.dify_version}"
    DIR="$HOME/dify"
    PORT="${local.dify_port}"

    echo "waiting for the inner Docker daemon"
    for _ in $(seq 1 90); do docker info >/dev/null 2>&1 && break; sleep 2; done
    docker info >/dev/null

    # 1) Dify's docker/ directory, pinned to a release tag.
    if [ ! -f "$DIR/.dify-version" ]; then
      SRC=$(mktemp -d)
      git clone -q --depth 1 --branch "$VERSION" --filter=blob:none --sparse \
        https://github.com/langgenius/dify.git "$SRC/dify"
      git -C "$SRC/dify" sparse-checkout set docker
      mkdir -p "$DIR"
      cp -a "$SRC/dify/docker/." "$DIR/"
      rm -rf "$SRC"
      echo "$VERSION" > "$DIR/.dify-version"
    elif [ "$(cat "$DIR/.dify-version")" != "$VERSION" ]; then
      echo "WARNING: ~/dify is $(cat "$DIR/.dify-version"), the template pins $VERSION. Not upgrading."
    fi

    # 2) Per-workspace secrets. Written once and never printed.
    if [ ! -f "$DIR/.env" ]; then
      (
        umask 077
        hex() { openssl rand -hex 32; }
        WV=$(hex)
        SB=$(hex)
        cat > "$DIR/.env" <<EOF
    COMPOSE_PROFILES=weaviate,postgresql,collaboration
    EXPOSE_NGINX_PORT=$PORT
    SECRET_KEY=$(openssl rand -base64 42)
    DIFY_AGENT_LOCAL_SANDBOX_AUTH_TOKEN=$(hex)
    DB_PASSWORD=$(hex)
    REDIS_PASSWORD=$(hex)
    WEAVIATE_API_KEY=$WV
    WEAVIATE_AUTHENTICATION_APIKEY_ALLOWED_KEYS=$WV
    SANDBOX_API_KEY=$SB
    CODE_EXECUTION_API_KEY=$SB
    PLUGIN_DAEMON_KEY=$(hex)
    PLUGIN_DIFY_INNER_API_KEY=$(hex)
    EOF
      )
    fi

    # 3) Publish only nginx, and only on the workspace's loopback. The inner daemon shares
    #    the workspace's network namespace, so 0.0.0.0 would be reachable from other
    #    containers on the host bridge. The plugin debugging port is not published.
    cat > "$DIR/docker-compose.override.yaml" <<'EOF'
    services:
      nginx:
        ports: !override
          - "127.0.0.1:$${EXPOSE_NGINX_PORT:-8080}:$${NGINX_PORT:-80}"
      plugin_daemon:
        ports: !reset []
    EOF

    # 4) Start (or reconcile) the stack and wait for the console API.
    cd "$DIR"
    docker compose -p dify up -d
    for _ in $(seq 1 120); do
      curl -fsS -o /dev/null "http://127.0.0.1:$PORT/console/api/setup" && break
      sleep 5
    done
    curl -fsS "http://127.0.0.1:$PORT/console/api/setup"
    echo
    echo "Dify is up on 127.0.0.1:$PORT"
  EOT
}

resource "coder_app" "dify" {
  count        = var.dify_app_enabled ? 1 : 0
  agent_id     = coder_agent.main.id
  slug         = "dify"
  display_name = "Dify"
  icon         = "/icon/container.svg"
  url          = "http://localhost:${local.dify_port}"
  share        = "owner"
  subdomain    = true

  healthcheck {
    url       = "http://localhost:${local.dify_port}/console/api/setup"
    interval  = 10
    threshold = 60
  }
}

resource "docker_volume" "home_volume" {
  name = "coder-${data.coder_workspace.me.id}-home"
  lifecycle {
    ignore_changes = all
  }
  labels {
    label = "coder.owner"
    value = data.coder_workspace_owner.me.name
  }
  labels {
    label = "coder.owner_id"
    value = data.coder_workspace_owner.me.id
  }
  labels {
    label = "coder.workspace_id"
    value = data.coder_workspace.me.id
  }
  labels {
    label = "coder.workspace_name_at_creation"
    value = data.coder_workspace.me.name
  }
}

resource "docker_volume" "dind_data" {
  name = "coder-${data.coder_workspace.me.id}-dind"
  lifecycle {
    ignore_changes = all
  }
  labels {
    label = "coder.owner"
    value = data.coder_workspace_owner.me.name
  }
  labels {
    label = "coder.owner_id"
    value = data.coder_workspace_owner.me.id
  }
  labels {
    label = "coder.workspace_id"
    value = data.coder_workspace.me.id
  }
}

resource "docker_volume" "dind_socket" {
  name = "coder-${data.coder_workspace.me.id}-dindsock"
  lifecycle {
    ignore_changes = all
  }
  labels {
    label = "coder.workspace_id"
    value = data.coder_workspace.me.id
  }
}

resource "docker_container" "workspace" {
  count      = data.coder_workspace.me.start_count
  image      = "codercom/example-base:ubuntu"
  name       = "coder-${data.coder_workspace_owner.me.name}-${lower(data.coder_workspace.me.name)}"
  hostname   = data.coder_workspace.me.name
  entrypoint = ["sh", "-c", replace(coder_agent.main.init_script, "/localhost|127\\.0\\.0\\.1/", "host.docker.internal")]
  env        = ["CODER_AGENT_TOKEN=${coder_agent.main.token}"]
  host {
    host = "host.docker.internal"
    ip   = "host-gateway"
  }
  volumes {
    container_path = "/home/coder"
    volume_name    = docker_volume.home_volume.name
    read_only      = false
  }
  volumes {
    container_path = "/run/dind"
    volume_name    = docker_volume.dind_socket.name
    read_only      = false
  }
  labels {
    label = "coder.owner"
    value = data.coder_workspace_owner.me.name
  }
  labels {
    label = "coder.owner_id"
    value = data.coder_workspace_owner.me.id
  }
  labels {
    label = "coder.workspace_id"
    value = data.coder_workspace.me.id
  }
  labels {
    label = "coder.workspace_name"
    value = data.coder_workspace.me.name
  }
}

# Docker daemon for this workspace, in the workspace container's network namespace.
# The home volume is mounted at the same path as in the workspace, because Compose bind
# mounts (./volumes, ./nginx, ...) are resolved by this daemon, not by the workspace.
# On stop, dockerd stops the Dify containers with their own stop signals before exiting.
resource "docker_container" "dind" {
  count                 = data.coder_workspace.me.start_count
  image                 = "docker:29.9.3-dind"
  name                  = "coder-${data.coder_workspace_owner.me.name}-${lower(data.coder_workspace.me.name)}-dind"
  privileged            = true
  network_mode          = "container:${docker_container.workspace[0].id}"
  destroy_grace_seconds = 60
  # The first argument must be "dockerd": if it starts with "-", the image's entrypoint adds
  # --host=tcp://0.0.0.0:2375 (no TLS, no auth).
  command = [
    "dockerd",
    "--host=${local.dind_socket}",
    "--group=996", # the "docker" group of the coder user in codercom/example-base
    "--bip=${var.dind_bridge_ip}",
    "--default-address-pool=base=${var.dind_address_pool},size=24",
    "--shutdown-timeout=30",
  ]
  volumes {
    container_path = "/var/lib/docker"
    volume_name    = docker_volume.dind_data.name
  }
  volumes {
    container_path = "/run/dind"
    volume_name    = docker_volume.dind_socket.name
  }
  volumes {
    container_path = "/home/coder"
    volume_name    = docker_volume.home_volume.name
  }
  labels {
    label = "coder.owner"
    value = data.coder_workspace_owner.me.name
  }
  labels {
    label = "coder.workspace_id"
    value = data.coder_workspace.me.id
  }
}
```

### 設計上の注意

- **Dify の画像タグのうち、Dify が固定していないもの**（`nginx:latest`、`ubuntu/squid:latest`、`busybox:latest`）は、ワークスペースごとに取得した時点の版になる。フェーズ 1 では Dify の公式の構成どおりとし、手順 9 で実際の版を記録する。
- **`dify_version` を上げても既存のワークスペースは上がらない。** 起動スクリプトは警告を出すだけ。アップグレードの手順（`dify-env-sync.sh`、DB のマイグレーション、バックアップ）は別に作る。
- **初回セットアップを最初に済ませた人が管理者になる。** 画面に届くのは、ワークスペースの持ち主と Coder の Owner だけ（port-forward も App も Coder の認証を通る）なので、フェーズ 1 では `INIT_PASSWORD` を設定しない。フェーズ 2 では起動スクリプトで管理者を自動作成する。
