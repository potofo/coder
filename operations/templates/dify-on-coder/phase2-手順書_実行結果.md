# フェーズ 2 実装手順書 実行結果

- **実施日**：2026-12-05（07:03 から 07:45、JST）
- **対象**：[phase2-手順書.md](phase2-手順書.md)（2 回目のドライランの後の版。[検証結果](phase2-手順書_検証結果.md)）
- **作業者**：<自宅サーバー> の root（Claude Code）。ワークスペース `dify-p2` の作成と Update（2 回）、ブラウザでの確認、D3 の判断は運用者（`potofo`）
- **結論**：**フェーズ 2 の合格条件 1 から 4 を満たした（5 は手順書のとおり実機では確かめていない）。** 新しいワークスペース `dify-p2` で、「Dify」ボタンを押すだけで、持ち主のアカウントにサインインした状態で Dify が開いた。Dify は改造していない。
- **実施で見つかった不具合が 2 つ**あり、どちらも直して版を上げ、手順書（付録 B、付録 C、手順 3）に反映した（§3）。どちらもドライランで見逃したもの。
- **持ち主の ID は UPN ではなくメールアドレスになった**（`DIFY_SSO_UPN_SOURCE=email`）。持ち主のアクセストークンに `upn` クレームが無かった（§1.4 で予想していたとおり）。

---

## 1. 経過

| 時刻（JST） | 手順 | 内容 |
|---|---|---|
| 07:03 | 1 | 事前の確認。すべて合格 |
| 07:04 | 2、3 | モジュール（`sso/` の 5 ファイル）と `main.tf` を作成。構文の確認はすべて合格 |
| 07:04 | 4 | 版 `p2-dify-1.20.0-sso` を登録 |
| 07:1x | 5 | 運用者が `dify-p2` を作成。**起動スクリプトが構文エラー**（`here-document at line 33 delimited by end-of-file`）。Dify の `docker/` の取得までで止まり、何も起動していない（§3 の #7） |
| 07:16 | 5 | `main.tf` の字下げを直し、Terraform 自身に展開させて構文を確かめ、版 `p2-dify-1.20.0-sso-r2` を登録。運用者が Update |
| 07:18 | 5 | Dify は起動し「Dify is up」まで進んだが、**`install.sh bootstrap` が `chmod … Operation not permitted` で失敗**。管理者は作られず、SSO のページは「not ready yet」を返した（§3 の #8） |
| 07:26 | 5 | `install.sh` を直し、同じ状況を再現して直ることを確かめ、版 `p2-dify-1.20.0-sso-r3` を登録。運用者が Update |
| 07:27:39 | 5 | 「configured」「created the Dify admin for the workspace owner」「ready」「helper health HTTP 200」 |
| 07:28 | 6、7.1 | 起動と ID、SSO の動作の確認。すべて合格 |
| 07:3x | 7.2 | 運用者のブラウザでの確認。すべて合格 |
| 07:3x | 8 | 隔離と秘密の確認。すべて合格 |
| 07:3x | 9 | D3：運用者が「受け入れる」を選んだ |
| 07:4x | 10 | 記録とパッケージ |

---

## 2. 手順ごとの結果

### 2.1 手順 1：事前の確認

| 確認 | 結果 |
|---|---|
| テンプレート | `p1-dify-1.20.0-app` が Active |
| ワークスペース | `potofo/dify-p1` だけ |
| 持ち主の Entra の UPN とメールアドレス | どちらも取れた。ハッシュは UPN が `539dfd57…`、メールアドレスが `25c5c798…`（改行なし、小文字） |
| ホスト | メモリの available 41 GiB、ディスクの空き 802 GB |

### 2.2 手順 2、3：ファイルの作成と構文の確認

| 作ったもの | 内容 |
|---|---|
| `templates/dify-on-coder/sso/` | `sso.py`、`gateway.conf`、`compose.sso.yaml`、`install.sh`（755）、`README.md`。手順書の付録 B と同一であることを確かめた |
| `templates/dify-on-coder/main.tf` | 付録 C の差分（実施の後の版） |
| `secrets/dify-on-coder.variables.yaml` | `sso_enabled: true` を追加（`secrets.example/` には `false` の見本） |
| `templates/dify-on-coder/README.md` | シングルサインオンの行と、変数 `sso_enabled` を追加 |

構文の確認は、`install.sh`、`sso.py`、`gateway.conf`（`nginx -t`）、`terraform validate`、`terraform fmt -check`、`lock unchanged` がすべて通った。**ただし、起動スクリプトの bash の構文は、この確認では調べられていなかった**（§3 の #7）。

### 2.3 手順 4、5：登録とワークスペースの作成

| 版 | 内容 | 結果 |
|---|---|---|
| `p2-dify-1.20.0-sso` | 最初の登録 | ロックファイルの警告なし。登録した版に `sso/` の 5 ファイルが入っていた。`dify-p2` の起動スクリプトが構文エラー（#7） |
| `p2-dify-1.20.0-sso-r2` | `main.tf` の字下げを直した | 起動スクリプトの構文は通ったが、`bootstrap` が権限で失敗（#8） |
| `p2-dify-1.20.0-sso-r3` | `install.sh` を直した | 「ready」まで進んだ。いま Active で、`dify-p2` はこの版（healthy） |

