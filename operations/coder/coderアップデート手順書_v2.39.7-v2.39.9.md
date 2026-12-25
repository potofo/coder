# Coder アップデート手順書（v2.39.7 → v2.39.9）

`<自宅サーバー>` の Docker（docker compose）で動かしている Coder を、v2.39.7 から同じ 2.39 系の最新のパッチ v2.39.9 に上げる手順。v2.39.8 を飛ばして v2.39.9 に直接上げる（パッチは同じ系統の中で飛ばしてよい）。前回の更新（[coderアップデート手順書_v2.39.6-v2.39.7.md](coderアップデート手順書_v2.39.6-v2.39.7.md)。ドライランの指摘を反映した版）と同じ手順で、版と確かめる変更点が違う。**v2.39.8 には破壊的変更が 9 つある**（§1.2）。

| 項目 | 内容 |
|---|---|
| 対象 | `/docker/coder` のコンテナ `coder-coder-1`（`coder-database-1` の `postgres:17` は変えない） |
| 版 | `ghcr.io/coder/coder:v2.39.7` → `ghcr.io/coder/coder:v2.39.9` |
| チャネル | v2.39.9 は **Stable**（2026-12-23 から）。v2.39.8 は 2026-12-22 に Stable になり、翌日の v2.39.9 で置き換わった |
| 変更するファイル | `compose.override.yaml` の `image:` の 1 行だけ |
| 停止時間 | 1 分ほど（コンテナの作り直しだけ。前回は約 2 秒。DB のマイグレーションはない） |
| 戻し方 | **イメージを v2.39.7 に戻すだけ**（DB のスキーマが変わらないため）。念のため DB のバックアップも取る |

参照した資料:

