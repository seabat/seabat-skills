# seabat-skills プロジェクトプロファイル（<プロジェクト名>）

<!--
seabat-skills プラグインのスキル・エージェントが読むプロファイルのテンプレート。`/seabat-skills:sync-project-profile` で
プロジェクトを調べて作れる（あれば、このテンプレートで増えた節を追加できる）。手で作る場合は、プロジェクトルートの
`.claude/seabat-skills/profile.md` にコピーし、`<…>` を埋める（使わない項目は空欄、まだ決めていない項目は `<未決定>` にする）。このコメントはコピー後に削除してよい
seabat-skills の設定は `.claude/seabat-skills/` にまとめ、1つのスキルだけが使う設定（操作レシピ・テストケース集など）は
スキル名のフォルダ（例: `.claude/seabat-skills/<スキル名>/`）に、複数のスキルが使う設定（このファイル・スクリーンショット）は直下に置く
-->

seabat-skills プラグインのスキル・エージェント（`seabat-skills:feature-workflow` 一式や、単独で使う verify-regression・
operate-android-app 等）が読む、**このプロジェクト固有の値**をまとめたファイル。

- 見出し（`## …`）と表の列名・項目名は各スキルが参照するため変更しないこと
- 値の書き方: まだ決めていない項目は `<未決定>`、わざと空にした項目（使わない・なし）は空欄にする。`<未決定>` は `/seabat-skills:sync-project-profile` が一覧にする
- 各スキルは `<未決定>` を空欄と同じに扱う（本ファイルと各スキルで「空」と書いたときは両方を指す）
- 項目が存在しない・空の場合、その工程は「未実施（プロファイル未定義）」として報告し、フローは止めない

---

## 基本

| 項目 | 値 |
|---|---|
| 言語 | <例: 日本語（コード内コメント・commit メッセージ・PR・ドキュメント）> |
| ルール索引 | <ルールの一覧と「いつ読むか」を書いた場所。例: `CLAUDE.md` の「詳細ルール」節> |
| ルールディレクトリ | <例: `.claude/rules/`（省略時の既定）> |

- ルールディレクトリの各ルールファイルの末尾に「## 判定基準」節（チェック対象ファイルと、
  ID 付きのチェック項目・必須 / 推奨）を置くと、`seabat-skills:check-project-rule-compliance` がそれに従って差分を判定する

## ブランチ

| 項目 | 値 |
|---|---|
| 開発ブランチ | <例: `develop`（Git Flow）/ `main`（GitHub Flow）。feature ブランチの起点、差分の比較基準> |
| feature ブランチのプレフィックス | <例: `feature/`> |

- ブランチの作成は「役割とスキル」節の「ブランチ作成」行のスキルが行う（行がなければ `seabat-skills:create-feature-branch`）
- `seabat-skills:create-feature-branch` は Git Flow 向けで、`develop` がないと止まる。本ファイルを読まず、
  `git config gitflow.branch.develop` / `gitflow.prefix.feature`、なければ既定値 `develop` / `feature/` を使う。
  上の表の値はスキル側の値と一致させること
- Git Flow 以外（GitHub Flow など）のプロジェクトは、`seabat-skills:feature-workflow` の「ブランチ作成スキルとの約束事」を
  満たす自前のスキルを「ブランチ作成」行に書く

## 設計書

| 項目 | 値 |
|---|---|
| 置き場所 | <例: `docs/design/`> |
| ファイル名 | <例: `<機能名>.md`（機能名はブランチ作成スキルの `estimate` の結果）> |

## コマンド

| 用途 | コマンド | 実行条件 |
|---|---|---|
| 整形 | <整形コマンド> | 常に |
| 簡易検証 | <実装担当の引き渡し前に通すコマンド（例: デバッグビルド）> | 常に |
| lint | <lint コマンド> | 常に |
| 単体テスト | <全単体テストのコマンド> | 常に |
| ビルド | <ビルドコマンド（プラットフォームごとに行を分けてよい）> | 常に |
| 追加検証 | <条件付きで実行するコマンド> | <例: 差分に〜の変更がある場合> |