`dify-p1` は Update していない。

### 2.4 手順 6：起動と ID の確認

| 確認 | 結果 |
|---|---|
| 1) サービス | running 17 個（Dify の 15 個、`sso_gateway`、`sso`）、exited 1 個（`init_permissions`） |
| 2) モジュールのファイル | 4 ファイルとも、テンプレートと同じ（sha256） |
| 3) 秘密のファイル | `secret` は 700 `coder`、`admin.json` は 600 `coder`。パスワードは、起動スクリプトのログにも `sso` と `sso_gateway` のログにも 0 件 |
| 4) ID | `DIFY_SSO_UPN_SOURCE=email`。`.env` の `DIFY_SSO_UPN` と `admin.json` の `email` のハッシュは、どちらも `25c5c798…` で、手順 1 のメールアドレスのハッシュと一致した |
| 5) 待ち受け | `127.0.0.1:8080`（ゲートウェイ）だけ。Dify の nginx は `:0`（公開されていない） |
| 6) 振り分け | `/` は 302 で `/sso/login` へ、`/sso/healthz` は 200、`/console/api/setup` は `{"step":"finished",...}` |

### 2.5 手順 7：SSO の動作

**7.1 ワークスペースの中で**

| 確認 | 結果 |
|---|---|
| `/sso/login` | 302 で `/apps` へ。Cookie は `access_token`、`refresh_token`、`csrf_token` の 3 つ |
| サインインしたアカウント | プロフィールの Email のハッシュが `25c5c798…`（手順 6 の 4 と一致） |
| `next` | `/explore` はそのまま、`//evil.example` は `/apps` に置き換わる |

**7.2 ブラウザで（運用者）**：7-1 から 7-6 がすべて合格。

| # | 確認 | 結果 |
|---|---|---|
| 7-1 | シークレットウィンドウで Coder にサインインし、「Dify」ボタン | Dify のサインイン画面を出さずに、アプリ一覧が出た |
| 7-2 | アカウントの Email | 持ち主の Coder のメールアドレス |
| 7-3 | Dify の Cookie を消してボタンを押す | 再びサインインした状態で出た（Cookie の消し方は、Chrome のアドレスバーのサイト情報か、開発者ツールの Application → Cookies） |
| 7-4 | サインアウト | `/signin` で止まった（行き来しない） |
| 7-5 | ボタンを押す | サインインした状態で出た |
| 7-6 | ワークフローのコード実行ノードのテスト実行 | 成功 |

### 2.6 手順 8：隔離と秘密

| 確認 | 結果 |
|---|---|
| 未ログイン | `/`、`/sso/login`、`/sso/healthz` のどれも 303 で `coder.<公開ドメイン>/api/v2/applications/auth-redirect` へ |
| 別ユーザー（`claude-operator`） | `/`、`/sso/login` ともに 404 |
| ワークスペースの IP | 8080、8090 に届かない |
| エージェントのログ | パスワードの形の文字列は 0 件 |

合格条件 5（Entra で無効にした人は入れない）は、手順書のとおり実機では確かめていない（Coder のセッションが Entra のリフレッシュで切れることによる）。

### 2.7 手順 9：D3

Coder の Owner は、全ワークスペースのアプリに接続できる（v2.39.1 の `coderd/rbac/roles.go`。ドライランで確認）。SSO があると、Owner がほかの人の「Dify」を開けば、その人の Dify の管理者としてサインインされる。

**運用者の判断：受け入れる**。Owner は管理者として信頼する。今の利用者は Owner 自身だけ。利用者が増えるときに、`CODER_DISABLE_OWNER_WORKSPACE_ACCESS=true` を見直す。

### 2.8 手順 10：記録とパッケージ

| 作業 | 結果 |
|---|---|
| `secrets/placeholders.tsv` | `<UPN(potofo)>` を追加（今回は UPN が使われなかったので、文書には出てこない） |
| [plan.md](plan.md) | ステータス、D2（A に決定し実施済み、U1）、D3（受け入れる）、フェーズ 2 の 2-1 から 2-8 のチェック |
| README、`templates/README.md` | ステータスと版（`p2-dify-1.20.0-sso-r3`）を更新 |
| テンプレートの zip | `dist/dify-on-coder-template-p2-dify-1.20.0-sso.zip`（20 KB、`sso/` を含む）と `.sha256`。`INSTALL.md` にシングルサインオンの節を追加 |
| モジュールの zip | `dist/dify-sso-module-p2.zip`（7 KB、`dify-sso/` に 5 ファイル）と `.sha256`。展開して、リポジトリの `sso/` と同一であることを確かめた |
| 秘匿値の検査 | `ops/render-secrets.sh check` は終了コード 0（zip を文字列として読む警告は出るが、検査は通る） |
| コミット | 未実施（運用者の指示を待つ。`dist/` の zip は `git add -f`） |

