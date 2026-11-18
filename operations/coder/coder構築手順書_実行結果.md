# Coder 構築手順書 実行結果

- **実施日**: 2026-11-15（JST 06:33〜06:50 ごろ）
- **手順書**: [coder構築手順書.md](coder構築手順書.md)（ドライラン検証の指摘を反映した版。検証は [coder構築手順書_検証結果.md](coder構築手順書_検証結果.md)）
- **実施者**: <自宅サーバー> の root（Claude Code）。運用者がポータルでの割り当てと Entra でのサインインを行った
- **結果**: ✅ `https://coder.<公開ドメイン>` を公開した。ログインは Entra ID（`potofo-coder`）だけで、パスワードと GitHub のログインは止まっている。開発用トンネル（`try.coder.app`）は止まっている。
  D1 = B のとおり、Owner は新しい OIDC ユーザー `potofo` になった。ワークスペースは `potofo/development` として作り直し、旧ワークスペースのホームを丸ごと写した（§3）。
  **運用者の端末での確認が 5 項目残っている**（§4）。

---

## 1. 手順ごとの結果

| 手順 | 結果 | 記録 |
|---|---|---|
| 0. 開発用トンネルを止める | ✅ | バックアップ `compose.override.yaml.bak.20261115-063342`。`secrets/` を `700`、中身を `600` に直した。再起動後のログには「Opening tunnel」が出ず、Web UI は `http://<自宅サーバーLAN_IP>:7080`。`https://<開発用トンネルID>.pit-1.try.coder.app/healthz` は **502** になった（それまでは 200） |
| 1. 事前の確認とバックアップ | ✅（一部、手順書と違うやり方） | `ts=20261115-063410`。`/docker/backup/coder/`（`700`）に DB のダンプ `coder-20261115-063410.sql.gz`（326 KB、テーブル 118）と `compose.yaml.diff.20261115-063410` を取った。版は `v2.39.1+6e6ab22`。コンテナの中の CLI のログインは、パスワードの対話入力ではなく、既存の `claude-operator` トークンを `--use-token-as-session` で渡して行った（§2-1） |
| 2. Entra のアプリ `potofo-coder` | ✅ | appId `<AppID:potofo-coder>`、サービスプリンシパル `<SP_ID:potofo-coder>`。リダイレクト URI・任意クレーム（`email`・`preferred_username`）・委任の許可 4 つ・「割り当てが必要」オンを設定。作成直後は Entra の反映が遅れて続きの操作が失敗したため、待ってからやり直した（§2-2）。シークレット `coder-oidc` は期限 **2027-11-14T21:35:45Z**、`secrets/coder-oidc.env`（`600`）に表示せずに書いた。利用者の割り当て（<利用者A(管理者)>）は運用者がポータルで行った |
| 3. Lightsail nginx | ✅ | バックアップ `nginx.conf.template.bak.20261114-213612` / `nginx.conf.bak.20261114-213612`（Lightsail の時計は UTC）。差分は追加した 23 行だけ。`nginx -t` は成功し、reload した。inode は変わっていない（`262412`）。`nginx.conf` とバックアップをすべて `600` にした。Lightsail → `<WireGuard通信IP(自宅サーバー)>:7080/healthz` は OK。既存の hermes 302・t3 200・dify 302 も変わっていない |
| 4. CloudFront・Route 53 | ✅ | CloudFront の代替ドメイン名を 9 個にした（差分は `Aliases` だけ）。反映は `Deployed`。Route 53 の A / AAAA エイリアスは変更 ID `/change/<Route53変更ID>` で `INSYNC`。`https://coder.<公開ドメイン>/healthz` は OK。Lightsail へ直接（`X-Origin-Verify` なし）つなぐと **403** |
| 5. Coder を公開用の設定に | ✅ | `git checkout compose.yaml` のあと、手順書どおりに `compose.override.yaml` を書いた。`docker compose config` の結果は `image v2.39.1`・`group_add 983`・`ports 0.0.0.0:7080` だけ。`coder-nginx-1` は削除された。`coder-firewall.service` を有効にし、`DOCKER-USER` の先頭に `CODER` チェーンが入った。`authmethods` は `password: true / github: false / oidc: true`。シークレットも読み込まれている。`<管理者ユーザー名>/development` を Restart すると、エージェントが `https://coder.<公開ドメイン>` で `connected` になった。`.git/info/exclude` に `compose.override.yaml.bak.*` を足した（§2-3） |
| 6. 動作の確認 | ✅（LAN の別の端末からの確認は残り） | `healthz` は OK。`/api/v2/users/oidc/callback` は 307 で `login.microsoftonline.com/<EntraテナントID先頭>-…/oauth2/v2.0/authorize` へ転送された（`redirect_uri` は `https://coder.<公開ドメイン>/api/v2/users/oidc…`）。IPv6 の `:7080` には接続できない。LAN の IPv4 は、<自宅サーバー> 自身から試すと `DOCKER-USER` を通らないので 200 になる。**LAN の別の端末からの確認が残っている**（§4） |
| 7. Owner を Entra に移し、パスワードログインを止める | ✅ | `potofo`（`<管理者メール(Microsoftアカウント)>`、`oidc`、Owner）を作った。運用者が Entra でサインインして `active` になった。ID トークンのメールが一致することも、これで確かめられた。ワークスペースは `potofo/development` として作り直した（§3）。そのうえで `CODER_DISABLE_PASSWORD_AUTH: "true"` にし、`authmethods` が `password: false / github: false / oidc: true` になった |
| 8. 後片付け | ✅（`<管理者ユーザー名>` の Suspend は残り） | `claude-operator`（100 年トークン）を `coder tokens rm` で失効させ、`secrets/coder-token.txt` を `shred` した。`secrets/` に残っているのは `coder-oidc.env` だけ。`nginx/`（ローカル CA の秘密鍵を含む）を削除した。Windows のローカル CA の削除と `<管理者ユーザー名>` の Suspend は残っている（§4） |
| 9. 最終確認 | 一部 ✅ | §4 を参照 |
| 10. 文書と監視 | ✅ | `/usr/local/sbin/check-services` に `https://coder.<公開ドメイン>/healthz` を追加した（バックアップ `check-services.bak.20261115-*`）。実行して全項目 OK（coder は 200）。更新した文書は §5 のとおり |

