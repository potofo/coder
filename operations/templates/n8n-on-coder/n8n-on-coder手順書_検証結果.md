# n8n on Coder テンプレート作成手順書 ドライラン検証結果

- **検証日**：2026-12-12
- **対象**：[n8n-on-coder手順書.md](n8n-on-coder手順書.md)（§1 から §11、付録 A と B）
- **方法**：**Coder にはテンプレートを登録していない。稼働中のもの（Coder、ホストの n8n、ほかのワークスペース）は変えていない。**
  - **手順 1**：書かれたとおりに実行した。ただし `chmod 600` は実行していない（確認だけ）。
  - **手順 2、3**：手順書から付録 A と B を取り出して一時フォルダに置き、変数ファイルの作成（手順書の Python。出力先だけを一時フォルダに）、構文の確認、ロックファイルの作成を行った。
  - **起動の確認（手順 6 の一部と §11 の D1 から D5）**：テンプレートと同じ形を使い捨てで作った。
    - ワークスペースのコンテナの代わりに `codercom/example-base:ubuntu` を起動した（Coder のエージェントの代わりに `sleep`）。
    - n8n のコンテナは、そのネットワーク名前空間で `n8nio/n8n:3.5.6` を起動した。環境変数は付録 A のとおりで、ホスト名と URL は本番と同じ値（ワークスペース `n8n`、持ち主 `potofo`）にした。
    - 取り込みのファイルは、`upload` と同じ形（root の 644、`/tmp/coder-openrouter.json`）で置いた。OpenRouter のキーは本物を使った。
    - Owner は、n8n の API で使い捨てのもの（`dryrun@example.invalid`）を作った。要求は、Coder が転送するのと同じ形（`127.0.0.1` への http、公開のホスト名の `Host`、`X-Forwarded-Proto: https`）にした。
  - **後始末**：確認の後、コンテナ 2 つ、ボリューム、一時フォルダ（キーを含む変数ファイルと取り込みのファイル）を消した。
- **結論**：テンプレートの構成（2 つのコンテナ、`127.0.0.1` だけでの待ち受け、サブドメインの URL、Secure の Cookie、WebSocket、OpenRouter の資格情報の形と暗号化）は、手順書のとおりに動いた。ただし、**付録 A の起動のスクリプトでは、ワークスペースを作った最初の起動で OpenRouter の資格情報の取り込みが失敗する**（#1）。取り込みを n8n の起動の後にする形に直したものを試し、成功した。ほかに直す点が 2 つある（#2、#3）。
- **反映状況（2026-12-12）**：§5 の 1 から 4 を [手順書](n8n-on-coder手順書.md) に反映した。
  - #1：付録 A の `entrypoint` を 1.1 の形にし（待つ URL は `${local.n8n_port}` を使う）、§1.2 の説明を直した。
  - #2：付録 A の `healthcheck` とメタデータ、手順 6 の 2) を `/healthz/readiness` にした。
  - #3：§1.3 の取り込みのファイルの記述を直した。
  - §11 を「ドライランで確かめたことと、実施で確かめること」にし、D1 から D5 の結果を書いた。§2 に N5（n8n の利用状況の送信）を足した。
  - 反映の後、付録 A は `terraform validate` と `fmt -check` を通り、`entrypoint` のスクリプトは（`${local.n8n_port}` を 5678 にして）`sh -n` を通った。スクリプトの中身は、1.1 で新しいボリュームで試したものと同じ。

---

## 1. 指摘事項