- [v2.39.8 のリリースノート](https://github.com/coder/coder/releases/tag/v2.39.8)（2026-12-22 公開。破壊的変更 9 つと修正）
- [v2.39.9 のリリースノート](https://github.com/coder/coder/releases/tag/v2.39.9)（2026-12-23 公開。修正 1 つ）
- [Upgrade](https://coder.com/docs/install/operate/upgrade)、[リリースとサポートの方針](https://coder.com/docs/reference/releases)
- 前回の更新の [実行結果](coderアップデート手順書_v2.39.6-v2.39.7_実行結果.md)
- 本書のドライランの [検証結果](coderアップデート手順書_v2.39.7-v2.39.9_検証結果.md)（2026-12-26。指摘は本書に反映済み）
- 別のオリジンからの要求の判定の実装：このリポジトリの v2.39.8 の `coderd/workspaceapps/proxy.go`（`allowAppRequestOrigin`、#33978 のバックポート `592e848ce5`）

---

## 1. v2.39.8 と v2.39.9 の変更点とこの環境への影響（2026-12-26 に確かめた）

### 1.1 DB のマイグレーション

**ない。** v2.39.7 と v2.39.9 の間で `coderd/database/migrations` に変更がない（このリポジトリに取得した 2 つのタグの差分で確かめた）。いまの DB は `schema_migrations` の版が `634`、`dirty` が `f`。

### 1.2 v2.39.8 の破壊的変更とこの環境への影響

| 変更 | この環境への影響 |
|---|---|
| **非公開のワークスペースのアプリが、別のオリジンからの要求を拒否する**（#33978）。WebSocket、フォームの POST、単純な POST が別のオリジンから来ると 403 | **影響は無い見込み。ただし、ブラウザでの確認で必ず確かめる**（§1.3、手順 3 の表の 3 から 6） |
| ワークスペースのビルドの状態（`coder state pull`、`GET /api/v2/workspacebuilds/{id}/state`）を読むには、ワークスペースへの接続の権限が要る（#33892）。Template Admin がほかの人のワークスペースの状態を読むと 403 | なし。運用の手順とスクリプトで `coder state pull` を使っていない（`ops/`、`operations/`、`templates-backup/` を探して確かめた）。`claude-operator`（Template Admin）は、もともとほかの人のワークスペースを止められない |
| ワークスペースとテンプレートの ACL の更新で、ID を正規の形で扱う（#33891） | なし。ACL を API や Terraform で設定していない |
| Owner を消せるのは Owner だけ（#33889） | なし。Owner は運用者だけで、消す予定はない |
| フレームの中の Web ターミナルは `?command=` を無視する（#33435） | なし。ターミナルをフレームに埋め込んでいない |
| AI Gateway が API キーのスコープを確かめる（#33845）、AI Gateway のプロキシが要求の行き先を確かめる（#33538）、AI Gateway のプロキシが IPv6 の `::` を拒否する（#33836、Enterprise） | なし。AI Gateway を設定していない（`coder-coder-1` に関係する環境変数が無い） |
| ワークスペースのエージェントの応答は 32 MiB まで（#30183） | なし。影響を受けるのは Coder のチャットのツールで、使っていない |

v2.39.8 のそのほかの修正：Go 1.26.12、websocket のライブラリの更新（リダイレクトのダウングレードの修正を含む）、SSH のホスト名の確かめ、ワークスペースのクォータの処理、サブエージェントの削除の確かめなど。どれも修正のみ。v2.39.9 の修正は、公開の MCP クライアントの `client_id` を本文で送ること（#34101）だけで、Coder の MCP サーバーの OAuth2 は使っていない。

### 1.3 別のオリジンからの要求の拒否（#33978）の詳しい判断

実装（`allowAppRequestOrigin`）では、次の要求は**通る**。

- `public` のアプリへの要求（この環境のアプリはどれも owner 限定なので、対象外）
- `GET`、`HEAD`、`OPTIONS`（WebSocket のハンドシェイクを除く）
- `Sec-Fetch-Site: same-origin` の要求（ブラウザが HTTPS で同じオリジンに送るもの）
- `Origin` の無い要求（CLI、IDE の拡張、サーバーからの要求）
- `Origin` の host が、要求の host（`X-Forwarded-Host` を信頼する設定なら、その値）と同じもの
- パス型のアプリ（`https://coder.<公開ドメイン>/@<owner>/<ws>/apps/<slug>`）では、`Origin` が Coder のアクセス URL の host と同じもの
- サブドメイン型のアプリ（`*.coder.<公開ドメイン>`）では、`Origin` が同じ持ち主のほかのサブドメイン型のアプリのもの

拒否されるのは、**別のサイトのページから、非公開のアプリに POST や WebSocket を送ったとき**だけ。この環境のワークスペースのアプリは 7 つで、**すべて共有の水準が `owner`（非公開。#33978 の対象）**。サブドメイン型は `dify/dify` と `n8n/n8n`、ほか（`development/code-server`、`hermes/dashboard`、`hermes/code-server`、`hermes/tmux`、`personal-agent/personal-agent`）はパス型（2026-12-26 に確かめた）。アプリごとの判断:

| アプリ | 型 | 判断 |
|---|---|---|
| Dify（`dify--dify--<owner>.coder.<公開ドメイン>`） | サブドメイン | Dify の画面と API は同じ host（`CONSOLE_API_URL` もこの host にしてある）。SSO は「Dify」ボタンのリンク（GET）。Microsoft のプラグインの OAuth の戻りは GET。**影響なし** |
| n8n（`n8n--n8n--<owner>.coder.<公開ドメイン>`） | サブドメイン | 画面、API、push の WebSocket は同じ host。Microsoft の OAuth の戻りは GET。外のサービスからの Webhook は、もともと Coder のサインインを通れないので使っていない。**影響なし** |
| Hermes Webapp（`/@<owner>/hermes.main/apps/dashboard/`） | パス | 画面と API は Coder と同じ host。Hermes の OIDC の戻りは GET（Hermes は `form_post` を使わない。v1.1.1 のイメージで確かめた）で、`/hermes-oidc` は前段の nginx が受けて 302 で振り分ける。**影響なし** |
| personal-agent（`/@<owner>/personal-agent/apps/personal-agent/`） | パス | 画面は Coder と同じ host。**影響なし** |
| code-server、tmux、Web ターミナル | パスまたは Coder の画面 | 同じ host からの WebSocket。**影響なし** |

- 前段（CloudFront、Lightsail の nginx）が `Host` を書き換えていても、ブラウザは同じオリジンの要求に `Sec-Fetch-Site: same-origin` を付けるので通る。
- 万一、使い方のどこかで 403（「This app accepts this request only from its own pages ...」）が出たら、まずその要求がどこから来ているかを確かめる。サーバー全体で前の動きに戻す `--dangerous-allow-cross-origin-app-requests`（`CODER_DANGEROUS_ALLOW_CROSS_ORIGIN_APP_REQUESTS`）があるが、守りが弱くなるので、使う前に運用者と決める。
- ワークスペースのプロキシ（Enterprise）は使っていないので、「コントロールプレーンを先に上げる」の注意は当たらない。

### 1.4 その他

- ワークスペースのエージェントは、**ワークスペースを再起動したときに** v2.39.9 になる。再起動しなくても v2.39.7 のエージェントのまま動く。
- v2.39.7 は、新しいパッチが出た時点でサポートの対象から外れている。
- 2.39 は、2.41 が出ると Security Support に下がり、その 1 か月後にサポートが終わる。長く使うなら、その前に 2.40（ESR）に上げる（§8）。

---

## 2. 実施前に決めること

| # | 決めること | 推奨 |
|---|---|---|
| U1 | 実施日時 | 利用の少ない時間帯。利用者に 1 分ほど止まることを伝える |
| U2 | 上げる版 | `v2.39.9`。実施日に v2.39.x の新しいパッチが出ていれば、その最新版を使い、本書の `v2.39.9` を読み替える（§1.2 の表に、その版の変更を足して確かめる） |
| U3 | 動いているワークスペースの扱い | 作業後に各自（または管理者）が再起動する。止めずに作業してよい |
| U4 | 未コミットの変更 | 実施の前にコミットしておく（手順 1 の 1) で `git status --short` が空であることを確かめるため）。2026-12-26 に `gh auth login` と `gh auth setup-git` でプッシュできるようになった |
| U5 | 作業用ユーザーのトークンの期限 | `claude-operator-20261218` の期限は 2027-01-17（[coder-public_handoff.md](coder-public_handoff.md) §8.4）。実施がそれより後なら、先に作り直す |
| U7 | **ghcr.io の認証情報** | このサーバーの Docker に保存されている `ghcr.io` の認証情報（`/root/.docker/config.json`）が無効で、`docker manifest inspect` と `docker pull` が `denied` になる（2026-12-26 に確かめた。認証情報なしなら通る）。`ghcr.io/coder/coder` は公開のイメージなので、**実施の前に運用者が `docker logout ghcr.io` で消すか、有効なトークンで `docker login ghcr.io` し直す**。このサーバーでは VoxShelf の非公開のイメージ（`ghcr.io/potofo/voxshelf-*`）も ghcr.io から取得しているので、**ログアウトではなく、`read:packages` のトークンで `docker login ghcr.io` し直すのを勧める**。済ませられないときは、手順 1 の 2) と手順 2 の 2) を、認証情報の無い一時の設定で行う（各手順の注記。[検証結果](coderアップデート手順書_v2.39.7-v2.39.9_検証結果.md) の #1） |
| U6 | 画面の確認の時間 | 手順 3 の表の 3 から 6（アプリの中の保存と会話）は、§1.3 の確認なので省かない。運用者と 15 分ほど |