---

## 2. 手順書と違うやり方をしたところ

1. **コンテナの中の CLI のログイン（手順 1 の 4）**: パスワードの対話入力ではなく、`CODER_SESSION_TOKEN` をコンテナに引き継ぎ、`coder login --use-token-as-session` で既存の `claude-operator` トークンを使った。トークンは画面にもコマンドの引数にも出していない。このトークンは手順 8 で失効させたので、今はコンテナの中の CLI はログインしていない。
2. **Entra の反映の遅れ（手順 2）**: `az ad app create` の直後に `app update` と `sp create` を実行すると、「Resource … does not exist」で失敗した。アプリが見えるようになるまで待ってからやり直した。`appRoleAssignmentRequired` の確認も、直後は古い値（`false`）が返ったため、時間をおいて `true` を確かめた。**手順書の手順 2 の 1) のあとに「`az ad app show` が通るまで待つ」を足すとよい。**
3. **`.git/info/exclude`（手順 5）**: 手順 0・1 で作った `compose.override.yaml.bak.*` が `git status` に未追跡として出たため、`.git/info/exclude` に `compose.override.yaml.bak.*` を足した。手順書の「`git status --short` で何も出ないこと」は、これで満たした。

## 3. ワークスペースの作り直し（D1 = B）

Entra でログインした `potofo` には、旧ユーザー `<管理者ユーザー名>`（パスワード）のワークスペースが見えない。そこで運用者と相談し、`potofo` で作り直すことにした。

| 作業 | 結果 |
|---|---|
| 検討した別案 | 実験的な break-glass API（`PUT /api/experimental/users/email`）で `<管理者ユーザー名>` のメールを変え、OIDC に切り替える案。運用者の判断で採らなかった |
| `potofo/development` の作成 | テンプレート `docker`（パラメーターなし）。ワークスペース ID `<ワークスペースID(2)>` |
| ホームの複製 | 両方のワークスペースを止めてから、`coder-<ワークスペースID(1)先頭>-…-home`（`<管理者ユーザー名>`、2.0 GB）の中身を `coder-<ワークスペースID(2)先頭>-…-home`（`potofo`）に `cp -a` で写した。`diff -rq` で一致を確かめた。`.claude`（Claude Code の設定と認証）・`projects`（`othello`・`test.md`）・VS Code Server などを含む |
| 起動 | `potofo/development` は `connected`。ホームの中身も確認した |
| 旧ワークスペース | `<管理者ユーザー名>/development` は **停止したまま残してある**。ボリュームも消していない |

## 4. 残っている作業と確認（運用者）

| # | 内容 | 手順書の対応 |
|---|---|---|
| 1 | **LAN の別の PC から** `curl.exe -m 5 http://<自宅サーバーLAN_IP>:7080/healthz` がタイムアウトになること | 手順 6、手順 9 の #9 |
| 2 | **Windows の CLI と VS Code のつなぎ直し**: `coder login https://coder.<公開ドメイン>`（Entra でログイン）。VS Code の Coder 拡張は URL を `https://coder.<公開ドメイン>` にし、ワークスペースを `potofo/development` に変える | 手順 5 のつなぎ直し、手順 9 の #6 |
| 3 | **`<管理者ユーザー名>` を Suspend する**: `potofo` で Deployment → Users →`<管理者ユーザー名>` → Suspend。コンテナの中の CLI は手順 8 でログアウトしたので、画面から行う。`<管理者ユーザー名>/development` をいつ削除するかもあわせて決める | 手順 7 |
| 4 | **Windows から試験用ローカル CA を削除する**（PowerShell）: `Get-ChildItem Cert:\CurrentUser\Root \| Where-Object Thumbprint -eq <試験用ローカルCAの拇印> \| Remove-Item` | 手順 8 |
| 5 | **手順 9 の残りの確認**: #1 スマートフォンの回線から Entra でサインインできるか、#2 Cookie の `Secure`、#5 code-server の Claude Code のパネル、#6 Direct / DERP、#7 30 分放置、#8 割り当てのない Entra ユーザーが拒否されるか（AADSTS50105） | 手順 9 |

