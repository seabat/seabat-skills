# seabat-skills

生成AIエージェント向けのスキルを配置するリポジトリです。
Claude Code には**プラグイン**としてインストールできます。

プロジェクトに依存しない汎用スキルとサブエージェントだけを置いています（特定アプリの実装規約に依存するスキルは、
各プロジェクトの `.claude/skills/` に置く方針です）。

## 収録内容

Git Flow の feature ブランチ作成・commit・PR 作成、アプリバージョン更新・リリース PR 作成、README 更新、ディスク容量の整理・GIF 変換・
Kotlin コード改善・KMP / CMP アプリアイコン差し替えのスキルと、設計・実装・レビュー・テストをエージェントに任せて進める
機能開発フロー（`feature-workflow`）とその開発エージェントを収録しています。

何から使い始めればよいかは [おすすめの使い方](docs/skills-and-agents.md#おすすめの使い方) を、
各スキル・エージェントの説明・前提・使い方は [docs/skills-and-agents.md](docs/skills-and-agents.md) を参照してください。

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

## 構成

リポジトリ直下がマーケットプレース、プラグイン本体は `plugins/seabat-skills/` 配下です。

```
.
├── .claude-plugin/marketplace.json           # マーケットプレース定義（name: seabat）
├── .github/workflows/validate.yml            # CI（tests/ の検査を実行する）
├── CLAUDE.md                                 # スキル追加時の規約
├── docs/skills-and-agents.md                 # 収録スキル・エージェントの説明・前提・使い方
├── plugins/seabat-skills/
│   ├── .claude-plugin/plugin.json            # プラグイン定義（name: seabat-skills）
│   ├── agents/<agent-name>.md                # サブエージェント
│   ├── docs/expected-behavior/               # スキルの期待動作の記述
│   └── skills/<skill-name>/SKILL.md          # スキル本体
└── tests/                                    # プラグインの検証（配布対象外。CI でも実行）
    ├── check-skills.sh                       # スキル構成の検査
    ├── check-detect-app-versions.sh          # increment-app-version の検出スクリプトの回帰検査
    ├── check-detect-app-change.sh            # feature-workflow のアプリのコードの変更の判定の回帰検査
    ├── check-detect-readme-change.sh         # feature-workflow の README 更新のきっかけの判定の回帰検査
    ├── check-user-report.sh                  # feature-workflow のユーザー向け報告の形の検査の回帰検査
    ├── check-sync-project-profile.sh         # sync-project-profile のスクリプトの回帰検査
    ├── check-workflow-environment.sh         # feature-workflow の環境の確認の回帰検査
    └── check-release-branch.sh               # start / finish-release-branch の判定の回帰検査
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
bash tests/check-user-report.sh          # feature-workflow の check-user-report.sh を変えた場合
bash tests/check-sync-project-profile.sh # sync-project-profile のスクリプトかプロファイルのテンプレートを変えた場合
bash tests/check-workflow-environment.sh # feature-workflow の check-environment.sh を変えた場合
bash tests/check-release-branch.sh       # start / finish-release-branch のスクリプトを変えた場合
```

## ライセンス

MIT License（[LICENSE](LICENSE)）
