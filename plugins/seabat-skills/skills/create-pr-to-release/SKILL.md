---
name: create-pr-to-release
description: Git Flow のリリース準備として、本番ブランチとアプリバージョンを比べて必要なら上げ、前回リリースからの差分でストア向けリリースノートを作り、release ブランチへマージする Pull Request を作成する。マージ先の release ブランチは実行者に確認する。「リリース準備をして」「release ブランチに PR を出して」「リリースノートを作って release に PR」のような依頼で起動する。
allowed-tools: Bash, Read, Write, Skill
---

# release ブランチへの PR 作成（リリース準備）

Git Flow のリリース準備として、次の3つを順に行う。すべての出力は日本語で行う。

1. 本番ブランチと比べて、アプリバージョンを上げていなければ上げる（`seabat-skills:increment-app-version` に任せる）
2. 前回リリースからの差分を確認し、ストア向けのリリースノートを作って保存する
3. 現在のブランチから release ブランチへマージする PR を作成する

- **マージ先（release ブランチ）は必ず実行者に確認する。** release ブランチの名前はプロジェクトごとに違う
  （`release`・`release/1.5.0`・`1.5.0` など）ため、推測で決めない
- バージョンの判定は同梱の `scripts/compare-app-versions.sh` が行う。**ファイルを手で書き換えない**
  （書き換えと commit は `seabat-skills:increment-app-version` が行う）
- push と PR の作成は元に戻せないため、呼ばれ方に関係なく、実行前に内容を示して確認を取る（ステップ6）

## サポート範囲

アプリバージョンの判定・更新は `seabat-skills:increment-app-version` と同じく KMP / CMP プロジェクトに限る。
GitHub（認証済みの `gh` CLI）と `origin` リモートを前提とする。

---

## 手順

### ステップ1: ブランチの確認

1. 作業ツリーに commit していない変更があれば（`git status --porcelain`）、一覧を示して止まる
   （バージョン更新とリリースノートの commit に巻き込まないため）
2. `git fetch origin` で最新を取得する
3. 次の3つを決めて、まとめて実行者に確認する

| 役割 | 決め方 |
|---|---|
| PR の元（現在のブランチ） | `git branch --show-current` |
| 本番ブランチ | `git config gitflow.branch.master`。なければ `origin` にある `main` / `master` |
| マージ先（release ブランチ） | 候補を示して**選んでもらう**。候補は `git config gitflow.prefix.release`（なければ `release/`）で始まるもの・名前が `release` のもの・名前がバージョン番号（`X.Y.Z`）のものを、`git branch -r` から挙げる。候補がなければ名前を入力してもらう |

- マージ先が `origin` に存在しなければ、その旨を伝えて止まる（このスキルは release ブランチを作らない。
  Git Flow の `release/X.Y.Z` なら `/seabat-skills:start-release-branch` で作れることを添える）
- PR の元がマージ先・本番ブランチと同じなら止まる

### ステップ2: バージョンの確認と更新

```bash
cd "$(git rev-parse --show-toplevel)"
bash "${CLAUDE_SKILL_DIR}/scripts/compare-app-versions.sh" origin/<本番ブランチ> [--android <file>]... [--pbxproj <file>]...
```

| 結果 | 扱い |
|---|---|
| `RESULT: ALREADY_BUMPED` | `CURRENT` と `PRODUCTION` の値を示してステップ3へ進む |
| `RESULT: NEEDS_BUMP` | 値を示し、「まだバージョンを上げていません」と伝えて `seabat-skills:increment-app-version` を呼ぶ（書き換え前の確認はそのスキルが行う）。終わったらスクリプトを再実行し、`ALREADY_BUMPED` になったことを確かめてから進む。中断・中止されたら、状況を伝えて止まる |
| 終了コード 3（`RESULT: SELECT`） | 検出結果の `[candidate]` から選んでもらい、`--android` / `--pbxproj` を付けて再実行する |
| 終了コード 1 / 2 | 出力（理由と検出結果）を示して止まる |

以降のステップでは、更新後の versionName を `<新しい版>` として使う。

### ステップ3: 前回リリースからの差分

1. 前回リリースのタグを決める: `gh release list --limit 1 --exclude-drafts --exclude-pre-releases` の最新。
   なければ `git describe --tags --abbrev=0 origin/<本番ブランチ>`。どちらもなければ、比べる起点を実行者に尋ねる
2. 前回タグ以降のマージ commit を集める: `git log <前回タグ>..HEAD --merges --oneline`。
   PR 番号が読み取れるものは `gh pr view <番号> --json title,body` で内容を確かめる。
   マージ commit がなければ `git log <前回タグ>..HEAD --no-merges --oneline` を使う
3. 変更の一覧（PR 番号・タイトル）を示す

### ステップ4: リリースノートの保存先

前回の版のリリースノートを探し、同じ場所を候補にする。

```bash
git ls-files | grep -E "(^|/)<前回の版（タグの先頭の v を除く）>\.md$"
```

- 見つかれば、そのディレクトリの `<新しい版>.md` を保存先の候補として確認する。前回のファイルの書式も読んでおく（ステップ5で合わせる）
- 見つからなければ、保存先のパスを実行者に尋ねる。保存しないと答えられたら、PR 本文にだけ載せる

### ステップ5: リリースノートの作成

1. ステップ3の変更から、**エンドユーザー向け**の下書きを作る
   - 技術的な内容は平易な言葉に言い換える。利用者に見えない変更（開発ツール・ドキュメント・CI など）は入れない
   - PR タイトル・番号・URL は入れない
   - 箇条書きで簡潔に（例:「・○○機能を追加しました」「・○○の不具合を修正しました」）
2. 下書きを示し、「このリリースノートでよいですか？修正があれば教えてください」と確認する。確定するまで繰り返す
3. 保存先があれば書き込む。前回のファイルがあればその書式に合わせ、なければ次の書式にする

   ```markdown
   # <新しい版> リリースノート

   ## App Store / Google Play 掲載文

   ・<変更内容1>
   ・<変更内容2>
   ```

4. `seabat-skills:commit-changes` に `--only <保存先>` を付けて commit を任せる（目的: <新しい版> のリリースノートの追加）

### ステップ6: PR の作成

1. PR の内容を組み立てる
   - タイトル: `<新しい版> リリース`（リポジトリに release ブランチへの過去の PR があれば、`gh pr list --base <マージ先> --state merged --limit 5` のタイトルに合わせる）
   - 本文: 確定したリリースノートと、ステップ3の変更の一覧（PR 番号・タイトル）、バージョン（本番 → 新しい版）
2. 次を示して確認する。**確認が取れるまで push も PR の作成もしない**

   ```
   次の内容で push して PR を作成します。
     元 → マージ先: <現在のブランチ> → <release ブランチ>
     未 push の commit: <git log origin/<現在のブランチ>..HEAD --oneline。上流がなければ「上流なし（新規に push）」>
     タイトル: <タイトル>
     本文: <本文>
   よいですか？（y / 修正内容を入力 / 中止）
   ```

3. 確認が取れたら push して PR を作る

   ```bash
   git push -u origin <現在のブランチ>
   gh pr create --base <release ブランチ> --head <現在のブランチ> --title "<タイトル>" --body "<本文>"
   ```

   すでに同じ元とマージ先の PR が開いていれば（`gh pr list --head <現在のブランチ> --base <release ブランチ>`）、
   新しく作らずにその URL を示し、本文を更新するか確認する

### ステップ7: 報告

PR の URL、バージョン（本番 → 新しい版）、リリースノートの保存先、作った commit を報告して終わる。