---

## 3. 手順 1: 事前の確認とバックアップ

```sh
cd /docker/coder
ts=$(date +%Y%m%d-%H%M%S); echo $ts      # 以後の手順でも同じ ts を使う
mkdir -p /docker/backup/coder

# 1) 現況（記録用）
curl -s http://127.0.0.1:7080/api/v2/buildinfo | jq -r .version     # v2.39.7+10ead11
docker compose ps
docker exec coder-database-1 psql -U username -d coder -Atc "select version, dirty from schema_migrations"   # 634|f
git status --short                         # 何も出ないこと（U4）

# 2) 新しいイメージがあること（取得は手順 2 で行う）。denied になるときは U7
docker manifest inspect ghcr.io/coder/coder:v2.39.9 >/dev/null && echo OK
#   U7 を済ませられないときの代わり（認証情報の無い一時の設定。運用者の設定は変えない）
#   G=$(mktemp -d); DOCKER_CONFIG=$G docker manifest inspect ghcr.io/coder/coder:v2.39.9 >/dev/null && echo OK

# 3) 設定ファイル
cp -p compose.override.yaml compose.override.yaml.bak.$ts

# 4) データベース（マイグレーションは無いが、念のため取る）
docker exec coder-database-1 pg_dump -U username coder | gzip > /docker/backup/coder/coder-$ts.sql.gz
chmod 600 /docker/backup/coder/coder-$ts.sql.gz
gunzip -t /docker/backup/coder/coder-$ts.sql.gz && ls -la /docker/backup/coder/coder-$ts.sql.gz

# 5) 起動を止める設定が無いこと（v2.39.6 の更新の §1.2。何も出ないこと）
docker exec coder-coder-1 env | grep -E 'SSH_CONFIG_OPTIONS|SSH_HOSTNAME_PREFIX'
```