| # | 重要度 | 箇所 | 内容 | 直し方 |
|---|---|---|---|---|
| 1 | 🔴 取り込みが失敗する | 付録 A の `entrypoint`（§11 の D1、D5） | **新しいボリュームの最初の起動で、`n8n import:credentials` が `No active encryption key found` で失敗する。** n8n 3.x は暗号化の鍵を DB（`deployment_key`）にも持ち、それを作るのは n8n の本体（main）の起動のとき。付録 A は、本体より前に取り込むので、最初の起動では鍵がまだ無い。2 回目以降の起動では成功した（ログで、1 回目は failed、2 回目と 3 回目は imported）。ワークスペースを作った直後に資格情報が無いことになる | 取り込みを、n8n の本体の起動の後に、裏で行う形にする（下の 1.1）。**直した形を新しいボリュームで試し、最初の起動で取り込めた**（`/healthz` は 5 秒、`/healthz/readiness` は 11 秒、取り込みは 16 秒）。n8n の起動を待たせないので、D5（起動が遅くなる）も無くなる |
| 2 | 🟡 起動の途中で Healthy | 付録 A の `coder_app` の `healthcheck`、`metadata` | **`/healthz` は、DB のマイグレーションより前から `200` を返す**（ログで、`n8n ready on 127.0.0.1, port 5678` の後に約 800 行のマイグレーションが続く）。Coder のアプリが、n8n がまだ使えないうちに Healthy になる。n8n には、使えるようになってから `200` を返す `/healthz/readiness` がある（初回の起動で、`/healthz` の 6 秒後に `200`） | `healthcheck` の `url` とメタデータの確認を `/healthz/readiness` にする |
| 3 | 🟡 記述の誤り | §1.3 の「OpenRouter のキーは全ワークスペースで共通」、§11 の D4 | **「ワークスペースの持ち主は、ワークスペースの中で取り込みのファイルを読める」は誤り。** 取り込みのファイルは n8n のコンテナの `/tmp` にあり、Coder の端末（エージェントのコンテナ）からは見えない。一方で、ファイルは root の 644 で、`/tmp` は sticky なので、`node` ユーザー（n8n）は消せない。コンテナを作り直すまで（停止まで）残る | 記述を直す。「取り込みのファイルは n8n のコンテナの `/tmp` に、コンテナが消えるまで残る（Coder の端末からは見えない。ホストの root は読める）」。キーそのものは、どのワークスペースも運用者のキーを使うことに変わりはない |

### 1.1 直した起動のスクリプト（#1）

付録 A の `docker_container.n8n` の `entrypoint` の `<<-EOT` の中を、次にする。

```sh
if [ -s /tmp/coder-openrouter.json ]; then
  (
    for attempt in 1 2 3; do
      i=0
      until wget -q -O /dev/null http://127.0.0.1:5678/healthz/readiness; do
        i=$((i + 1)); [ "$i" -ge 150 ] && break
        sleep 2
      done
      if n8n import:credentials --input=/tmp/coder-openrouter.json >/dev/null 2>&1; then
        echo "[coder] OpenRouter credential imported"; exit 0
      fi
      sleep 10
    done
    echo "[coder] OpenRouter credential import failed" >&2
  ) &
fi
exec /docker-entrypoint.sh
```

- n8n の本体の起動（`exec /docker-entrypoint.sh`）を先に進め、取り込みは裏で、`/healthz/readiness` が `200` になってから行う。失敗したら 10 秒おいて、3 回まで試す。
- n8n のイメージには `curl` が無いので、`wget` を使う（イメージにある）。
- n8n の本体と取り込みの CLI が同じ SQLite を同時に使う形になるが、ドライランでは問題なかった（本体が動いているときの取り込みは、3 回とも成功した）。
- `import:credentials` の出力は捨てている（キーは出力されないが、取り込みのたびに数十行のマイグレーションの確認のログが出るため）。失敗の原因を見るときは、`docker exec <n8n のコンテナ> n8n import:credentials --input=/tmp/coder-openrouter.json` を手で実行する。

---

## 2. 確認して問題なかったこと

### 2.1 手順 1 から 3

| 確認 | 結果 |
|---|---|
| 手順 1 の 1) | `secrets/openrouter.txt` は 1 行、`sk-or-` の形、Git の対象外。権限は **644 のまま**（ドライランでは `chmod` していない） |
| 手順 1 の 2) | `Digest: sha256:9a233a6b…`（手順書の値と同じ）、ユーザー `node` |
| 手順 1 の 3) | Coder のテンプレートは `dify`、`docker`、`hermes-agent`、`personal-agent`（`n8n` は無い）。ワイルドカードは `*.coder.<公開ドメイン>` |
| 付録 A | 手順書から取り出したものは、作成のときに確かめたものと同一 |
| 手順 2 の 3.（変数ファイル） | 600 で作られ、キーは `openrouter_api_key` と `timezone` だけ。キーは画面に出ない |
| 手順 3 | `Success! The configuration is valid.`、`fmt-ok`。ロックファイルは `coder/coder` 2.20.0、`kreuzwerker/docker` 4.7.0 |
| 資格情報の JSON | `terraform console` で、`local.openrouter_credential` の `type` が `openRouterApi` になる（値は sensitive として表示されない） |

### 2.2 起動と構成（使い捨ての再現）

