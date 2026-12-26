---
name: finish-release-branch
description: Git Flow のリリースの終わりとして、release ブランチ（release/X.Y.Z）を本番ブランチ（main）と開発ブランチ（develop）へマージする PR を作り、マージ後にもう一度呼ばれると、前回のリリースと同じ形でタグ（GitHub Release）を付けて release ブランチを消す。PR のマージはしない。「リリースを終えて」「release ブランチを main と develop にマージして」「リリースのタグを付けて release ブランチを消して」のような依頼で起動する。
allowed-tools: Bash, Read
---

# release ブランチの終了（Git Flow のリリースの終わり）

release ブランチを本番ブランチ・開発ブランチへ入れ、タグを付けてブランチを消す。すべての出力は日本語で行う。
作業は2回に分かれる。

| 回 | すること |
|---|---|
| 1回目 | 本番ブランチ・開発ブランチへの PR を作って止まる。**マージは人が行う**（レビュー必須などの保護ルールをスキルが迂回しないため） |
| 2回目（マージ後） | マージを確かめてから、タグ（GitHub Release）を付け、release ブランチを消す |

- どこまで進んでいるかは同梱の `scripts/detect-release-finish.sh` が判定する（`PHASE:`）。何回目かを覚えておく必要はない
- PR の作成・タグの作成・ブランチの削除は元に戻しにくいため、呼ばれ方に関係なく、それぞれの実行前に内容を示して確認を取る
- タグは前回のリリースの形にならう（名前の `v` の有無・Release の名前・本文の作り方）。前例がなければ尋ねる

## 引数

| 引数 | 意味 |
|---|---|
| なし | origin にある release ブランチが1本ならそれを終える。複数なら選んでもらう |
| `<release ブランチ名>` / `<X.Y.Z>` | そのブランチを終える |

## サポート範囲

GitHub（認証済みの `gh` CLI）と `origin` リモート、`python3` を前提とする。hotfix ブランチは扱わない。
ストアでの公開などリリース自体の作業は、このスキルの外で済ませてから呼ぶ。

---

## 手順

### ステップ1: 調べる

```bash
cd "$(git rev-parse --show-toplevel)"
bash "${CLAUDE_SKILL_DIR}/scripts/detect-release-finish.sh" [<ブランチ名 | X.Y.Z>]
```

| 結果 | 扱い |
|---|---|
| 終了コード 3（`CANDIDATE:`） | 候補から選んでもらい、引数に付けて再実行する |
| 終了コード 1（`ERROR:`） | 理由を示して止まる |
| `PHASE: STOP` | `STOP:` の理由を示して止まる |
| `PHASE: CREATE_PRS` | ステップ2へ |
| `PHASE: WAIT_MERGE` | 開いている PR（`PR:` の行）の URL を示し、マージしてからもう一度呼ぶよう伝えて終わる。マージ可否が `CONFLICTING` なら、衝突を解消する必要があることも伝える |
| `PHASE: TAG` | ステップ3へ |
| `PHASE: DELETE` | ステップ4へ |
| `PHASE: DONE` | 終わっていることを伝えて終わる |

### ステップ2: PR を作る（1回目）

`NEED_PR:` のマージ先ごとに PR を作る。

1. タイトルは、リポジトリにそのマージ先への過去の PR があれば形を合わせる（`gh pr list --base <マージ先> --state merged --limit 5`）。
   なければ `<版> リリース（<マージ先> へ）` とする。本文は、版と、release ブランチで足された commit
   （`git log --oneline origin/<マージ先>..origin/<ブランチ>`）にする
2. 次を示して確認する。**確認が取れるまで PR を作らない**

   ```
   次の PR を作ります。マージは人が行ってください。
     <ブランチ> → <マージ先>: <タイトル>
     …（NEED_PR の数だけ）
   よいですか？（y / 修正内容を入力 / 中止）
   ```

3. 作る

   ```bash
   gh pr create --base <マージ先> --head <ブランチ> --title "<タイトル>" --body "<本文>"
   ```

4. 作った PR の URL を示し、マージしたらもう一度このスキルを呼ぶよう伝えて終わる。マージは、本番ブランチへの PR を先にする
   （Git Flow の順。タグは本番ブランチへのマージ commit に付ける）

### ステップ3: タグを付ける（2回目）

1. 付けるものを決める

   | 前例（`VALUE: release_title` / `VALUE: release_notes`） | 付けるもの |
   |---|---|
   | `tag` / `generated` | GitHub Release。名前はタグと同じ、本文は自動生成（`--generate-notes`） |
   | どちらかが `other` | GitHub Release。前回の Release（`VALUE: previous_release`）を `gh release view` で示し、名前と本文の作り方を尋ねる |
   | `none`（前回の GitHub Release がない） | GitHub Release を作るか、git のタグだけにするかを尋ねる（`VALUE: tag` の前例のタグがあれば、名前の形はそれに合わせる） |

2. 次を示して確認する。**確認が取れるまで作らない**

   ```
   次のタグを付けます。
     タグ: <VALUE: tag>（前例: <VALUE: tag の3列目>）
     付ける commit: <TAG_TARGET>（<本番ブランチ> へのマージ commit）
     GitHub Release: 名前 <名前> / 本文 <自動生成 | 決めた内容>（git のタグだけの場合は「作らない」）
   よいですか？（y / 修正内容を入力 / 中止）
   ```

3. 作る

   ```bash
   # GitHub Release（タグも一緒にできる）
   gh release create <タグ> --target <TAG_TARGET> --title "<名前>" --generate-notes   # 本文を決めた場合は --notes-file
   # git のタグだけの場合
   git tag <タグ> <TAG_TARGET> && git push origin <タグ>
   ```

4. ステップ1をもう一度実行し、`PHASE: DELETE` になったことを確かめてからステップ4へ

### ステップ4: release ブランチを消す（2回目）

1. 次を示して確認する。**確認が取れるまで消さない**

   ```
   release ブランチを消します（本番ブランチ・開発ブランチへのマージとタグ <タグ> は確認済み）。
     origin/<ブランチ>（ローカルにあればそれも）
   よいですか？（y / 中止）
   ```

2. 消す。拒否されたら（保護ルールなど）、メッセージをそのまま示して止まる。設定を変えて回避しない

   ```bash
   git push origin --delete <ブランチ>
   git branch -d <ブランチ> 2>/dev/null || true   # ローカルにあれば。マージ済みでなければ -d が拒むので残す
   ```

3. ステップ1をもう一度実行し、`PHASE: DONE` になったことを確かめる

### ステップ5: 報告

```markdown
## release ブランチの終了結果
- ブランチ: <ブランチ>（<作った PR / マージ待ち / 削除済み>）
- PR: <マージ先ごとの URL と状態>
- タグ: <タグ>（<GitHub Release の URL | git のタグ | まだ>）
- 次の作業: <PR のマージ後にもう一度呼ぶ / なし>
```