### 手順 9 のうち、こちらで確かめたもの

| # | 確認 | 結果 |
|---|---|---|
| 3 | 監査ログのログイン元 IP | `potofo` のログイン（06:39:40）が `<自宅グローバルIP>`。自宅のグローバル IP（docs/01-overview.md（非公開））で、`<WireGuard通信IP(Lightsail)>` や CloudFront の IP ではない ✅ |
| 4 | ワークスペース | `potofo/development` のエージェントが `connected` ✅ |
| 9 | 7080 番への直接接続 | IPv6 は接続できない ✅。LAN の IPv4 は、別の端末からの確認待ち（上の #1） |
| 10 | 開発用トンネル | 502 ✅ |
| — | HSTS | `Strict-Transport-Security: max-age=31536000` ✅ |

### 消してよいもの（運用者の判断）

- `/docker/coder/compose.override.yaml.bak.20261115-063342` と `.bak.20261115-063410`: 100 年トークンの上限（`876600h`）とトンネル時代の設定が入っている。切り戻しに使う場合も、手順 0 より後の状態にあたるのは `063410` のほう。新しい設定が安定したら、両方とも削除してよい。
- `/usr/local/sbin/check-services.bak.20261115-*`、Lightsail の `*.bak.20261114-213612`。

## 5. 更新した文書

| 文書 | 内容 |
|---|---|
| [docs/aws/01-route53.md](../reference/aws/01-route53.md) | 9 ホスト、`coder.<公開ドメイン>` の行 |
| [docs/aws/03-cloudfront.md](../reference/aws/03-cloudfront.md) | 代替ドメイン名 9 個、最終更新 |
| [docs/aws/05-lightsail-frontstack.md](../reference/aws/05-lightsail-frontstack.md) | 振り分け表に coder（XFF の扱い）、実測に `healthz` |
| [docs/azure/04-entra-apps.md](../reference/azure/04-entra-apps.md) | 一覧に `potofo-coder`、§3.2.1 に設定とシークレットの期限 |
| [docs/<自宅サーバー>/05-docker.md](../reference/host/05-docker.md) | Coder の公開、版の固定、7443 番の撤去、`CODER` チェーン、ワークスペース |
| docs/01-overview.md（非公開） | 公開ホスト一覧、LAN からの使い方、期限表に `potofo-coder`（2027-11-14） |
| docs/images/system-architecture.svg（非公開） | Coder のラベル（`coder.<公開ドメイン>` → `:7080`） |
| [coder構築手順書.md](coder構築手順書.md) | 状態を「実施済み」に |

## 6. 切り戻し

手順書 §14 のとおり。今回の値は次のとおり。

- **<自宅サーバー>**: `compose.override.yaml.bak.20261115-063410`（手順 0 の後の状態）、`/docker/backup/coder/coder-20261115-063410.sql.gz`
- **Lightsail**: `nginx.conf.template.bak.20261114-213612`・`nginx.conf.bak.20261114-213612`
- **Entra**: appId `<AppID:potofo-coder>`
- **最短の遮断**: Route 53 の `coder.<公開ドメイン>`（A / AAAA）を削除する

## 7. 実施後の変更

### 7.1 code-server の開き方（2026-11-15、テンプレート `docker` の版 `ja-locale-5-no-folder`）

運用者の依頼で、code-server を最初に開いたときにフォルダーを開かないようにした。あわせて、新しいプロジェクトを `~/projects` の下に作るのを既定にした。

| 変更（`modules.tf` の `module "code-server"`） | 効果 |
|---|---|
| `folder = ""`（元は `/home/coder/projects`） | アプリの URL が `http://localhost:13337/`（`?folder=` なし）になる |
| `additional_args` に `--ignore-last-opened` を追加 | 前回開いたフォルダーを開き直さず、毎回空のウィンドウで始まる |
| `machine_settings` に `files.dialog.defaultPath` と `git.defaultCloneDirectory`（どちらも `/home/coder/projects`） | 「フォルダーを開く」「新しいフォルダー」のダイアログと Git のクローン先が `~/projects` から始まる。`Machine/settings.json` はワークスペースの起動のたびに書き直されるので、既存のワークスペースにも効く |

- **登録と更新**: 運用者が作った期限 1 日のトークン（`potofo`）で `coder templates push` し、`potofo/development` を `coder update --yes` で新しい版に更新した（ビルド 5）。トークンは作業後に `coder tokens rm` で失効させ、ファイルを `shred` した。
- **確認**: 次の 4 点を確かめた。
  - code-server が `--ignore-last-opened` 付きで動いている
  - `Machine/settings.json` に 2 つの設定が入っている
  - アプリの URL が `http://localhost:13337/` になっている
  - `healthz` が 200 を返す
