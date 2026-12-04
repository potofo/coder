# Dify on Coder — フィジビリティ調査

対象は [構成案（README）](../README.md)。調査エージェントが公式資料・公式ソースを確認した結果をまとめた。Dify CE のソース確認は **1.20.0** を基準とする。本番設定の変更や実機 PoC は行っていない。

## 結論

- **管理画面での二重ログインを許容するなら、CE を無改造で利用者ごとに払い出す PoC に進める。** Coder で入口を本人に限定しても、Dify の管理画面は独自のログインとセッションを持つ。[1][2]
- **Coder ログインだけで Dify 管理画面にも入りたいなら、無改造 CE と Coder Apps だけでは成立しない。** 公式 SSO のある Enterprise を優先比較し、独自 SSO は本体改修・保守が必要になる前提で評価する。[2][5][22]
- **APIM 用の本人委任トークンは別の問題。** Coder External Auth で取得・更新できる根拠はあるが、実際の Entra テナントと APIM で期限をまたぐ動作は未確認。[12][13][14]

## 1. SSO：どの画面に、どの本人情報が必要か

| 要件 | 成立見込みと条件 |
| --- | --- |
| 管理画面で別ログイン可 | CE のままで PoC 候補。Coder App の `share = "owner"` で入口を本人に限定し、各インスタンスで管理者の初回セットアップを行う。[1][2][3] |
| 公開 Web アプリだけ Coder ログインで使いたい | 本人限定の Coder App 内に Dify の Web アプリを置き、Dify 側は匿名利用とする案。これは入口認証であり、Dify 内での本人識別や SSO ではない。管理画面には別途ログインする。[1][4] |
| 管理画面も、または Web アプリ内の本人識別も SSO 必須 | 同じ IdP を Coder と Enterprise に設定し、資格情報の再入力なしに対象画面に入れるか検証する。Enterprise の内部メンバー向けと外部利用者向け SSO は別。公式本番デプロイは Helm が前提で、CE の Compose をそのまま置き換える想定にしない。[5][21][22] |

### 自作・第三者モジュールを差し込めるか

確認範囲では、既存 UI の**正式なログインとセッション発行**を差し替える公開プラグイン拡張点は見つからなかった。Endpoint は独自の HTTP 窓口を追加する仕組みで、Tool OAuth はツールが外部サービスにアクセスするための認可。どちらも既存 UI の SSO プラグインではない。[6][23][24]

外部認証プロキシ単体は入口を守る方式と考える。Dify 内でも本人・権限を扱う独自 SSO が必須なら、ベンダーが別の正式手段を示さない限り、Dify 本体のフォークを前提に、アカウントとの紐付け、失効、セキュリティ更新、アップグレード時の回帰試験を見積もる。[1][2][6]

### ライセンスは技術可否と別に確認

CE 1.20.0 のライセンス原文で、独自 SSO 実装を一律禁止する条項は調査範囲では見当たらなかった。ただし、Enterprise の有償機能を解除してよいという意味ではない。原文にはマルチテナント利用の書面承認とフロントエンドの表示に関する条件があり、テナントを Dify の workspace と定義している。[7]

各利用者が単一 workspace の独立した Dify を持つ構成は、一つの Dify に複数 workspace を入れる構成とは技術的に異なる。ただし、共通基盤から組織が一括提供する形態の扱いは、この調査だけでは断定しない。運用主体、利用者範囲、各インスタンスと workspace の対応、独自改修の有無を示し、採用前に LangGenius へ書面で確認する。[7]

## 2. Coder 上の隔離・公開・永続化

- **隔離：** ホストの Docker ソケット共有と特権 DinD は採用しない。Sysbox とワークスペース専用 Docker を候補に、ホスト OS・カーネル・cgroup・ストレージの組み合わせ、および Dify Sandbox の動作を確認する。VM 相当の隔離が必須なら別案を検討。[8][9][11]
- **公開：** Coder Agent から到達可能なワークスペース内ループバック上の Nginx を、本人限定 Coder App に接続する案。初回セットアップ・コンソール・Web アプリ・API に、未認証や別ユーザーが通れる直接経路を作らない。Compose のプラグインデバッグ用など、不要なポート公開は外す。[1][3][11]
- **永続化：** DB、ベクトル DB、アップロード、プラグインデータと復元用設定を、利用者ごとの永続領域に分ける。停止・再作成後の復元と、ワークスペース削除時の消去・バックアップ保持は別要件とする。[10][11]

## 3. APIM 認証と OpenAI 互換

- **本人委任：** Coder ログイン用トークンを転送せず、別の Entra アプリ登録と Coder External Auth で APIM が保護する API の委任スコープと `offline_access` を要求する案。APIM 側で発行元・テナント・宛先・スコープと、利用者別 API への権限を確認する。同じ宛先を共有する場合、URL を分けるだけで他人の API へのアクセスを防げるとは扱わない。[12][15][16]
- **更新：** ワークスペースの認証プロキシは Agent の認証コンテキストで `coder external-auth access-token <provider>` を呼ぶ。リフレッシュトークンは Coder 側で管理する案で、アクセストークンの取得失敗時は転送しない。初回同意後にブラウザなしで更新できること、失効・条件付きアクセス時の再認可は実テナントで検証する。[13][14][25]
- **モデルアクセス：** Dify の OpenAI 互換プラグインから、固定の内部プロキシを経由して利用者専用 APIM に接続する。ストリーミングの逐次表示と、埋め込みを使った文書取り込み・検索を両方テストする。トークンはログや共通テンプレートに残さない。[17][18]