- <使ってはいけないコマンド、並列実行の禁止など、コマンドの注意>

## アプリのコード

| 項目 | 値 |
|---|---|
| パス | <アプリの動作に関わるパス。`/` で終わればリポジトリのルートからのディレクトリ、`/` を含まなければどの階層でも一致するファイル名。例: `app/src/`、`shared/`、`build.gradle.kts`> |

- 差分がどれにも当たらなければ、`seabat-skills:feature-workflow` は単体テストとリグレッションテストを省く
  （ドキュメント・スキルだけの変更などで、アプリ向けのテストを回さないため）
- 空・この節がない場合は省かない（他の項目と違い「未実施」にはせず、通常どおり行う）

## 単体テスト

| 項目 | 値 |
|---|---|
| テストの置き場所 | <テストディレクトリ> |
| 必ず書く層 | <例: UseCase、Repository、ViewModel> |
| 書かない層 | <例: UI、プラットフォーム固有の実装（受け入れテストで確認する）> |

## プラットフォーム

| プラットフォーム | 標準端末 | 物理端末 | 操作スキル | 操作レシピ |
|---|---|---|---|---|
| <プラットフォーム名> | <エミュレータ・シミュレータ等の名前。Android は実機のモデル名（例: Pixel 7a）も書ける。名前に説明を添えるときは、名前だけをバッククォートで囲む> | <例: `--device <platform>` 指定時のみ使用可 / 標準端末が実機のため使用可 / 非対応> | <端末を操作するスキル。例: `seabat-skills:operate-android-app` / `seabat-skills:operate-ios-app`、または自前のスキル> | <操作スキルが読むプロジェクトの手順書のパス（起動手順・画面遷移マップ）。ひな形は各操作スキルに同梱の `recipe-template.md`。例: `.claude/seabat-skills/operate-android-app/recipe.md`。自前のスキルで不要なら空欄> |

- 端末の起動・ビルド・インストール・アプリ起動は、各操作スキル（seabat-skills の操作スキルでは操作レシピ）の「起動手順」に従う
- テストで登録するデータの接頭辞: <例: `[test]`>（終了時にこの接頭辞のデータのみ削除する。既存データには触れない）
- 失敗時スクリーンショットの保存先: <ディレクトリ。例: `.claude/seabat-skills/screenshots/`（verify-regression と verify-acceptance が共有するため直下に置き、git の管理対象外にする）>

### 環境起因とみなす事象（差し戻さない）

- <コード変更と無関係に起きる失敗（端末に接続できない、外部サービスの認証エラー等）>

## リグレッション

「リグレッションテスト」の行は `seabat-skills:feature-workflow` が読み、工程 7（リグレッションテスト）を行うかを決める。
行・節がない、または値が空なら `しない`。`する` にするときは「役割とスキル」節に「リグレッション」行も書く（`しない` なら「リグレッション」行があっても使わない）。

ほかの行は `seabat-skills:verify-regression` が読む（Android と iOS の両方を持つアプリ向け。「プラットフォーム」節に `android` と `ios` の行が必要。
自前のリグレッションスキルを使う場合や、`しない` の場合は不要）。

| 項目 | 値 |
|---|---|
| リグレッションテスト | <`する` / `しない`（既定: `しない`）> |
| テストケース集 | <例: `.claude/seabat-skills/verify-regression/test-cases.md`。`## Android` / `## iOS` の表を持つ。結果の記録先でもある。「更新運用」の直接更新してよい対象に入れる。初めて作るときは `seabat-skills:verify-regression` スキルに同梱の `test-cases-template.md` をコピーする> |
| 画面と機能の情報源 | <例: 画面の実装ファイルの場所、操作レシピ（画面遷移マップ）> |
| 再発防止チェック | <例: 過去のデグレの再発防止ルールのファイルと、チェックの見出しの形式。なければ空欄> |

### 影響範囲の求め方