- **注意**: フォルダーを開いていないウィンドウでは、Claude Code がホームディレクトリで動く。ホームへの信頼は保存されないので、Claude Code は `~/projects` の下のフォルダーを開いてから使う。
- テンプレートの元ファイルは Coder の中（版の履歴）にしかない。変更前の版 `ja-locale-4` に戻すには、Coder の画面の Templates → docker → Versions から行う。

### 7.2 フォルダーが `/home/coder` で開く問題の修正（2026-11-15、版 `ja-locale-6-extdir` → `ja-locale-7-ja-wait`）

7.1 の後も、code-server が `?folder=/home/coder` で開いた。

**原因**: code-server モジュール 1.5.0 の `run.sh` は、`extensions_dir = ""` のとき `"$EXTENSION_ARG"` を空の文字列のまま code-server に渡す。code-server は、URL にフォルダーの指定がないと、コマンドラインの最後の引数をフォルダーとして開く（`out/node/routes/vscode.js`）。空の引数は `path.resolve("")`、つまりカレントディレクトリ（`/home/coder`）になる。ワークスペースの中で code-server を別のポートで起動して比べ、空の引数があると 302 で `?folder=` へ転送され、ないと 200 になることを確かめた。

| 版 | 変更 |
|---|---|
| `ja-locale-6-extdir` | `extensions_dir` に既定の場所 `/home/coder/.local/share/code-server/extensions` を明示した（拡張機能の置き場所は変わらない）。空の引数がなくなり、`/` は 200 になった |
| `ja-locale-7-ja-wait` | 6 では、日本語化のスクリプト（`code-server Japanese`）が code-server の展開中に `lib/node` を実行して「Text file busy」（終了コード 126）で失敗し、エージェントが `start_error` になった。待ち条件を「`lib/node` がある」から「`http://localhost:13337/healthz` が応答する」に変えた |

- **確認（ビルド 8）**: 次の 4 点を確かめた。
  - エージェントが `connected/ready`
  - 日本語化のスクリプトが「languagepacks.json generated: ja」で正常に終わった
  - code-server のコマンドラインに空の引数がない
  - `GET /` が 200（転送されない）
- VS Code に出た「Startup script failed … "code-server Japanese" (exit code 126)」の通知は、ビルド 7（`ja-locale-6-extdir`）のときのもの。
- トークンについて。
  - 運用者の依頼で、期限切れで残っていた `claude-operator` の 2 つ（`<管理者ユーザー名>` の 100 年トークンと、`potofo` の 1 日トークン）を DB から削除し、同じ名前で作り直せるようにした。
  - 作り直した `claude-operator`（`potofo`、7 日）は、作業が続くので残してある。ファイルは `secrets/coder-session-token.txt`（600）。
  - 今後トークンを片付けるときは `coder tokens rm --delete` を使う（`rm` だけでは期限切れになるだけで、名前が残る）。

### 7.3 VS Code Desktop の「フォルダーを開く」の既定（2026-11-15、版 `ja-locale-8-vscode-desktop`）

VS Code Desktop（Coder 拡張でのリモート接続）では、「フォルダーを開く」が `/home/coder/` から始まったままだった。

- **原因**: VS Code は `files.dialog.defaultPath`（スコープ `machine`）を、リモート側のユーザー設定（`userRemoteValue`）から読む。リモート側の設定ファイルはクライアントごとに別で、code-server は `~/.local/share/code-server/Machine/settings.json`（7.1 で設定済み）、VS Code Desktop は `~/.vscode-server/data/Machine/settings.json`（未設定だった）。
- **対応**:
  - `potofo/development` の `~/.vscode-server/data/Machine/settings.json` に、`files.dialog.defaultPath` と `git.defaultCloneDirectory`（どちらも `/home/coder/projects`）を `jq` で書き足した。既存の `git.useIntegratedAskPass`・`github.gitAuthentication` は残した。
  - Coder のエージェントは起動のたびにこのファイルを読み、2 つのキーだけを書き換えて保存する（`cli/gitauth/vscode.go`）ので、書き足した設定は消えない。
  - テンプレートの `startup_script` にも同じ書き足しを入れた（版 `ja-locale-8-vscode-desktop`）。作業中の接続を切らないよう、`potofo/development` の版の更新（再起動）はしていない。次に Restart したときに新しい版になる。

### 7.4 Copilot チャットを止め、Claude Code を右側のペインで開く（2026-11-15、版 `ja-locale-9-claude-sidebar`）

起動すると右側のペインに Copilot のチャットが開いていた。運用者の希望で、右側には Claude Code を開くようにした。

| 設定（Machine 設定。スコープはどれも `window`） | 値 | 効果 |
|---|---|---|
| `chat.disableAIFeatures` | `true` | 組み込みの Copilot チャットと AI 機能を止める |
| `workbench.secondarySideBar.defaultVisibility` | `visible` | フォルダーを開いていなくても右側のペインを表示する（既定 `visibleInWorkspace`） |
| `claudeCode.preferredLocation` | `sidebar` | Claude Code を右側のペイン（拡張の `claude-sidebar-secondary`）で開く（それまでは `panel`） |

