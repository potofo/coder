# フェーズ 3 実装手順書：Dify のデータストアを Elasticsearch（日本語、kuromoji）に変える

- **作成日**：2026-12-05
- **元にした計画**：[plan.md](plan.md) の「フェーズ 3」（手順 3-1 から 3-8）
- **状態**：2026-12-05 に実施済み（手順 1 から 9）。結果は [phase3-手順書_実行結果.md](phase3-手順書_実行結果.md)。ドライランの指摘（[検証結果](phase3-手順書_検証結果.md) の #1、#2）と、実施で見つかった 2 点（確認スクリプトの標準入力、ナレッジの名前）を反映済み
- **作業者**：<自宅サーバー> の root（Claude Code を含む）と、運用者（`potofo`、ワークスペースの作成、埋め込みモデルの設定、ブラウザでの確認）
- **所要時間の目安**：1.5〜2 時間（埋め込みモデルの用意を除く）
- **前提**：[フェーズ 2](phase2-手順書.md) を実施済み（テンプレート `dify` の版 `p2-dify-1.20.0-sso-r3` が Active。「Dify」ボタンで SSO が働く）

---

## 1. 概要

### 1.1 目的

新しいワークスペースの Dify が、ナレッジのベクトルストアに Weaviate ではなく Elasticsearch を使うようにする。Elasticsearch には日本語の解析器（kuromoji の形態素解析と ICU の正規化）が入り、日本語の全文検索とハイブリッド検索で、活用形や表記の揺れを吸収してヒットするようにする。Dify は改造しない（Dify 1.20.0 の標準の `VECTOR_STORE=elasticsearch-ja` を使う）。

### 1.2 方針（plan.md の判断点の決定）

| 判断点 | 決定 | 理由 |
|---|---|---|
| **D4：検証に使う埋め込みモデル** | **運用者が手順 7 で用意する。OpenAI 互換の埋め込み API**（APIM 経由、または検証用の別の API）を、Dify のプラグイン「OpenAI-API-compatible」で登録する | Elasticsearch を使うのは「高品質」のナレッジだけで、埋め込みモデルが要る。手順 1 から 6 は埋め込みモデルなしで進められる |
| **D5：Weaviate の扱い** | **新しいワークスペースでは Weaviate を起動しない**（Compose のプロファイルを `elasticsearch-ja` にする）。既存のワークスペース（`dify-p2`）は変えない | 既存のナレッジのストアは変わらない。移行（`vdb-migrate`）はこの手順書の範囲外 |
| **D6：kuromoji のプラグインの入れ方** | **Dify の公式のとおり、コンテナの起動時に入れる**。手順 8 で、作り直したときの時間を測る | 作成時の下調べで、起動からプラグインの導入、健全になるまで 21 秒だった |

### 1.3 テンプレートの変更

| 変更 | 内容 |
|---|---|
| 変数 `vector_store` | `elasticsearch-ja`（既定）か `weaviate`。それ以外は入力検査で拒否する。起動スクリプトが `~/dify/.env` を**初めて作るときだけ**使う（既存のワークスペースの `.env` は書き換えない。ナレッジのストアが変わってしまうため） |
| `.env` | `COMPOSE_PROFILES=<vector_store>,postgresql,collaboration`、`VECTOR_STORE=<vector_store>`、生成した `ELASTICSEARCH_PASSWORD` |
| `docker-compose.override.yaml` | `elasticsearch: ports: !reset []`（既定の 9200 番の公開を外す） |
| メタデータ | 「Dify vector store」（`.env` の `VECTOR_STORE`） |

差分は付録 A。

### 1.4 作成前に確かめたこと（2026-12-05）

