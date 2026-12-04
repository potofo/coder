# フェーズ 3 実装手順書 実行結果

- **実施日**：2026-12-05（07:58 から 08:30、JST）
- **対象**：[phase3-手順書.md](phase3-手順書.md)（ドライランの指摘を反映した版。[検証結果](phase3-手順書_検証結果.md)）
- **作業者**：<自宅サーバー> の root（Claude Code）。ワークスペース `dify-p3` の作成、埋め込みモデルの登録とナレッジの取り込み、画面のハイブリッド検索、Stop と Start は運用者（`potofo`）
- **結論**：**フェーズ 3 の合格条件 1 から 5 を満たした。** 新しいワークスペース `dify-p3` は、手作業なしで Elasticsearch（kuromoji と ICU 入り）で起動し、Weaviate は起動しなかった。日本語の全文検索で、活用形（「走った」に対する `走る`）、活用形（「住んで」に対する `住む`）、全角（「ＡＩ」に対する `AI`）がヒットし、文字を共有するだけの別の語（`京都`、`走行`）はヒットしなかった。停止と起動、Elasticsearch の作り直しの後も、索引と検索の結果は変わらなかった。
- **手順書との違い**：
  1. 手順 4 の登録は、1 回目に Claude Code の自動許可の判定で止められ、運用者の明示の指示を受けてから実行した（何も実行されていなかった）。
  2. 画面が、ナレッジにファイル名から `p3-ja.txt...` という名前を自動で付けた。確認スクリプトにはその名前を渡した（手順書に反映済み）。
  3. 確認スクリプトが、Elasticsearch の索引の部分で止まり、検索の部分が実行されなかった。原因を直して再実行した（§3）。
- **D4（埋め込みモデル）**：運用者が、OpenRouter 経由の `openai/text-embedding-3-large`（プラグイン「OpenRouter」）を登録した。API キーは作業者に渡っていない。

---

## 1. 経過

| 時刻（JST） | 手順 | 内容 |
|---|---|---|
| 07:58 | 1、2、3 | 事前の確認、テンプレートの変更（付録 A、変数 `vector_store: elasticsearch-ja`、README）、構文の確認。すべて合格 |
| 07:59 | 4 | 登録が自動許可の判定で止められた。運用者の指示を受けて実行 |
| 08:01 | 4 | 版 `p3-dify-1.20.0-es` を登録（Active）。ロックファイルの警告なし |
| 08:01:58 | 5 | 運用者が `dify-p3` を作成 |
| 08:03:00 までに | 5 | 「Dify is up」「created the Dify admin for the workspace owner」「ready」「helper health HTTP 200」（Elasticsearch のイメージの取得を含めて約 1 分） |
| 08:04 | 6 | 起動と Elasticsearch の確認。すべて合格 |
| 08:1x | 7 | 運用者が埋め込みモデルを登録し、ナレッジを取り込んだ。確認スクリプトの不具合を直して実行し、全文検索は PASS |
| 08:20 | 8 | 運用者が Stop と Start。索引と検索の結果が残っていた |
| 08:21 | 8 | Elasticsearch の作り直し（24 秒、プラグインを取り直した） |
| 08:22 | 9 | リソースの測定 |
| 08:2x | 10 | 記録とパッケージ |

---

## 2. 手順ごとの結果

### 2.1 手順 1 から 4

| 確認 | 結果 |
|---|---|
| 手順 1 | Active は `p2-dify-1.20.0-sso-r3`、ワークスペースは `dify-p2` だけ、メモリの available 40 GiB、ディスクの空き 802 GB、`vm.max_map_count` 1048576 |
| 手順 2 | `main.tf` に付録 A を当てた（検証済みのファイルと同一）。`secrets/dify-on-coder.variables.yaml` に `vector_store: elasticsearch-ja`、`secrets.example/` に見本。`templates/dify-on-coder/README.md` に `vector_store` と 9200 番の説明 |
| 手順 3 | `terraform validate`、`fmt-ok`、`lock unchanged`、`vector_store=foo` の拒否（`1`）、Terraform に展開させた起動スクリプトの `bash -n`、`EOF` 2 つ、`COMPOSE_PROFILES` と `VECTOR_STORE` が `elasticsearch-ja`、`elasticsearch: ports: !reset []` |
| 手順 4 | 版 `p3-dify-1.20.0-es` が Active |

