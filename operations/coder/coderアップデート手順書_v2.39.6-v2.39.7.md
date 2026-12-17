# Coder アップデート手順書（v2.39.6 → v2.39.7）

`<自宅サーバー>` の Docker（docker compose）で動かしている Coder を、v2.39.6 から同じ 2.39 系の最新のパッチ v2.39.7 に上げる手順。前回の更新（[coderアップデート手順書_v2.39.1-v2.39.6.md](coderアップデート手順書_v2.39.1-v2.39.6.md)）と同じ手順で、版と確認する変更点だけが違う。

| 項目 | 内容 |
|---|---|
| 対象 | `/docker/coder` のコンテナ `coder-coder-1`（`coder-database-1` の `postgres:17` は変えない） |
| 版 | `ghcr.io/coder/coder:v2.39.6` → `ghcr.io/coder/coder:v2.39.7` |
| チャネル | v2.39.7 は **Stable**（2026-12-15 から）。GitHub の「Latest」もこの版 |
| 変更するファイル | `compose.override.yaml` の `image:` の 1 行だけ |
| 停止時間 | 1 分ほど（コンテナの作り直しだけ。前回は約 2 秒。DB のマイグレーションはない） |
| 戻し方 | **イメージを v2.39.6 に戻すだけ**（DB のスキーマが変わらないため）。念のため DB のバックアップも取る |

参照した資料:

- [v2.39.7 のリリースノート](https://github.com/coder/coder/releases/tag/v2.39.7)（2026-12-15 公開）
- [Upgrade](https://coder.com/docs/install/operate/upgrade)
- [リリースとサポートの方針](https://coder.com/docs/reference/releases)
- 前回の更新の [実行結果](coderアップデート手順書_v2.39.1-v2.39.6_実行結果.md)（起動のログに出る、更新と関係のない警告とエラーの判断を含む）
- 本書のドライランの [検証結果](coderアップデート手順書_v2.39.6-v2.39.7_検証結果.md)（2026-12-18。指摘は本書に反映済み）

---

## 1. v2.39.7 の変更点とこの環境への影響

### 1.1 DB のマイグレーション

**ない。** v2.39.6 と v2.39.7 の間で `coderd/database/migrations` に変更がない（2026-12-18 に、このリポジトリに取得した 2 つのタグの差分で確かめた）。いまの DB は `schema_migrations` の版が `634`、`dirty` が `f`（v2.39.6 にしたときから変わっていない）。

### 1.2 変更とこの環境への影響

| 変更 | この環境への影響 |
|---|---|
| **破壊的変更**：リリースの成果物（バイナリなど）の署名を、Cloud KMS の GPG の鍵だけで行う（#33208）。あわせて文書「Verify Coder releases」が増えた | なし。コンテナのイメージ（`ghcr.io/coder/coder`）を使っており、成果物の署名を確かめる仕組みは使っていない。手元の `coder` CLI をダウンロードして署名を確かめている場合だけ、新しい鍵を使う |
| 権限の無い利用者がテンプレートの版を作ろうとしたとき、`403` を返す（#33319）。作成の前に、テンプレート（またはその組織のテンプレート）の `create` の権限を確かめるようになった | なし。テンプレートを push する作業用ユーザー `claude-operator` はロール `template-admin` を持つ（2026-12-18 に確かめた）。運用者 `potofo` は Owner。手順 3 の 4) で `coder templates versions list` を確かめる |
| AI Gateway の API キーの確かめ方を厳しくした（#33414） | なし。AI Gateway（`aibridge`）は設定していない（`coder-coder-1` に関係する環境変数が無い） |
| 同梱の Terraform を 1.17.3 に更新（#33421） | なし。テンプレートの再 push は不要。手順 3 の表の 6 で、ワークスペースのビルドが通ることを確かめる |
| イメージの土台の Alpine を 3.24.3 から 3.25.0 に更新（#33167） | ほぼなし。運用の手順は、`coder-coder-1` の中で `sh`、`wget`、`tar`、`coder`、`terraform` を使う。手順 3 の 4) で、これらがあることを確かめる |
| websocket のライブラリを v1.8.16 に更新（#33059） | なし（修正のみ）。ワークスペースへの接続（`CODER_DERP_FORCE_WEBSOCKETS`）は手順 3 の表の 3 と 7 で確かめる |
| チャットのワークスペースを確かめてから、エージェントの Git の参照を保存する（#31494） | なし。Coder のチャットの機能は使っていない |
| 依存ライブラリの更新（`golang.org/x/net`、`klauspost/compress`、ダッシュボードの `react-router` など）、文書、CI の変更 | なし |

### 1.3 その他

- ワークスペースのエージェントは、**ワークスペースを再起動したときに** v2.39.7 になる。再起動しなくても v2.39.6 のエージェントのまま動く。
- v2.39.6 は、v2.39.7 が出た時点でサポートの対象から外れている（パッチは最新のものだけがサポートされる）。
- 2026-12-18 の時点で、2.40 系の最新は v2.40.2、2.41 はまだ出ていない。2.39 は、2.41 が出ると Security Support に下がり、その 1 か月後にサポートが終わる。長く使うなら、その前に 2.40（ESR）に上げる（§8）。

---

## 2. 実施前に決めること

| # | 決めること | 推奨 |
|---|---|---|
| U1 | 実施日時 | 利用の少ない時間帯。利用者に 1 分ほど止まることを伝える |
| U2 | 上げる版 | `v2.39.7`。実施日に v2.39.x の新しいパッチが出ていれば、その最新版を使い、本書の `v2.39.7` を読み替える（§1.2 の表に、その版の変更を足して確かめる） |
| U3 | 動いているワークスペースの扱い | 作業後に各自（または管理者）が再起動する。止めずに作業してよい |
| U4 | 未コミットの変更 | 実施の前にコミットしておく（手順 1 の 1) で `git status --short` が空であることを確かめるため） |
| U5 | **作業用ユーザーのトークンの期限** | `claude-operator` のトークンは **2026-12-21 に切れる**（2026-12-18 に確かめた）。実施がそれより後なら、先に作り直す（[coder-public_handoff.md](coder-public_handoff.md) §8.4）。手順 3 の 4) と、テンプレートの push で使う。実施が前でも、切れる前に作り直しておく |

---

## 3. 手順 1: 事前の確認とバックアップ

```sh
cd /docker/coder
ts=$(date +%Y%m%d-%H%M%S); echo $ts      # 以後の手順でも同じ ts を使う
mkdir -p /docker/backup/coder

# 1) 現況（記録用）
curl -s http://127.0.0.1:7080/api/v2/buildinfo | jq -r .version     # v2.39.6+598972d
docker compose ps
docker exec coder-database-1 psql -U username -d coder -Atc "select version, dirty from schema_migrations"   # 634|f
git status --short                         # 何も出ないこと（U4）

# 2) 新しいイメージがあること（取得は手順 2 で行う）
docker manifest inspect ghcr.io/coder/coder:v2.39.7 >/dev/null && echo OK

# 3) 設定ファイル
cp -p compose.override.yaml compose.override.yaml.bak.$ts

# 4) データベース（マイグレーションは無いが、念のため取る）
docker exec coder-database-1 pg_dump -U username coder | gzip > /docker/backup/coder/coder-$ts.sql.gz
chmod 600 /docker/backup/coder/coder-$ts.sql.gz
gunzip -t /docker/backup/coder/coder-$ts.sql.gz && ls -la /docker/backup/coder/coder-$ts.sql.gz

# 5) 起動を止める設定が無いこと（前回の §1.2。何も出ないこと）
docker exec coder-coder-1 env | grep -E 'SSH_CONFIG_OPTIONS|SSH_HOSTNAME_PREFIX'
```

---

## 4. 手順 2: 版を書き換えて起動する

```sh
cd /docker/coder

# 1) 版を書き換える
sed -i 's|ghcr.io/coder/coder:v2.39.6|ghcr.io/coder/coder:v2.39.7|' compose.override.yaml
grep -n 'image:' compose.override.yaml      # ghcr.io/coder/coder:v2.39.7 であること
docker compose config --images             # coder が v2.39.7、database が postgres:17 であること

# 2) 先にイメージを取得する（停止時間を短くするため）
docker compose pull coder

# 3) coder だけ作り直す（database はそのまま）
docker compose up -d coder

# 4) 起動を待つ（1 分ほど。Ctrl-C でログの表示だけ止める）
docker compose logs -f --since 5m coder | grep -E --line-buffered \
  'migration|Started HTTP listener|View the Web UI|\[erro\]|\[crit\]|\[warn\]|fatal|panic'
#   "Started HTTP listener" と "View the Web UI" が出れば起動完了
#   Coder のログの印は [erro] [crit] [warn]。"error" では当たらないので、印で絞る
#   マイグレーションの行は出ないか、適用するものが無い旨だけが出る
```

- 5 分を超えても起動しないとき、またはコンテナが再起動を繰り返すときは、§7 の切り戻しを行う。
- 次の行は v2.39.6 でも出ていたもので、問題ではない（前回の実行結果の §2.3、[検証結果](coderアップデート手順書_v2.39.6-v2.39.7_検証結果.md) の #2）。
  - `[erro] embedded NATS pubsub is enabled but this replica has no cluster host; ...`（起動のときに 1 回。1 台の構成では PostgreSQL の pubsub を使う）
  - `[warn] coder will not check email_verified for OIDC logins`（起動のときに 1 回。`CODER_OIDC_IGNORE_EMAIL_VERIFIED=true` による、意図どおりの警告）
  - `[warn] coderd.userauth: allowing unverified oidc email ...`（サインインのたびに出る。同じ設定による）
  - `[erro] coderd: failed to query logs ... error writing to websocket`（ビルドのログを画面で見ている途中で、ブラウザがつながりを閉じたとき）

---

## 5. 手順 3: 動作を確認する

```sh
cd /docker/coder

# 1) 版とヘルスチェック（ホストの中から。127.0.0.1:7080 は DOCKER-USER を通らない）
curl -s http://127.0.0.1:7080/healthz; echo                          # OK
curl -s http://127.0.0.1:7080/api/v2/buildinfo | jq -r .version      # v2.39.7+...
docker compose ps                                                    # coder-coder-1 が Up
docker exec coder-database-1 psql -U username -d coder -Atc "select version, dirty from schema_migrations"   # 634|f のまま

# 2) 公開 URL
curl -s -o /dev/null -w '%{http_code}\n' https://coder.<公開ドメイン>/healthz      # 200
curl -s -o /dev/null -w '%{http_code} %{redirect_url}\n' \
  https://coder.<公開ドメイン>/api/v2/users/oidc/callback                          # 307 で login.microsoftonline.com へ

# 3) ファイアウォールが生きていること（コンテナの作り直しで DOCKER-USER の規則は消えない）
systemctl is-active coder-firewall.service
iptables -S DOCKER-USER | head

# 4) コンテナの中の道具と CLI（作業用ユーザー claude-operator のトークン）
docker exec coder-coder-1 sh -c 'cat /etc/alpine-release; terraform version | head -1; which wget tar'
#   3.25.0、Terraform v1.17.3、/usr/bin/wget と /bin/tar
O=$(cat secrets/coder-operator-token.txt)
docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder version
docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder templates list
docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder templates versions list hermes-agent | head -3
#   dify、docker、hermes-agent、n8n、personal-agent が出て、版の一覧が読めること（#33319 の後も template-admin で扱える）
```

ブラウザでの確認（運用者と）:

| # | 確認 | 期待 |
|---|---|---|
| 1 | `https://coder.<公開ドメイン>` に Entra ID でサインイン | ダッシュボードが開き、フッターの版が v2.39.7。v2.39.7 の通知が消える |
| 2 | `development` のワークスペースを **再起動** | 起動し、エージェントが Connected。エージェントの版が v2.39.7 |
| 3 | code-server を開く、ターミナルを開く | 開ける（`CODER_DERP_FORCE_WEBSOCKETS` の経路が動いている） |
| 4 | `dify` の「Dify」ボタン（`*.coder.<公開ドメイン>` のサブドメイン型のアプリ） | Dify に持ち主としてサインインした状態で開く |
| 5 | `n8n` の「n8n」ボタン | n8n が開く |
| 6 | `hermes` の「Hermes Dashboard」ボタン | ダッシュボードが開く（Hermes の OIDC のサインインを含む） |
| 7 | テンプレート `docker` で新しいワークスペースを作る（試験後に削除） | ビルドが成功する（同梱の Terraform 1.17.3 で動く） |
| 8 | VS Code（Remote SSH または Coder 拡張）から接続 | 接続できる。必要なら拡張と手元の `coder` CLI を更新する |

---

## 6. 手順 4: 後処理

1. 動いているワークスペース（`development`、`dify`、`hermes`、`n8n`、`personal-agent`）を順に再起動し、エージェントを v2.39.7 にする。`hermes` を再起動すると、イメージのタグ `latest` も読み直す（その時点の Hermes の最新版になる）。
2. 文書の版の記載を `v2.39.6` から `v2.39.7` に直す。
   - [coder-public_handoff.md](coder-public_handoff.md)（版の固定の 2 か所。本書へのリンク）
   - [reference/host/05-docker.md](../reference/host/05-docker.md)（Coder の版固定）
   - [coder構築手順書.md](coder構築手順書.md) の §15.4「定期作業」の表の「版の更新」の行（本書へのリンク）
   - 構成図 [images/coder-architecture.svg](images/coder-architecture.svg) の版
   - 過去の記録（各手順書の実行結果など）の `v2.39.6` は、その時点の事実なので直さない
3. `compose.override.yaml` と文書の変更をコミットする（コミットの前に `ops/render-secrets.sh check`）。
4. 問題なく 1 週間ほど運用できたら、`compose.override.yaml.bak.<ts>` を削除する。前回までの控え（`compose.override.yaml.bak.20261115-*`、`.bak.20261205-*`、`.bak.20261210-*`）もこのとき消してよい。DB のバックアップは、今回の `/docker/backup/coder/coder-<ts>.sql.gz` を次の版の更新まで残し、前回の `coder-20261210-064559.sql.gz` はこのとき消してよい。

---

## 7. 切り戻し

DB のスキーマは変わらないので、**イメージを v2.39.6 に戻すだけで元に戻る**。DB の復元は通常は不要。

```sh
cd /docker/coder

# A) 版を戻す
cp -p compose.override.yaml.bak.<ts> compose.override.yaml
grep -n 'image:' compose.override.yaml      # v2.39.6 であること

# B) v2.39.6 で起動し、§5 の 1)〜3) で確認する
docker compose up -d coder
docker exec coder-database-1 psql -U username -d coder -Atc "select version, dirty from schema_migrations"   # 634|f
```

- `schema_migrations` が `634|f` でないときだけ、手順 1 の DB のバックアップを復元する。バックアップ以降の変更（作成したワークスペース、ビルドの記録など）は失われる。

  ```sh
  cd /docker/coder
  docker compose stop coder
  docker exec coder-database-1 psql -U username -d postgres -c "DROP DATABASE coder WITH (FORCE)"
  docker exec coder-database-1 psql -U username -d postgres -c "CREATE DATABASE coder OWNER username"
  gunzip -c /docker/backup/coder/coder-<ts>.sql.gz | docker exec -i coder-database-1 psql -U username -d coder -v ON_ERROR_STOP=1 -q
  docker exec coder-database-1 psql -U username -d coder -Atc "select version, dirty from schema_migrations"   # 634|f
  docker compose up -d coder
  ```
- 切り戻した後、v2.39.7 で再起動したワークスペースは、次の再起動でエージェントが v2.39.6 に戻る。

---

## 8. 次の版の更新

- **2.39 系の新しいパッチ**：同じ手順で上げる。§1.2 の表に、その版のリリースノートの変更を足して確かめる。パッチには DB のマイグレーションが入らないので、戻し方も同じ。
- **2.40（ESR）**：DB のマイグレーションがあり、戻すには DB の復元が要る。v2.39.1 から v2.40.0 への手順書（中止。[coderアップデート手順書_v2.39.1-v2.40.0_中止.md](coderアップデート手順書_v2.39.1-v2.40.0_中止.md)）を参考に、上げる元をその時点の 2.39 系の最新、上げる先をその時点の 2.40 系の最新のパッチ（2026-12-18 の時点で v2.40.2）にして、新しく手順書を作る。2.39 のサポートが終わる前（2.41 が出てから 1 か月ほど）に行う。
