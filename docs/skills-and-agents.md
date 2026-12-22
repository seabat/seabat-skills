# スキル・エージェントの詳細

[README](../README.md) の「収録スキル」「収録エージェント」の表を詳しくした説明です。
プロジェクト固有の値（コマンド・端末・ブランチ規則・役割ごとのスキル・`/code-review` のレベル）は、各プロジェクトの
プロファイル `.claude/feature-workflow.md` に書き、スキル・エージェントはそこから読みます
（テンプレートは `plugins/seabat-skills/skills/feature-workflow/profile-template.md`）。

名前はプラグインの名前空間付きで `seabat-skills:<name>` になります。

## スキル

### feature-workflow と開発エージェントが使うスキル

| スキル | 説明 |
|---|---|
| `/seabat-skills:feature-workflow` | 要件を受け取り、設計・実装・レビュー・テストの各工程を開発エージェントに任せて進める進行役（承認は設計後と結果確認の2回。commit は各工程で変更のまとまりごとに作られる）。使い方: `/seabat-skills:feature-workflow [--quick] [--device <platform>] <要件>`（同名のスキルがなければ `/feature-workflow` でも起動する）。`--quick` は設計書を作らず作業メモで進め、リグレッションテストも省略する軽量モード。差戻しは必須指摘・テスト失敗のみ最大3周。モデルからは自動起動しない |
| `seabat-skills:write-design-doc` | 設計書（置き場所・ファイル名はプロファイルの「設計書」節）または作業メモを、受け入れ条件（`AC-n`・検証タグ `[単体]`/`[端末]`）中心の決まった形式で作成する |
| `seabat-skills:gather-project-context` | 作業内容に関係するルール・スキル・プロファイル設定を、CLAUDE.md の索引とルールの判定基準から動的に選び、要点を返す。開発エージェントが作業開始時に呼ぶ |
| `seabat-skills:verify-build` | プロファイルに定義された整形・lint・単体テスト・ビルドのコマンドを実行し、ログを要約して失敗原因を分類する（`quick`: 実装者の引き渡し前 / `full`: テスト工程） |
| `seabat-skills:write-unit-tests` | 既存テストの書き方を読み取って合わせ、受け入れ条件（`[単体]`）と差分から単体テストを追加し、受け入れ条件との対応表を作る |
| `seabat-skills:verify-acceptance` | 受け入れ条件から受け入れテストケース（目的・手順・期待）を作成し（`create`）、プロファイルの操作スキルを使って端末で実行・記録する（`run`）。テストデータにはプロファイルの接頭辞を付け、終了時にそれだけを削除する |
| `seabat-skills:update-rules` | 開発中に得た知見をルール・スキルへの更新提案としてまとめ（`propose`）、承認された提案を既存の書式に合わせて反映し、別 commit にする（`apply`）。プラグインのスキル・エージェントへの提案は反映せず、seabat-skills 側で別途対応する |
| `seabat-skills:update-readme` | プロファイルの「README」節に定義された README ごとの管轄セクションと情報源を読み、ずれている箇所だけを直す。プロファイルの「README 更新のきっかけ」節のパスのファイルを変えたときや、依頼されたときに使う。`/feature-workflow` の中では工程 9 の `seabat-skills:doc-updater` が `--no-confirm` で呼ぶ |
| `seabat-skills:review-rules` | プロジェクトのルール（既定 `.claude/rules/`）の全ルールに現在の差分が準拠しているかを、各ルールの「判定基準（review-rules）」節に従ってレビューする（判定は差分の追加・変更行のみ。必須は FAIL、推奨は WARN）。指摘・修正案の提示のみ行う。pre-commit フックから `--staged` で呼べるほか、`seabat-skills:code-reviewer` からも呼ばれる |
| `seabat-skills:create-feature-branch`・`commit-changes`・`create-pr` | Git Flow の feature ブランチの作成・変更のまとまりごとの commit・PR 作成（`/feature-workflow` から使う）。commit メッセージの形式は `commit-changes` が commit ルール（なければリポジトリの前例）から決める |

### リリースに使うスキル