- `potofo/development` の code-server（`~/.local/share/code-server/Machine/settings.json`）と VS Code Desktop（`~/.vscode-server/data/Machine/settings.json`）の両方に、すぐ書き足した。
- テンプレートでは、code-server は `machine_settings`、VS Code Desktop は `startup_script` の `jq` で同じ値を入れる。
- 7.3 と同じく、ワークスペースの版の更新（再起動）はしていない。
- **注意**: Machine 設定は利用者設定より優先される。Claude Code 拡張は、開いた場所に合わせて `claudeCode.preferredLocation` を利用者設定に書き換えるが、Machine 設定の `sidebar` が勝つので、既定は右側のままになる。

### 7.5 Claude Code CLI・Node.js・Python（2026-11-15、版 `ja-locale-10-devtools`）

運用者の依頼で、テンプレートに Claude Code（Ubuntu ネイティブ版の CLI）と Node.js・Python を入れた。

- **方針**: ワークスペースのコンテナは起動のたびに作り直され、残るのは `/home/coder`（ボリューム）だけ。そのため apt は使わず、ホームの下に入れる。新しい `coder_script "dev_tools"`（表示名「Claude Code CLI / Node.js / Python」）が、起動のたびに足りないものだけを入れる。すべて入っていれば 1 秒以内に終わる。

| 対象 | 入れ方 | 場所 |
|---|---|---|
| Claude Code CLI | `curl -fsSL https://claude.ai/install.sh \| bash`（ネイティブ版。自分で更新する） | `~/.local/bin/claude` → `~/.local/share/claude/versions/…` |
| Node.js | nodejs.org の最新 LTS（`dist/index.json` で判定）の tarball。入れた時点では v26.13.1、npm 11.20.0 | `~/.local/opt/node-<版>`。`node`・`npm`・`npx`・`corepack` を `~/.local/bin` にリンク。`npm config prefix` を `~/.local` にし、`npm i -g` も残るようにした |
| Python | イメージの Python 3.14.4（`pip`・`venv` あり）を使う | Ubuntu にない `python`・`pip` という名前を、`~/.local/bin` にリンク |
| PATH | code-server や VS Code のターミナルはログインしないシェルで、`~/.local/bin` を PATH に足す `~/.profile` を読まない | `~/.bashrc` に、PATH に足す処理を 1 回だけ追記（`# >>> coder template: local bin >>>`） |

- **確認**:
  - `potofo/development` で同じスクリプトを実行し、2 回目は何もせずに終わることを確かめた。
  - 試験用のワークスペース `potofo/devtools-test` を新しく作り、空のホームから全部入ることを確かめた。確かめたあとで削除した。
  - どちらも、PATH を最小にしたログインしないシェルで、`python`・`pip`・`node`・`npm`・`claude` が使えた。
- **版の更新**: `potofo/development` は、作業中なので更新（再起動）していない。必要なものはすでに直接入れてある。
- **Node.js の更新**: 入っている版はそのまま使い続ける。新しい LTS にするときは、`~/.local/opt/node*` と `~/.local/bin/{node,npm,npx,corepack}` を消して Restart する。

### 7.6 「ようこそ」画面のチュートリアルに環境の説明を追加（2026-11-15、版 `ja-locale-11-guide`）

運用者の依頼で、code-server と VS Code Desktop の「ようこそ」画面の「チュートリアル」欄に、「この Coder 環境の使い方」を出すようにした。

- **作り**: 説明だけの小さな拡張機能 `potofo.workspace-guide`（`contributes.walkthroughs`）。Marketplace には公開しない。
  - `dev_tools` スクリプトの最後で、`package.json` と Markdown 5 本を作る。
  - それを VSIX（マニフェスト付きの zip を `python3` の `zipfile` で作る）にして、code-server と、接続したことのある VS Code Desktop のサーバー（`~/.vscode-server/cli/servers/*/server/bin/code-server`）に `--install-extension --force` で入れる。
- **手順（5 つ）**:
  1. この環境に入っているもの（版の一覧。ホームだけが残ること）
  2. プロジェクトは `~/projects` の下に作る（「フォルダーを開く」ボタン）
  3. Claude Code for VS Code を使う（「Claude Code を開く」ボタン → `claude-vscode.sidebar.open`）
  4. Claude Code CLI を使う（「ターミナルを開く」ボタン）
  5. Python と Node.js（`venv` と `npm` の使い方）
- **版の表示**: 説明文の版（Claude Code CLI・Python・Node.js・npm）は固定で書かず、インストール後に実際の版を埋め込む。
- **入れ直しの条件**: 内容の SHA-256 をインストール先ごとに `~/.local/share/workspace-guide/` に記録し、内容が変わったときだけ入れ直す（版が上がったときも入れ直しになる）。VS Code Desktop のサーバーは Desktop で接続したあとにしか存在しないので、次の起動で入る。
- **確認**:
  - `potofo/development` に直接入れ、code-server と VS Code Desktop の 2 つのサーバーに入ること、2 回目は何もしないことを確かめた。
  - 試験用のワークスペース `potofo/guide-test` を新しく作り、空のホームから入ることを確かめた。確かめたあとで削除した。