---

## 4. 手順 2: 版を書き換えて起動する

```sh
cd /docker/coder

# 1) 版を書き換える
sed -i 's|ghcr.io/coder/coder:v2.39.7|ghcr.io/coder/coder:v2.39.9|' compose.override.yaml
grep -n 'image:' compose.override.yaml      # ghcr.io/coder/coder:v2.39.9 であること
docker compose config --images             # coder が v2.39.9、database が postgres:17 であること

# 2) 先にイメージを取得する（停止時間を短くするため）
docker compose pull coder
#   U7 を済ませられないときは、上の行の代わりに次を実行する（3) の up -d は、ローカルにあるイメージを使い、取得しに行かない）
#   DOCKER_CONFIG=$G docker pull ghcr.io/coder/coder:v2.39.9; rmdir $G
docker image inspect ghcr.io/coder/coder:v2.39.9 --format '{{.Id}}'   # ローカルにあること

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
- 次の行は v2.39.7 でも出ていたもので、問題ではない（[v2.39.7 の更新の実行結果](coderアップデート手順書_v2.39.6-v2.39.7_実行結果.md) の §2.2、[その検証結果](coderアップデート手順書_v2.39.6-v2.39.7_検証結果.md) の #2）。
  - `[erro] embedded NATS pubsub is enabled but this replica has no cluster host; ...`（起動のときに 1 回。1 台の構成では PostgreSQL の pubsub を使う）
  - `[warn] coder will not check email_verified for OIDC logins`（起動のときに 1 回。`CODER_OIDC_IGNORE_EMAIL_VERIFIED=true` による、意図どおりの警告）
  - `[warn] coderd.userauth: allowing unverified oidc email ...`（サインインのたびに出る。同じ設定による）
  - `[erro] coderd: failed to query logs ... error writing to websocket`（ビルドのログを画面で見ている途中で、ブラウザがつながりを閉じたとき）
- 別のオリジンからの要求を拒否したときは、`[debu]` の `refused cross-origin request to workspace app` が出る（既定のログの水準では出ない）。手順 3 の画面の確認で 403 が出たときは §1.3 を見る。

---

## 5. 手順 3: 動作を確認する

```sh
cd /docker/coder

# 1) 版とヘルスチェック（ホストの中から。127.0.0.1:7080 は DOCKER-USER を通らない）
curl -s http://127.0.0.1:7080/healthz; echo                          # OK
curl -s http://127.0.0.1:7080/api/v2/buildinfo | jq -r .version      # v2.39.9+...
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
#   3.25.0、Terraform v1.17.3（v2.39.8 と v2.39.9 では変わらない見込み。変わっていたら記録する）、/usr/bin/wget と /bin/tar
O=$(cat secrets/coder-operator-token.txt)
docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder version
docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder templates list
docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder templates versions list hermes-agent | head -3
#   dify、docker、hermes-agent、n8n、personal-agent が出て、版の一覧が読めること（#33319 の後も template-admin で扱える）
```

ブラウザでの確認（運用者と）:

| # | 確認 | 期待 |
|---|---|---|
| 1 | `https://coder.<公開ドメイン>` に Entra ID でサインイン | ダッシュボードが開き、フッターの版が v2.39.9。v2.39.9 の通知が消える |
| 2 | `development` のワークスペースを **再起動** | 起動し、エージェントが Connected。エージェントの版が v2.39.9 |
| 3 | code-server を開いてファイルを保存する。Web ターミナルを開く | 開けて、保存できる（WebSocket。`CODER_DERP_FORCE_WEBSOCKETS` の経路が動いている） |
| 4 | `dify` の「Dify」ボタン（`*.coder.<公開ドメイン>` のサブドメイン型のアプリ）。チャットフロー「Outlook メール確認」を開いて実行する | Dify に持ち主としてサインインした状態で開き、実行できる（アプリの中の POST。#33978 の後も同じオリジンの要求は通る） |
| 5 | `n8n` の「n8n」ボタン。ワークフローを 1 つ開いて保存する | 開いて保存でき、画面の右上が接続中のまま（POST と、n8n の push の WebSocket） |
| 6 | `hermes` の「Hermes Webapp」ボタン（パス型のアプリ）。短い会話をする | Hermes の OIDC のサインインの後に会話でき、応答が返る（サインインの戻りは GET なので #33978 に当たらない） |
| 7 | テンプレート `docker` で新しいワークスペースを作る（試験後に削除） | ビルドが成功する（同梱の Terraform 1.17.3 で動く） |
| 8 | VS Code（Remote SSH または Coder 拡張）から接続 | 接続できる。必要なら拡張と手元の `coder` CLI を更新する |

