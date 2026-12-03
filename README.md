# seabat-skills

生成AIエージェント向けのスキルを配置するリポジトリです。
Claude Code には**プラグイン**としてインストールできます。

プロジェクトに依存しない汎用スキルだけを置いています（特定アプリの実装規約に依存するスキルは、
各プロジェクトの `.claude/skills/` に置く方針です）。

## 収録スキル

| スキル | 内容 | 前提 |
|---|---|---|
| `commit-changes` | 変更をまとまりごとの小さな commit にする。メッセージ形式はプロジェクトの規約か直近の git log に合わせる。修正を原因の commit に統合する fixup / autosquash、pre-commit フックによる中止（自動整形・FAIL）にも対応する | `git`（autosquash の非対話実行は Git 2.44 以降） |
| `feature-branch` | Git Flow の feature ブランチを作る。要件から `feature/<動詞始まりの kebab-case>` の名前を作り、`develop` を fast-forward で最新にしてから切る。`feature/*` 上や同名ブランチがある場合はそれを使う（hotfix・release は扱わない） | `git`、Git Flow の開発ブランチ（`develop`。`git flow init` 済みならその設定に従う） |
| `free-disk-space` | Mac の SSD 空き容量を増やす。開発環境（Xcode / iOS シミュレータ / Android SDK / Gradle / Kotlin Native / Rust）が溜めるキャッシュ・ビルド成果物・古い版と、ゴミ箱・ダウンロードフォルダを洗い出し、選んだものだけを削除する | macOS。ゴミ箱を空にする場合は Finder の自動化許可 |
| `generate-gif` | 動画ファイル（`.mov` / `.mp4` など）を ffmpeg で GIF アニメーションに変換する | `ffmpeg`（`brew install ffmpeg`） |
| `icon-replacer` | KMP / CMP プロジェクトの Android・iOS アプリアイコン、スプラッシュ、背景色を一括で差し替える。差し替え先はプロジェクトから自動検出し、承認後に上書きする（Android・iOS 単独、React Native・Flutter は対象外） | KMP / CMP プロジェクト、`python3`、Android Studio の Image Asset で生成済みの foreground |
| `kotlin-refiner` | Kotlin コードを解析し、慣用的な Kotlin のテクニック（17 項目）を適用して改善提案・自動修正を行う | Kotlin プロジェクト |
| `pr-create` | 現在のブランチから Pull Request を日本語で作成する。ベースブランチの自動検出、未コミット変更のコミット、push までを行う | `git`、認証済みの `gh` CLI |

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
/feature-branch             # 要件を伝えて develop から feature ブランチを作る
/free-disk-space quick      # 既知のキャッシュだけを集計する簡易モード
/free-disk-space deep       # ホーム全体まで掘り下げる DEEP モード
/generate-gif               # 変換元の動画を指定して GIF に変換する
/icon-replacer              # 画像 2 枚と背景色を指定してアプリアイコンを差し替える
/kotlin-refiner             # 解析対象のファイル・ディレクトリを指定して改善提案を受ける
/pr-create                  # 現在のブランチから PR を作成する
```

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
├── .github/
│   ├── scripts/check-skills.sh               # スキル構成の検査
│   └── workflows/validate.yml                # CI
├── CLAUDE.md                                 # スキル追加時の規約
└── plugins/seabat-skills/
    ├── .claude-plugin/plugin.json            # プラグイン定義（name: seabat-skills）
    ├── docs/expected-behavior/               # スキルの期待動作の記述
    └── skills/<skill-name>/SKILL.md          # スキル本体
```

`docs/expected-behavior/` にはスキルの期待動作とアサーションを置いています。
`claude plugin eval` が扱う `case.yaml` 形式への移植は未対応です。

## スキルを追加する

守るべき規約は [CLAUDE.md](CLAUDE.md) にあります。追加後は次を実行して検証してください。

```bash
claude plugin validate plugins/seabat-skills
bash .github/scripts/check-skills.sh
```

## ライセンス

MIT License（[LICENSE](LICENSE)）