- **気づいた点**: `potofo/development` の VS Code Desktop のサーバー（`~/.vscode-server/extensions`）には、Claude Code 拡張が入っていない（日本語の言語パックだけ）。Desktop で Claude Code を使うには、拡張機能の画面で「SSH: coder… にインストール」が必要になる。

### 7.7 切断しても AI エージェントを動かし続ける・拡張機能の一覧（2026-11-15、版 `ja-locale-12-tmux-extlist`）

運用者の依頼: 「リモート接続を切断しても、30 日は AI エージェントを動かし続けられるようにする」。

**調べたこと**

| 対象 | 状態 |
|---|---|
| Coder の自動停止 | テンプレートの `default_ttl_ms` 0・`activity_bump_ms` 0、ワークスペースの `ttl_ms`・`deadline` なし。**自動では止まらない**（休止・自動削除も 0）。`advanced_template_scheduling` は `not_entitled` |
| code-server | `--reconnection-grace-time 2592000`（30 日）で起動済み。猶予のタイマーは 1 秒ごとに数を減らす `ProcessTimeRunOnceScheduler` なので、`setTimeout` の上限（約 24.8 日）にはかからない |
| VS Code Desktop（Remote-SSH） | サーバーの既定は 3 時間（10,800,000 ms）。今は Windows 側の VS Code が `command-shell --reconnection-grace-time 28800`（8 時間）を渡している。サーバー側では変えられない（拡張ホストの `VSCODE_RECONNECTION_GRACE_TIME` は、サーバーがこの値で上書きする） |
| VS Code の作り（code-server・Desktop 共通） | 猶予が効くのは**予期しない切断**（回線断・スリープ）だけ。**ウィンドウやタブを閉じると正常な切断として扱われ、拡張ホストはすぐ終了する**（「The client has disconnected gracefully」）。別のウィンドウで接続し直すと、古い拡張ホストは 5 分後に終了する（`shortenReconnectionGraceTime`） |

**結論と対応**: VS Code の中で動くもの（Claude Code for VS Code、VS Code のターミナル）は、猶予を延ばしても閉じれば止まる。そこで、切断と無関係に動かし続ける方法として **tmux の中で Claude Code CLI を動かす**仕組みを入れた。

- **tmux 3.6**: イメージにないので、初回に `apt-get download` で `tmux`・`libevent-core-2.1-7t64`・`libjemalloc2` の `.deb` を `~/.cache/coder-debs/tmux` に保存し、起動のたびにそこから `dpkg -i` する。入らなかったときは保存した `.deb` を消して、次の起動で取り直す。
- **`claude-tmux [名前]`**（`~/.local/bin`）: 今のフォルダー名（または指定した名前）の tmux セッションで `claude` を起動する。セッションがあればつなぎ直す。`Ctrl-b d` で抜けても動き続ける。
- **`~/.tmux.conf`**: マウス操作を有効にし、履歴を 10 万行にする（ファイルがないときだけ作る）。
- **チュートリアル**: 手順「切断しても AI エージェントを動かし続ける」を追加した（動かし方ごとの違いの表、`claude-tmux` の使い方、止まる条件）。
- **確認**:
  - `potofo/development` で、tmux のサーバーが PID 1 の子として独立して動き、呼び出した側のセッションが終わっても残ることを確かめた。
  - 試験用のワークスペース `potofo/tmux-test` で、新しく作ったときのダウンロードとインストール、Restart 後に保存した `.deb` から入ることを確かめた。確かめたあとで削除した。
- **止まる条件**: ワークスペースの Stop / Restart（テンプレートの版の更新を含む）と、<自宅サーバー> の再起動。会話の履歴は `~/.claude` に残るので、`claude --continue` で再開できる。

**拡張機能の一覧（運用者の依頼）**: チュートリアルの「この環境に入っているもの」に、インストール済みの VS Code 拡張機能の表（表示名・ID・版・入っている場所）を加えた。

- 起動時に、`~/.local/share/code-server/extensions` と `~/.vscode-server/extensions` の `package.json` を読んで作る。表示名が `%…%` のときは、`package.nls.ja.json` などから日本語の名前を引く。
- 拡張機能は code-server が起動する前に入るので、code-server の `healthz` が応答するのを待ってから読む。
- 今の内容は、Claude Code for VS Code（`anthropic.claude-code` 2.1.325、code-server）と、Japanese Language Pack（`ms-ceintl.vscode-language-pack-ja` 1.131.0、code-server・VS Code Desktop）。

**同じ時間帯の出来事**: 旧ワークスペース `<管理者ユーザー名>/development` が、07:30:26（JST）に `potofo` のアカウントで、自宅の IP `<自宅グローバルIP>` から（画面で）削除され、ホームのボリュームも消えた。中身は §3 で `potofo/development` に写して一致を確かめてあるので、データは失われていない。

