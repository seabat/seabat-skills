---
name: sync-project-profile
description: seabat-skills のプロファイル（.claude/seabat-skills/profile.md）と操作レシピを、プロジェクトを調べて作る。すでにあれば、テンプレートで増えた節・項目と空欄・<未決定> の項目だけを埋める（値が入った項目は変えない）。承認を得てから書き、commit はしない。KMP / CMP・Android・iOS は自動で調べ、それ以外は質問で埋める。「プロファイルを作って」「プロファイルを最新にして」のような依頼や、/feature-workflow がプロファイルのないときに呼ぶ。
allowed-tools: Read, Glob, Grep, Bash, Write, Edit, AskUserQuestion
---

# プロファイルの作成・同期

seabat-skills のスキル・エージェントが読むプロファイル `.claude/seabat-skills/profile.md` を、
プロジェクトの実態とテンプレートに合わせる。

| 状態 | モード | すること |
|---|---|---|
| プロファイルがない | 作成 | プロファイルと操作レシピを、調べた値と既定値で作る |
| プロファイルがある | 同期 | テンプレートで増えた節・項目と、空欄・`<未決定>` の項目だけを埋める。値が入った項目は、調べた値と違っても変えない（手で調整した値を守るため。古くなった値は verify-build などの失敗で分かる） |

- 書き換えは**承認の後**に行う。commit はしない（書き換えたファイルの一覧を報告する）
- 呼び出し元（`seabat-skills:feature-workflow` 等）があれば、報告を返して呼び出し元の工程に戻る

## 同梱ファイル

| ファイル | 用途 |
|---|---|
| `${CLAUDE_SKILL_DIR}/scripts/detect-project-profile.sh` | プロジェクトから値を調べる（読み取り専用） |
| `${CLAUDE_SKILL_DIR}/scripts/diff-profile-sections.sh` | プロファイルとテンプレートの節・項目の差と、残ったプレースホルダー・`<未決定>` の項目を出す（読み取り専用） |
| `${CLAUDE_SKILL_DIR}/../feature-workflow/profile-template.md` | プロファイルのテンプレート |
| `${CLAUDE_SKILL_DIR}/../operate-android-app/recipe-template.md`・`${CLAUDE_SKILL_DIR}/../operate-ios-app/recipe-template.md` | 操作レシピのひな形 |

---

