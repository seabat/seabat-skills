# seabat-skills

生成AIエージェント向けのスキルを配置するリポジトリです。
Claude Code には**プラグイン**としてインストールできます。

プロジェクトに依存しない汎用スキルとサブエージェントだけを置いています（特定アプリの実装規約に依存するスキルは、
各プロジェクトの `.claude/skills/` に置く方針です）。

## 収録スキル

| スキル | 内容 | 前提 |
|---|---|---|
| `verify-acceptance` | 設計書の受け入れ条件から受け入れテストケースを作り（create）、端末・実行環境でプロジェクトの操作スキルを使って実行・記録する（run） | feature-workflow のプロファイル |
| `increment-app-version` | KMP / CMP プロジェクトの Android（versionName / versionCode）と iOS（MARKETING_VERSION / CURRENT_PROJECT_VERSION）のアプリバージョンを同じ値に更新し、対象ファイルだけを commit する。対象はプロジェクトから自動検出する（変数参照で書かれたバージョンは対象外）。バージョン更新の依頼や、リリース準備などの他のスキルから起動する | KMP / CMP プロジェクト、`git`、`python3` |
| `commit-changes` | 変更をまとまりごとの小さな commit にする。メッセージの形式は commit ルール（CLAUDE.md・CONTRIBUTING.md・`.claude/rules/` 等）を優先し、なければ直近の git log に合わせる。修正を原因の commit に統合する fixup / autosquash、pre-commit フックによる中止（自動整形・FAIL）にも対応する | `git`（autosquash の非対話実行は Git 2.44 以降） |
| `write-design-doc` | 受け入れ条件（AC-n）中心の設計書、または小さな修正向けの作業メモを決まった形式で作る | feature-workflow のプロファイル |
| `feature-workflow` | 要件から、設計・実装・レビュー・テストを開発エージェントに任せて進める進行役（承認は設計後と結果確認の2回）。明示的に `/seabat-skills:feature-workflow` で起動する | feature-workflow のプロファイル（下記） |
| `create-feature-branch` | Git Flow の feature ブランチを作る。要件から `feature/<動詞始まりの kebab-case>` の名前を作り、`develop` を fast-forward で最新にしてから切る。`develop` に未マージの `feature/*` 上や同名ブランチがある場合はそれを使う（マージ済みなら使わない。hotfix・release は扱わない） | `git`、Git Flow の開発ブランチ（`develop`。`git flow init` 済みならその設定に従う） |
| `free-disk-space` | Mac の SSD 空き容量を増やす。開発環境（Xcode / iOS シミュレータ / Android SDK / Gradle / Kotlin Native / Rust）が溜めるキャッシュ・ビルド成果物・古い版と、ゴミ箱・ダウンロードフォルダを洗い出し、選んだものだけを削除する | macOS。ゴミ箱を空にする場合は Finder の自動化許可 |
| `generate-gif` | 動画ファイル（`.mov` / `.mp4` など）を ffmpeg で GIF アニメーションに変換する | `ffmpeg`（`brew install ffmpeg`） |
| `replace-app-icons` | KMP / CMP プロジェクトの Android・iOS アプリアイコン、スプラッシュ、背景色を一括で差し替える。差し替え先はプロジェクトから自動検出し、承認後に上書きする（Android・iOS 単独、React Native・Flutter は対象外） | KMP / CMP プロジェクト、`python3`、Android Studio の Image Asset で生成済みの foreground |
| `refine-kotlin` | Kotlin コードを解析し、慣用的な Kotlin のテクニック（17 項目）を適用して改善提案・自動修正を行う | Kotlin プロジェクト |
| `create-pr` | 現在のブランチから Pull Request を日本語で作成する。ベースブランチの自動検出、未コミット変更のコミット、push までを行う | `git`、認証済みの `gh` CLI |
| `create-pr-to-release` | Git Flow のリリース準備。本番ブランチとアプリバージョンを比べて必要なら上げ（`increment-app-version` を使う）、前回リリースからの差分でストア向けリリースノートを作って保存し、release ブランチへマージする PR を作成する。マージ先の release ブランチは実行者に確認する | KMP / CMP プロジェクト、`git`、認証済みの `gh` CLI、`python3` |
| `gather-project-context` | 作業内容に関係するプロジェクトのルール・スキル・プロファイル設定を選び、要点をまとめる | feature-workflow のプロファイル（なくても CLAUDE.md とルールで動く） |
| `update-rules` | 開発中の知見をルール・スキルへの更新提案にまとめ（propose）、承認された提案を反映して別 commit にする（apply）。プラグイン内のファイルへの提案は反映しない | feature-workflow のプロファイル |
| `review-rules` | 差分が、プロジェクトのルールファイル末尾の「判定基準（review-rules）」節に準拠しているかを判定する。`--staged` で pre-commit フック用の判定マーカーを出す | ルールファイル（既定 `.claude/rules/`） |
| `verify-build` | プロファイルの整形・lint・単体テスト・ビルドのコマンドを実行し、失敗原因を分類して返す（quick / full） | feature-workflow のプロファイル |
| `write-unit-tests` | 受け入れ条件と差分から、既存テストの書き方に合わせて単体テストを書く | feature-workflow のプロファイル（なければ既存テストから推定） |
| `update-readme` | プロファイルの「README」節に定義された README ごとの管轄セクションと情報源を読み、README のずれている箇所だけを直す。`--no-confirm` で確認を省く | feature-workflow のプロファイルの「README」節 |

