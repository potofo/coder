# n8n on Coder テンプレート作成手順書 実行結果

- **実行日**：2026-12-12
- **対象**：[n8n-on-coder手順書.md](n8n-on-coder手順書.md)（[検証結果](n8n-on-coder手順書_検証結果.md) の §1 から §8 を反映した版）
- **作業者**：`<自宅サーバー>` の root（手順 1 から 4、6 のサーバー側、7）。ワークスペースの作成、Update、画面の操作は運用者（`potofo`）
- **結論**：テンプレート `n8n` を Coder に登録し、版 **`n8n-3.5.6-nosearch`** が Active。運用者のワークスペース `n8n` はこの版で動いている。
  - OpenRouter の資格情報「OpenRouter (Coder)」は、最初の起動で取り込まれた。
  - n8n Assistant も、モデル（OpenRouter）、Code sandbox（ホストの n8n の Sandbox Service）、Web 検索（使わない）がそろい、初期設定の画面を出さずに使える状態。
  - 実行の途中で、Assistant について手順書に無かった問題が 3 つ見つかった（§3）。そのたびに、ドライラン（検証結果の §6 から §8）をしてから手順書とテンプレートを直した。版は 4 つになった。
- **未実施**：ブラウザでの確認のうち、資格情報の「Test」、ワークフローの実行、Assistant への質問（手順 6 の 3、4、7 の後半）。運用者が画面で確かめる（§5）。

---

## 1. 手順ごとの結果

| 手順 | 結果 |
|---|---|
| 1. 事前の確認 | 合格。`n8nio/n8n:3.5.6` の digest は手順書のとおり。`secrets/openrouter.txt` の権限を 644 から **600** にした |
| 2. テンプレートを作る | 合格。`templates-backup/n8n-on-coder/` に `main.tf`、`README.md` を作った。変数ファイル `secrets/n8n-on-coder.variables.yaml`（600）は手順書の Python で作った（キーは表示していない）。見本 `secrets.example/n8n-on-coder.variables.yaml` と `templates-backup/README.md` の行と節を足した |
| 3. 構文の確認とロックファイル | 合格。`terraform validate`、`fmt -check` を通った。`.terraform.lock.hcl` を作った（コミットでは `git add -f`） |
| 4. Coder に登録する | 合格。版の履歴は §2 |
| 5. ワークスペースを作る | 運用者が作った。途中で 2 回作り直した（§3）。今のワークスペースは 01:39（UTC）に `n8n-3.5.6-nosearch` で作ったもの（新しいボリューム） |
| 6. 動作の確認 | サーバー側はすべて合格（§4）。ブラウザでは、Owner の作成、資格情報の一覧、Assistant の初期設定の画面の表示を運用者が確かめた。残りは §5 |
| 7. 記録とコミット | リソースを測った（§4.3）。この文書を作った。コミットは指示を待つ |

---

## 2. テンプレートの版

| 版 | 作成（UTC） | 内容 |
|---|---|---|
| `n8n-3.5.6` | 2026-12-11 22:59 | 手順書のとおり。n8n 3.5.6、OpenRouter の資格情報の取り込み |
| `n8n-3.5.6-assistant` | 2026-12-12 01:11 | n8n Assistant のモデルを環境変数で OpenRouter にする（変数 `instance_ai_model`） |
| `n8n-3.5.6-sandbox` | 2026-12-12 01:22 | Assistant の Code sandbox に、ホストの n8n の Sandbox Service を共有する（変数 `sandbox_network`、`sandbox_service_url`、`sandbox_service_api_key`） |
| `n8n-3.5.6-nosearch` | 2026-12-12 01:31 | Assistant の Web 検索の既定を「使わない」にする（n8n の起動の前に DB に入れる） |
| **`n8n-3.5.6-shorthost`**（Active） | 2026-12-12 02:24 | 実行の後の変更。n8n に設定するホスト名を、Coder がアプリのボタンで開く短い形（`n8n--<ws>--<owner>`）にした。それまでは `n8n--main--<ws>--<owner>` で、n8n の OAuth の戻り先がブラウザで開く URL と食い違っていた（M365 の連携アプリの手順書の作成で判明）。ワークスペースの Update で反映 |

- 説明文は README の front matter から更新された：「利用者ごとの n8n（3.5.6）。OpenRouter の資格情報と Assistant の設定入り。「n8n」ボタンで開く」。
- 変数ファイルに `sandbox_network: "n8n_default"` と `sandbox_service_api_key`（`/docker/n8n/.env` の `N8N_SANDBOX_SERVICE_API_KEY` から。表示していない）を足した。

---

## 3. 実行中に見つかったことと対応

