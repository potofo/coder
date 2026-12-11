# Hermes Agent テンプレート Web の移行手順書（Web Dashboard → gateway の Webapp）

Coder のテンプレート `hermes-agent` で、ブラウザから開く Hermes の画面を、非推奨になった **Web Dashboard**（`hermes dashboard`）から、gateway が配信する **Webapp**（`hermes webapp`）に切り替える手順。

| 項目 | 内容 |
|---|---|
| きっかけ | ダッシュボードの上部に「The Web Dashboard is deprecated: the gateway's Webapp (`hermes webapp`) and Hermes Desktop replace it. See what a move would do with `hermes gateway migrate --backends --apply --dry-run`.」と出る（Hermes Agent v1.0.0、2026-12-10） |
| 対象 | テンプレート `hermes-agent`（Active の版 `readme-subscriptions`）と、そのワークスペース（`potofo/hermes`） |
| マスタ | 運用者の PC（`do_push_coder.ps1` で push）。このリポジトリの [`templates-backup/hermes-agent/`](../../../templates-backup/hermes-agent/) はバックアップ |
| 変えるもの | テンプレートの `main.tf`（コンテナの環境変数、起動時の初期化スクリプト、アプリの表示名）と `README.md` |
| 変えないもの | Coder のアプリの URL（`/@<owner>/<ws>.main/apps/dashboard`）、中継（`dashboard-proxy.py`、`127.0.0.1:9120`）、OIDC の設定（Entra のアプリ登録、リダイレクト URI）、前段の nginx（`/hermes-oidc/auth/callback` の振り分け）、データ（`/opt/data`） |
| 止まる時間 | ワークスペースの Update（コンテナの作り直し）の間。LINE などの gateway も止まる |

---

## 1. 事前に理解しておくこと

### 1.1 Webapp とは

- Webapp は、Hermes Desktop の画面をブラウザで使うもの。**gateway 自身が、自分の HTTP の待ち受けで配信する。** Web Dashboard は、gateway とは別のプロセス（`hermes dashboard`）だった。
- 中身は、Web Dashboard と同じ Web サーバーのアプリ（`hermes_cli.web_server`）を、gateway の待ち受けに載せたもの（`gateway/run_api.py`）。そのため、次のものはそのまま使える（v1.0.0 のソースで確認）。
  - サインイン（`dashboard_auth` のプラグイン。Entra の OIDC は `HERMES_DASHBOARD_OIDC_*` の環境変数で設定する `self-hosted` のプロバイダー）
  - サインインの経路（`/auth/...`）
  - 状態の API（`/api/status`。Coder のアプリのヘルスチェックが使う）
  - `X-Forwarded-Prefix` の扱い（中継が付ける、Coder のパスの接頭辞）
- 設定は `config.yaml` の `webapp:` の 4 つだけ（`gateway/webapp_listener.py`）。

  | キー | 既定 | 内容 |
  |---|---|---|
  | `webapp.enabled` | `false` | `true` で gateway が Webapp を配信する |
  | `webapp.host` | `127.0.0.1` | 待ち受けのアドレス。ループバックならサインインは不要（ただし `public_url` があればサインインが要る） |
  | `webapp.port` | `9120` | 待ち受けのポート |
  | `webapp.public_url` | `""` | リバースプロキシ経由で公開するときの URL。OAuth のリダイレクト先になり、ループバックでもサインインが必須になる。**`dashboard.public_url`（`HERMES_DASHBOARD_PUBLIC_URL`）は Webapp には効かない** |

- Webapp の画面の部品（`/opt/hermes/apps/desktop/dist-webapp`）は、イメージに作成済みで入っている。

### 1.2 移行ツールの判断（2026-12-10、`potofo/hermes` で実行）

`hermes gateway migrate --backends --apply --dry-run`（何も変えない）は、**自動では移行できない** と判断した。ダッシュボードが、コンテナのイメージが宣言する s6 のサービスで動いているため。代わりに、手で行う手順を示した。

1. `config.yaml` に `webapp.enabled: true`、`webapp.host` と `webapp.port` に古いダッシュボードのアドレス（`127.0.0.1:9119`）、`webapp.public_url` に今の公開 URL（`https://coder.<公開ドメイン>/hermes-oidc`）を書く。
2. 古い起動の環境の `HERMES_DASHBOARD_*` を、gateway にも渡す。
3. `HERMES_DASHBOARD=1` を外してコンテナを作り直す。
4. 古いダッシュボードのポートを、gateway が待ち受けるようにする。

この手順書は、これをテンプレートの変更として行う。

### 1.3 いまの構成と、移行の後の構成