| 項目 | 結果 |
|---|---|
| Compose の構成 | `elasticsearch-ja` のプロファイルで、Weaviate は起動せず、Elasticsearch（`8.14.3`、メモリの上限 2 GiB）が起動する。上書きで 9200 番の公開がなくなる。生成したパスワードは Elasticsearch（`ELASTIC_PASSWORD`）と api、worker（`ELASTICSEARCH_PASSWORD`）に届き、既定の `elastic` は残らない（作業用のコピーで `docker compose config`） |
| テンプレート | 付録 A の `main.tf` が `terraform validate` と `terraform fmt -check` を通り、ロックファイルは変わらない。`vector_store` の入力検査が働く（`foo` を拒否）。起動スクリプトを Terraform 自身に展開させた形が `bash -n` を通り、内側のヒアドキュメントの終わりが行頭にある |
| Elasticsearch と kuromoji | `dify-p2` の Docker の中で、Dify のエントリポイントで使い捨てのコンテナを起動した。イメージの取得は 11 秒（展開後 1.91 GB）、起動からプラグイン 2 つ（`analysis-icu`、`analysis-kuromoji` 8.14.3）の導入を経て健全（green）になるまで 21 秒、待機中のメモリは 1.49 GiB（上限 2 GiB）。確認の後に消した |
| 日本語の解析 | Dify の `ja_analyzer` と同じ設定で「東京都に住んでいました。昨日はＡＢＣ公園を走った。」を分割すると `東京 / 都 / 住む / 昨日 / abc / 公園 / 走る`。標準の解析器では `東 / 京 / 都 / に / 住 / ん / で / い / ま / し / た / …` と 1 文字ずつになる |
| 検索の確認スクリプト | [phase3-search-check.sh](phase3-search-check.sh)。SSO の管理者（`admin.json`）でのサインインと、ナレッジがないときの動作を `dify-p2` で確かめた |
| ホストのカーネル | `vm.max_map_count` は 1048576（Elasticsearch の要件 262144 を満たす） |

### 1.5 変更する場所

| 場所 | 変更 | 手順 |
|---|---|---|
| `templates/dify-on-coder/main.tf` | 付録 A | 2 |
| `secrets/dify-on-coder.variables.yaml`、`secrets.example/…` | `vector_store: elasticsearch-ja` | 2 |
| `templates/dify-on-coder/README.md`、`templates/README.md` | 変数とストアの説明 | 2、10 |
| Coder のテンプレート `dify` | 版 `p3-dify-1.20.0-es` | 4 |
| Coder のワークスペース | `potofo/dify-p3`（新規） | 5 |
| `templates/dify-on-coder/dist/` | テンプレートの zip を作り直す | 10 |

### 1.6 注意

- **メモリが 1 人分で約 1.5 GiB 増える**（Elasticsearch の待機中の実測。上限は 2 GiB）。`dify-p2`（約 2.7 GiB）と合わせて、ホストの空きを手順 1 で確かめる。
- **既存のワークスペースは変わらない。** `dify-p2` を Update しても、`.env` があるので Weaviate のまま（上書きのファイルに Elasticsearch の行が足されるが、Elasticsearch は起動しないので影響しない）。
- **kuromoji のプラグインは、Elasticsearch のコンテナを作り直すたびにインターネットから取得する。** ワークスペースの停止と起動ではコンテナは作り直されない（dind のボリュームに残る）。
- **埋め込みモデルの API キーは、運用者が Dify の画面で入力する。** 作業者（Claude Code）には渡さない。手順書にも書かない。

---

## 2. 手順 1：事前の確認（plan 3-1）

```sh
cd /docker/coder
O=$(cat secrets/coder-operator-token.txt)
c() { docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder "$@"; }

c templates versions list dify | awk 'NR==1 || /Active/'          # p2-dify-1.20.0-sso-r3 が Active
c list --all | grep -E 'WORKSPACE|dify' | awk '{print $1, $3, $6}'  # dify-p3 はまだない
free -g | sed -n '1,2p' | awk '{print $1, $NF}'                       # available が 10 GiB 以上
df -h "$(docker info --format '{{.DockerRootDir}}')" | tail -1
sysctl vm.max_map_count                                               # 262144 以上
```

運用者が用意しておくもの（D4）：OpenAI 互換の埋め込み API の **エンドポイント URL**、**モデル名**、**API キー**。ワークスペースから届く URL であること。