## ステップ1: 調べる

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/detect-project-profile.sh" "$(git rev-parse --show-toplevel)"
```

| 出力 | 扱い |
|---|---|
| `VALUE: <キー>\t<値>\t<根拠>` | 調べた値。承認の画面で「検出（根拠）」として示す |
| `ASK: <キー>\t<理由>` | 1つに決まらない値。同じキーの `CANDIDATE:` を選択肢にして、承認の前に AskUserQuestion で尋ねる |
| `ASK: branch.develop` | 下の「develop がないとき」に従って尋ねる |
| `CANDIDATE: device.android` / `device.ios` | その環境で見つかった端末名。標準端末の案に使い、「既定値・要確認」とする |
| `RESULT: UNSUPPORTED <理由>` | 自動では調べない。理由を伝え、テンプレートの全項目を AskUserQuestion で尋ねて埋める（作成モード）。同期モードでは、ステップ2 の節・項目の差だけを扱う |
| 終了コード 1 | 理由を伝えて止まる。何も書かない |

### develop がないとき

作るプロファイルは、`seabat-skills:feature-workflow` が最後まで動くものにする。feature-workflow は「ブランチ作成」行が空なら
`seabat-skills:create-feature-branch` を使い、このスキルは開発ブランチ（既定 `develop`）がないと止まる。
そのため `ASK: branch.develop` が出たら、AskUserQuestion で次のどちらかを選んでもらう（空欄のままにはしない）。

| 選択肢 | プロファイル | ほかにすること |
|---|---|---|
| `develop` を作る（推奨） | 開発ブランチ: `develop` / ブランチ作成: `seabat-skills:create-feature-branch` | `VALUE: branch.default` のブランチ（なければ起点を尋ねる）から `develop` を作る。origin に push するかも尋ねる |
| 自前のブランチ作成スキルを使う | 開発ブランチ・ブランチ作成: 利用者の答え | なし。スキルは feature-workflow の「ブランチ作成スキルとの約束事」を満たす必要があることを伝える |

キーとテンプレートの対応:

| キー | プロファイルの節 › 項目 | 操作レシピ |
|---|---|---|
| `branch.develop` / `branch.prefix` | ブランチ › 開発ブランチ / feature ブランチのプレフィックス | |
| `branch.default` | （書かない。`develop` を作るときの起点） | |
| `rules.index` / `rules.dir` | 基本 › ルール索引 / ルールディレクトリ | |
| `design.dir` | 設計書 › 置き場所 | |
| `command.format` / `command.lint` / `command.unit_test` / `command.quick_check` | コマンド › 整形 / lint / 単体テスト / 簡易検証 | |
| `command.build.android` / `command.build.ios` | コマンド › ビルド（プラットフォームごとに行を分ける） | |
| `app_code.paths` | アプリのコード › パス | |
| `unit_test.dirs` | 単体テスト › テストの置き場所 | |
| `readme.files` | README の表の「README」列 | |
| `android.*` | プラットフォーム › `android` の行 | Android の「起動手順」2・3 |
| `ios.*` | プラットフォーム › `ios` の行 | iOS の「起動手順」2・3 |

## ステップ2: 案を作る

### 作成モード

テンプレートをもとに、全節を埋めた案を作る。見出しと表の列名・項目名はテンプレートのまま変えない。
各値には出どころを付ける。

| 出どころ | 値 |
|---|---|
| 検出 | ステップ1 の `VALUE` |
| 回答 | ステップ1 の `ASK` に対する利用者の答え |
| **既定値・要確認** | 人が決める値。下の表の既定値で埋める（値は入れ、合っているかの確認を承認の画面で求める） |
| **未決定** | 調べても既定値でも決まらない値、または利用者が「後で決める」と答えた値。`<未決定>` と書く |

空欄と `<未決定>` は使い分ける。空欄は、わざと空にする項目（「空欄」と書いた既定値）だけに使う。

| 節 › 項目 | 既定値 |
|---|---|
| 基本 › 言語 | `CLAUDE.md`・`README` の言語 |
| 設計書 › 置き場所 / ファイル名 | `docs/design/`（検出がなければ） / `<機能名>.md` |
| コマンド › 追加検証 | 空欄（行は残す。消すと同期のたびに「増えた項目」として出るため） |
| 単体テスト › 必ず書く層 / 書かない層 | UseCase、Repository、ViewModel / UI、プラットフォーム固有の実装（受け入れテストで確認する） |
| プラットフォーム › 標準端末 | `CANDIDATE: device.*` のうち新しいもの。なければ `<未決定>` |
| プラットフォーム › 物理端末 | `--device <platform>` 指定時のみ使用可 |
| プラットフォーム › 操作スキル / 操作レシピ | `seabat-skills:operate-<platform>-app` / `.claude/seabat-skills/operate-<platform>-app/recipe.md` |
| テストデータの接頭辞 / 失敗時スクリーンショットの保存先 | `[test]` / `.claude/seabat-skills/screenshots/` |
| 環境起因とみなす事象 | 端末・シミュレータに接続できない、ビルド環境（SDK・Xcode）の不足 |
| リグレッション › リグレッションテスト | `しない`（ほかの行は空欄） |
| commit › 環境変数 | 空欄 |
| レビュー › `/code-review` のレベル | `medium` |
| README の表 / README 更新のきっかけ | `readme.files` の README を1行ずつ置き、管轄するセクション・情報源・パスは `<未決定>` |
| 役割とスキル | ブランチ作成: `seabat-skills:create-feature-branch`（「develop がないとき」に自前のスキルを選んだらそのスキル）／ルール検査: `seabat-skills:check-project-rule-compliance`／リグレッション: 空欄／README 更新: README があれば `seabat-skills:update-readme`／PR 作成: `seabat-skills:create-pr` |
| 更新運用 | 直接更新してよい: 操作レシピ／提案 → 承認が必要: ルールディレクトリの `*.md`、プロジェクトのスキルの `SKILL.md`、本ファイル |

テンプレートの HTML コメントは消す。テンプレートの `<…>`（例・説明）は残さない（決まらない値は `<未決定>` と書く）。

**操作レシピ**は、`android.*` / `ios.*` の値があるプラットフォームごとに、ひな形をもとに作る。

- 「起動手順」節の 2（ビルド・インストール）・3（アプリを起動する）を、調べた値で埋める。1（端末を決める）はひな形の説明を、
  具体的な手順として書き直す（標準端末はプロファイルを参照する）
- 「画面遷移マップ」「機能別確認レシピ」「操作の注意」は、中身を `未記入（操作して分かったことを書き足す）` の1行にする
  （画面は調べられないため。操作スキルが確認のたびに書き足す）

**`.gitignore`** には、失敗時スクリーンショットの保存先を足す（下の「スクリーンショットの保存先の確かめ方」で、入っていない場合）。
テストが失敗すると保存先に画像ができ、そのままでは機能の commit に混ざるため。

### 同期モード

1. 節・項目の差を出す

   ```bash
   bash "${CLAUDE_SKILL_DIR}/scripts/diff-profile-sections.sh" .claude/seabat-skills/profile.md "${CLAUDE_SKILL_DIR}/../feature-workflow/profile-template.md"
   ```

   - `MISSING_SECTION` / `MISSING_ITEM`: 追加の候補にする。値は作成モードと同じ決め方で埋める。
     同じ節に名前の似た節・項目（テンプレートの改名前の名前など）があれば、追加ではなく名前の修正を候補にする（値はそのまま。同じ意味の行が2つにならないようにするため）
   - `PLACEHOLDER`: テンプレートの `<…>` が残った項目。`VALUE` があればその値、なければ `<未決定>` に直す候補にする
   - `UNDECIDED`: `<未決定>` の項目。2 と同じく扱う
2. 空欄・`<未決定>`（`UNDECIDED`）の項目のうち、上のキーの対応表で `VALUE` があるものを、その値で埋める候補にする。
   値が入っている項目は、`VALUE` と違っても候補にしない。`VALUE` のない `<未決定>` の項目は、承認の画面で「未決定」として示すだけにする
3. 操作レシピがあれば、「起動手順」節の 2・3 のうち、ひな形のプレースホルダー（`<…>`）のまま・空のものだけを同じく埋める。
   ほかの節と、書かれている手順は変えない。操作レシピがなく `android.*` / `ios.*` の値があれば、作成を候補にする
4. プロファイルの失敗時スクリーンショットの保存先が `.gitignore` に入っていなければ、足すことを候補にする
5. 「ブランチ作成」が空か `seabat-skills:create-feature-branch` なら、ブランチの値が create-feature-branch と揃っているかを確かめる。
   create-feature-branch はプロファイルを読まないため、揃っていないと feature-workflow が止まるか、起点がずれる。
   このときは値が入っていても直す候補にする（値を守る原則の例外。動かない組み合わせを残さないため）
   - `ASK: branch.develop` が出た → 「develop がないとき」と同じく尋ね、その答えで開発ブランチ・ブランチ作成を直す候補にする
   - 開発ブランチ・プレフィックスが `VALUE: branch.develop` / `VALUE: branch.prefix` と違う → その値に直す候補にする

候補がなければ「差はない」と報告して終わる。何も書かない。

### スクリーンショットの保存先の確かめ方

保存先の中のファイルが git に無視されるかを確かめる（`.gitignore` の書き方の違いに左右されないため）。

```bash
git check-ignore -q "<保存先>/x.png" && echo IGNORED || echo NOT_IGNORED
```

`NOT_IGNORED` なら、リポジトリのルートの `.gitignore` の末尾に保存先（例: `.claude/seabat-skills/screenshots/`）を1行足す。
`.gitignore` がなければ作る。保存先が空なら何もしない。

## ステップ3: 承認

案を表で示してから AskUserQuestion で確認する。表にない項目は書き換えない。

作成モード:

| 節 | 項目 | 値 | 出どころ |
|---|---|---|---|
| コマンド | 単体テスト | `./gradlew allTests` | 検出（Kotlin Multiplatform のモジュールがある） |
| 単体テスト | 必ず書く層 | UseCase、Repository、ViewModel | **既定値・要確認** |

同期モード（候補ごとに選べるよう、AskUserQuestion は複数選択にする）:

| 節 | 項目 | 今の値 | 新しい値 | 種類 |
|---|---|---|---|---|
| コマンド | lint | （空欄） | `./gradlew ktlintCheck` | 空欄に検出値 |
| README 更新のきっかけ | （節） | なし | パス: `<未決定>` | **追加・未決定** |

`develop` を作る場合は、作るブランチと push するかを示し、push は別の問いで確かめる（push は外部に出る操作のため）。

| ブランチ | 起点 | push |
|---|---|---|
| `develop` | `main`（`<短縮ハッシュ>`） | 確認する |

あわせて、作らないファイルを示す。

| ファイル | いつ・どう作るか |
|---|---|
| リグレッションのテストケース集 | リグレッションテストを `する` にするとき。`seabat-skills:verify-regression` 同梱の `test-cases-template.md` をコピーする |
| 失敗時スクリーンショットの保存先 | テストが初めて失敗したときに作られる（`.gitignore` には今回足す） |

修正の指示があれば案を直して、もう一度示す。

## ステップ4: 書いて検算する

承認された内容だけを書く。プロファイルは `.claude/seabat-skills/profile.md`、操作レシピはプロファイルの「操作レシピ」列のパスに書く。
`.gitignore` に足したら、もう一度「スクリーンショットの保存先の確かめ方」を実行し、`IGNORED` になることを確かめる。

`develop` を作ることが承認されたら、今のブランチは変えずに作る。push が承認されたときだけ push する。

```bash
git branch develop <起点>
git push -u origin develop               # push が承認されたときだけ
git rev-parse --verify --quiet refs/heads/develop   # 作れたことを確かめる
```

書いたあと、ステップ2 の `diff-profile-sections.sh` をもう一度実行する。

- `MISSING_SECTION` / `MISSING_ITEM` が出た → 書き漏れ。承認した案と照らして直す（同期モードで選ばれなかった候補は除く）
- `PLACEHOLDER` が出た → テンプレートの `<…>` の書き残し。承認した値か `<未決定>` に直す
- `UNDECIDED` → 承認の画面で「未決定」とした項目と一致することを確かめる

## ステップ5: 報告

```markdown
## プロファイルの同期結果

- モード: 作成 / 同期
- 書き換えたファイル: <パスの一覧>（commit していない）
- 作ったブランチ: なし / `develop`（起点 <ブランチ> @ <短縮ハッシュ>、push した / していない）
- 未決定のまま残した項目: <`UNDECIDED` の節 › 項目の一覧>（`<未決定>` と書いた）
- 既定値で埋めた項目（合っているか確認してほしい）: <節 › 項目の一覧>
- 作らなかったファイル: <ステップ3 の表>
```

単独で呼ばれた場合は、commit するなら `seabat-skills:commit-changes` を使えることを添える。
