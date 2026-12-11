# Hermes Agent テンプレート Web の移行手順書 ドライラン検証結果

- **検証日**：2026-12-10
- **対象**：[hermes-webapp移行手順書.md](hermes-webapp移行手順書.md)（§1 から §10）
- **方法**：**稼働中のワークスペース `potofo/hermes`、テンプレート、Coder は変えていない。**
  - **試験のコンテナ**：`potofo/hermes` と同じ Hermes のイメージ（v1.0.0、upstream `2e0157dd`。検証の当時は v0.23.6 と書いていたが、2026-12-12 に、2026-12-10 の作り直しの時点で v1.0.0 だったことが分かった）で、使い捨てのコンテナを作った。データのボリュームは新しい空のもの（新しいワークスペースと同じ始まり方）を使った。
  - **手順 2 のテンプレートの変更を再現した**：
    - 環境変数は、稼働中のコンテナのものから、ダッシュボードの起動の 3 行（`HERMES_DASHBOARD`、`_HOST`、`_PORT`）を外した。OIDC と中継の変数はそのまま。
    - 初期化スクリプト `90-coder-webapp` は、§4.1 の 2. の `upload` を Terraform が展開する形（`hermes_home=/opt/data`、`dashboard_port=9119`、OIDC あり）で置いた。
    - 中継（`dashboard-proxy.py` と s6 の `run`）は、稼働中のコンテナから写した（バックアップと同一）。
    - コマンドは `gateway run`。
  - **ネットワーク**：OIDC の確認で Entra の discovery に届く必要があるので、通常のブリッジを使った。データが空なので、LINE などのボットは設定されておらず、gateway からほかの外への接続はない。
  - **手順 5 と 8**：§7 のコマンドを試験のコンテナで実行した。切り戻し（§8）は、同じボリュームで前の版の環境（`HERMES_DASHBOARD=1` あり、初期化スクリプトなし）のコンテナを起動して試した。
  - **後始末**：確認の後、コンテナ、ボリューム、環境変数のファイル（OIDC のシークレットを含む）は消した。
- **結論**：**手順書の設計どおりに動く。** 次のことを確かめた。
  - 初期化スクリプトが gateway の起動の前に `webapp.*` を書き、gateway が Webapp を `127.0.0.1:9119` で配信する。古いダッシュボードは起動しない。
  - 中継経由の `/api/status`、Coder の接頭辞付きの転送、Entra への OIDC のサインインの開始（リダイレクト URI は今と同じ）が動く。
  - 切り戻しの注意（Webapp を先に止める）も正しい。

  手順書のコマンドに直す点が 2 つある（#1、#2）。ブラウザでのサインインの完了と、画面の機能（D5）は、実施のときに確かめる。
- **反映状況（2026-12-12）**：#1、#2 と §4 の 3 を [手順書](hermes-webapp移行手順書.md) に反映した。
  - #1：§7 の 2) を `docker exec $WS pgrep -fc 'dashboard --host'` にした。
  - #2：§3 の 1) と §7 の 1) の `hermes gateway status | head -1` を `| sed -n 1p` にした（§3 の 1) の `hermes --version` も同じ形にした）。
  - §10：「ドライランで確かめたことと、実施で確かめること」にし、D1 と D2 は確認済み、D3 と D4 はサインインの前（開始）まで確認済み、D5 は未確認とした。
  - あわせて、Hermes の版の記載を v0.23.6 から v1.0.0 に直し、プロバイダーの名前を `self-hosted` に直した。

---

## 1. 指摘事項

| # | 重要度 | 箇所 | 内容 | 直し方 |
|---|---|---|---|---|
| 1 | 🟠 確認が効かない | §7 の 2) | **`ps -eo args \| grep -c "[h]ermes dashboard"` は、ダッシュボードが動いていても `0` になる。** ダッシュボードのプロセスは `python -P -c '…' dashboard --host 127.0.0.1 --port 9119 …` と見え、`hermes dashboard` という文字列を含まないため。前の版の環境（ダッシュボードが動いている）でも `0` だった | `docker exec $WS pgrep -fc 'dashboard --host'` にする（`sh -c` を挟まない。挟むと、そのコマンド自身が数に入る）。前の版で `1`、新しい版で `0` になることを確かめた |
| 2 | 🟡 表示が乱れる | §3 の 1)、§7 の 1) | **`hermes gateway status \| head -1` は、最初の行を出した後に `BrokenPipeError` のトレースバックを出す。** `head` が読むのをやめた後も、Hermes が書き続けるため。判定には影響しないが、失敗に見える | `hermes gateway status \| sed -n 1p` にする（`sed` は最後まで読む）。トレースバックが出ないことを確かめた |

---

## 2. 確認して問題なかったこと

### 2.1 初期化スクリプトと設定（§10 の D1、D2）

| 確認 | 結果 |
|---|---|
| 実行の順番 | `01-hermes-setup`、`015-supervise-perms`、`02-reconcile-profiles` の後に `90-coder-webapp` が実行され、`exited 0`。その後に gateway が起動した |
| D2：`cont-init.d` の中の `hermes config set` | 4 つとも `✓ Set webapp.… in /opt/data/config.yaml`。`config.yaml` は `hermes:hermes` の 600 のまま |
| D1：ポートの型 | `config.yaml` に `port: 9119`（引用符なし、数値）で保存された。`hermes config get webapp` は `enabled: true`、`host: 127.0.0.1`、`port: 9119`、`public_url: https://coder.<公開ドメイン>/hermes-oidc` |
| `host` | 既定と同じ値（`127.0.0.1`）なので、`config.yaml` には書かれない。`config get` では `127.0.0.1` |
| `hermes webapp --status` | `Serving at http://127.0.0.1:9119` |
| `hermes gateway status` | `Gateway is running` |