合格：上のコメントのとおり。埋め込み API の 3 つがそろっている。

---

## 3. 手順 2：テンプレートのファイルを変える

1. `templates/dify-on-coder/main.tf` に付録 A の差分を当てる。
2. 変数の値を足す。

```sh
cd /docker/coder
grep -q '^vector_store:' secrets/dify-on-coder.variables.yaml || echo 'vector_store: elasticsearch-ja' >> secrets/dify-on-coder.variables.yaml
grep -q '^vector_store:' secrets.example/dify-on-coder.variables.yaml || echo 'vector_store: elasticsearch-ja   # or weaviate; used only when a workspace first creates ~/dify/.env' >> secrets.example/dify-on-coder.variables.yaml
grep -E '^(dify_app_enabled|sso_enabled|vector_store):' secrets/dify-on-coder.variables.yaml
```

3. `templates/dify-on-coder/README.md` の変数の表に `vector_store` を足し、「公開」の行に「Elasticsearch の 9200 番は出さない」を足す。

---

## 4. 手順 3：構文の確認

```sh
cd /docker/coder
D=templates/dify-on-coder
docker exec coder-coder-1 mkdir -p /tmp/dify-tpl-check/sso
for f in main.tf .terraform.lock.hcl sso/sso.py sso/gateway.conf sso/compose.sso.yaml sso/install.sh sso/README.md; do
  docker exec -i coder-coder-1 sh -c "cat > /tmp/dify-tpl-check/$f" < $D/$f
done
docker exec -w /tmp/dify-tpl-check coder-coder-1 sh -c \
  'terraform init -backend=false -input=false -no-color >/dev/null && terraform validate -no-color && terraform fmt -check -diff -no-color && echo fmt-ok'
docker exec coder-coder-1 cat /tmp/dify-tpl-check/.terraform.lock.hcl | cmp - $D/.terraform.lock.hcl && echo "lock unchanged"
# vector_store の入力検査
docker exec -w /tmp/dify-tpl-check coder-coder-1 sh -c \
  'echo var.vector_store | terraform console -no-color -var dind_bridge_ip=x -var dind_address_pool=y -var vector_store=foo 2>&1 | grep -c "vector_store must be"'   # 1
docker exec -u 0 coder-coder-1 rm -r /tmp/dify-tpl-check
```

**起動スクリプトの展開の確認（必須）**：[フェーズ 2 手順書](phase2-手順書.md) の手順 3 と同じ（[phase2-render-check.py](phase2-render-check.py) は変数 `vector_store` に対応済み）。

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
grep -c '^EOF$' $T/rendered.sh                                                       # 2
grep -E '^(COMPOSE_PROFILES|VECTOR_STORE)=' $T/rendered.sh                           # elasticsearch-ja
grep -A1 '^  elasticsearch:' $T/rendered.sh                                          # ports: !reset []
rm -r "$T"
```

合格：すべてコメントのとおり。

---

## 5. 手順 4：Coder に登録する

[フェーズ 2 手順書](phase2-手順書.md) の手順 4 と同じ。版の名前とメッセージだけを変える。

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
  --name p3-dify-1.20.0-es --message "Elasticsearch with the Japanese analyzer (phase 3)" --yes > /tmp/push-p3.log 2>&1; echo "rc=$?"
docker exec -u 0 coder-coder-1 rm -r /tmp/dify-push /tmp/dify-vars.yaml
grep -c -i 'lock.hcl' /tmp/push-p3.log; rm /tmp/push-p3.log                           # 0
c templates versions list dify | awk 'NR==1 || /Active/'                             # p3-dify-1.20.0-es
```

---

## 6. 手順 5：検証用のワークスペースを作る（plan 3-4）

運用者が `https://coder.<公開ドメイン>/templates/dify` から、名前を `dify-p3` にしてワークスペースを作る。ホストで起動を待つ（初回は Elasticsearch のイメージ 1.9 GB の取得を含む）。