### 7.8 ワークスペースで Docker を使えるようにする（2026-11-15、版 `ja-locale-14-dind-unix-only`）

運用者の依頼: 「coder ユーザーが docker を操作できない」。ワークスペースには Docker の CLI（29.9.3）と `docker` グループ（GID 996）はあったが、ソケットがなかった。

**方式の選択（運用者が決定）**: ホストの <自宅サーバー> では 36 個のコンテナ（Dify・n8n・Coder 自身など）が動いている。ホストの `docker.sock` を渡すと、ワークスペースと AI エージェントがホストの root と同じ権限を持つ。そこで、**ワークスペースごとに専用の Docker デーモン（`docker:29.9.3-dind`、privileged のサイドカー）**を立てる方式にした。Sysbox は、ホストの Docker の再起動が必要なうえ、カーネル 7.0 への対応が確認できないので見送った。

| テンプレートの変更 | 内容 |
|---|---|
| `docker_container.dind` | `docker:29.9.3-dind`、`privileged`。`network_mode = container:<workspace>` でワークスペースとネットワークを共有するので、`docker run -p` で公開したポートがワークスペースの `localhost` で使える。引数は `dockerd --host=unix:///run/dind/docker.sock --group=996 --bip=<dindブリッジIP>/24 --default-address-pool=base=<dindアドレスプール>/16,size=24`（ワークスペースの `eth0` の `172.17.0.0/16` と重ならない範囲） |
| `docker_volume.dind_data` | `/var/lib/docker`（イメージ・コンテナ・ボリューム）。再起動しても残り、ワークスペースを削除すると消える |
| `docker_volume.dind_socket` | `/run/dind`。DinD とワークスペースでソケットを共有する |
| `startup_script` | `sudo ln -sfn /run/dind/docker.sock /var/run/docker.sock`。`DOCKER_HOST` なしで `docker` が使える |

**途中で見つけて直した問題**: 最初の版（`ja-locale-13-dind`、有効にはしていない）は、引数を `--host=…` から始めていた。そのため、イメージのエントリーポイントが **`--host=tcp://0.0.0.0:2375`（TLS なし・認証なし）** を足した。ワークスペースとネットワークを共有しているので、ホストの既定のブリッジにいる別のコンテナから、この privileged な Docker の API に届いた（`/version` の応答で確認）。試験用のワークスペースはすぐに削除した。引数を `dockerd` から始めると、エントリーポイントは待ち受け先を足さない（PID ファイルの掃除・`docker-init`・iptables の判定は行う）。`ja-locale-14` ではこの形にした。

**確認（試験用のワークスペース `potofo/dind-test`、確かめたあとで削除）**:

- `docker version` がクライアント・サーバーとも 29.9.3。`docker run hello-world` が動いた。`-p 8080:80` の nginx に、ワークスペースの `localhost:8080` から 200 が返った。
- 内側のブリッジは `<dindブリッジネットワーク>/24`。ホストから内側のコンテナは見えず、ワークスペースからホストのコンテナも見えない。
- DinD は `/run/dind/docker.sock` だけで待ち受けている。ホストの既定のブリッジにいる別のコンテナから、2375・2376 番に届かない。
- Restart 後もイメージ（`hello-world`）が残る。DinD の起動には、ワークスペースの準備完了から数秒かかる。
- ワークスペースを削除すると、DinD 用のボリュームも消える（残り 0）。

**適用**: `ja-locale-14-dind-unix-only` を有効にした。`potofo/development` は `outdated`（古い版）のまま。更新（Restart）すると tmux の中の処理も止まるので、運用者の都合のよいときに行う。

**残るリスク**: DinD は privileged なので、ワークスペースの中で悪意のある操作をすると、ホストに抜け出す余地はある（ホストの `docker.sock` を渡す方式よりは、ずっと手間がかかる）。また、ワークスペースで `0.0.0.0` に公開したポートには、ホストの既定のブリッジにいる別のコンテナから届く（Docker を使う前からある性質）。

### 7.9 チュートリアルに「Coder Community 版について」を追加（2026-11-15、版 `ja-locale-15-community`）

運用者が示した文案をもとに、チュートリアルの最後の手順として「Coder Community 版について（ライセンスと制約）」を加えた。

- **内容**:
  - 企業でも無料で使える（AGPL-3.0、商用利用の禁止なし、ユーザー数・ワークスペース数の上限なし）
  - AGPL-3.0 の条件（改変して社外にネットワーク経由で使わせる場合はソースコードを公開する義務）
  - Community 版で使えない・制限がある機能の表
  - この環境で実際に影響しているもの（外観の設定、自動停止の詳細設定、グループ同期）
  - Premium を検討する目安と出典、法的な助言ではない旨
- **表の確認**: 「Premium のみ」の項目は、この環境の `/api/v2/entitlements` で `not_entitled` であることを確かめた（`audit_log`・`template_rbac`・`access_control`・`multiple_organizations`・`high_availability`・`workspace_proxy`・`multiple_external_auth`・`appearance`・`advanced_template_scheduling` など）。「Coder Agents の同時実行 5 つまで」は、この環境では確認できないので、出典どおりと明記した。
- **適用**: `potofo/development` には直接入れた（code-server と VS Code Desktop の 2 つのサーバー）。テンプレートは `ja-locale-15-community`（DinD を含む）を有効にした。`potofo/development` は、Docker の反映（Restart）を待って `outdated` のまま。

