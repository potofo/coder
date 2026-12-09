# Coder アップデート手順書（v2.39.1 → v2.39.6）

`<自宅サーバー>` の Docker（docker compose）で動かしている Coder を、v2.39.1 から同じ 2.39 系の最新のパッチ v2.39.6 に上げる手順。

| 項目 | 内容 |
|---|---|
| 対象 | `/docker/coder` のコンテナ `coder-coder-1`（`coder-database-1` の `postgres:17` は変えない） |
| 版 | `ghcr.io/coder/coder:v2.39.1` → `ghcr.io/coder/coder:v2.39.6` |
| チャネル | v2.39.6 は **Stable**（2026-12-08 から）。GitHub の「Latest」もこの版 |
| 変更するファイル | `compose.override.yaml` の `image:` の 1 行だけ |
| 停止時間 | 1 分ほど（コンテナの作り直しだけ。DB のマイグレーションはない） |
| 戻し方 | **イメージを v2.39.1 に戻すだけ**（DB のスキーマが変わらないため）。念のため DB のバックアップも取る |

参照した資料:

- [v2.39.6 のリリースノート](https://github.com/coder/coder/releases/tag/v2.39.6)（v2.39.2、v2.39.4、v2.39.5 も同じ場所。v2.39.3 のリリースは無い）
- [Upgrade](https://coder.com/docs/install/operate/upgrade)
- [リリースとサポートの方針](https://coder.com/docs/reference/releases)
- 2.40（ESR）への更新の手順書（中止）：[coderアップデート手順書_v2.39.1-v2.40.0_中止.md](coderアップデート手順書_v2.39.1-v2.40.0_中止.md)。2.40 の変更点と、DB の復元の方法の参考

---

## 1. v2.39.2 から v2.39.6 の変更点とこの環境への影響

### 1.1 DB のマイグレーション

**ない。** v2.39.1 と v2.39.6 の間で `coderd/database/migrations` に変更がない（2026-12-10 に、このリポジトリの 2 つのタグの差分で確かめた）。リリースの方針でも、DB のスキーマを変える修正はパッチに入れず、次のマイナー版に回すとされている。いまの DB は `schema_migrations` の版が `634`、`dirty` が `f`。

### 1.2 変更とこの環境への影響

| 版 | 変更 | この環境への影響 |
|---|---|---|
| v2.39.2 | 同梱の Terraform を 1.17.2 に更新 | なし。テンプレートの再 push は不要 |
| v2.39.5 | トンネル（`coder server` の組み込みトンネル）で最初のユーザーを作るときにセットアップのトークンを求める。最初のユーザーを作る要求は 1 つだけ通す | なし。トンネルは使っておらず、ユーザーは作成済み |
| v2.39.5 | SSH のホスト名の接頭辞（`CODER_SSH_HOSTNAME_PREFIX`）に `*` や `?` を拒否 | なし。設定していない |
| v2.39.5 | ID で範囲を絞った API キーで、一覧の API が 500 を返す不具合を修正。プロビジョナーの待ち行列の扱いの改善。テンプレートのパラメーターの集計の高速化 | なし（改善のみ） |
| v2.39.6 | **ワークスペースのアプリに Coder のセッショントークンを渡さなくなった**（`Coder-Session-Token` ヘッダーと `coder_session_token` クエリを転送しない、#31633） | なし。Dify（SSO モジュールは Coder のトークンを使わない）、code-server、Hermes のダッシュボード（Hermes 自身の OIDC で認証する）のどれも、Coder のトークンを使っていない。2.40 の破壊的変更と同じもので、この版で先に入る |
| v2.39.6 | 外部アプリの URL の `$SESSION_TOKEN` を渡してよい送り先の判定を厳しくした（ダッシュボード、#32760） | なし。テンプレートのアプリの URL に `$SESSION_TOKEN` を使っていない |
| v2.39.6 | デプロイメントの SSH の設定（`CODER_SSH_CONFIG_OPTIONS`）を、取り除かずに警告を出す形にした。受け付けない値があると `coder server` が起動しない（#33150） | なし。設定していない |
| v2.39.6 | 同梱の Terraform をリポジトリのチェックサムで確かめる。Go を 1.26.11 に更新。ダッシュボードの API の要求のパスをエンコードする | なし（修正のみ） |

### 1.3 その他

- ワークスペースのエージェントは、**ワークスペースを再起動したときに** v2.39.6 になる。再起動しなくても v2.39.1 のエージェントのまま動く。
- v2.39.1 は、同じ系統に新しいパッチが出た時点でサポートの対象から外れている（パッチは最新のものだけがサポートされる）。v2.39.6 にはセキュリティの修正が入っている。
- 2.39 は、2.41 が出ると Security Support に下がり、その 1 か月後にサポートが終わる（1 月の版は出ないこともある）。長く使うなら、その前に 2.40（ESR、2027-12 ごろまでサポート）に上げる。

---

## 2. 実施前に決めること

| # | 決めること | 推奨 |
|---|---|---|
| U1 | 実施日時 | 利用の少ない時間帯。利用者に 1 分ほど止まることを伝える |
| U2 | 上げる版 | `v2.39.6`。実施日に v2.39.x の新しいパッチが出ていれば、その最新版を使い、本書の `v2.39.6` を読み替える（§1.2 の表に、その版の変更を足して確かめる） |
| U3 | 動いているワークスペースの扱い | 作業後に各自（または管理者）が再起動する。止めずに作業してよい |
| U4 | 未コミットの変更 | 実施の前にコミットしておく（手順 1 の 1) で `git status --short` が空であることを確かめるため） |
| U5 | 作業用ユーザーのトークンの期限 | `claude-operator` のトークンは 2026-12-21 に切れる。実施がそれより後なら、先に作り直す（[coder-public_handoff.md](coder-public_handoff.md) §8.4）。手順 3 の 4) で使う |

---

## 3. 手順 1: 事前の確認とバックアップ

```sh
cd /docker/coder
ts=$(date +%Y%m%d-%H%M%S); echo $ts      # 以後の手順でも同じ ts を使う
mkdir -p /docker/backup/coder

# 1) 現況（記録用）
curl -s http://127.0.0.1:7080/api/v2/buildinfo | jq -r .version     # v2.39.1+6e6ab22
docker compose ps
docker exec coder-database-1 psql -U username -d coder -Atc "select version, dirty from schema_migrations"   # 634|f
git status --short                         # 何も出ないこと（U4。compose.override.yaml を書き換える前の状態を、コミットで残しておく）

# 2) 新しいイメージがあること（取得は手順 2 で行う）
docker manifest inspect ghcr.io/coder/coder:v2.39.6 >/dev/null && echo OK

# 3) 設定ファイル
cp -p compose.override.yaml compose.override.yaml.bak.$ts

# 4) データベース（マイグレーションは無いが、念のため取る）
docker exec coder-database-1 pg_dump -U username coder | gzip > /docker/backup/coder/coder-$ts.sql.gz
chmod 600 /docker/backup/coder/coder-$ts.sql.gz
gunzip -t /docker/backup/coder/coder-$ts.sql.gz && ls -la /docker/backup/coder/coder-$ts.sql.gz

# 5) 起動を止める設定が無いこと（§1.2。何も出ないこと）
docker exec coder-coder-1 env | grep -E 'SSH_CONFIG_OPTIONS|SSH_HOSTNAME_PREFIX'
```

---

## 4. 手順 2: 版を書き換えて起動する

```sh
cd /docker/coder

# 1) 版を書き換える
sed -i 's|ghcr.io/coder/coder:v2.39.1|ghcr.io/coder/coder:v2.39.6|' compose.override.yaml
grep -n 'image:' compose.override.yaml      # ghcr.io/coder/coder:v2.39.6 であること
docker compose config --images             # coder が v2.39.6、database が postgres:17 であること

# 2) 先にイメージを取得する（停止時間を短くするため）
docker compose pull coder

# 3) coder だけ作り直す（database はそのまま）
docker compose up -d coder

# 4) 起動を待つ（1 分ほど。Ctrl-C でログの表示だけ止める）
docker compose logs -f --since 5m coder | grep -E --line-buffered \
  'migration|Started HTTP listener|View the Web UI|error|fatal|warn.*ssh'
#   "Started HTTP listener" と "View the Web UI" が出れば起動完了
#   マイグレーションの行は出ないか、適用するものが無い旨だけが出る
```

- 5 分を超えても起動しないとき、またはコンテナが再起動を繰り返すときは、§7 の切り戻しを行う。

---

## 5. 手順 3: 動作を確認する

```sh
cd /docker/coder

# 1) 版とヘルスチェック（ホストの中から。127.0.0.1:7080 は DOCKER-USER を通らない）
curl -s http://127.0.0.1:7080/healthz; echo                          # OK
curl -s http://127.0.0.1:7080/api/v2/buildinfo | jq -r .version      # v2.39.6+...
docker compose ps                                                    # coder-coder-1 が Up
docker exec coder-database-1 psql -U username -d coder -Atc "select version, dirty from schema_migrations"   # 634|f のまま

# 2) 公開 URL
curl -s -o /dev/null -w '%{http_code}\n' https://coder.<公開ドメイン>/healthz      # 200
curl -s -o /dev/null -w '%{http_code} %{redirect_url}\n' \
  https://coder.<公開ドメイン>/api/v2/users/oidc/callback                          # 307 で login.microsoftonline.com へ

# 3) ファイアウォールが生きていること（コンテナの作り直しで DOCKER-USER の規則は消えない）
systemctl is-active coder-firewall.service
iptables -S DOCKER-USER | head

# 4) CLI（コンテナの中。作業用ユーザー claude-operator のトークン）
O=$(cat secrets/coder-operator-token.txt)
docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder version
docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder templates list
```

ブラウザでの確認（運用者と）:

| # | 確認 | 期待 |
|---|---|---|
| 1 | `https://coder.<公開ドメイン>` に Entra ID でサインイン | ダッシュボードが開き、フッターの版が v2.39.6 |
| 2 | `development` のワークスペースを **再起動** | 起動し、エージェントが Connected。エージェントの版が v2.39.6 |
| 3 | code-server を開く、ターミナルを開く | 開ける（`CODER_DERP_FORCE_WEBSOCKETS` の経路が動いている） |
| 4 | `dify-p3` の「Dify」ボタン（`*.coder.<公開ドメイン>` のサブドメイン型のアプリ） | Dify に持ち主としてサインインした状態で開く（#31633 の後も、SSO が動いている） |
| 5 | `hermes` の「Hermes Dashboard」ボタン | ダッシュボードが開く（Hermes の OIDC のサインインを含む） |
| 6 | テンプレート `docker` で新しいワークスペースを作る（試験後に削除） | ビルドが成功する（同梱の Terraform 1.17.2 で動く） |
| 7 | VS Code（Remote SSH または Coder 拡張）から接続 | 接続できる。必要なら拡張と手元の `coder` CLI を更新する |

---

## 6. 手順 4: 後処理

1. 動いているワークスペース（`development`、`dify-p2`、`dify-p3`、`hermes`、`personal-agent` など）を順に再起動し、エージェントを v2.39.6 にする。
2. 文書の版の記載を `v2.39.1` から `v2.39.6` に直す。
   - [coder-public_handoff.md](coder-public_handoff.md)（版の固定）
   - [reference/host/05-docker.md](../reference/host/05-docker.md)（Coder の版固定）
   - [coder構築手順書.md](coder構築手順書.md) の §15.4「定期作業」の表の「版の更新」の行に本書へのリンクを足す
3. `compose.override.yaml` と文書の変更をコミットする（コミットの前に `ops/render-secrets.sh check`）。
4. 問題なく 1 週間ほど運用できたら、`compose.override.yaml.bak.<ts>` を削除する。DB のバックアップ `/docker/backup/coder/coder-<ts>.sql.gz` は次の版の更新まで残す。

---

## 7. 切り戻し

DB のスキーマは変わらないので、**イメージを v2.39.1 に戻すだけで元に戻る**。DB の復元は通常は不要。

```sh
cd /docker/coder

# A) 版を戻す
cp -p compose.override.yaml.bak.<ts> compose.override.yaml
grep -n 'image:' compose.override.yaml      # v2.39.1 であること

# B) v2.39.1 で起動し、§5 の 1)〜3) で確認する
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
- 切り戻した後、v2.39.6 で再起動したワークスペースは、次の再起動でエージェントが v2.39.1 に戻る。

---

## 8. 次の版の更新

- **2.39 系の新しいパッチ**：同じ手順で上げる。§1.2 の表に、その版のリリースノートの変更を足して確かめる。パッチには DB のマイグレーションが入らないので、戻し方も同じ。
- **2.40（ESR）**：DB のマイグレーションがあり、戻すには DB の復元が要る。v2.39.1 から v2.40.0 への手順書は中止した（[coderアップデート手順書_v2.39.1-v2.40.0_中止.md](coderアップデート手順書_v2.39.1-v2.40.0_中止.md)）。2.40 に上げるときは、それを参考に、上げる元を v2.39.6（またはその時点の 2.39 系の最新）、上げる先をその時点の 2.40 系の最新のパッチにして、新しく手順書を作る。2.39 のサポートが終わる前（2.41 が出てから 1 か月ほど）に行う。