```sh
WS=coder-potofo-dify-p3
docker exec -u coder $WS sh -c 'L=$(grep -l "waiting for the inner Docker" /tmp/coder-script-*.log | head -1); grep -E "dify-sso|Dify is up|elasticsearch" "$L" | tail -8'
# 「Dify is up」「dify-sso: ready」「dify-sso: helper health HTTP 200」が出れば完了
```

---

## 7. 手順 6：起動と Elasticsearch の確認（plan 3-4、合格条件 1 と 3）

```sh
WS=coder-potofo-dify-p3
w() { docker exec -u coder -e DOCKER_HOST=unix:///run/dind/docker.sock -w /home/coder/dify $WS "$@"; }

# 1) サービス：Weaviate がなく、Elasticsearch がある。running 17 個（Dify の 15 個と SSO の 2 個）、exited 1 個
w docker compose -p dify ps --all --format '{{.Service}} {{.State}}' | grep -E '^(weaviate|elasticsearch) '   # elasticsearch running だけ
w docker compose -p dify ps --all --format '{{.State}}' | sort | uniq -c

# 2) ストアとパスワード（値は出さない）
w sh -c 'grep -E "^(VECTOR_STORE|COMPOSE_PROFILES)=" .env'                                   # elasticsearch-ja
w sh -c 'grep -c "^ELASTICSEARCH_PASSWORD=.\{64\}$" .env'                                     # 1（16 進 64 文字）
w sh -c 'docker compose -p dify config | grep -c -E "difyai123456|WVF5YThaHlkYwhGUSmCRgsX3tD5ngdN8pkih|lYkiYYT6owG|QaHbTe77Ct|: \"?dify-sandbox\"?$|: \"?elastic\"?$"'   # 0

# 3) 公開：9200 番はワークスペースの中でも待ち受けていない
w sh -c 'ss -ltn | grep -E ":(9200|9300)\b"' || echo "9200/9300: not listening on the workspace"
w docker compose -p dify port elasticsearch 9200                                             # :0

# 4) プラグインと健全性
w sh -c 'docker compose -p dify exec -T -e ES_PW="$(sed -n s/^ELASTICSEARCH_PASSWORD=//p .env)" elasticsearch sh -c '"'"'curl -s -u "elastic:$ES_PW" "http://localhost:9200/_cat/plugins?h=component,version"; curl -s -u "elastic:$ES_PW" http://localhost:9200/_cluster/health | grep -o "\"status\":\"[a-z]*\""'"'"
w sh -c 'docker compose -p dify logs elasticsearch | grep -E "Installing|Installed" | head -4'

# 5) 日本語の分割（Dify の ja_analyzer と同じ設定）
w sh -c 'docker compose -p dify exec -T -e ES_PW="$(sed -n s/^ELASTICSEARCH_PASSWORD=//p .env)" elasticsearch sh -c '"'"'curl -s -u "elastic:$ES_PW" -H "Content-Type: application/json" http://localhost:9200/_analyze -d "{\"char_filter\":[\"icu_normalizer\",\"kuromoji_iteration_mark\"],\"tokenizer\":\"kuromoji_tokenizer\",\"filter\":[\"kuromoji_baseform\",\"kuromoji_part_of_speech\",\"ja_stop\",\"kuromoji_number\",\"kuromoji_stemmer\"],\"text\":\"東京都に住んでいました。昨日はＡＢＣ公園を走った。\"}"'"'" | jq -r '[.tokens[].token] | join(" / ")'
# 東京 / 都 / 住む / 昨日 / abc / 公園 / 走る

# 6) SSO とメタデータ
w curl -s -o /dev/null -w '/ -> %{http_code} %{redirect_url}\n' http://127.0.0.1:8080/   # 302 .../sso/login
```

合格：1 から 6 がすべてコメントのとおり。運用者がワークスペースの画面で、メタデータ「Dify vector store」が `elasticsearch-ja` であることも確かめる。

---

## 8. 手順 7：埋め込みモデルと日本語のナレッジ（plan 3-5、合格条件 2）

### 8.1 運用者が画面で行う