| スキル | 説明 |
|---|---|
| `/seabat-skills:increment-app-version` | KMP / CMP プロジェクトの Android（`versionCode` / `versionName`）と iOS（`CURRENT_PROJECT_VERSION` / `MARKETING_VERSION`）のアプリバージョンを同じ値に更新し、対象ファイルだけを commit する。対象はプロジェクトから自動検出し、対象ファイルにあるバージョンの記載はすべて同じ値に揃える。引数なしならマイナー +1 の案を示す。push・PR は行わない。バージョン更新の依頼か `/seabat-skills:create-pr-to-release` から起動する（バージョン更新を求められていない作業の途中では起動しない） |
| `/seabat-skills:create-pr-to-release` | Git Flow のリリース準備。本番ブランチとアプリバージョンを比べ、上げていなければ `seabat-skills:increment-app-version` で上げる。前回リリースからの差分でストア向けリリースノートを作り、前回分と同じ場所に保存して commit する（前回分が見つからなければ保存先を尋ねる）。マージ先の release ブランチを実行者に確認してから push し、PR を作る（push・PR の前に確認する） |

その他のスキル（`free-disk-space`・`generate-gif`・`replace-app-icons`・`refine-kotlin`）は README の表を参照してください。

## エージェント

| エージェント | 説明 |
|---|---|
| `seabat-skills:feature-designer` | 要件から、受け入れ条件（`AC-n`）を中心とした設計書を作る設計担当。軽量モードでは作業メモ（ファイルにせず返答で返す）を作る。未決事項は勝手に決めずに列挙する。書き込めるのは設計書1ファイルだけ |
| `seabat-skills:feature-implementer` | 承認済みの設計書（または作業メモ）に沿って実装する実装担当。差戻し時は必須の指摘だけを直す。引き渡し前に `seabat-skills:verify-build quick` を通し、変更のまとまりごとに commit する。差戻しの修正は原因の commit に統合する |
| `seabat-skills:code-reviewer` | 差分を ①設計書との照合 ②プロジェクトルール（`seabat-skills:review-rules`）③言語・フレームワーク特有の落とし穴とセキュリティ ④正しさ（組み込みの `/code-review`）の観点でレビューし、必須 / 推奨と根拠付きの1つの指摘リストを返す。コードは編集しない |
| `seabat-skills:tester` | 単体テスト・受け入れテスト・リグレッションテストを担うテスト担当。受け入れテストとリグレッションテストは、ケース作成・対象選定を1体で行ったあと、端末での実行をプラットフォームごとに並列で行う。プロダクションコードは直さずに差し戻す |
| `seabat-skills:doc-updater` | 承認済みのルール・スキル・エージェント定義の更新提案を `update-rules apply` で反映（ルール再検査つき）し、README をプロファイルの「README 更新」スキルで更新して、それぞれ実装とは別の commit にするドキュメント更新担当。README の更新は工程 9 でブランチの最終状態に対して1回だけ行う（提案がなくても起動される）。書き込めるのは提案の対象ファイルと README だけ |

## テストの種類

`seabat-skills:tester` が行うテストは次の3種類で、`/feature-workflow` はこの順に1種類ずつ実行します（前のテストで差戻し対象が出たら次に進まない）。
受け入れテストは、開発チームが要件単位で受け入れ条件（`AC-n`）を満たすかを確かめるテスト（アジャイルの Acceptance Test。ユーザーが行う UAT とは別物）です。
そのうち今後もデグレを確認すべきものは、リグレッションテストのケース集に追加して定着させます。

| 種類 | 確かめること | どこで |
|---|---|---|
| 単体テスト | 変更したクラスの振る舞い | プロファイルの「コマンド」節の単体テスト |
| 受け入れテスト | 今回の要件が受け入れ条件どおりに動くか | プロファイルの「プラットフォーム」節の端末（端末を使わないケースはコマンド・`claude -p` で確かめる） |
| リグレッションテスト | 既存の機能を壊していないか | 端末（プロファイルの「リグレッション」スキルのケース集から、影響するケースを選定） |

これらは `/feature-workflow` が進行役となって順に起動します。サブエージェントは別のサブエージェントを起動できず、
ユーザーにも質問できないため、並列化と承認は `/feature-workflow` が行います。