| 確認 | 結果 |
|---|---|
| n8n の起動 | `n8n ready on 127.0.0.1, port 5678`、`Version: 3.5.6`。新しいボリュームでの最初の起動は、マイグレーションを含めて約 11 秒（`/healthz/readiness`） |
| 待ち受け | `127.0.0.1:5678`（n8n）と `127.0.0.1:5679`（Task Broker）だけ。同じブリッジのほかのコンテナから、ワークスペースの IP の 5678 番には届かない（接続を拒否） |
| 取り込みのファイルの読み取り（D4） | root の 644 のファイルを `node` が読めた（取り込みが成功した） |
| 資格情報の保存 | `credentials_entity` に `coderOpenRouter1`、`openRouterApi`。`data` は暗号化されていて、キーの文字列（`sk-or`）を含まない |
| 手順 6 の 3)（`export:credentials`） | 書かれたとおりに動いた。`"type":"openRouterApi"` が出て、`sk-or-` は `0` 件 |

### 2.3 サインイン、資格情報、WebSocket（§11 の D1 から D3）

| 確認 | 結果 |
|---|---|
| D1：資格情報の持ち主 | 取り込んだ資格情報は、Owner を作る前の仮の Owner の個人のプロジェクト（`personal`）に入り、**Owner を作った後に、その Owner の資格情報の一覧に出た**（API の応答にキーは含まれない） |
| D2：Cookie | Owner の作成とサインインが `200`。Cookie `n8n-auth` は `HttpOnly; Secure; SameSite=Lax`。Coder と同じ形（http で、`X-Forwarded-Proto: https`）で送った Cookie で、資格情報の一覧が `200` で読めた。`N8N_PROXY_HOPS=1` についての警告はログに無い |
| D3：WebSocket | n8n の push（`/rest/push`）の WebSocket のハンドシェイクが `101 Switching Protocols` |
| 資格情報のテスト | n8n の資格情報のテスト（画面の「Test」と同じ API）が `Connection successful!`。OpenRouter のキーは有効（OpenRouter の `/key` も `200`） |
| D5：起動の遅れ | #1 の直し方では、n8n の起動を待たせない |

---

## 3. 気付いたこと（判断に使う情報）

| 内容 | 判断 |
|---|---|
| ログに「Python task runner を起動できない（イメージに Python 3 が無い）」と出る | n8n のイメージに Python が無いため。Code ノードの Python は使えない。JavaScript は使える（JS Task Runner は登録された） |
| ログに `N8N_RUNNERS_MODE`（internal）が非推奨と出る | n8n の既定のまま。外部のランナー（`n8nio/runners`）は、別のコンテナが要るので、このテンプレートでは使わない |
| n8n の利用状況の送信（`N8N_DIAGNOSTICS_ENABLED`、既定 `true`） | ログに PostHog への送信の行がある。止めるなら `N8N_DIAGNOSTICS_ENABLED=false` を足す（止めると Code ノードの「Ask AI」が使えなくなる、と公式の文書にある）。判断事項に足すとよい |

---

## 4. 実施のときにしか確かめられないこと

| 項目 | 理由 |
|---|---|
| Coder のサブドメイン型のアプリを通した画面の表示、サインイン、WebSocket | ドライランでは Coder を通していない（Coder の転送と同じ形の要求で確かめた） |
| Coder のエージェントの起動とメタデータ | ドライランではエージェントの代わりに `sleep` を使った |
| OpenRouter のモデルでワークフローを実行すること | 資格情報のテストまで確かめた。モデルの呼び出しは課金されるので行っていない |
| テンプレートの `upload` が置くファイルの持ち主と権限 | `upload` と同じ形（root、644）を `docker cp` で再現した |
| リソース（メモリ、ディスク） | 実施のときに測る |

---

## 5. 実施前に手順書へ反映すること（まとめ）

1. **#1**：付録 A の `entrypoint` を 1.1 の形にする。§1.2 の「起動のたびに取り込む」の説明と、§11 の D1、D5 を結果に合わせる。
2. **#2**：付録 A の `coder_app` の `healthcheck` と、`metadata` の確認の URL を `/healthz/readiness` にする。手順 6 の 2) も `/healthz/readiness` にする。
3. **#3**：§1.3 と §11 の D4 の、取り込みのファイルについての記述を直す。
4. （任意）§2 に、n8n の利用状況の送信（`N8N_DIAGNOSTICS_ENABLED`）の判断を足す。

実施の前に行うこと：

5. `secrets/openrouter.txt` の権限を 600 にする（手順 1 の 1)）。

---

## 6. 追加の検証：n8n Assistant を OpenRouter にする（2026-12-12）