1. `dify-p3` の「Dify」ボタンで Dify を開く（SSO でサインインする）。
2. 「プラグイン」で、マーケットプレイスから「OpenAI-API-compatible」をインストールする。
3. 「設定」→「モデルプロバイダー」→「OpenAI-API-compatible」→「モデルを追加」で、**モデルタイプ「Text Embedding」**、モデル名、API キー、API エンドポイント URL（手順 1 で用意したもの）を入れて保存する。
4. 「設定」→「モデルプロバイダー」→「システムモデル設定」で、埋め込みモデルに 3 のモデルを選ぶ。
5. 「ナレッジ」→「ナレッジを作成」→「テキストファイルからインポート」で、次の内容のテキストファイル（`p3-ja.txt`、UTF-8）を取り込む。ナレッジの名前は **`p3-ja`**（画面は、ファイル名から `p3-ja.txt...` のような名前を自動で付ける。名前を変えないときは、8.2 のスクリプトにその名前を渡す）、インデックス方法は **「高品質」**、埋め込みモデルは 3 のモデル、検索設定は「ハイブリッド検索」にする。

```text
私たちのチームは東京都に住んでいます。
毎朝、近くの公園を走った後で会議を始めます。
昨日の会議では、ＡＩの活用について議論しました。
```

6. 取り込みが「利用可能」になったら、「検索テスト」で、検索方法を「全文検索」「ベクトル検索」「ハイブリッド検索」に切り替えながら、`走る` と `AI` で検索する。

### 8.2 ホストで確かめる

```sh
cd /docker/coder
docker exec -i -u coder -e DOCKER_HOST=unix:///run/dind/docker.sock coder-potofo-dify-p3 \
  bash -s p3-ja < operations/templates/dify-on-coder/phase3-search-check.sh
# ナレッジの名前が自動で付いた場合は、p3-ja の代わりにその名前を渡す（例：'p3-ja.txt...'）
```

合格：

| 確認 | 期待 |
|---|---|
| ナレッジ | `indexing_technique` が `high_quality`、文書が `completed` |
| Elasticsearch の索引 | ナレッジの ID を含む索引があり、文書数が 1 以上。マッピングに `"analyzer":"ja_analyzer"` がある |
| 全文検索 | `走る`（本文は「走った」）、`住む`（本文は「住んで」）、`AI`（本文は全角の「ＡＩ」）、`東京`、`公園`、`会議` で 1 件以上、**`京都`（本文は「東京都」）と `走行`（本文は「走った」）で 0 件**。スクリプトの最後が `full-text result: PASS` |
| ベクトル検索 | `走る`、`東京`、`AI` で 1 件以上（埋め込みモデルが働いている） |

**0 件であるべき語を確かめる理由**：Dify の全文検索は、語を OR で結ぶ `match` の問い合わせ。1 文字ずつに分ける解析器でも、文字が 1 つでも共通すればヒットするので、`走る` や `住む` のヒットだけでは kuromoji の効果を区別できない。違いが出るのは、全角と半角の吸収（`AI`）と、文字を共有するだけの別の語で誤ってヒットしないこと（`京都`、`走行`）。ドライランで、標準の解析器では `AI` が 0 件、`京都` と `走行` が 1 件になることを確かめた（[検証結果](phase3-手順書_検証結果.md) §2.3）。
| 画面のハイブリッド検索（運用者） | `走る` と `AI` で、取り込んだ文書が出る |

### 8.3 比較（任意）

`dify-p2`（Weaviate）にも同じ埋め込みモデルを設定し、同じファイルを同じ名前（`p3-ja`）、「高品質」で取り込んで、手順 8.2 のスクリプトを `coder-potofo-dify-p2` に対して実行する。8 語の全文検索の結果（特に `AI`、`京都`、`走行`）の違いを記録する。Weaviate の全文検索のトークン化は Elasticsearch の標準の解析器とは違うので、結果は予想せず、そのまま記録する。

---

## 9. 手順 8：永続化とプラグインの再取得（plan 3-6、合格条件 4）