### 7.10 VS Code Desktop にも Claude Code for VS Code を入れる（2026-11-15、版 `ja-locale-16-desktop-claude`）

- **現象**: VS Code Desktop（リモート接続）で、Claude Code for VS Code が使えなかった。拡張機能は、code-server（`~/.local/share/code-server/extensions`、Open VSX）と VS Code Desktop（`~/.vscode-server/extensions`、VS Code Marketplace）で別々に入る。Desktop 側には日本語の言語パックしか入っていなかった。
- **対応**:
  - `potofo/development` に、Desktop のサーバーの CLI（`~/.vscode-server/cli/servers/Stable-69047191…/server/bin/code-server --install-extension anthropic.claude-code`）で 2.1.325 を入れた。
  - テンプレートの `dev_tools` にも、Desktop のサーバーがあれば入っているかを確かめ、なければ入れる処理を足した。Desktop のサーバーは、Desktop で一度接続したあとにしか存在しない。拡張機能のフォルダーは全版のサーバーで共通。
  - チュートリアルの拡張機能の表は「code-server・VS Code Desktop」になった。
- **初めて Desktop で接続するワークスペース**: 起動時にはまだサーバーがないので、入るのは次の起動から。最初から入れたい場合は、Windows 側の VS Code の設定 `remote.SSH.defaultExtensions` に `anthropic.claude-code` を入れる（Remote-SSH が接続時に入れる）。
- `potofo/development` は更新（再起動）していない（拡張機能は直接入れたため不要）。

### 7.11 Kiro CLI を入れる（2026-11-15、版 `ja-locale-17-kiro`）

運用者の依頼で、テンプレートに Kiro CLI を入れた。

- **入れ方**: 公式のインストーラー `curl -fsSL https://cli.kiro.dev/install | bash -s -- --no-modify-path`（[kiro.dev/docs/cli](https://kiro.dev/docs/cli/)）。
  - 実行する前に中身を読み、次の点を確かめた。
    - 入れる先は `~/.local/bin/kiro-cli`（`Q_INSTALL_GLOBAL` を付けなければ `/usr/local/bin` には入れない）
    - ダウンロードしたものをマニフェストの SHA-256 で検証する
    - `--no-modify-path` でシェルの設定ファイルを書き換えない
    - 依存は `curl`・`unzip`・`sha256sum`（イメージにある）
  - `dev_tools` スクリプトが、`~/.local/bin/kiro-cli` がないときだけ実行する。失敗しても、ほかのツールのインストールは止めない。更新は `kiro-cli update`。
- **版**: 3.3.0（バイナリ 1 つ、約 222 MB）。設定とログイン情報は `~/.kiro` と `~/.local/share/kiro-cli`（ホームの下なので残る）。
- **チュートリアル**:
  - 表に「Kiro CLI 3.3.0 / `kiro-cli`」を足した。
  - 新しい手順「Kiro CLI を使う」を加えた。ブラウザのない環境なので `kiro-cli login --use-device-flow` でログインすること、`kiro-cli` / `--resume` / `update` の使い方を書いた。
  - tmux の手順に `tmux new -As kiro kiro-cli` の例を足した。
- **確認**:
  - `potofo/development` に直接入れた。`.bashrc` と `.profile` が変わっていないことを確かめた。
  - 試験用のワークスペース `potofo/kiro-test` を新しく作り、Kiro CLI 3.3.0・Claude Code CLI・tmux・Docker（DinD）がすべて入ることを確かめた。確かめたあとで削除した（ボリュームの残り 0）。
- `potofo/development` は更新（再起動）していない（直接入れたため不要）。

### 7.12 チュートリアルが更新されない問題（2026-11-15、版 `ja-locale-18-guide-version`）

- **現象**: Kiro CLI を加えた後も、チュートリアルに反映されていないように見えた。ファイル（code-server・VS Code Desktop の両方）には Kiro CLI が入っていた。
- **原因**: 説明の拡張機能 `potofo.workspace-guide` の版が、ずっと `1.0.0` のままだった。VS Code は拡張機能を版ごとにキャッシュするので、同じ版で中身だけ入れ替えると、古いチュートリアルが表示され続けることがある。
- **対応**:
  - 版を内容から作るようにした（`1.0.<内容の SHA-256 の先頭 7 桁を 10 進にした数>`。今は `1.0.24433546`）。内容が変われば版も変わる。
  - 新しい版が入った場所では、古い版のフォルダーを消す。
- **確認**: `potofo/development` の code-server と VS Code Desktop の両方で `potofo.workspace-guide@1.0.24433546` が有効になり、古い `1.0.0` は消えた。
- **表示するには**: ブラウザの再読み込み、または VS Code Desktop で「開発者: ウィンドウの再読み込み」が必要。
