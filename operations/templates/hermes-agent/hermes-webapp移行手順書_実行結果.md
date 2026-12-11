# Hermes Agent テンプレート Web の移行手順書 実行結果

- **実施日**：2026-12-12（06:08 から、JST）
- **対象**：[hermes-webapp移行手順書.md](hermes-webapp移行手順書.md)（ドライランの指摘を反映した版。[検証結果](hermes-webapp移行手順書_検証結果.md)）
- **作業者**：`<自宅サーバー>` の root（Claude Code）。ワークスペースの Update とブラウザでの確認は運用者（`potofo`）
- **結論**：**`potofo/hermes` の画面は、gateway の Webapp に切り替わった。** 本番のワークスペースで次のことを確かめた。
  - コマンドでの確認（手順 5 の 1) から 4)）は、すべて合格。
  - 運用者がブラウザで「Hermes Webapp」を開き、Entra ID でサインインして Webapp の画面（「Hermes got a new look」）が出た。既存の会話（5 件）も見えている。
  - 予定していなかったこととして、Update で Hermes が v1.0.0 から **v1.0.2** に上がった（§3 の 1）。
- **手順書との違い**：
  1. **テンプレートは PC のマスタではなく、Coder の Active の版から直して、このサーバーから push した**（W3 と違う。作業者が PC のファイルに触れられないため。2026-12-05 の `readme-subscriptions` と同じやり方）。直す前に、取り出した版がこのリポジトリのバックアップと同一であることを確かめた。**PC のマスタには、この版を取り込む必要がある**（§4）。
  2. 手順 1 の 2) で、移行ツールが「古い起動のコマンドラインが読めないので、待ち受けのアドレスが分からない」と出した（ドライランのときは出なかった）。テンプレートが `127.0.0.1:9119` に固定しているので、手順は変えずに進めた。

---

## 1. 経過

| 時刻（JST） | 手順 | 内容 |
|---|---|---|
| 06:08 | 1 | 事前の確認、`config.yaml` の控え（`ts=20261212-060811`）。すべて合格 |
| 06:08 | 2 | Coder から Active の版を取り出し、バックアップと同一であることを確かめて、§4.1 と §4.2 の変更を当てた。`terraform validate` は合格 |
| 06:09 | 3 | 版 `webapp` を push（Active） |
| 06:14 から 06:15 | 4 | 運用者が Update。ビルド 36（停止、`readme-subscriptions`）とビルド 37（起動、`webapp`）。コンテナは 06:15:15 に起動 |
| 06:1x | 5 | 運用者がブラウザで Webapp を開いた。コマンドでの確認はすべて合格 |
| 06:2x | 9 | バックアップの取り直し、文書の更新 |

---

## 2. 手順ごとの結果

### 2.1 手順 1：事前の確認とバックアップ

| 確認 | 結果 |
|---|---|
| 1) 版と状態 | `Hermes Agent v1.0.0`（upstream `2e0157dd`）。`The Webapp is off.`（`enabled: false`、`port: 9120`、`public_url: ''`）。`Gateway is running`。プロファイルは `default` だけ |
| 2) 移行ツールの判断 | `s6 dashboard cannot be migrated automatically`。手で行う手順は §1.2 と同じ。今回は「古い起動のコマンドラインが読めない」旨も出た（上の「手順書との違い」の 2） |
| 3) `config.yaml` の控え | `/opt/data/config.yaml.bak.20261212-060811`（600）。**Hermes v1.0.2 が起動のときに `/opt/data/backups/config/` に移した**（§3 の 3） |

### 2.2 手順 2：テンプレートの変更