```
いま:
  ブラウザ → Coder のアプリ「Hermes Dashboard」(パス方式、owner 限定)
           → 中継 dashboard-proxy 127.0.0.1:9120（X-Forwarded-Prefix を付ける。OIDC の戻り先のクッキー）
           → hermes dashboard 127.0.0.1:9119（s6 のサービス。HERMES_DASHBOARD=1 で起動）
  gateway（コンテナの CMD の gateway run）は別に動く（LINE など）

移行の後:
  ブラウザ → Coder のアプリ（同じ URL）
           → 中継 dashboard-proxy 127.0.0.1:9120（変えない）
           → gateway の Webapp 127.0.0.1:9119（webapp.enabled、host 127.0.0.1、port 9119、public_url）
  s6 の dashboard のサービスは、HERMES_DASHBOARD が無いので起動せず止まったまま
```

- **Webapp の待ち受けは 9119 にする**（既定の 9120 は、中継が使っている）。中継の転送先（`PROXY_UPSTREAM`）が 9119 のままでよい。
- gateway はコンテナの CMD（`gateway run`）で、コンテナの環境変数をすべて受け取る。そのため、OIDC の環境変数（`HERMES_DASHBOARD_OIDC_*`）は、今の `docker_container` の `env` のままで gateway に届く。`/opt/data/.env` に写す必要はない。
- `webapp.public_url` は、環境変数ではなく `config.yaml` に書く。テンプレートが、コンテナの起動のたびに `/etc/cont-init.d/` のスクリプトで書く（s6-overlay は、`cont-init.d` を gateway の起動より前に名前の順で実行する。イメージには `01-hermes-setup`、`015-supervise-perms`、`02-reconcile-profiles` がある）。

### 1.4 確認済みの前提（2026-12-10）

| 確認 | 結果 |
|---|---|
| Hermes の版 | v1.0.0（upstream `2e0157dd`、イメージのビルドは 2026-12-08。`hermes webapp`、`hermes gateway migrate --backends` がある）。2026-12-10 のワークスペースの作り直しで、タグ `latest` が v0.23.6 から上がった |
| Webapp の状態 | `The Webapp is off.`（`webapp.enabled: false`、`port: 9120`、`public_url: ''`） |
| プロファイル | `default` だけ。gateway は動いている（ホストに gateway が 1 つの形になっている） |
| ダッシュボードの s6 のサービス | `HERMES_DASHBOARD` が真でなければ、起動せずに止まったままになる（`/etc/s6-overlay/s6-rc.d/dashboard/run`） |

---

## 2. 実施前に決めること

| # | 決めること | 推奨 |
|---|---|---|
| W1 | 実施日時 | LINE などの gateway が止まってもよい時間帯。Update の間だけ止まる |
| W2 | アプリの表示名 | `Hermes Webapp` にする。slug の `dashboard` は変えない（URL、中継の接頭辞、前段の振り分けが slug に依存するため） |
| W3 | 作業する場所 | PC のマスタを直して push する。このリポジトリのバックアップでは直さない（直した後に取り直す） |

---

## 3. 手順 1: 事前の確認とバックアップ

`<自宅サーバー>` で実行する。

```sh
WS=coder-potofo-hermes
h() { docker exec -u hermes -e HOME=/opt/data $WS bash -lc "$*" 2>&1 | grep -v 'install out of sync'; }

# 1) 版と状態（記録用）
h 'hermes --version | sed -n 1p'                  # Hermes Agent v1.0.0 以上
h 'hermes webapp --status'                        # The Webapp is off.
h 'hermes config get webapp'
h 'hermes gateway status | sed -n 1p'             # Gateway is running（head -1 だと BrokenPipeError が出る）
h 'hermes profile list'                           # default だけ

# 2) 移行ツールの判断（何も変えない）
h 'hermes gateway migrate --backends --apply --dry-run'
#   "s6 dashboard cannot be migrated automatically" と、§1.2 の手で行う手順が出ること

# 3) 設定のバックアップ（ボリュームの中）
ts=$(date +%Y%m%d-%H%M%S); echo $ts
h "cp -p /opt/data/config.yaml /opt/data/config.yaml.bak.$ts && ls -la /opt/data/config.yaml.bak.$ts"
```

PC では、マスタのフォルダのいまの状態を控える（Git で管理していればコミット、していなければフォルダの写し）。

---

## 4. 手順 2: テンプレートを直す（PC のマスタ）

### 4.1 `main.tf`