### 2.2 古いダッシュボードが止まっていること（§7 の 2)）

| 確認 | 結果 |
|---|---|
| `HERMES_DASHBOARD=` の数 | `0` |
| `hermes gateway migrate --backends` | `No running or enabled hermes serve / hermes dashboard backend found.` |
| ダッシュボードのプロセス | `pgrep -fc 'dashboard --host'` で `0`（#1 の直した確認） |

### 2.3 中継と接頭辞（§7 の 3)、§10 の D3）

Coder がするのと同じように、接頭辞を外したパスと公開のホスト名（`Host`）、`X-Forwarded-Proto: https` で、中継（`127.0.0.1:9120`）に要求した。

| 確認 | 結果 |
|---|---|
| `/api/status`（中継経由、直接） | どちらも `200` |
| `/`（サインインしていない） | `302` で `/@<owner>/<ws>.main/apps/dashboard/auth/login?provider=self-hosted` へ。**リダイレクトに Coder の接頭辞が付く** |
| Webapp の画面の部品 | `index.html` の参照は相対（`./assets/...`）。`/assets/index-…js`（Webapp の部品）、`/assets/vendor-react-…js`、`/apple-touch-icon.png` は中継経由で `200`（サインインなしで配信される） |
| `index.html` の書き換え | ソース（`web_server_dashboard.py`）で、`X-Forwarded-Prefix` があると、配信する `index.html` の絶対パスと `__HERMES_BASE_PATH__` を接頭辞に合わせる。Webapp の部品（`dist-webapp`）にも同じ処理が使われる |

### 2.4 OIDC のサインイン（§10 の D4）

| 確認 | 結果 |
|---|---|
| サインインの開始（`/auth/login?provider=self-hosted`、中継経由） | `302` で `login.microsoftonline.com` の authorize へ。`client_id`、`code_challenge`（PKCE）、`redirect_uri`、`scope`、`state` が付く |
| リダイレクト URI | **`webapp.public_url` に `/auth/callback` を足したもの（`https://coder.<公開ドメイン>/hermes-oidc/auth/callback`）と一致。** Entra のアプリ登録と前段の nginx の振り分けは、今のままでよい |
| 中継のクッキー | `hermes_oidc_return`（`Path=/hermes-oidc`、600 秒）が付く。前段の nginx の振り分けに使うもので、今と同じ |
| Hermes のクッキー | PKCE のクッキーが、Coder の接頭辞のパスで付く |
| サインインの後 | ソース（`webapp_sign_in.py`）で、サインインの関門がある Webapp では、OAuth のコールバックが成功すると Webapp のサインインのクッキー（`hermes_webapp_signin_<gateway>`）も付く。そのため、Entra のサインインだけで使える（`hermes webapp` の 1 回限りのリンクは要らない） |

### 2.5 切り戻し（§8）

同じボリューム（Webapp を有効にした後）で、前の版の環境のコンテナを起動した。

| 場合 | 結果 |
|---|---|
| (a) `webapp.enabled: true` のまま前の版を起動 | ダッシュボードと gateway の Webapp が、両方とも 9119 で待ち受けようとした。今回はダッシュボードが先に取り、gateway は `Webapp unavailable: could not listen on 127.0.0.1:9119 (Address already in use)` を記録した。**どちらが取るかは起動の順番次第なので、手順書の注意は正しい** |
| (b) 手順書どおり `hermes config set webapp.enabled false` の後に前の版を起動 | `The Webapp is off.`。ダッシュボードが 9119 で動き、中継経由の `/api/status` も `200` |
| (c) その後、もう一度新しい版を起動 | 初期化スクリプトが `webapp.enabled: true` に戻し、`Serving at http://127.0.0.1:9119` |

### 2.6 手順書の全体

| 確認 | 結果 |
|---|---|
| コードブロックの構文 | 4 つとも `bash -n` を通る |
| 移行ツールの判断（§1.2） | 稼働中の `potofo/hermes` で、`--backends --apply --dry-run` が手順書のとおりの判断と手順を出すことを確かめた（手順書の作成のとき） |
| 稼働中のワークスペース | 試験の後も `webapp.enabled: false`、ダッシュボードが動いている（変えていない） |

---

## 3. 実施のときにしか確かめられないこと

| 項目 | 理由 |
|---|---|
| Entra でのサインインの完了（コールバックから、Webapp の画面が開くまで） | 運用者のサインインが要る。試験では authorize へのリダイレクトまで |
| サインインの後の画面の表示（接頭辞の付いた URL で、画面が崩れないこと） | サインインの後の `index.html` の書き換えは、ソースで確かめただけ |
| D5：ダッシュボードにあった機能が Webapp にもあること | 画面が Hermes Desktop のものに変わる。運用者が画面で確かめる |
| 既存のデータでの動作（会話の履歴、LINE などのボット） | 試験は空のデータで行った |
| テンプレートの push と Update | テンプレートのマスタは運用者の PC にある |

---

## 4. 実施前に手順書へ反映すること（まとめ）

1. **#1**：§7 の 2) のダッシュボードのプロセスの確認を、`docker exec $WS pgrep -fc 'dashboard --host'`（`0` であること）にする。
2. **#2**：§3 の 1) と §7 の 1) の `hermes gateway status | head -1` を、`hermes gateway status | sed -n 1p` にする。
3. §10 の D1 から D4 を、確かめた結果に合わせて書き直す（D1、D2 は確認済み。D3、D4 はサインインの前まで確認済みで、残りは実施のとき）。