各スキル・エージェントの詳しい説明とテストの種類は [docs/skills-and-agents.md](docs/skills-and-agents.md) にあります。

## 収録エージェント

feature-workflow の各工程を担うサブエージェントです。`seabat-skills:feature-workflow` から起動されます（名前は `seabat-skills:<name>`）。

| エージェント | 役割 |
|---|---|
| `feature-designer` | 要件から受け入れ条件中心の設計書（または作業メモ）を作る。コードは変更しない |
| `feature-implementer` | 承認済みの設計に沿って実装し、変更のまとまりごとに commit する。差戻しの修正も行う |
| `code-reviewer` | 設計書との照合・プロジェクトのルール・言語特有の落とし穴・`/code-review` の観点でレビューし、必須 / 推奨の指摘を返す |
| `tester` | 単体テスト・受け入れテスト・リグレッションテストを行う。プロダクションコードは修正しない |
| `doc-updater` | 承認されたルール・スキルの更新提案の反映と README の更新を行い、それぞれ別 commit にする |

## インストール

```bash
claude plugin marketplace add seabat/seabat-skills
claude plugin install seabat-skills@seabat
```

Claude Code のセッション内からも実行できます。

```
/plugin marketplace add seabat/seabat-skills
/plugin install seabat-skills@seabat
```

インストール後、セッションを再起動すると各スキルが使えるようになります。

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
/create-pr-to-release       # バージョン確認・リリースノート作成のうえ release ブランチへ PR を作成する
/increment-app-version 1.5.0    # Android と iOS のアプリバージョンを 1.5.0 に更新して commit する
```

### feature-workflow の前提

- プロジェクトルートに **プロファイル `.claude/feature-workflow.md`** を置きます。コマンド・端末・ブランチ規則・
  役割ごとのスキルなど、プロジェクト固有の値はすべてここから読みます。テンプレートは
  `plugins/seabat-skills/skills/feature-workflow/profile-template.md` にあります（プロファイルがないと、
  依存する工程を「未実施」として進めます）
- README の更新は、工程 9 で `doc-updater` がプロファイルの「README 更新」スキルを `--no-confirm` を付けて呼び、ブランチの最終状態に対して
  1回だけ行います（2.1.0 から。それまでは実装担当と反映担当がそれぞれ更新していました）。自前の README 更新スキルを指定する場合、
  `--no-confirm` を解釈しないスキルは確認を求めて止まることがあります
- 起動は `/seabat-skills:feature-workflow [--quick] [--device <platform>] <要件>`（他に同名のスキルがなければ `/feature-workflow` でも起動します）
- `feature-designer` は context7 の MCP ツールを `mcp__context7__*` の名前で使います。context7 を `context7` という名前の
  MCP サーバーとして登録していると使えます。なければ WebFetch / WebSearch で代替します
- pre-commit フックから `claude -p "/seabat-skills:review-rules --staged"` を呼ぶ場合は、commit する**各マシンに
  このプラグインの導入**が必要です

「変更をコミットして」「この要件で feature ブランチを作って」「ディスク容量を空けて」「この画面収録を gif にして」「PR を作成して」のような依頼でも起動します。

### free-disk-space の補足

集計スクリプトは **リポジトリ置き場**（git リポジトリ群の親ディレクトリ）を引数に取ります。
環境ごとに異なるため既定値を持たないので、起動時に尋ねられたら `~/src` のように答えてください。
Gradle・Kotlin・NDK・Rust の「どの版が使われているか」をこの配下の全リポジトリから調べ、
使用中の版を削除候補から外すために使います。

## 構成

リポジトリ直下がマーケットプレース、プラグイン本体は `plugins/seabat-skills/` 配下です。

```
.
├── .claude-plugin/marketplace.json           # マーケットプレース定義（name: seabat）
├── .github/workflows/validate.yml            # CI（tests/ の検査を実行する）
├── CLAUDE.md                                 # スキル追加時の規約
├── docs/skills-and-agents.md                 # スキル・エージェントの詳細とテストの種類
├── plugins/seabat-skills/
│   ├── .claude-plugin/plugin.json            # プラグイン定義（name: seabat-skills）
│   ├── agents/<agent-name>.md                # サブエージェント
│   ├── docs/expected-behavior/               # スキルの期待動作の記述
│   └── skills/<skill-name>/SKILL.md          # スキル本体
└── tests/                                    # プラグインの検証（配布対象外。CI でも実行）
    ├── check-skills.sh                       # スキル構成の検査
    ├── check-detect-app-versions.sh          # increment-app-version の検出スクリプトの回帰検査
    ├── check-detect-app-change.sh            # feature-workflow のアプリのコードの変更の判定の回帰検査
    └── check-detect-readme-change.sh         # feature-workflow の README 更新のきっかけの判定の回帰検査
```

`docs/expected-behavior/` にはスキルの期待動作とアサーションを置いています。
`claude plugin eval` が扱う `case.yaml` 形式への移植は未対応です。

## スキルを追加する

守るべき規約は [CLAUDE.md](CLAUDE.md) にあります。追加後は次を実行して検証してください。

```bash
claude plugin validate plugins/seabat-skills
bash tests/check-skills.sh
bash tests/check-detect-app-versions.sh   # increment-app-version の検出スクリプトを変えた場合
bash tests/check-detect-app-change.sh    # feature-workflow の detect-app-change.sh を変えた場合
bash tests/check-detect-readme-change.sh # feature-workflow の detect-readme-change.sh を変えた場合
```

## ライセンス

MIT License（[LICENSE](LICENSE)）