1. **コンテナの環境変数から、ダッシュボードの起動の 3 行を外す。**

   ```diff
    env = concat([
      "CODER_AGENT_TOKEN=${coder_agent.main.token}",
   -  "HERMES_DASHBOARD=1",
   -  "HERMES_DASHBOARD_HOST=127.0.0.1",
   -  "HERMES_DASHBOARD_PORT=${local.dashboard_port}",
      "PROXY_LISTEN=127.0.0.1:${local.proxy_port}",
      "PROXY_UPSTREAM=http://127.0.0.1:${local.dashboard_port}",
      "PROXY_PREFIX=${local.dashboard_prefix}",
   ```

   `local.oidc_env`（`HERMES_DASHBOARD_OIDC_*` と `PROXY_OIDC_ROUTE_PATH`）は残す。`HERMES_DASHBOARD_PUBLIC_URL` は Webapp には効かないが、害はないので残してよい（外す場合は、次の 2. の `public_url` を `local.oidc_public_url` から書くこと）。

2. **Webapp の設定を書く初期化スクリプトを足す。** `docker_container.hermes` の `upload` の並びに足す。

   ```hcl
     # Webapp（gateway が配信する画面）の設定。s6-overlay は cont-init.d を gateway（CMD）より前に実行する。
     # 待ち受けは中継の転送先（dashboard_port）。public_url は OIDC が揃っているときだけ（設定するとサインインが必須になる）
     upload {
       file       = "/etc/cont-init.d/90-coder-webapp"
       executable = true
       content    = replace(<<-EOT
         #!/command/with-contenv sh
         export HOME=${local.hermes_home}
         set_webapp() { /command/s6-setuidgid hermes /opt/hermes/bin/hermes config set "$1" "$2" || echo "[coder-webapp] failed: $1" >&2; }
         set_webapp webapp.enabled true
         set_webapp webapp.host 127.0.0.1
         set_webapp webapp.port ${local.dashboard_port}
         set_webapp webapp.public_url "${local.oidc_enabled ? local.oidc_public_url : ""}"
       EOT
       , "\r", "")
     }
   ```

3. **アプリの表示名を変える**（W2）。

   ```diff
    resource "coder_app" "dashboard" {
      agent_id     = coder_agent.main.id
      slug         = "dashboard"
   -  display_name = "Hermes Dashboard"
   +  display_name = "Hermes Webapp"
   ```

   `url`、`subdomain`、`share`、`healthcheck`（`/api/status`）は変えない。

### 4.2 `README.md`

- 構成の表の「ダッシュボード」の行を「Webapp」にし、「gateway が `127.0.0.1:9119` で配信する（`webapp.*` は `/etc/cont-init.d/90-coder-webapp` が起動のたびに書く）」とする。
- 使い方の 4 を「『Hermes Webapp』ボタンから開く」にする。
- 「ダッシュボードの認証（OIDC）」の節は、そのまま Webapp にも当てはまる。`public_url` の説明に「Webapp では `webapp.public_url`（初期化スクリプトが書く）を使う」と足す。

### 4.3 構文の確認

```sh
# PC で（Terraform がある場合）
terraform init -backend=false && terraform validate
```

PC に Terraform が無いときは、`<自宅サーバー>` の Coder のコンテナで確かめる（[`templates-backup/README.md`](../../../templates-backup/README.md) の「戻し方」と同じく、`/tmp` に置いて `terraform validate`）。

---

## 5. 手順 3: Coder に登録する

PC で、いつもの方法で push する。版の名前は例として `webapp`。

```powershell
..\do_push_coder.ps1   # secrets\hermes-oidc.tfvars.yaml を --variables-file で渡して push
```

- push では、テンプレートの README の front matter の `description` も更新される。
- 既存のワークスペースは、Update するまで前の版のまま動く。

---

## 6. 手順 4: ワークスペースを更新する

1. 運用者が、ワークスペース `hermes` の画面で **Update** を押す（`coder restart` ではなく Update。テンプレートの変更を反映するため）。
2. コンテナが作り直され、`90-coder-webapp` が `webapp.*` を書いてから gateway が起動する。

---

## 7. 手順 5: 動作を確認する

`<自宅サーバー>` で実行する。

