# スキル・エージェント

seabat-skills プラグインに収録しているスキル・エージェントの説明と使い方です。インストールは [README](../README.md) を参照してください。

名前はプラグインの名前空間付きで `seabat-skills:<name>` になります。他に同名のスキルがなければ、名前空間なしの `/<name>` でも起動します。

## おすすめの使い方

まずは、したいことに合わせて次のコマンドから使い始めてください。ここにないスキル・エージェントの多くは、
これらのコマンドの中から自動で呼ばれます（詳細は下の「[スキル](#スキル)」「[エージェント](#エージェント)」）。

| ユースケース | 何をするか | コマンドの例 |
|---|---|---|
| 準備（プロジェクトごとに最初に一度） | プロジェクトを調べて、各スキルが読むプロファイル `.claude/seabat-skills/profile.md` を作る。プラグインを更新したら、もう一度実行して増えた項目を埋める | `/seabat-skills:sync-project-profile` |
| 機能の開発（新規・改善） | 要件を渡すと、設計・実装・レビュー・テストをエージェントが進める。人は設計と結果を承認する | `/seabat-skills:feature-workflow 一覧を名前順に並べ替える`（小さな修正は `--quick`） |
| リリース（Git Flow） | ① `develop` の先頭から `release/x.y.z` を作る ② バージョンを上げ、ストア向けリリースノートを作り、`release/x.y.z` への PR を作る ③ リリース後、`main`・`develop` への PR を作り、マージ後にもう一度呼ぶとタグ（GitHub Release）を付けて `release/x.y.z` を消す（PR のマージは人が行う） | ① `/seabat-skills:start-release-branch 1.5.0` ② `/seabat-skills:create-pr-to-release` ③ `/seabat-skills:finish-release-branch` |
| 日々の作業 | 変更をまとまりごとに commit する、feature ブランチを作る、PR を作る | `/seabat-skills:commit-changes`、`/seabat-skills:create-feature-branch`、`/seabat-skills:create-pr` |
| 開発以外 | ディスク容量の整理、画面収録の GIF 変換 | `/seabat-skills:free-disk-space quick`、`/seabat-skills:generate-gif` |

## 使い方

スキル名をスラッシュコマンドとして呼び出すか、依頼の内容から自動で起動します。

```
/commit-changes             # 変更をまとまりごとに commit する
/seabat-skills:feature-workflow     # 要件を渡して、設計〜テストをエージェントに任せて進める
/create-feature-branch             # 要件を伝えて develop から feature ブランチを作る
/free-disk-space quick      # 既知のキャッシュだけを集計する簡易モード
/free-disk-space deep       # ホーム全体まで掘り下げる DEEP モード
/generate-gif               # 変換元の動画を指定して GIF に変換する
/replace-app-icons              # 画像 2 枚と背景色を指定してアプリアイコンを差し替える
/refine-kotlin             # 解析対象のファイル・ディレクトリを指定して改善提案を受ける
/create-pr                  # 現在のブランチから PR を作成する
/start-release-branch 1.5.0   # develop の先頭から release/1.5.0 を作る
/create-pr-to-release       # バージョン確認・リリースノート作成のうえ release ブランチへ PR を作成する
/finish-release-branch       # release ブランチを main・develop へ PR し、マージ後にタグを付けて消す
/increment-app-version 1.5.0    # Android と iOS のアプリバージョンを 1.5.0 に更新して commit する
/verify-regression --affected   # 差分の影響を受けるリグレッションケースを選ぶ
/operate-android-app        # Android アプリの画面を操作して動作を確かめる
/sync-project-profile       # プロジェクトを調べてプロファイルを作る（あれば最新のテンプレートに合わせる）
```

「変更をコミットして」「この要件で feature ブランチを作って」「ディスク容量を空けて」「この画面収録を gif にして」「PR を作成して」のような依頼でも起動します。

## スキル

「プロファイル」は、各プロジェクトのルートに置く seabat-skills のプロファイル `.claude/seabat-skills/profile.md` のことです（[feature-workflow のセットアップ手順](#feature-workflow-のセットアップ手順)）。
feature-workflow を使わず、verify-regression・operate-android-app などを単独で使うプロジェクトも同じファイルに値を書きます。
seabat-skills の設定は `.claude/seabat-skills/` にまとめます。1つのスキルだけが使う設定（操作レシピ・テストケース集など）はスキル名のフォルダ（例: `.claude/seabat-skills/verify-regression/test-cases.md`）に、複数のスキルが使う設定（プロファイル・失敗時スクリーンショット）は直下に置きます。プロファイル以外の場所はプロファイルに書いたパスで決まるため、この配置は推奨です。

3.0.0 でプロファイルを `.claude/seabat-skills/profile.md` に移しました（2.6.1〜2.6.x は `.claude/seabat-skills-profile.md`、2.6.0 までは `.claude/feature-workflow.md`、それより前は `.claude/dev-flow.md`）。
旧パスのファイルは読まれません。`.claude/seabat-skills/profile.md` がないと、プロファイルを読むスキル・エージェントは作業を始めずに止まり、移すか `/seabat-skills:sync-project-profile` で作るよう案内します（差分判定スクリプトは `ERROR` で止まります）。プラグインを更新したら、使う前に移してください。
移すには、プロジェクトで次を実行して commit します。

```bash
mkdir -p .claude/seabat-skills
git mv .claude/seabat-skills-profile.md .claude/seabat-skills/profile.md   # 旧パスが .claude/feature-workflow.md・.claude/dev-flow.md なら、そのファイルを移す
```

### feature-workflow と開発エージェントが使うスキル

| スキル | 説明 | 前提 |
|---|---|---|
| `/seabat-skills:feature-workflow` | 要件を受け取り、設計・実装・レビュー・テストの各工程を開発エージェントに任せて進める進行役（承認は設計後と結果確認の2回。commit は各工程で変更のまとまりごとに作られ、設計書・テストケース集への記録だけは工程 8 でファイルごとに1件にまとめる）。使い方: `/seabat-skills:feature-workflow [--quick] [--device <platform>] <要件>`。リグレッションテストは、プロファイルの「リグレッション」節で「する」にしたプロジェクトだけで行う（既定: しない）。`--quick` は設計書を作らず作業メモで進め、受け入れテストの端末での確認を絞り（[補足](#軽量モードの受け入れテスト)）、リグレッションテストも省略する軽量モード。差戻しは必須指摘・テスト失敗のみ最大3周。ブランチ作成は既定で `seabat-skills:create-feature-branch`（Git Flow 向け）を使い、Git Flow 以外のプロジェクトはプロファイルの「役割とスキル」節の「ブランチ作成」行で自前のスキルに替える。モデルからは自動起動しない | プロファイル、Git Flow の開発ブランチ（「ブランチ作成」行で別のスキルを指定した場合は不要） |
| `/seabat-skills:sync-project-profile` | プロファイルと操作レシピを、プロジェクトを調べて作る。KMP / CMP・Android・iOS はコマンド・ブランチ・アプリのコードのパス・起動手順（ビルド・インストール・起動）などを同梱スクリプトで調べ、人が決める値は既定値で埋めて「要確認」と示し、調べても既定値でも決まらない値は `<未決定>` と書く（わざと空にする項目は空欄。`<未決定>` の項目は同期のたびに一覧にする）。それ以外の種類は全項目を質問で埋める。プロファイルがあれば、テンプレートで増えた節・項目と、空欄・`<未決定>` の項目だけを埋める（値が入った項目は、調べた値と違っても変えない）。失敗時スクリーンショットの保存先が `.gitignore` になければ足す（同期モードでは候補に出す）。作るプロファイルは `/seabat-skills:feature-workflow` が動くものにする。Git Flow の開発ブランチ `develop` がなければ、`develop` を作るか自前のブランチ作成スキルにするかを尋ね、作るなら承認を得て既定ブランチから作る（push も確認する）。承認を得てから書き、commit はしない。`/seabat-skills:feature-workflow` はプロファイルがないとき、確認してからこのスキルで作り、同じ要件で続ける（作ったファイルは feature ブランチを作った直後に独立した commit にする）。操作レシピの画面遷移などと、リグレッションのテストケース集は作らない | `git`、`python3` |
| `seabat-skills:write-design-doc` | 設計書（置き場所・ファイル名はプロファイルの「設計書」節）または小さな修正向けの作業メモを、受け入れ条件（`AC-n`・検証タグ `[単体]`/`[端末]`）中心の決まった形式で作成する | プロファイル |
| `seabat-skills:gather-project-context` | 作業内容に関係するルール・スキル・プロファイル設定を、CLAUDE.md の索引とルールの判定基準から動的に選び、要点を返す。開発エージェントが作業開始時に呼ぶ | プロファイル（なくても CLAUDE.md とルールで動く） |
| `seabat-skills:verify-build` | プロファイルに定義された整形・lint・単体テスト・ビルドのコマンドを実行し、ログを要約して失敗原因を分類する（`quick`: 実装者の引き渡し前 / `full`: テスト工程） | プロファイル |
| `seabat-skills:write-unit-tests` | 既存テストの書き方を読み取って合わせ、受け入れ条件（`[単体]`）と差分から単体テストを追加し、受け入れ条件との対応表を作る | プロファイル（なければ既存テストから推定） |
| `seabat-skills:verify-acceptance` | 受け入れ条件から受け入れテストケース（目的・手順・期待）を作成し（`create`）、プロファイルの操作スキルを使って端末・実行環境で実行・記録する（`run`）。テストデータにはプロファイルの接頭辞を付け、終了時にそれだけを削除する | プロファイル |
| `seabat-skills:verify-regression` | Android と iOS の両方を持つアプリ（KMP / CMP）のリグレッションテスト（既存機能のデグレ確認）。プロファイルの「リグレッション」節のテストケース集を現在のコードと照合して棚卸しし、差分から影響を受けるケースを選ぶ選定モード（`--affected`）と、プロファイルの操作スキルで端末を操作してケースを実行し、結果（PASS / FAIL / 環境起因 / SKIP）を記録する実行モード（`--no-record` で記録せず記録値を返す）を持つ。プロファイルの「リグレッション」行に指定すると、テスト工程の `seabat-skills:tester` から呼ばれる。テストケース集のひな形（書き方の決まりと例）を `test-cases-template.md` として同梱し、ケース集のファイルがなければその場所を示して止まる | プロファイル（「リグレッション」節と、「プラットフォーム」節の `android` / `ios` の行） |
| `seabat-skills:operate-android-app` | Android アプリをエミュレータ / 実機で操作する。Android CLI と adb で UI レイアウトの取得（`layout` / `layout --diff`）・タップ・テキスト入力・スワイプを行い、トークン節約の規則に従って画面を確かめる。起動手順（端末の決定・ビルドとインストール・アプリ起動）・画面遷移マップ・機能別の確認手順は、プロファイルの「プラットフォーム」節の `android` の行の「操作レシピ」列が指すプロジェクトのファイルから読む。レシピのひな形 `recipe-template.md` を同梱し、レシピがなければ端末の準備はその場所を示して止まる（起動中のアプリの画面操作だけは続ける）。プロファイルの「操作スキル」列に指定すると、`seabat-skills:verify-acceptance`・`seabat-skills:verify-regression` から呼ばれる | Android CLI（`android` コマンド）、`adb`、プロファイルの操作レシピ（端末の準備をする場合） |
| `seabat-skills:operate-ios-app` | iOS アプリをシミュレータ / 実機で操作する。Maestro MCP で UI 階層の取得（`inspect_screen`）・タップ・テキスト入力・スワイプを行う。起動中のシミュレータを先に確かめてから対象を決め、Simulator.app を前面化する。起動手順・画面遷移マップ・機能別の確認手順は、プロファイルの「プラットフォーム」節の `ios` の行の「操作レシピ」列が指すプロジェクトのファイルから読む。レシピのひな形 `recipe-template.md` を同梱し、レシピがなければ端末の準備はその場所を示して止まる（起動中のアプリの画面操作だけは続ける）。プロファイルの「操作スキル」列に指定すると、`seabat-skills:verify-acceptance`・`seabat-skills:verify-regression` から呼ばれる | Xcode（`xcodebuild`・`xcrun simctl`）、Maestro CLI、Maestro MCP の登録（サーバー名 `maestro`。`claude mcp add -s user maestro -- maestro mcp`。ツール名 `mcp__maestro__*` は登録名に依存する）、プロファイルの操作レシピ（端末の準備をする場合） |
| `seabat-skills:propose-agent-doc-updates` | 開発中に得た知見を、エージェントが読むプロジェクトの文書（ルール・プロファイル・操作レシピなど）への更新提案としてまとめる。文書は書き換えない（[仕組み](#開発中の気づきをルールと操作レシピに反映する仕組み)） | プロファイル |
| `seabat-skills:apply-agent-doc-updates` | 承認された提案を既存の書式に合わせて反映し、ルールを再検査して、実装とは別の commit にする。プラグインのスキル・エージェントへの提案は反映せず、seabat-skills 側で別途対応する | プロファイル |
| `seabat-skills:update-readme` | プロファイルの「README」節に定義された README ごとの管轄セクションと情報源を読み、ずれている箇所だけを直す。プロファイルの「README 更新のきっかけ」節のパスのファイルを変えたときや、依頼されたときに使う。`/feature-workflow` の中では工程 9 の `seabat-skills:doc-updater` が `--no-confirm` で呼ぶ | プロファイルの「README」節 |
| `seabat-skills:check-project-rule-compliance` | プロジェクトのルール（既定 `.claude/rules/`）の全ルールに現在の差分が準拠しているかを、各ルールの末尾の「## 判定基準」節（以前の見出し「## 判定基準（check-project-rule-compliance）」も可）に従ってレビューする（判定は差分の追加・変更行のみ。必須は FAIL、推奨は WARN）。指摘・修正案の提示のみ行う。`--staged` で pre-commit フック用の判定マーカーを出す。`seabat-skills:code-reviewer` からも呼ばれる | ルールファイル（既定 `.claude/rules/`） |
| `seabat-skills:create-feature-branch` | Git Flow の feature ブランチを作る。要件から `feature/<動詞始まりの kebab-case>` の名前を作り、`develop` を fast-forward で最新にしてから切る。`develop` に未マージの `feature/*` 上や同名ブランチがある場合はそれを使う（マージ済みなら使わない。hotfix・release は扱わない） | `git`、Git Flow の開発ブランチ（`develop`。`git flow init` 済みならその設定に従う） |
| `seabat-skills:commit-changes` | 変更をまとまりごとの小さな commit にする。メッセージの形式は commit ルール（CLAUDE.md・CONTRIBUTING.md・`.claude/rules/` 等）を優先し、なければ直近の git log に合わせる。修正を原因の commit に統合する fixup / autosquash、pre-commit フックによる中止（自動整形・FAIL）にも対応する | `git`（autosquash の非対話実行は Git 2.44 以降） |
| `seabat-skills:create-pr` | 現在のブランチから Pull Request を日本語で作成する。ベースブランチの自動検出、未コミット変更のコミット、push までを行う | `git`、認証済みの `gh` CLI |

### リリースに使うスキル

| スキル | 説明 | 前提 |
|---|---|---|
| `/seabat-skills:increment-app-version` | KMP / CMP プロジェクトの Android（`versionCode` / `versionName`）と iOS（`CURRENT_PROJECT_VERSION` / `MARKETING_VERSION`）のアプリバージョンを同じ値に更新し、対象ファイルだけを commit する。対象はプロジェクトから自動検出し、対象ファイルにあるバージョンの記載はすべて同じ値に揃える（変数参照で書かれたバージョンは対象外）。引数なしならマイナー +1 の案を示す。push・PR は行わない。バージョン更新の依頼か `/seabat-skills:create-pr-to-release` から起動する（バージョン更新を求められていない作業の途中では起動しない） | KMP / CMP プロジェクト、`git`、`python3` |
| `/seabat-skills:start-release-branch` | Git Flow のリリースの開始。開発ブランチ（`develop`）の先頭から `release/X.Y.Z` を作って origin に push する（push の前に確認する）。版は引数か、前回のリリース（GitHub Release、なければタグ）のマイナー +1 の案を確認して決める。同名のブランチ・タグがある、前回より新しくない版は止まる。版の更新とリリースノートは作らない（作成後に `/seabat-skills:create-pr-to-release` で行う） | `git`、Git Flow の開発ブランチ。前回のリリースを GitHub Release から求める場合は認証済みの `gh` CLI |
| `/seabat-skills:create-pr-to-release` | Git Flow のリリース準備。本番ブランチとアプリバージョンを比べ、上げていなければ `seabat-skills:increment-app-version` で上げる。前回リリースからの差分でストア向けリリースノートを作り、前回分と同じ場所に保存して commit する（前回分が見つからなければ保存先を尋ねる）。マージ先の release ブランチを実行者に確認してから push し、PR を作る（push・PR の前に確認する） | KMP / CMP プロジェクト、`git`、認証済みの `gh` CLI、`python3` |
| `/seabat-skills:finish-release-branch` | Git Flow のリリースの終了。1回目は release ブランチから本番ブランチ（`main`）・開発ブランチ（`develop`）への PR を作って止まる（マージは人が行う）。マージ後の2回目は、前回の GitHub Release と同じ形（名前の `v` の有無・Release の名前・自動生成の本文）でタグを付け、release ブランチを消す（前例がなければ尋ねる）。進み具合は同梱のスクリプトが判定し、PR・タグ・削除のそれぞれの前に確認する | `git`、認証済みの `gh` CLI、`python3` |

### その他のスキル

| スキル | 説明 | 前提 |
|---|---|---|
| `/seabat-skills:free-disk-space` | Mac の SSD 空き容量を増やす。開発環境（Xcode / iOS シミュレータ / Android SDK / Gradle / Kotlin Native / Rust）が溜めるキャッシュ・ビルド成果物・古い版と、ゴミ箱・ダウンロードフォルダを洗い出し、選んだものだけを削除する（[補足](#free-disk-space-の補足)） | macOS。ゴミ箱を空にする場合は Finder の自動化許可 |
| `/seabat-skills:generate-gif` | 動画ファイル（`.mov` / `.mp4` など）を ffmpeg で GIF アニメーションに変換する | `ffmpeg`（`brew install ffmpeg`） |
| `/seabat-skills:replace-app-icons` | KMP / CMP プロジェクトの Android・iOS アプリアイコン、スプラッシュ、背景色を一括で差し替える。差し替え先はプロジェクトから自動検出し、承認後に上書きする（Android・iOS 単独、React Native・Flutter は対象外） | KMP / CMP プロジェクト、`python3`、Android Studio の Image Asset で生成済みの foreground |
| `/seabat-skills:refine-kotlin` | Kotlin コードを解析し、慣用的な Kotlin のテクニック（17 項目）を適用して改善提案・自動修正を行う | Kotlin プロジェクト |

## エージェント

feature-workflow の各工程を担うサブエージェントです。`seabat-skills:feature-workflow` から起動されます。
更新の提案から反映までの流れは「[開発中の気づきをルールと操作レシピに反映する仕組み](#開発中の気づきをルールと操作レシピに反映する仕組み)」を参照してください。

| エージェント | 説明 |
|---|---|
| `seabat-skills:feature-designer` | 要件から、受け入れ条件（`AC-n`）を中心とした設計書を作る設計担当。軽量モードでは作業メモ（ファイルにせず返答で返す）を作る。未決事項は勝手に決めずに列挙する。書き込めるのは設計書1ファイルだけ |
| `seabat-skills:feature-implementer` | 承認済みの設計書（または作業メモ）に沿って実装する実装担当。差戻し時は必須の指摘だけを直す。引き渡し前に `seabat-skills:verify-build quick` を通し、変更のまとまりごとに commit する。差戻しの修正は原因の commit に統合する |
| `seabat-skills:code-reviewer` | 差分を ①設計書との照合 ②プロジェクトルール（`seabat-skills:check-project-rule-compliance`）③言語・フレームワーク特有の落とし穴とセキュリティ ④正しさ（組み込みの `/code-review`）の観点でレビューし、必須 / 推奨と根拠付きの1つの指摘リストを返す。コードは編集しない |
| `seabat-skills:tester` | 単体テスト・受け入れテスト・リグレッションテストを担うテスト担当。受け入れテストとリグレッションテストは、ケース作成・対象選定を1体で行ったあと、端末での実行をプラットフォームごとに並列で行う。プロダクションコードは直さずに差し戻す |
| `seabat-skills:doc-updater` | 承認済みの、エージェント向け文書の更新提案を `seabat-skills:apply-agent-doc-updates` で反映（ルール再検査つき）し、README をプロファイルの「README 更新」スキルで更新して、それぞれ実装とは別の commit にするドキュメント更新担当。README の更新は工程 9 でブランチの最終状態に対して1回だけ行う（提案がなくても起動される）。書き込めるのは提案の対象ファイルと README だけ |

## テストの種類

`seabat-skills:tester` が行うテストは次の3種類で、`/feature-workflow` はこの順に1種類ずつ実行します（前のテストで差戻し対象が出たら次に進まない）。
受け入れテストは、開発チームが要件単位で受け入れ条件（`AC-n`）を満たすかを確かめるテスト（アジャイルの Acceptance Test。ユーザーが行う UAT とは別物）です。
そのうち今後もデグレを確認すべきものは、リグレッションテストのケース集に追加して定着させます。

| 種類 | 確かめること | どこで |
|---|---|---|
| 単体テスト | 変更したクラスの振る舞い | プロファイルの「コマンド」節の単体テスト |
| 受け入れテスト | 今回の要件が受け入れ条件どおりに動くか | プロファイルの「プラットフォーム」節の端末（端末を使わないケースはコマンド・`claude -p` で確かめる） |
| リグレッションテスト | 既存の機能を壊していないか | 端末（プロファイルの「リグレッション」スキルのケース集から、影響するケースを選定） |

### 軽量モードの提案

`--quick` を付けなくても、小さな修正で、ほかへの影響が少ないと判断できるときは、`/feature-workflow` が理由を添えて軽量モードを提案します。
切り替えるのは、あなたが同意した場合だけです。影響を判断できないときは提案せず、通常モードで進めます。

| 提案する時点 | 判断の材料 | 切り替えで減るもの |
|---|---|---|
| 設計の前 | 変更しそうな箇所とその利用元の検索 | 設計書の作成、端末での確認の一部、リグレッションテスト（「する」設定のとき） |
| 設計の承認 | 設計書の変更予定ファイルと影響範囲 | 端末での確認の一部、リグレッションテスト（「する」設定のとき）。設計書はリポジトリに残しません |

目安は、変更が1〜2ファイルで、新規の画面・クラス、データ構造の変更、プラットフォーム固有の変更を含まず、
変える箇所がほかの機能から使われていないことです。一度断ると、同じ実行の中では再び提案しません。

### 軽量モードの受け入れテスト

`--quick` では、受け入れ条件は減らさずに、端末で確かめる回数を減らします。通常モードの受け入れテストは変わりません。

| 絞り方 | 絞らない場合 |
|---|---|
| 端末での実行は代表の1プラットフォームだけにし、ほかはビルドの成功まで確かめる | プラットフォーム固有のコード・権限・画面遷移・保存データに触れた変更は、全プラットフォームで実行する |
| 複数の条件を1回の操作の流れにまとめ、端末のケースは3件までを目安にする | 収まらなければ条件を削らず、通常モードへの切り替えを提案する |
| 端末では主な正常系と変更箇所の表示・操作だけを確かめ、異常系・境界値・計算・並び順は単体テストに任せる | 単体テストで確かめられない条件は端末で確かめる |
| 端末のテストの FAIL を直した後は、PASS していないケースと主な正常系だけを再実行する | 修正で上の条件に当たるようになれば、全プラットフォームに広げる |

端末で確かめなかった条件とプラットフォームは、結果の承認で一覧にして示します。
共通のコードだけの変更でも、代表以外のプラットフォームだけで起きる表示崩れは見つけられません。気になる変更では通常モードを使ってください。

### テストの進め方

これらは `/feature-workflow` が進行役となって順に起動します。サブエージェントは別のサブエージェントを起動できず、
ユーザーにも質問できないため、並列化と承認は `/feature-workflow` が行います。

## 開発中の気づきをルールと操作レシピに反映する仕組み

開発を重ねるほど、ルールと操作レシピが実態に合っていく仕組みです。
`/feature-workflow` で開発すると、作業中に見つかった不具合の型や手順の誤りが、プロジェクトのルールと操作レシピへの更新提案として返ってきます。
人が選んだ提案だけが反映され、次の開発ではエージェントがそれを読んでから作業を始めます。

```mermaid
flowchart TD
    docs[("プロジェクトの文書<br>ルール・プロファイル・操作レシピ")]
    read["1. 読む<br>各担当が、作業に関係するものを読む"]
    work["2. 開発する<br>設計・実装・レビュー・テスト"]
    propose["3. 提案する<br>各担当が、報告の最後に更新の提案を書く"]
    choose{"4. 人が選ぶ<br>設計の承認・結果の承認"}
    apply["5. 反映する<br>doc-updater が書き、別の commit にする"]
    skip["反映しない"]

    docs --> read --> work --> propose --> choose
    choose -->|選んだ提案| apply
    choose -->|見送った提案| skip
    apply -->|次の開発で使われる| docs
```

| 段階 | 担当 | すること |
|---|---|---|
| 1. 読む | 設計・実装・レビュー・テストの各エージェント | `seabat-skills:gather-project-context` で、作業に関係するルールとスキルを選んで読む。操作レシピは、端末を操作するときに読む |
| 2. 開発する | 同上 | 作業の中で、同じ型で再発しうる不具合や、実態と合わない手順に気づく |
| 3. 提案する | 同上 | 報告の最後の「エージェント向け文書の更新の提案」に、対象・区分（承認が要るかなど）・変更内容・理由を書く。提案がなくても「なし」と書くので、書き忘れと区別できる |
| 4. 人が選ぶ | あなた | 提案を読み、反映するものを選ぶ。設計中の提案は設計の承認で、それ以外は結果の承認で選ぶ |
| 5. 反映する | `seabat-skills:doc-updater` | 選ばれた提案だけを `seabat-skills:apply-agent-doc-updates` で書く。ルールを変えたら、今回の差分が新しいルールに合うかも検査する |

設計の承認で選んだ提案は、実装の前に反映されます。そのため、新しく決めた規約は同じ開発の実装とレビューから使われます。

### 何が更新されるか

| 対象 | 更新のしかた | 使われる場面 |
|---|---|---|
| ルール（既定 `.claude/rules/`） | 提案 → 承認 → 反映。commit の可否を決める検査の基準にもなるため、承認なしには書き換えない | 設計・実装の前の確認、レビュー、ルール検査 |
| 操作レシピ | プロファイルで「直接更新してよい」としていれば、担当がその場で直す。端末のテストを並列に行う担当は、書き込みが衝突しないように提案として返す | 端末での受け入れテスト・リグレッションテスト |
| リグレッションテストのケース集 | 受け入れテストのうち、今後も確かめるべきものを加える（リグレッションテストを「する」設定のとき） | 次の開発のリグレッションテスト |
| プラグインのスキル・エージェント | **プロジェクトからは更新されない**。提案は「プラグイン側で対応が必要」として返るので、seabat-skills のリポジトリで直す | プラグインを更新した後のすべてのプロジェクト |

どのファイルに承認が要るかは、プロファイルの「更新運用」節で決めます。

### 例

| 開発中に起きたこと | 提案した担当 | 更新されたもの |
|---|---|---|
| 閉じる途中の画面から撮影画面を開くと、撮った画像が別の予約に入った | レビュー | ルールに、画面の間でデータを渡すときの必須のチェック項目が増えた |
| `adb shell input text` で長い URL を送ると、途中で切れた | テスト | Android の操作レシピに、分けて送る手順が増えた |

仕組みで決まっているのは、提案の欄を必ず書くことと、何を提案するかの基準（`seabat-skills:propose-agent-doc-updates` の「提案すべきもの」）です。
何に気づくかは作業の内容によるため、提案が出ない回もあります。

開発の途中でなくても、「この学びをルールに入れて」と頼めば `seabat-skills:propose-agent-doc-updates` が起動します。

## feature-workflow のセットアップ手順

使うプロジェクトごとに、次の順で準備します。1〜2 は必須、3〜5 は使う機能に応じて行います。

1. **プラグインを導入する** — [README](../README.md) の手順で `seabat-skills@seabat` をインストールします
2. **プロファイルを置く** — `/seabat-skills:sync-project-profile` で、プロジェクトを調べてプロジェクトルートの
   `.claude/seabat-skills/profile.md` と操作レシピを作ります（`/seabat-skills:feature-workflow` を初めて実行したときも、確認のうえ作ります）。
   「要確認」と示された項目（単体テストを書く層・標準端末など）は、承認のときに直します。
   手で作る場合は、テンプレート `plugins/seabat-skills/skills/feature-workflow/profile-template.md` をコピーして `<…>` を埋めます。
   各工程はこのファイルから値を読みます（プロファイルがないと、feature-workflow 以外のスキル・エージェントは止まります）。
   プラグインを更新したら、もう一度 `/seabat-skills:sync-project-profile` を実行すると、テンプレートで増えた節を追加できます
   Git Flow（`develop`）を使わないプロジェクトは、「役割とスキル」節の「ブランチ作成」行に、feature-workflow の
   「ブランチ作成スキルとの約束事」を満たす自前のスキルを指定します（既定の `seabat-skills:create-feature-branch` は `develop` がないと止まります）
3. **README の更新を設定する**（README を自動で更新する場合）— プロファイルの「README」「README 更新のきっかけ」節を埋め、
   「役割とスキル」節の「README 更新」行にスキル（例: `seabat-skills:update-readme`）を指定します。README は工程 9 で `doc-updater` がこのスキルを `--no-confirm` 付きで呼び、
   ブランチの最終状態に対して1回だけ更新します。自前のスキルを指定する場合、`--no-confirm` を解釈しないと確認を求めて止まることがあります
4. **context7 を登録する**（任意）— `feature-designer` は context7 の MCP ツールを `mcp__context7__*` の名前で使うため、
   `context7` という名前の MCP サーバーとして登録します。登録しない場合は WebFetch / WebSearch で代替します
5. **pre-commit フックを設定する**（任意）— フックから `claude -p "/seabat-skills:check-project-rule-compliance --staged"` を呼ぶ場合は、
   commit する**各マシンにこのプラグインを導入**します

端末を操作する道具（Android CLI・`adb`・Xcode・Maestro CLI・Maestro MCP の登録）、プロファイルの標準端末（AVD・シミュレータ、または接続した Android の実機）、Git 2.44 以降は、
マシンごとに用意します。`/seabat-skills:feature-workflow` は起動のたびに工程 0 でこれらを確かめ、足りなければ設計に入る前に知らせます
（テスト工程で初めて止まらないようにするため）。

準備ができたら `/seabat-skills:feature-workflow [--quick] [--device <platform>] <要件>` で起動します
（他に同名のスキルがなければ `/feature-workflow` でも起動します）。

## free-disk-space の補足

集計スクリプトは **リポジトリ置き場**（git リポジトリ群の親ディレクトリ）を引数に取ります。
環境ごとに異なるため既定値を持たないので、起動時に尋ねられたら `~/src` のように答えてください。
Gradle・Kotlin・NDK・Rust の「どの版が使われているか」をこの配下の全リポジトリから調べ、
使用中の版を削除候補から外すために使います。