ワークスペース `n8n` を作り直した後、運用者が、画面の左の「Assistant」が「Get started」のままであることに気付いた。テンプレートが入れるのはワークフローの資格情報だけで、Assistant のモデルの設定は無かった（ワークスペースの DB に `instanceAi` の設定は無く、資格情報「OpenRouter (Coder)」はあった）。運用者の決定で、Assistant のモデルを環境変数で OpenRouter にする形をテンプレートに足すことにし、その前に次を確かめた。

- **方法**：`n8nio/n8n:3.5.6`（テンプレートと同じ digest）の使い捨てのコンテナを、`N8N_INSTANCE_AI_ENABLED=true`、`N8N_INSTANCE_AI_MODEL=openrouter/anthropic/claude-sonnet-4.6`、`N8N_INSTANCE_AI_MODEL_API_KEY`（本物のキー。モード 600 の一時ファイルの `--env-file` で渡し、すぐに消した）で起動した。Owner は使い捨て（`dryrun@example.invalid`）を API で作った。
- **後始末**：コンテナ（ボリュームは無し）と一時ファイルを消した。

| 確認 | 結果 |
|---|---|
| 環境変数の名前 | `@n8n/config` の `instance-ai.config.js` に `N8N_INSTANCE_AI_ENABLED`、`N8N_INSTANCE_AI_MODEL`（既定 `anthropic/claude-opus-5-5`）、`N8N_INSTANCE_AI_MODEL_URL`、`N8N_INSTANCE_AI_MODEL_API_KEY` がある。プロバイダー `openrouter` は `OPENROUTER_API_KEY` も読む |
| 環境変数と画面の設定の優先 | `instance-ai-settings.service.js` の `resolveModelConfig`：自己ホスト（プロキシ無し）で、環境変数にキーか URL があれば、環境変数を使う（画面の設定より優先） |
| 設定の API（`GET /rest/assistant/settings`） | `enabled: true`、`modelEnvConfigured: true`、`envManaged.model` の `provider`、`apiKey`、`model` が `true` |
| モデルの確認（`POST /rest/assistant/settings/verify/model`） | `ok: true`（約 1 秒） |
| チャット（`POST /rest/instance-ai/threads` → `POST /rest/instance-ai/chat/<スレッド>`） | 応答があった（指示した文言が返った）。ログに `modelId: 'openrouter/anthropic/claude-sonnet-4.6'` |
| 画面の初期設定の画面 | **残る。** `deriveInstanceAiSetupState` は、モデル、サンドボックス、Web 検索の 3 つがそろって `setupCompleted` にする。サンドボックスは既定で無効（`none`）なので、環境変数だけではそろわない。画面（`InstanceAiView`）は、そろうまで管理者に初期設定の画面を出す。「Set up later」はホームへ移るだけ |
| サンドボックス無しでのチャット | サーバーのチャットの受け付け（`instance-ai.controller.js` の `chat`）が求めるのは、Assistant の有効化とモデルの設定だけ。上のチャットはサンドボックス無しで応答した |
| OpenRouter のモデルの ID | `anthropic/claude-sonnet-4.6` は OpenRouter の一覧（`/api/v1/models`）にある。より新しい `anthropic/claude-sonnet-5.5` もある |

**反映**：付録 A に変数 `instance_ai_model` と、`openrouter_api_key` があるときの 3 つの環境変数を足した。§1.2.1、§2 の N6、手順 6 の 7、§10、§11 の D6 を足した。直した `main.tf` は、Coder のコンテナの Terraform で `terraform validate` と `fmt -check` を通った。

**残ること**：画面の「Assistant」のページを初期設定の画面から抜けるには、サンドボックス（Daytona か n8n の Sandbox Service）が要る。このテンプレートには無い（ホストの n8n は、自分の Sandbox Service を使っている）。

---

## 7. 追加の検証：Code sandbox をホストの n8n と共有する（2026-12-12）

§6 の形を Update した後、運用者から「AI Assistant が開けない」と報告があった。n8n 3.5.6 の画面のコードを見ると、Assistant の入口（`/assistant` のチャット、ワークフローの画面の「Fix with Assistant」など）は、`setupCompleted`（モデル、Code sandbox、Web 検索の 3 つがそろう）を条件にしている。管理者には初期設定の画面だけが出る。§6 で「ワークフローの画面からなら使える」としたのは誤りだった（サーバーは応答するが、画面からは入れない）。Code sandbox には「使わない」の選択肢が無い。運用者の決定で、ホストの n8n（`/docker/n8n`）の Sandbox Service を共有する形にした。