### 2.2 手順 5、6：起動と Elasticsearch

| 確認 | 結果 |
|---|---|
| 1) サービス | `elasticsearch running`（`weaviate` はない）。running 17 個、exited 1 個 |
| 2) ストアとパスワード | `COMPOSE_PROFILES=elasticsearch-ja,postgresql,collaboration`、`VECTOR_STORE=elasticsearch-ja`。`ELASTICSEARCH_PASSWORD` は 16 進 64 文字（`1`）。既定のパスワードは `0` 件 |
| 3) 公開 | 9200 番、9300 番はワークスペースで待ち受けていない。`docker compose port elasticsearch 9200` は `:0` |
| 4) プラグインと健全性 | `analysis-icu 8.14.3`、`analysis-kuromoji 8.14.3`、`"status":"green"` |
| 5) 日本語の分割 | `東京 / 都 / 住む / 昨日 / abc / 公園 / 走る` |
| 6) SSO | `/` は 302 で `/sso/login` へ。ワークスペースは healthy |

### 2.3 手順 7：日本語のナレッジと検索

運用者の操作：プラグインの導入、埋め込みモデル（OpenRouter の `openai/text-embedding-3-large`）の登録、`p3-ja.txt`（手順書の 3 行）の「高品質」での取り込み、画面のハイブリッド検索（`走る`、`AI` で取り込んだ文書が出た）。運用者は、別に PDF のナレッジも 1 つ取り込んだ。

確認スクリプト（`bash -s 'p3-ja.txt...'`）の結果：

| 確認 | 結果 |
|---|---|
| ナレッジ | `indexing_technique: high_quality`、埋め込みモデル `openai/text-embedding-3-large`（`langgenius/openrouter/openrouter`）、文書 1 つ（`completed`、65 語） |
| Elasticsearch の索引 | `vector_index_<ナレッジの ID>_node` に 3 件（3 チャンク）。マッピングに `"analyzer":"ja_analyzer"` |
| 全文検索 | 下の表。**`full-text result: PASS`** |
| ベクトル検索 | `走る`、`東京`、`AI` で、それぞれ 3 件（上位 3 件） |

| 検索語 | 期待 | 件数 | 判定 |
|---|---|---|---|
| 走る（本文は「走った」） | hit | 1 | ok |
| 住む（本文は「住んで」） | hit | 1 | ok |
| AI（本文は全角の「ＡＩ」） | hit | 1 | ok |
| 東京 | hit | 1 | ok |
| 公園 | hit | 1 | ok |
| 会議 | hit | 2 | ok（2 行に出てくる） |
| 京都（本文は「東京都」） | none | 0 | ok |
| 走行（本文は「走った」） | none | 0 | ok |

手順 7 の 8.3（`dify-p2` の Weaviate との比較）は任意で、行っていない。

### 2.4 手順 8：永続化とプラグインの再取得

| 確認 | 結果 |
|---|---|
| Stop と Start（運用者） | 起動の後、索引は 3 件のまま、確認スクリプトは PASS（件数も同じ）。再起動の時刻からのログに、プラグインの導入の行は 0 件（取り直さない） |
| Elasticsearch の作り直し（`--force-recreate`） | 24 秒で健全。作り直しの直前からのログに「Installed analysis」が 2 件（取り直した）。索引は残り、確認スクリプトは PASS |

### 2.5 手順 9：リソース

[reports/dify-p3_リソース使用量_2026-12-05.md](reports/dify-p3_リソース使用量_2026-12-05.md) にまとめた。