---

## 3. 実施で見つかった不具合（反映済み）

| # | 重要度 | 内容 | 原因 | 直し方 |
|---|---|---|---|---|
| 7 | 🔴 起動しない | **起動スクリプトが構文エラー**（`warning: here-document at line 33 delimited by end-of-file (wanted 'EOF')`、`syntax error: unexpected end of file`） | `main.tf` の `coder_script.dify` で、モジュールのファイルを書き出す補間 `${local.sso_write}` の行を行頭に置いていた。Terraform の `<<-` は、補間の行も含めて最も浅い字下げの分だけを取り除くので、字下げが 0 になり、何も取り除かれなかった。内側のヒアドキュメント（`.env` を書く部分）の終わりの `EOF` が行頭に来ず、bash が終わりを見つけられなかった | 補間の行を、ほかの行と同じく字下げする（`      ${local.sso_write}`）。版 `p2-dify-1.20.0-sso-r2` |
| 8 | 🔴 SSO が働かない | **`install.sh bootstrap` が `chmod: changing permissions of '/home/coder/dify-sso/secret': Operation not permitted` で失敗**。管理者が作られず、`/sso/login` は「Single sign-on is not ready yet」 | 起動スクリプトは `configure` の後に Compose を起動する。その時点で `~/dify-sso/secret` が無く、`sso` コンテナのバインドマウントのために、ワークスペースの dockerd（root）が root の持ち物として作った。`bootstrap` は `coder` ユーザーで権限を変えられなかった | `install.sh` に `secret_dir` を足し、`configure`（Compose の起動前）でフォルダを `coder` の持ち物として作る。すでに root の持ち物なら `sudo -n chown` で直す。`dify-p1` の中で root の持ち物のフォルダを作って再現し、`coder` 700 に直ることを確かめた。版 `p2-dify-1.20.0-sso-r3` |
| 9 | 🟡 低 | 手順 6 の 1 のサービスの集計が、状態ごとにまとまらずに表示された（`5 running`、`1 exited`、`12 running`）。数は合っていた | サービス名で並べた後に状態を数えていた | 状態だけを並べて数える形にした |

**ドライランで見逃した理由**：

- #7：ドライランでは、起動スクリプトを Python で展開していた。その処理が、補間を差し込んでから字下げを取り除いていて、Terraform の実際の順序と逆だった。手順 3 に、**Terraform 自身に起動スクリプトを展開させて `bash -n` にかける確認**を足した（展開用の構成は [phase2-render-check.py](phase2-render-check.py) が作る）。この確認は、直す前の書き方で、運用者のログと同じエラー（33 行目のヒアドキュメント）を再現し、直した書き方では通る。
- #8：ドライランでは、`secret` フォルダを先に作ってから使い捨ての環境を動かしていたので、起動の順序の問題が表に出なかった。

---

## 4. 持ち主の ID について

- 取り出し元は `email`。持ち主のアクセストークン（Entra、Graph 向け）に `upn` クレームが無かった。持ち主は外部の Microsoft アカウントをテナントに迎えたメンバーで、その UPN は `…#EXT#@<テナント>.onmicrosoft.com` の形（§1.4）。
- Dify の管理者は、持ち主の Coder のメールアドレス（`<管理者メール(Microsoftアカウント)>`）で作られた。SSO の目的（Coder でサインインした本人が、そのまま自分の Dify に入る）は満たしている。
- 本当の UPN を Dify のアカウントにしたい場合は、Entra のアプリ `potofo-coder` に `upn` の任意クレームを足す（外部アカウントでは `include_externally_authenticated_upn` も要る）。Entra の変更なので、運用者が決める。すでに作られた `dify-p2` の管理者は変わらない（新しいワークスペースから反映される）。

---

## 5. いまの状態

| 対象 | 状態 |
|---|---|
| テンプレート `dify` | 版 `p2-dify-1.20.0-sso-r3` が Active（`sso_enabled = true`） |
| `potofo/dify-p2` | 起動中、healthy。版 `p2-dify-1.20.0-sso-r3`。Dify の管理者は持ち主のメールアドレス |
| `potofo/dify-p1` | 変えていない（版 `p1-dify-1.20.0-app`、SSO なし） |
| Coder 本体、前段、Entra | 変えていない |

## 6. 残っている作業

1. **コミット**：運用者の指示を待つ。対象は `templates/dify-on-coder/`（`sso/`、`main.tf`、`README.md`）、`dist/` の zip（`git add -f`）、`secrets.example/`、`templates/README.md`、`operations/templates/dify-on-coder/` の文書と `phase2-render-check.py`。
2. ~~**ホストの不要なファイル**~~：作業中のコマンドの誤りで、ホストのルートに空のファイル `/rendered.sh`（0 バイト）ができた。削除は安全確認で止められたので、運用者が 2026-12-05 に `rm /rendered.sh` で消した（削除済みを確認）。
3. **任意**：`dify-p1` は SSO なしのまま残っている。不要なら運用者が削除する。