1. 運用者が `dify-p3` を Stop し、Start する。ホストで手順 7 の 8.2 のスクリプトをもう一度実行し、索引の文書数と検索の結果が同じであることを確かめる。
2. Elasticsearch のコンテナを作り直したときのプラグインの再取得の時間を測る（設定の変更や版の更新で起きる）。

```sh
WS=coder-potofo-dify-p3
w() { docker exec -u coder -e DOCKER_HOST=unix:///run/dind/docker.sock -w /home/coder/dify $WS "$@"; }
TS=$(date -u +%Y-%m-%dT%H:%M:%SZ); t0=$(date +%s); w docker compose -p dify up -d --force-recreate elasticsearch >/dev/null 2>&1
for i in $(seq 1 60); do w sh -c 'docker compose -p dify exec -T -e ES_PW="$(sed -n s/^ELASTICSEARCH_PASSWORD=//p .env)" elasticsearch sh -c '"'"'curl -s -u "elastic:$ES_PW" http://localhost:9200/_cluster/health'"'"' 2>/dev/null | grep -q "\"status\""' && break; sleep 5; done
echo "recreated and ready after $(( $(date +%s) - t0 ))s"
w sh -c "docker compose -p dify logs elasticsearch --since $TS | grep -c 'Installed analysis'"                  # 2（作り直しで再取得した。作り直しの直前からのログだけを数える）
docker exec -i -u coder -e DOCKER_HOST=unix:///run/dind/docker.sock $WS bash -s p3-ja < /docker/coder/operations/templates/dify-on-coder/phase3-search-check.sh | tail -16   # 索引の文書数が同じで、full-text result: PASS
```

合格：停止と起動、作り直しの後も、索引の文書数と検索の結果が変わらない。作り直しの時間を記録する。

---

## 10. 手順 9：リソースの測定（plan 3-7）

[dify-p2 のリソースのレポート](reports/dify-p2_リソース使用量_2026-12-05.md) の §6 と同じ方法で、`dify-p3` の CPU（待機中の平均）、メモリ（現在とピーク、サービスごと）、ストレージを測り、`reports/dify-p3_リソース使用量_<日付>.md` にまとめる。`dify-p2`（Weaviate）との差を、1 人分の増分として書き、容量の見込み（§5）を更新する。

---

## 11. 手順 10：記録とパッケージ（plan 3-8）

1. 結果を `phase3-手順書_実行結果.md` に書く。
2. [plan.md](plan.md) のフェーズ 3 の手順にチェックを付け、D4 から D6 の決定と結果を書く。README と `templates/README.md` を更新する（ストア、版）。
3. テンプレートの zip を作り直す：[フェーズ 2 手順書](phase2-手順書.md) の手順 10 と同じ方法で、`dist/dify-on-coder-template-p3-dify-1.20.0-es.zip` を作る。`INSTALL.md` に、変数 `vector_store`、Elasticsearch のメモリ（約 1.5 GiB、上限 2 GiB）、kuromoji のプラグインの取得にインターネットが要ることを足す。`variables.example.yaml` に `vector_store: elasticsearch-ja` を足す。
4. `ops/render-secrets.sh check` を実行してから、運用者の指示があればコミットする（`dist/` の zip は `git add -f`）。

---

## 12. 切り戻し

- **テンプレート**：`secrets/dify-on-coder.variables.yaml` を `vector_store: weaviate` にして新しい版を push する。新しく作るワークスペースだけが Weaviate に戻る。
- **`dify-p3`**：`.env` のストアは変わらないので、Weaviate に戻すには、運用者がワークスペースを削除して作り直す（ナレッジは作り直しになる）。
- 既存の `dify-p2` は、この手順書では変えていない。

## 13. この手順書の範囲外

- 既存のワークスペース（`dify-p2`）のナレッジを Elasticsearch に移すこと（D5）。`.env` の `VECTOR_STORE` と `COMPOSE_PROFILES` を変えて Elasticsearch を起動し、`docker compose exec api flask vdb-migrate --scope knowledge` で移す。埋め込みを作り直すので、時間とモデルの利用料がかかる。必要になったら別の手順書にする。
- APIM 連携（D4 の推奨。この手順書では、運用者が用意した OpenAI 互換の API で代える）。