| # | 見つかったこと | 対応 |
|---|---|---|
| E1 | 最初のワークスペースで、n8n が初期設定のウィザード（サンドボックスや Assistant の LLM）を出した。運用者がウィザードで答えると、別の資格情報「n8n Assistant model」（Opus）が作られた | 運用者がワークスペースを作り直し、ウィザードをキャンセルした。2 回目の作成で、最初の起動での取り込み（`[coder] OpenRouter credential imported`）を確認した |
| E2 | 画面の左の「Assistant」が「Get started」のまま。テンプレートはワークフローの資格情報しか入れておらず、Assistant は自分のモデルの設定を持つ | 環境変数（`N8N_INSTANCE_AI_*`）で OpenRouter にする形を足した（手順書の §1.2.1、N6。検証結果の §6）。版 `n8n-3.5.6-assistant` |
| E3 | Update の後も Assistant を開けない。n8n 3.5.6 の画面は、モデル、Code sandbox、Web 検索の 3 つがそろうまで Assistant の入口を閉じる。Code sandbox には「使わない」の選択肢が無い | 運用者の決定で、ホストの n8n の Sandbox Service を共有する形を足した（§1.2.1、N7。検証結果の §7）。版 `n8n-3.5.6-sandbox`。Update の後、画面で Model と Code sandbox が「Found in server configuration」になった |
| E4 | Web 検索は環境変数で決められない。運用者が画面で「Disable」を選ぶ必要があった | 運用者の希望で、起動の前に DB に `searchDisabled: true` を入れる形を足した（§1.2.1、D8。検証結果の §8）。版 `n8n-3.5.6-nosearch` |

- E2 の説明のとき、「ワークフローの画面からなら Assistant を使える」と運用者に伝えたが、誤りだった（E3）。検証結果の §7 に記録した。
- E3 の調査のとき、ホストの n8n の Sandbox Service の設定を見るコマンドで、ランナーの登録トークンを伏せずに作業の出力に出した（外部には送っていない）。気になる場合は入れ替える。

---

## 4. 手順 6 の結果（サーバー側）

### 4.1 n8n と資格情報

| 確認 | 結果 |
|---|---|
| コンテナ | `coder-potofo-n8n`（`codercom/example-base:ubuntu`）と `coder-potofo-n8n-n8n`（`9a233a6b05e1`、n8n 3.5.6）が Up |
| n8n の版 | `3.5.6` |
| 起動のログ | `[coder] Assistant web search disabled by default` → `Editor is now accessible via:` → `[coder] OpenRouter credential imported`（新しいボリュームの最初の起動） |
| `/healthz/readiness` | `200` |
| 待ち受け | `127.0.0.1:5678` だけ |
| 資格情報 | `"type":"openRouterApi"` があり、書き出し（`--decrypted` なし）の中の `sk-or-` は 0（暗号化されている） |
| 公開 URL（未サインイン） | `303`（Coder のサインインへ） |

### 4.2 n8n Assistant

| 確認 | 結果 |
|---|---|
| 環境変数 | `N8N_INSTANCE_AI_ENABLED=true`、`N8N_INSTANCE_AI_MODEL=openrouter/anthropic/claude-sonnet-4.6`、`N8N_INSTANCE_AI_MODEL_API_KEY=***`（`secrets/openrouter.txt` と同じキーであることを、ハッシュで照合した）、`N8N_INSTANCE_AI_SANDBOX_ENABLED=true`、`_PROVIDER=n8n-sandbox`、`_EPHEMERAL=true`、`_NAME_PREFIX=coder-potofo-n8n-`、`N8N_SANDBOX_SERVICE_URL=http://sandbox-api:8080` |
| ネットワーク | `bridge` と `n8n_default` |
| Sandbox Service に届くこと | `http://sandbox-api:8080/` に `401`（届いている。キー無しなので拒否） |
| DB の設定 | `instanceAi.settings` の `searchDisabled` が `true`。`instanceAi.setupCompletedAt` が `2026-12-12T01:39:25Z`（Owner の作成の 9 秒後。運用者が画面を開いたときに、初期設定が終わっていると判定された） |
| 利用の記録 | Assistant のスレッドとメッセージは 0、ワークフローの実行は 0（まだ使っていない） |

### 4.3 リソース（2026-12-12、起動の約 3 分後、使っていない状態）

| 対象 | 値 |
|---|---|
| CPU | エージェントのコンテナ 0.13%、n8n 1.19% |
| メモリ | エージェントのコンテナ 43.7 MiB、n8n 495.2 MiB |
| ボリューム `coder-<ワークスペースの ID>-n8n-data` | 6.0 MB |
| イメージ `n8nio/n8n:3.5.6` | 2.16 GB |
| ホスト | メモリ 62 GiB（使用 35 GiB、available 26 GiB）、ディスク `/` 468 GB（使用 31 GB、7%）、16 コア |

---

## 5. 残っていること

| # | 内容 | 担当 |
|---|---|---|
| 1 | 資格情報「OpenRouter (Coder)」を開き、「Test」が成功すること（手順 6 の 3） | 運用者 |
| 2 | Manual Trigger → Basic LLM Chain → OpenRouter Chat Model（OpenRouter (Coder)）のワークフローを実行し、応答が返ること（手順 6 の 4） | 運用者 |
| 3 | 「Assistant」でチャットの画面が出て、質問に応答があること（手順 6 の 7）。サンドボックスを使う質問なら、ホストのランナーに `coder-potofo-n8n-` のサンドボックスができる | 運用者 |
| 4 | ブラウザを開き直してサインインが保たれること、ワークスペースの Restart の後にデータが残ること（手順 6 の 5、6） | 運用者 |
| 5 | ホストのランナーに、ドライラン（検証結果の §7）のときにできたサンドボックス `sandbox-021afc8c-748` が Up のまま残っている。Sandbox Service の自動停止と自動削除に任せる（消すなら、ホストの n8n の運用として行う） | 運用者 |
| 6 | 変更のコミット（`templates-backup/n8n-on-coder/`、`.terraform.lock.hcl` は `git add -f`、手順書、検証結果、この文書、README、見本）。`secrets/` は入れない | 指示を待つ |
