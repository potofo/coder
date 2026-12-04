# Coder ワイルドカード URL 手順書 実行結果

- **実施日**：2026-12-05（06:25 から 06:40、JST）
- **対象**：[coderワイルドカードURL手順書.md](coderワイルドカードURL手順書.md)（ドライランの後の版。[検証結果](coderワイルドカードURL手順書_検証結果.md)）
- **作業者**：<自宅サーバー> の root（Claude Code）。ワークスペース `dify-p1` の Update とブラウザでの確認は運用者（`potofo`）
- **結論**：**手順 1 から 8 をすべて実施し、合格した。** `*.coder.<公開ドメイン>` のサブドメイン型のアプリが開通し、ワークスペース `dify-p1` の「Dify」ボタンから Dify を開けるようになった。既存の 9 ホストの応答は、作業の前後で変わっていない。
- **手順書との違い**：手順 2 で、ACM の検証用の情報が 10 秒後にまだ出ておらず、Route 53 の登録が AWS CLI の入力検査で止まった（AWS には何も送られていない）。情報が出るまで待ってやり直した。この点と、もう 1 点（§3）を手順書に反映した。

---

## 1. 経過

| 時刻（JST） | 手順 | 内容 |
|---|---|---|
| 06:25:02 | 1 | 事前の確認。すべて合格。`compose.override.yaml` と `secrets/compose.env` のバックアップ（`.bak.20261205-062507`） |
| 06:25:16 | 2 | ACM に証明書 `*.coder.<公開ドメイン>` を要求。検証用の情報がまだ無く、Route 53 の登録が入力検査で止まる（§3 の #4） |
| 06:26:12 | 2 | 検証用の CNAME を登録（INSYNC） |
| 06:26:20 | 2 | 証明書が ISSUED（`wait certificate-validated` は 06:26:13 に戻ったが、その時点では PENDING_VALIDATION。§3 の #5） |
| 06:26:36 | 3 | Lightsail の nginx にブロックを追加し、再読み込み |
| 06:26:54 | 4 | CloudFront の配信を作成 |
| 06:30:02 | 4 | 配信の展開が完了（約 3 分） |
| 06:30:43 | 5 | Route 53 に `*.coder.<公開ドメイン>` の A と AAAA を追加（INSYNC） |
| 06:31:04 | 6 | Coder に `CODER_WILDCARD_ACCESS_URL` を設定し、コンテナを作り直し。06:31:11 に `/healthz` が OK（**停止は約 7 秒**） |
| 06:31 | 7 | 経路の確認 |
| 06:31:47 | 8 | テンプレート `dify` の版 `p1-dify-1.20.0-app` を push |
| 06:33:11 | 8 | 運用者が `dify-p1` を Update。起動完了 |
| 06:33 から | 8 | 未ログイン、別ユーザー、ヘルスチェックの確認。運用者のブラウザでの確認 |

---

## 2. 手順ごとの結果

### 2.1 手順 1：事前の確認

| 確認 | 結果 |
|---|---|
| AWS | `user/potofo`、Administrators |
| 既存の配信と証明書 | 配信 1 つ（代替ドメイン 9 個）、証明書 `*.<公開ドメイン>`（ISSUED） |
| Route 53 | `coder.<公開ドメイン>` の A と AAAA だけ |
| Coder | `CODER_WILDCARD_ACCESS_URL` は未設定、`/healthz` は OK |

`compose.override.yaml` のバックアップは、`cp -p` が元の権限（644）を保つので 600 にならなかった。このファイルは秘密値を含まない（`${...}` で参照するだけ）ので、そのままにした。`secrets/compose.env` のバックアップは 600。

### 2.2 手順 2：ACM の証明書

- 証明書 `*.coder.<公開ドメイン>`（RSA-2048、ID `<ACM証明書ID(coderアプリ)>`、タグ `purpose=coder-workspace-apps`）が ISSUED になった。
- 検証用の CNAME（`_<token>.coder.<公開ドメイン>`）は、自動更新のため残してある。

### 2.3 手順 3：Lightsail の nginx

| 確認 | 結果 |
|---|---|
| バックアップ | `nginx.conf.template.bak.20261204-212636`、`nginx.conf.bak.20261204-212636`（600）。時刻は Lightsail の UTC |
| 差分 | 追加 22 行、削除 0 行（秘密値を伏せて比較） |
| `nginx -t`、再読み込み | 成功。稼働中の設定に `server_name *.coder.<公開ドメイン>` が 1 つ |
| 直接の要求 | `x.coder.<公開ドメイン>` は 403、`coder.<公開ドメイン>` は 403、`unknown.<公開ドメイン>` は 404 |
| 既存の 9 ホスト | 手順 1 の前と同じ応答 |

### 2.4 手順 4：CloudFront の配信

- 配信 `<CloudFront配信ID(coderアプリ)>`（`<CloudFront配信ドメイン(coderアプリ)>.cloudfront.net`）を作成し、約 3 分で Deployed になった。
- 設定：代替ドメインは `*.coder.<公開ドメイン>` だけ。オリジンは `origin.<公開ドメイン>`。ヘッダーは `X-Origin-Verify`（既存の配信と同じ値。表示していない）。キャッシュは Managed-CachingDisabled、オリジンへの要求は Managed-AllViewer。利用者側は redirect-to-https。証明書は手順 2 のもの。
- 作業ディレクトリ（権限 700）は、作成の直後に消した。

### 2.5 手順 5：Route 53

| 確認 | 結果 |
|---|---|
| `*.coder.<公開ドメイン>` の A と AAAA | 新しい配信の IP に解決（`coder.<公開ドメイン>` は今までの配信の IP のまま） |
| `coder.<公開ドメイン>/healthz` | OK |
| `x--y--z--w.coder.<公開ドメイン>` | 200（Coder のダッシュボードとして応答） |