| 確認 | 結果 |
|---|---|
| 元にした版 | Coder の Active の版 `readme-subscriptions`。このリポジトリのバックアップを実値に戻したものと同一 |
| `main.tf` | 手順書の §4.1 のとおり。ダッシュボードの起動の 3 行（`HERMES_DASHBOARD=1`、`_HOST`、`_PORT`）を外し、初期化スクリプト `/etc/cont-init.d/90-coder-webapp` の `upload` を足し、アプリの表示名を「Hermes Webapp」にした。slug、URL、中継、ヘルスチェックは変えていない |
| `README.md` | §4.2 のとおり（構成の表、OIDC の節、使い方の 4、サブスクリプションの節の「ダッシュボード」） |
| `terraform validate` | `Success! The configuration is valid.`（Coder のコンテナで） |
| `terraform fmt -check` | `content = replace(<<-EOT` の桁揃えで差が出るが、元の版も同じ差が出る（テンプレートの書き方）。最小の変更にするため、そのままにした |

### 2.3 手順 3：Coder への登録

| 確認 | 結果 |
|---|---|
| push | 版 `webapp`（メッセージ「Serve the gateway Webapp instead of the deprecated Web Dashboard」）。`secrets/hermes-oidc.tfvars.yaml` を渡した |
| Active | `webapp` が Active |
| front matter | アイコンと説明は README の front matter のとおり（内容は変えていない） |

### 2.4 手順 4：ワークスペースの更新（運用者）

運用者がワークスペースの画面で Update した。ビルド 36（`readme-subscriptions` での停止）とビルド 37（`webapp` での起動）が作られ、コンテナは 06:15:15 に起動した。Coder のエージェントは v2.39.6 になり、「Outdated」の表示も消えた（Coder の v2.39.6 への更新の後処理を兼ねた）。

### 2.5 手順 5：動作の確認（本番のワークスペース）

| 確認 | 結果 |
|---|---|
| 1) `hermes config get webapp` | `enabled: true`、`host: 127.0.0.1`、`port: 9119`、`public_url: https://coder.<公開ドメイン>/hermes-oidc` |
| 1) `hermes webapp --status` | `Serving at http://127.0.0.1:9119` |
| 1) `hermes gateway status \| sed -n 1p` | `✓ Gateway is running`（トレースバックは出ない） |
| 2) `HERMES_DASHBOARD=` の数 | `0` |
| 2) `hermes gateway migrate --backends` | `No running or enabled hermes serve / hermes dashboard backend found.` |
| 2) `pgrep -fc 'dashboard --host'` | `0` |
| 3) 中継経由の `/api/status` | `200` |
| 4) 初期化スクリプトのログ | `running /etc/cont-init.d/90-coder-webapp`、4 つの `✓ Set webapp.…`、`exited 0`。失敗の行はない |
| `config.yaml` の変化 | 手順 1 の控えと比べて、増えたのは `webapp:` の下の 4 つのキー（`enabled`、`host`、`port`、`public_url`）だけ。ほかの設定は変わっていない |
| アプリの状態（Coder） | 「Hermes Webapp」は `healthy`、「code-server」は `healthy` |
| 主のモデル、データ | `openai-codex` の `gpt-6.2-sol` のまま。`/opt/data` は約 5.3 GB |

ブラウザでの確認（運用者）:

| # | 確認 | 結果 |
|---|---|---|
| 1 | ワークスペースの画面で「Hermes Webapp」が Healthy | 合格（上の表） |
| 2 | 「Hermes Webapp」を開き、Entra ID でサインインして Webapp が開く。非推奨の案内が出ない | **合格**。`/@potofo/hermes.main/apps/dashboard/#/` で「Hermes got a new look」の画面が出た。右下の版は `client v1.0.2`、`backend v1.0.2` |
| 3 | 会話を 1 つ送り、応答が返る | 未記録（運用者が使う中で確かめる） |
| 4 | 移行の前の会話が見える | **合格**。「Sessions → Chats」に 5 件 |
| 5 | LINE などのボットが応答する | 未記録（gateway は動いている） |
| 6 | ブラウザを閉じて、もう一度開く | 未記録 |