---

## 付録 A：`templates/dify-on-coder/main.tf` の差分

フェーズ 2 の版（`p2-dify-1.20.0-sso-r3`）からの差分。§1.4 の確認を通した内容。

```diff
@@ -39,6 +39,16 @@
   type        = bool
 }
 
+variable "vector_store" {
+  default     = "elasticsearch-ja"
+  description = "Vector store of Dify for knowledge bases: elasticsearch-ja (Elasticsearch with the kuromoji Japanese analyzer) or weaviate. Used only when ~/dify/.env is first created; existing workspaces keep their store."
+  type        = string
+  validation {
+    condition     = contains(["elasticsearch-ja", "weaviate"], var.vector_store)
+    error_message = "vector_store must be elasticsearch-ja or weaviate."
+  }
+}
+
 variable "sso_enabled" {
   default     = false
   description = "Sign in to Dify as the workspace owner through the single sign-on module in sso/. Takes effect for workspaces whose Dify is set up after it is enabled."
@@ -127,6 +137,14 @@
   }
 
   metadata {
+    display_name = "Dify vector store"
+    key          = "34_dify_vector_store"
+    script       = "sed -n 's/^VECTOR_STORE=//p' $${HOME}/dify/.env 2>/dev/null | grep . || echo weaviate"
+    interval     = 600
+    timeout      = 1
+  }
+
+  metadata {
     display_name = "Dify SSO account"
     key          = "35_dify_sso"
     script       = var.sso_enabled ? "echo '${local.sso_upn} (${local.sso_upn_claim})'" : "echo off"
@@ -184,7 +202,8 @@
         WV=$(hex)
         SB=$(hex)
         cat > "$DIR/.env" <<EOF
-    COMPOSE_PROFILES=weaviate,postgresql,collaboration
+    COMPOSE_PROFILES=${var.vector_store},postgresql,collaboration
+    VECTOR_STORE=${var.vector_store}
     EXPOSE_NGINX_PORT=$PORT
     SECRET_KEY=$(openssl rand -base64 42)
     DIFY_AGENT_LOCAL_SANDBOX_AUTH_TOKEN=$(hex)
@@ -196,13 +215,15 @@
     CODE_EXECUTION_API_KEY=$SB
     PLUGIN_DAEMON_KEY=$(hex)
     PLUGIN_DIFY_INNER_API_KEY=$(hex)
+    ELASTICSEARCH_PASSWORD=$(hex)
     EOF
       )
     fi
 
     # 3) Publish only nginx, and only on the workspace's loopback. The inner daemon shares
     #    the workspace's network namespace, so 0.0.0.0 would be reachable from other
-    #    containers on the host bridge. The plugin debugging port is not published.
+    #    containers on the host bridge. The plugin debugging port and Elasticsearch (9200)
+    #    are not published.
     cat > "$DIR/docker-compose.override.yaml" <<'EOF'
     services:
       nginx:
@@ -210,6 +231,8 @@
           - "127.0.0.1:$${EXPOSE_NGINX_PORT:-8080}:$${NGINX_PORT:-80}"
       plugin_daemon:
         ports: !reset []
+      elasticsearch:
+        ports: !reset []
     EOF
 
     # 3b) Single sign-on module (sso/ in the template). It puts a gateway in front of Dify's
```

## 付録 B：検索の確認スクリプト

[phase3-search-check.sh](phase3-search-check.sh)（リポジトリのファイル）。ワークスペースの中で `coder` ユーザーとして実行する。サインインし、ナレッジの設定、文書の状態、Elasticsearch の索引（文書数と解析器）を出す。全文検索は 8 語（ヒットすべき 6 語と、0 件であるべき 2 語）の件数と判定を出し、最後に `full-text result: PASS` か `FAIL` を出す。API がエラーを返したときは件数を `error` とし、判定は NG にする。ベクトル検索は 3 語の件数を出す。パスワードとトークンは表示しない。