```sh
WS=coder-potofo-hermes
h() { docker exec -u hermes -e HOME=/opt/data $WS bash -lc "$*" 2>&1 | grep -v 'install out of sync'; }

# 1) 設定と配信
h 'hermes config get webapp'           # enabled: true、host: 127.0.0.1、port: 9119、public_url: https://coder.<公開ドメイン>/hermes-oidc
h 'hermes webapp --status'             # gateway が Webapp を配信している
h 'hermes gateway status | sed -n 1p'  # Gateway is running

# 2) 古いダッシュボードが止まっていること
docker exec $WS env | grep -c '^HERMES_DASHBOARD='       # 0
h 'hermes gateway migrate --backends'                    # s6 dashboard が動いていない（移す相手が無い）
docker exec $WS pgrep -fc 'dashboard --host'           # 0（sh -c を挟まない。挟むとそのコマンド自身が数に入る）

# 3) 中継経由の応答（Coder のヘルスチェックと同じ）
docker exec $WS sh -c 'curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:9120/api/status'   # 200

# 4) 初期化スクリプトのログ（失敗の行が無いこと）
docker logs $WS 2>&1 | grep -E 'coder-webapp|webapp' | tail -5
```

ブラウザでの確認（運用者）:

| # | 確認 | 期待 |
|---|---|---|
| 1 | ワークスペースの画面 | アプリ「Hermes Webapp」が Healthy |
| 2 | 「Hermes Webapp」を開く | Entra ID のサインインに回され、サインインの後に Webapp（Hermes Desktop の画面）が開く。非推奨の案内が出ない |
| 3 | 会話を 1 つ送る | 応答が返る（主のモデルで） |
| 4 | 既存のセッション | 移行の前の会話が見える（`/opt/data` は変えていない） |
| 5 | LINE などのボット | 応答する（gateway が動いている） |
| 6 | ブラウザを閉じて、もう一度開く | サインインが保たれるか、Entra でサインインし直して開く |

---

## 8. 切り戻し

1. PC で、前の版（`readme-subscriptions`）を Active に戻す（`coder templates versions promote` か、画面の Versions で Promote）。
2. **Update の前に、Webapp を止める。** `90-coder-webapp` が無い前の版では `webapp.*` が `config.yaml` に残り、gateway の Webapp と s6 のダッシュボードの両方が 9119 で待ち受けようとするため。

   ```sh
   WS=coder-potofo-hermes
   docker exec -u hermes -e HOME=/opt/data $WS bash -lc 'hermes config set webapp.enabled false'
   # または手順 1 の 3) の控えを戻す
   docker exec -u hermes -e HOME=/opt/data $WS bash -lc 'cp -p /opt/data/config.yaml.bak.<ts> /opt/data/config.yaml'
   ```

3. 運用者がワークスペースを Update する。§7 の 3) と、ブラウザで「Hermes Dashboard」が開くことを確かめる。

---

## 9. 後処理

1. このリポジトリのバックアップを取り直す（[`templates-backup/README.md`](../../../templates-backup/README.md) の「取り直し方」）。表の版と日付も直す。
2. 問題なく 1 週間ほど運用できたら、`/opt/data/config.yaml.bak.<ts>` を消す。
3. ほかの利用者の `hermes-agent` のワークスペースがあれば、各自に Update を案内する。

---

## 10. ドライランで確かめたことと、実施で確かめること

2026-12-10 にドライランで確かめた（[検証結果](hermes-webapp移行手順書_検証結果.md)。同じイメージの使い捨てのコンテナで、空のデータから）。

| # | 確かめること | 結果 |
|---|---|---|
| D1 | `hermes config set webapp.port 9119` が数値として保存され、`webapp_settings` が受け付けること | **確認済み**。`port: 9119`（数値）で保存され、`Serving at http://127.0.0.1:9119` |
| D2 | `cont-init.d` の中で `s6-setuidgid hermes /opt/hermes/bin/hermes config set` が動くこと | **確認済み**。イメージの初期化スクリプトの後、gateway の前に実行され、4 つとも書けた。`config.yaml` は `hermes:hermes` の 600 のまま |
| D3 | 中継経由で、Webapp の画面の部品が接頭辞付きで読めること | **サインインの前まで確認済み**。サインインへのリダイレクトに接頭辞が付く。画面の部品（`./assets/...` の相対参照）は中継経由で `200`。サインインの後の画面の表示は、実施のときに確かめる |
| D4 | Webapp のサインインが `self-hosted`（Entra の OIDC）で動き、前段の振り分けを通って戻ってくること | **サインインの開始まで確認済み**。`login.microsoftonline.com` へ PKCE 付きで回り、リダイレクト URI は今と同じ（`…/hermes-oidc/auth/callback`）。中継の `hermes_oidc_return` も付く。前段の振り分けは 2026-12-12 に動きで確かめた（[README](README.md) §8.2）。Entra でのサインインの完了は、実施のときに確かめる |
| D5 | ダッシュボードにあった機能（セッションの一覧、設定の画面など）が、Webapp にもあること | 未確認。画面が Hermes Desktop のものに変わるので、実施のときに運用者が確かめる |