D5（ダッシュボードにあった機能が Webapp にもあること）：Webapp の最初の画面が、ダッシュボードの名前と Webapp の名前の対応を示した。Sessions → Chats（5）、Profiles → Agents（1）、Artifacts → Library、Cron jobs → Routines（0）。左の一覧には Chats、Agents、Connections、Hermes Market、Library、Routines、Inbox、Notifications、Settings がある。

---

## 3. 実施で見つかったこと

| # | 内容 | 判断と対応 |
|---|---|---|
| 1 | **Update で Hermes が v1.0.0 から v1.0.2 に上がった**（イメージ `sha256:0e964bd…` から `sha256:08cb9e4a…`、upstream `750c82d8`）。パラメーター `hermes_version` が `latest` なので、Update のビルドで最新のイメージを取得したため | 予定外だが、動作に問題は見えていない（Webapp、gateway、設定とデータは無事）。画面の移行と Hermes の版の更新が同時に起きるので、切り分けが難しくなる。次からは、版を固定するか、移行の前に版を上げておくことを手順書に書くとよい（[README](README.md) §15 の 2） |
| 2 | **`config.yaml` の控えが `/opt/data/backups/config/` に移された**。Hermes v1.0.2 が起動のときに、`/opt/data` の直下の控えのファイルを片付けたと思われる | 控えは失われていない（600 のまま）。手順書の §8 の切り戻しで控えを戻すときは、`/opt/data/backups/config/config.yaml.bak.<ts>` を使う |
| 3 | **`config.yaml` の権限が 640（`hermes:hermes`）になった**。手順 1 の控え（`cp -p`）は 600。ドライラン（v1.0.0）では 600 のままだった | v1.0.2 の動き（`hermes config set` か起動のとき）と思われる。グループ `hermes` は `hermes` ユーザーだけなので、実害は小さい。気になるなら `chmod 600` で戻せる（次の書き込みで変わるかは未確認） |
| 4 | Update で Coder のエージェントが v2.39.6 になった | Coder の更新（[実行結果](../../coder/coderアップデート手順書_v2.39.1-v2.39.6_実行結果.md)）の後処理の、このワークスペースの再起動を兼ねた |

---

## 4. 後処理

| 作業 | 結果 |
|---|---|
| このリポジトリのバックアップ | 版 `webapp` から取り直し、`ops/render-secrets.sh sanitize` をかけた。実値に戻すと、push したものと同一。[`templates-backup/README.md`](../../../templates-backup/README.md) の表の版を `webapp`（2026-12-12）にした |
| [README](README.md)（テンプレートの現状） | 構成、環境変数、置くファイル、アプリ、稼働状態（v1.0.2）、版の履歴（18 版）、課題の 1 を更新 |
| **PC のマスタ** | **不要になった。** 2026-12-12 に、マスタを PC からこのリポジトリの [`templates-backup/hermes-agent/`](../../../templates-backup/hermes-agent/) に移した（ホスト固有の値を変数にし、値は `secrets/hermes-agent.variables.yaml`）。PC の写しと `do_push_coder.ps1` は使わない |
| `config.yaml` の控え | 1 週間ほど問題なく使えたら、`/opt/data/backups/config/config.yaml.bak.20261212-060811` を消してよい |
| コミット | 未実施（運用者の指示を待つ） |

---

## 5. いまの状態

| 対象 | 状態 |
|---|---|
| テンプレート `hermes-agent` | 版 `webapp` が Active |
| `potofo/hermes` | 版 `webapp`、Hermes v1.0.2、Coder のエージェント v2.39.6。Webapp を `127.0.0.1:9119` で配信。古いダッシュボードは起動していない |
| 切り戻し | 手順書の §8。前の版 `readme-subscriptions` を Active に戻し、**Update の前に `hermes config set webapp.enabled false`**（または控えを `/opt/data/backups/config/` から戻す）、そのうえで Update。ただし Hermes の版は v1.0.2 のまま（タグ `latest`） |