---

## 6. 手順 4: 後処理

1. 動いているワークスペース（`development`、`dify`、`hermes`、`n8n`、`personal-agent`）を順に再起動し、エージェントを v2.39.9 にする。`hermes` を再起動すると、イメージのタグ `latest` も読み直す（その時点の Hermes の最新版になる）。
2. 文書の版の記載を `v2.39.7` から `v2.39.9` に直す。
   - [coder-public_handoff.md](coder-public_handoff.md)（版の固定の 2 か所。本書へのリンク）
   - [reference/host/05-docker.md](../reference/host/05-docker.md)（Coder の版固定）
   - [coder構築手順書.md](coder構築手順書.md) の §15.4「定期作業」の表の「版の更新」の行（本書へのリンク）
   - 構成図 [images/coder-architecture.svg](images/coder-architecture.svg) の版
   - 過去の記録（各手順書の実行結果など）の `v2.39.7` は、その時点の事実なので直さない
3. `compose.override.yaml` と文書の変更をコミットする（コミットの前に `ops/render-secrets.sh check`）。
4. 問題なく 1 週間ほど運用できたら、`compose.override.yaml.bak.<ts>` と前回までの控え（`compose.override.yaml.bak.2026*`）を削除する。DB のバックアップは、今回の `/docker/backup/coder/coder-<ts>.sql.gz` を次の版の更新まで残し、それより前のもの（`coder-20261115-*`、`coder-20261210-*`、`coder-20261218-*`）はこのとき消してよい。

---

## 7. 切り戻し

DB のスキーマは変わらないので、**イメージを v2.39.7 に戻すだけで元に戻る**。DB の復元は通常は不要。

```sh
cd /docker/coder

# A) 版を戻す
cp -p compose.override.yaml.bak.<ts> compose.override.yaml
grep -n 'image:' compose.override.yaml      # v2.39.7 であること

# B) v2.39.7 で起動し、§5 の 1)〜3) で確認する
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
- §1.3 の拒否だけが問題のとき（403 が出る使い方があり、すぐには直せないとき）は、切り戻す代わりに、`compose.override.yaml` の `environment` に `CODER_DANGEROUS_ALLOW_CROSS_ORIGIN_APP_REQUESTS: "true"` を足して `docker compose up -d coder` する方法もある。守りが弱くなるので、運用者と決めてから、一時的に使う。
- 切り戻した後、v2.39.9 で再起動したワークスペースは、次の再起動でエージェントが v2.39.7 に戻る。

---

## 8. 次の版の更新

- **2.39 系の新しいパッチ**：同じ手順で上げる。§1.2 の表に、その版のリリースノートの変更を足して確かめる。パッチには DB のマイグレーションが入らないので、戻し方も同じ。v2.39.8 のように、パッチでも破壊的変更が入ることがあるので、「BREAKING CHANGES」の節は必ず読む。
- **2.40（ESR）**：DB のマイグレーションがあり、戻すには DB の復元が要る。v2.39.1 から v2.40.0 への手順書（中止。[coderアップデート手順書_v2.39.1-v2.40.0_中止.md](coderアップデート手順書_v2.39.1-v2.40.0_中止.md)）を参考に、上げる元をその時点の 2.39 系の最新、上げる先をその時点の 2.40 系の最新のパッチにして、新しく手順書を作る。2.39 のサポートが終わる前（2.41 が出てから 1 か月ほど）に行う。