- **方法**：テンプレートと同じ形を使い捨てで作った。ワークスペース役の `codercom/example-base:ubuntu` を `bridge` で作って `n8n_default` にもつなぎ、`host.docker.internal:host-gateway` を足した。n8n 3.5.6 はそのネットワークの中で、§1.2.1 の環境変数（モデルとサンドボックス。キーはモード 600 の一時ファイルの `--env-file` で渡し、すぐに消した）で起動した。Owner は使い捨て。
- **後始末**：コンテナ 2 つと一時ファイルを消した。ホストの n8n、Sandbox Service、ランナーは動いたまま（変えていない）。

| 確認 | 結果 |
|---|---|
| 環境変数の名前（n8n 3.5.6） | `N8N_INSTANCE_AI_SANDBOX_ENABLED`、`_PROVIDER`、`_EPHEMERAL`、`_NAME_PREFIX`、`N8N_SANDBOX_SERVICE_URL`、`N8N_SANDBOX_SERVICE_API_KEY` がある（`@n8n/config`）。ホストの n8n（2.50.9）と同じ名前 |
| ネットワーク | `bridge` と `n8n_default` の両方につながった。`sandbox-api` は `n8n_default` のアドレスに引け、キー無しの要求に `401`（届いている）。Coder（`host.docker.internal:7080/healthz`）にも `200` |
| 設定の API（変更の前） | `sandboxEnabled: true`、`sandboxProvider: n8n-sandbox`、`sandboxEnvConfigured: true`、`modelEnvConfigured: true`。`setupCompleted: false`（Web 検索が未設定） |
| サンドボックスの確認（`POST /rest/assistant/settings/verify/sandbox`） | `ok: true`（約 0.7 秒）。ランナーの中にサンドボックスのコンテナができた |
| Web 検索を「使わない」（`PUT /rest/assistant/settings` の `searchDisabled: true`。画面の「Disable」と同じ） | `setupCompleted: true` になった |
| サンドボックスを使うチャット（6×7 を計算させる） | 正しく応答した（`42`） |

**反映**：付録 A に変数 `sandbox_network`、`sandbox_service_url`、`sandbox_service_api_key` と、ワークスペースのコンテナの `networks_advanced`（`bridge` と `n8n_default`）、n8n の環境変数を足した（3 つの変数がそろうときだけ）。§1.2.1、§2 の N7、手順 2 の変数ファイル、手順 6 の 7、§10、§11 の D7 を直した。`terraform validate` と `fmt -check` を通った。

---

## 8. 追加の検証：Web 検索の既定を「使わない」にする（2026-12-12）

運用者の希望で、初期設定の画面の Web search を既定で「Disable」にし、画面を出さないようにした。

- **調べたこと**：Web 検索の「使わない」（`searchDisabled`）には環境変数が無い。DB の `settings` の `instanceAi.settings`（JSON）にだけ保存され、n8n の起動のときに読まれる（`loadFromDb` → `applyAdminSettings`）。運用者のワークスペースでは、画面で選んだ後の行に `"searchDisabled":true` があり、`instanceAi.setupCompletedAt` もできていた。
- **方法**：`n8nio/n8n:3.5.6`（テンプレートと同じ digest）の使い捨てのコンテナで、新しいボリュームから試した。最後は、付録 A の `entrypoint` のスクリプトを取り出して（ポートを 5678 にして）そのまま起動した。取り込みのファイルは試験用の資格情報にした。
- **後始末**：コンテナと一時ファイルを消した。

| 確認 | 結果 |
|---|---|
| 新しいボリュームで DB を先に作る | `n8n export:workflow --all` は書き出すものが無く終了コード 1 だが、DB（`database.sqlite`）とテーブルはできた（約 6 秒） |
| スクリプトで値を入れる | 1 回目は `disabled by default`、2 回目は `already decided`（上書きしない） |
| その後の n8n の起動 | 設定の API で `searchDisabled: true`、`enabled: true`。エラーは無し |
| 資格情報の取り込み | 起動の後の `import:credentials` は成功（DB を先に作っても、暗号化の鍵の問題は起きない） |
| 付録 A の起動のスクリプトそのまま（新しいボリューム） | `[coder] Assistant web search disabled by default` → `[coder] OpenRouter credential imported`。再起動で `already decided` → `imported` |
| テンプレート | `terraform validate`、`fmt -check` を通った。`terraform console` で取り出したスクリプトは、試したものと同じ |