| 変更ファイル | 影響範囲の求め方 |
|---|---|
| <例: 画面の実装ファイル> | <例: その画面> |

- 表がなければ、スキル既定の KMP 向けの求め方（画面・ViewModel・UseCase・Repository・DataSource・DB・ナビゲーション/DI・ビルド設定）で選ぶ

## commit

| 項目 | 値 |
|---|---|
| /feature-workflow の中の commit に付ける環境変数 | <例: pre-commit フックの重い検査を省くための変数。なければ空欄> |

- commit は `seabat-skills:commit-changes` で作る。このスキルは本ファイルを読まないため、
  /feature-workflow とエージェントは上の環境変数を `--env <変数>=<値>` として渡す
- メッセージの形式は本ファイルには書かない。プロジェクトの commit ルール（CLAUDE.md・CONTRIBUTING.md・`.claude/rules/` 等。
  なければリポジトリの前例）から `seabat-skills:commit-changes` が決める

## レビュー

| 項目 | 値 |
|---|---|
| `/code-review` のレベル | <例: `medium`（省略時の既定。差戻し2周目以降は1段下げる）> |

## README

`seabat-skills:update-readme` が読む。README ごとに、管轄するセクションと情報源を書く。表にないセクションは更新しない。

| README | 管轄するセクション | 情報源 |
|---|---|---|
| <例: `README.md`> | <例: 「技術スタック」「開発環境」> | <例: 依存の定義ファイル、ビルド設定> |

- <書式の細則・固有の注意があれば箇条書きで書く>

## README 更新のきっかけ

| 項目 | 値 |
|---|---|
| パス | <README の情報源があるパス。書き方は「アプリのコード」節と同じ。例: `.claude/`、`build.gradle.kts`> |

- `seabat-skills:feature-workflow` は、反映する提案がなく、差分がどれにも当たらなければ、工程 9 で README を更新しない
  （README に関係しない開発で、README と情報源を読み比べるだけの実行を省くため）
- 空・この節がない場合は省かない（「README 更新」行があれば、毎回 README を照合する）

## 役割とスキル

| 役割 | スキル | 備考 |
|---|---|---|
| ブランチ作成 | <例: `seabat-skills:create-feature-branch`（Git Flow 向け。行がない・空ならこれを使う）> | <自前のスキルを使う場合は、`seabat-skills:feature-workflow` の「ブランチ作成スキルとの約束事」（`estimate <要件>` / `create <ブランチ名>`）を満たすこと> |
| ルール検査 | <例: `seabat-skills:check-project-rule-compliance`> | `--base <起点ブランチ>` を渡せる |
| リグレッション | <例: `seabat-skills:verify-regression`（Android と iOS の両方を持つアプリ向け。「リグレッション」節が必要）> | <例: 選定モード `--affected --base <起点> --design <設計書>`、実行モード `<platform> <No.一覧> --skip-inventory --no-record`>（自前のスキルを使う場合は、選定モード・実行モード（記録しない指定を含む）の呼び方を書き、`seabat-skills:feature-workflow` の「リグレッションスキルとの約束事」を満たすこと） |
| README 更新 | <例: `seabat-skills:update-readme`（「README」節が必要）> | <備考。実行条件のパスは「README 更新のきっかけ」節に書く。`seabat-skills:doc-updater` が /feature-workflow の工程 9 で `--no-confirm` を付けて呼ぶ> |
| PR 作成 | <例: `seabat-skills:create-pr`> | ユーザーの確認後のみ |

## 更新運用

| 区分 | 対象 |
|---|---|
| 直接更新してよい | <テスト担当がその場で更新してよいファイル（操作レシピ・テストケース表など）> |
| 提案 → 承認が必要 | <例: `<ルールディレクトリ>/*.md`、`<スキルディレクトリ>/*/SKILL.md`、本ファイル> |
| プラグインのスキル・エージェント | プロジェクトからは反映しない（`seabat-skills:apply-agent-doc-updates` は「プラグイン側で対応が必要」として返す） |