## 4. 容量：11 コンテナ想定は再確認

公式の最低要件は 2 CPU コア・4 GiB RAM。これは 16 GB のホストで何人動くかを保証する値ではない。調査エージェントが公式 **1.20.0** の Compose と既定プロファイルを静的に照合したところ、選ばれるのは初期化用 1 件を含む **21 サービス定義**。実行中のコンテナ数ではない。採用バージョンを固定し、`docker compose config --services` と実際の稼働内訳を確認する。[11][19][20]

## PoC の合格条件

1. **1 人で起動・隔離を確認：** 本人だけが初回セットアップと Web/API に到達できる。別ユーザー・未認証・直接接続は拒否される。再開と計算コンテナ再作成後に文書、ワークフロー、管理アカウントが残る。削除時の扱いも合意どおり。
2. **SSO 要件を決めて検証：** 二重ログイン可なら CE のログインが機能すること。SSO 必須なら、新規ブラウザで Coder ログイン後、対象画面に追加の資格情報入力なしで入り、Dify 側でも本人と権限が一致すること。
3. **APIM の期限をまたぐ：** 初回同意後、ブラウザを閉じたままトークン期限をまたいで呼び出せる。利用者 A の資格情報で B の API は拒否される。委任取り消し後は安全に停止し、再認可で復旧する。チャットの逐次表示と文書取り込み・検索も通ること。
4. **2 人で負荷を測る：** コールドスタート、代表文書の同時取り込み、検索・ワークフローを同時実行し、メモリ、CPU、応答時間を記録。OOM、予期しない再起動、持続的なスワップがないこと。ピーク時 `MemAvailable ≥ 2 GiB` は暫定の余力基準で、未達時は 2 人運用を承認しない。

## Sources

[1] https://github.com/coder/terraform-provider-coder/blob/main/docs/resources/app.md — Coder App: shareと公開方式
[2] https://github.com/langgenius/dify/blob/1.20.0/api/controllers/console/auth/login.py — Dify CE 1.20.0: コンソールのログイン実装
[3] https://github.com/langgenius/dify/blob/1.20.0/api/controllers/console/setup.py — Dify CE 1.20.0: 初回セットアップ実装
[4] https://github.com/langgenius/dify/blob/1.20.0/api/services/web_passport_service.py — Dify CE 1.20.0: Webアプリの認証実装
[5] https://enterprise-docs.dify.ai/en/3.13.x/administer/sso/introduction — Dify Enterprise: 内部・外部SSO
[6] https://docs.dify.ai/en/develop-plugin/getting-started/choose-plugin-type — Dify: 公開プラグイン種別
[7] https://github.com/langgenius/dify/blob/1.20.0/LICENSE — Dify CE 1.20.0: ライセンス原文
[8] https://coder.com/docs/admin/templates/extending-templates/docker-in-workspaces — Coder: ワークスペース内のDocker
[9] https://github.com/nestybox/sysbox/blob/master/docs/distro-compat.md — Sysbox: ホストOSの互換表
[10] https://coder.com/docs/admin/templates/extending-templates/resource-persistence — Coder: リソースの永続化
[11] https://github.com/langgenius/dify/blob/1.20.0/docker/docker-compose.yaml — Dify 1.20.0: Compose定義
[12] https://coder.com/docs/admin/external-auth — Coder: External Auth
[13] https://coder.com/docs/reference/cli/external-auth/access-token — Coder CLI: external-auth access-token
[14] https://github.com/coder/coder/blob/main/coderd/externalauth/externalauth.go — Coder: External Authと更新処理の実装
[15] https://learn.microsoft.com/en-us/entra/identity-platform/scopes-oidc — Microsoft Entra: 委任スコープとoffline_access
[16] https://learn.microsoft.com/en-us/azure/api-management/validate-azure-ad-token-policy — Azure APIM: Entraトークンの検証
[17] https://github.com/langgenius/dify-official-plugins/tree/main/models/openai_api_compatible — Dify: OpenAI API Compatibleプラグインの公式ソース
[18] https://learn.microsoft.com/en-us/azure/api-management/how-to-server-sent-events — Azure APIM: SSEの取り扱い
[19] https://docs.dify.ai/en/self-host/deploy/quick-start/docker-compose — Dify: Composeクイックスタートと最低要件
[20] https://github.com/langgenius/dify/blob/1.20.0/docker/.env.example — Dify 1.20.0: 既定のComposeプロファイル
[21] https://enterprise-docs.dify.ai/en/3.13.x/deploy/test-production/production-deployment — Dify Enterprise: Helmでの本番デプロイ
[22] https://dify.ai/pricing/dify-enterprise — Dify: Enterpriseの公式機能比較
[23] https://docs.dify.ai/en/develop-plugin/dev-guides-and-walkthroughs/endpoint — Dify: Endpointプラグイン仕様
[24] https://docs.dify.ai/en/develop-plugin/dev-guides-and-walkthroughs/tool-oauth — Dify: Tool OAuth仕様
[25] https://learn.microsoft.com/en-us/entra/identity-platform/refresh-tokens — Microsoft Entra: リフレッシュトークンと失効