**ドライランで判断を保留していた点**：Lightsail のオリジンの証明書は `origin.<公開ドメイン>` だけを対象にしているが、新しい配信から Host ヘッダー `*.coder` で接続でき、オリジンまでの経路が通った。

### 2.6 手順 6：Coder

| 確認 | 結果 |
|---|---|
| `docker compose config` | `CODER_WILDCARD_ACCESS_URL` は `*.coder.<公開ドメイン>` |
| 作り直し | 06:31:04 に開始、06:31:11 に `/healthz` が OK。版は v2.39.1 のまま、DB のコンテナは作り直していない |
| `/api/v2/applications/host` | `*.coder.<公開ドメイン>`（トークン付き） |
| ワークスペース | 4 つ（development、dify-p1、hermes、personal-agent）が Started かつ healthy に戻った |

変えたファイル：`compose.override.yaml`（1 行）、`secrets/compose.env`（1 行、Git の対象外）、`secrets.example/compose.env`（1 行）。

### 2.7 手順 7：経路の確認

| 確認 | 結果 |
|---|---|
| 証明書 | `subject: CN=*.coder.<公開ドメイン>` |
| 存在しないアプリ | 「Application Not Found」（404） |
| 既存の 9 ホスト | coder 200、dify 302、n8n 302、auth 204、librechat 302、s 302、books 302、hermes 302、t3 200（作業の前と同じ） |

### 2.8 手順 8：「Dify」ボタン

| 確認 | 結果 |
|---|---|
| push | 版 `p1-dify-1.20.0-app`（`dify_app_enabled = true`）。計画に `coder_app.dify[0]` が入った。ロックファイルの警告なし |
| Update | 運用者が実施。06:33:11 に起動完了 |
| アプリの状態 | healthy、サブドメイン型、共有は owner |
| 未ログイン | 303 で `https://coder.<公開ドメイン>/api/v2/applications/auth-redirect?redirect_uri=…` に回された |
| 別ユーザー（`claude-operator`） | 404「Application Not Found」 |
| 運用者のブラウザ | 「Dify」ボタンから Dify のサインイン画面が出て、`dify-p1@example.com` の管理者でサインインでき、ワークフロー `p1-code` のテスト実行が成功した |

---

## 3. 手順書への指摘（実施で見つかったこと）

| # | 重要度 | 手順 | 内容 | 直し方（反映済み） |
|---|---|---|---|---|
| 4 | 🔴 失敗する | 手順 2 | **要求から 10 秒後でも、ACM の検証用の情報（`ResourceRecord`）がまだ無かった。** `null` のまま Route 53 の JSON を作り、`change-resource-record-sets` が入力検査で止まった（AWS には何も送られていない） | 情報が出るまで 5 秒おきに待つ形にした（今回は待ち始めて約 5 秒で出た） |
| 5 | 🟡 低 | 手順 2 | **`aws acm wait certificate-validated` は、状態が ISSUED になる前に戻ることがある。** 戻った直後は PENDING_VALIDATION で、7 秒後に ISSUED になった | ISSUED になるまで待つ処理を足した |
| 6 | ℹ️ 参考 | 手順 1 | `cp -p` は元の権限を保つので、`umask 077` を付けても `compose.override.yaml` のバックアップは 644 になる | 秘密値を含まないので対応なし |

---

## 4. 記録と反映（手順 9）

| 作業 | 結果 |
|---|---|
| `secrets/placeholders.tsv` | `<CloudFront配信ID(coderアプリ)>`、`<CloudFront配信ドメイン(coderアプリ)>`、`<ACM証明書ID(coderアプリ)>` を追加 |
| [coder-public_handoff.md](coder-public_handoff.md) | §3.1 に `CODER_WILDCARD_ACCESS_URL`、§4 にワークスペースのアプリ（証明書、配信、DNS、nginx）を追加 |
| [plan.md](../templates/dify-on-coder/plan.md) | D1 を「A1-a に決定し、実施済み」、フェーズ 1 の 1-6 にチェック |
| dify-on-coder の文書 | フェーズ 1 の手順書の手順 10、実行結果の §2.8、README、`templates/README.md`、`templates/dify-on-coder/README.md` を更新 |
| 秘匿値の検査 | `ops/render-secrets.sh check` は終了コード 0 |
| コミット | 未実施（運用者の指示を待つ） |

---

## 5. いまの状態と切り戻し

| 対象 | 状態 |
|---|---|
| ACM | 証明書 `*.coder.<公開ドメイン>`（新しい配信が使用中）。既存の `*.<公開ドメイン>` は変えていない |
| CloudFront | 配信が 2 つ。既存の配信（9 ホスト）は変えていない |
| Route 53 | `*.coder.<公開ドメイン>` の A と AAAA、検証用の CNAME を追加 |
| Lightsail nginx | `*.coder` のブロックを追加（バックアップあり） |
| Coder | `CODER_WILDCARD_ACCESS_URL` を設定（v2.39.1） |
| テンプレート `dify` | 版 `p1-dify-1.20.0-app` が Active。`dify-p1` はこの版 |

切り戻しは、手順書 §11 のとおり逆の順で行う。どの段階でも、既存の 9 ホストには影響しない。

別の作業者のアップグレード手順書（v2.39.1 → v2.40.0）は、`compose.override.yaml` の `image:` だけを変えるので、今回の 1 行と衝突しない。アップグレードの後も `CODER_WILDCARD_ACCESS_URL` は引き継がれる。