| 資源 | dify-p3（Elasticsearch） | dify-p2（Weaviate） |
|---|---|---|
| CPU（待機中） | 0.16 コア | 0.15 コア |
| メモリ（現在） | 4.59 GiB（うち Elasticsearch 1.49 GiB） | 2.72 GiB |
| ストレージ | 約 13.9 GB | 約 11.6 GB |

1 人分の目安を、メモリ 4.6 GiB に更新した。dify-p3 の起動前のメモリの空き（41 GiB）から単純計算で約 8 人分（Weaviate の構成では約 12 人分）。

### 2.6 手順 10：記録とパッケージ

| 作業 | 結果 |
|---|---|
| [plan.md](plan.md) | ステータス、D4（OpenRouter で実施、APIM の後に切り替え）、D5、D6 の結果、フェーズ 3 の 3-1 から 3-7 のチェック（3-8 は `dify-p2` の移行を行っていないので未チェック） |
| README、`templates/README.md` | ステータスと版（`p3-dify-1.20.0-es`） |
| テンプレートの zip | `dist/dify-on-coder-template-p3-dify-1.20.0-es.zip`（23 KB）と `.sha256`。`INSTALL.md` にベクトルストアの節と 1 人分のリソースの更新、`variables.example.yaml` に `vector_store`、`tools/` に `phase3-search-check.sh` を追加 |
| 秘匿値の検査 | `ops/render-secrets.sh check` は終了コード 0 |
| コミット | 未実施（運用者の指示を待つ） |

---

## 3. 実施で見つかったこと（反映済み）

| # | 重要度 | 内容 | 原因 | 直し方 |
|---|---|---|---|---|
| 3 | 🔴 確認が途中で止まる | **確認スクリプトが、Elasticsearch の索引の部分の後で終わり、全文検索とベクトル検索の部分が実行されなかった** | スクリプトを `bash -s` で標準入力から渡している。途中の `docker compose exec` が標準入力を読み、スクリプトの残りの行を読み取ってしまった。ドライランでは、この部分だけを取り出して実行していたので、後ろに続く行がなく、表に出なかった | `docker compose exec` に `</dev/null` を付けた（[phase3-search-check.sh](phase3-search-check.sh)）。再実行で最後まで動いた |
| 4 | 🟡 低 | **画面は、ナレッジにファイル名から `p3-ja.txt...` という名前を自動で付けた。** 確認スクリプトの既定の名前（`p3-ja`）では「not found」になる | 画面の既定の動作 | 手順書の 8.1 と 8.2 に、名前を変えないときはその名前をスクリプトに渡す、と書いた |

---

## 4. いまの状態

| 対象 | 状態 |
|---|---|
| テンプレート `dify` | 版 `p3-dify-1.20.0-es` が Active（`vector_store = elasticsearch-ja`、`dify_app_enabled = true`、`sso_enabled = true`） |
| `potofo/dify-p3` | 起動中、healthy。Elasticsearch、SSO。ナレッジ 2 つ（`p3-ja.txt...`、運用者の PDF）。埋め込みモデルは OpenRouter |
| `potofo/dify-p2` | 変えていない（Weaviate、版 `p2-dify-1.20.0-sso-r3`） |
| Coder 本体、前段、Entra | 変えていない |

## 5. 残っている作業

1. **コミット**：運用者の指示を待つ。
2. **APIM 連携**：埋め込みモデルを APIM 経由に切り替える（D4）。
3. **2 人分の容量測定**：Elasticsearch の構成で、同時の取り込みと検索を実測する。
4. **任意**：`dify-p2` の Weaviate との比較（手順 7 の 8.3）、`dify-p2` の移行（3-8）。
5. **Dify のバージョンアップ**：2026-12-05 時点の最新の安定版は 1.20.0（その後は `2.0.0-beta` だけ）。安定版が出たら、既存のワークスペースのアップグレードの手順書を作る（`dify_version` を上げても、既存のワークスペースは自動では上がらない。SSO モジュールの確かめ直しも要る）。
