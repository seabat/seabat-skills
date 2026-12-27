---
name: commit-changes
description: 変更を、commit ルール（なければリポジトリの前例）に従って、変更のまとまりごとの小さな commit にする。修正を原因の commit に統合する fixup / autosquash と、pre-commit フックによる中止（自動整形・レビュー FAIL）にも対応する。「commit して」「変更をコミットして」「この修正を元の commit にまとめて」のような依頼や、開発エージェントの commit 工程で起動する。
allowed-tools: Bash, Read
---

# commit の作成

## 引数

| 引数 | 意味 |
|---|---|
| なし（既定） | 新しい commit を作る |
| `fixup <原因の commit>` | 修正を、原因になった commit への fixup commit として記録する |
| `autosquash --base <起点>` | 記録した fixup commit を、それぞれの原因の commit に統合する。`<起点>` には起点ブランチ名（例: `develop`）を渡す（統合の基準にする分岐点はスキル内で求める） |
| `--env <KEY=VALUE>` | `git commit` に付ける環境変数（複数可）。pre-commit フックの動作を切り替えたい呼び出し元が指定する |
| `--only <path>...` | 指定したパスだけを commit する（`git commit --only -- <paths>` 相当）。すでにステージされている他のファイルを巻き込まない。指定がなければ従来どおり（ステージした内容を commit する） |

## 入力

- commit の目的（例: 「実装」「ルール更新の反映」）と内容の要約
- 含めるファイル（指定がなければ現在の変更すべて。ただし下記の除外に従う）

## commit の粒度

- **1つの commit に1つの目的**（例: 「UseCase が保存名を返す」「ViewModel に多重実行ガードを追加」）。
  大きすぎる commit は避ける。目的の違う変更は、パスを分けてステージし、別々の commit にする
- テストは、対応する実装と同じ commit か、その直後の commit に入れる

---

## ステップ1: 変更の確認とステージ

```bash
git status --porcelain
git diff --stat HEAD
```

- 含めるファイルを**パスを指定して**ステージする（`git add -A` で無差別に入れない）
- `--only` が指定された場合はステージしない（ステップ3でパスを指定して commit する）。指定されたパスに変更がなければ中止して返す
- 次は含めない: 機密ファイル（`.env`、`local.properties`、`google-services.json`、鍵・証明書など）、
  ビルド成果物、一時ファイル。該当があれば報告する
- 目的が異なる変更（例: 実装とルール更新）が混在する場合は、呼び出し元の指示に従って分ける

## ステップ2: メッセージを作る

形式（件名の形・type・言語・本文）は次の順に決める。上で決まった事項は下を見ない。

1. **呼び出し元の指示**
2. **commit ルール**: 次の標準の置き場を順に探す（プロファイル `.claude/seabat-skills/profile.md` は読まない。
   このスキルはプロファイルに依存しないため）
   - `CLAUDE.md`・`.claude/CLAUDE.md`・`CONTRIBUTING.md`・`.github/CONTRIBUTING.md` にある commit の規約と、
     そこから参照されているルールファイル
   - `.claude/rules/` のうち、ファイル名か見出しが commit に関するもの（例: `commit.md`）
3. **commit の前例**: 件名の形（type の有無・言語）とトレーラーの有無を見る

   ```bash
   git log -20 --format=%s     # 件名の形
   git log -10 --format=%B     # 本文・トレーラーの有無
   ```

- **commit ルールがあれば、前例と食い違っていてもルールに従う**（前例はルールがない事項だけに使う）
- 1行目は変更の要点を簡潔に。必要なら空行の後に本文で「何を・なぜ」を箇条書きする

### トレーラー（Co-Authored-By 等）

次の順に決める。

1. 呼び出し元の指示（例: 「トレーラーを付けない」）
2. commit ルールの規定（付ける・付けない・例外）
3. セッションの帰属の指示（system 等）
4. 前例

- 帰属の指示は「ユーザー自身の指示がそれより優先する」とされているため、commit ルールをセッションの帰属の指示より優先する

## ステップ3: commit する

```bash
git commit -F - <<'EOF'
<メッセージ>
EOF
```

`--env` が指定された場合は、その環境変数を付けて commit する（例: `SKIP_X=1 git commit -F - …`）。
fixup commit・autosquash も同様に付ける。

`--only` が指定された場合は、指定したパスだけを commit する。インデックスにある他のファイル（ステージ済みの無関係な変更）は
commit に入らず、ステージされたまま残る。

```bash
git commit --only -F - -- <path>... <<'EOF'
<メッセージ>
EOF
```

- **`-F` / `-m` は必ず `--` より前に置く。** `--` 以降はすべてパスとして解釈されるため、逆順にすると
  `pathspec ... did not match` で失敗する

### pre-commit フックで中止された場合

| 状況 | 対応 |
|---|---|
| フックが自動整形してファイルを変更・再ステージした旨を出して中止 | 整形差分を `git diff --cached --stat` で確認し、**1回だけ**同じコマンド（同じメッセージ・同じ指定）で commit を再実行する |
| フックのレビューで FAIL（規約違反等）が出て中止 | 再試行しない。フックの出力（FAIL の項目・修正案）をそのまま返す |
| フックの実行環境エラー（コマンド不在・ネットワーク等） | 再試行しない。エラー内容を返す |

- **`--no-verify` は使わない**（ユーザーが明示的に指示した場合を除く）
- 既存の commit の書き換えは、下記「修正を原因の commit に統合する」の手順でのみ行う
  （それ以外の `--amend` や rebase は、ユーザーが明示的に指示した場合を除いて行わない）

---

## 修正を原因の commit に統合する（fixup / autosquash）

レビューやテストの指摘で修正が必要になった場合は、修正用の commit を履歴に残さず、**原因になった commit を
上書きする**。

### 1. 原因の commit を特定する

```bash
git log --oneline <起点>..HEAD
git log -L <開始行>,<終了行>:<ファイル> --oneline <起点>..HEAD   # 該当箇所を最後に変更した commit
```

### 2. push 済みでないことを確認する

```bash
git branch -r --contains <原因の commit>    # 出力があれば push 済み
```

**push 済みの commit は書き換えない。** その場合は通常の新しい commit（目的: 指摘の修正）として記録する。

### 3. fixup commit を作る（`fixup <原因の commit>`）

修正をステージし、`git commit --fixup=<原因の commit>` で commit する（pre-commit は通常どおり動く）。

### 4. 統合する（`autosquash --base <起点>`）

```bash
base=$(git merge-base "<起点>" HEAD)                    # 起点ブランチとの分岐点
git rebase --autosquash --autostash "$base"             # Git 2.44 以降は -i なしで動く
git log --oneline "$base"..HEAD                         # fixup! の commit が残っていないこと
```

- 統合の基準には、渡された起点ブランチそのものではなく分岐点（`base`）を使う
  （起点ブランチ（develop 等）が分岐後に進んでいると、ブランチ名を基準にした場合はブランチ全体がその先端に載り直るため）。
  呼び出し側はブランチ名を渡すだけでよい
- ローカルに `<起点>` のブランチがなければ `origin/<起点>` で分岐点を求める
- 未 commit の変更（呼び出し元が後でまとめて commit する記録など）は `--autostash` で退避し、統合の後に戻す。
  戻すときに衝突した場合、退避した変更は stash に残るので、`git stash list` の結果を添えて状況を返す（自分で解消しない）
- Git 2.44 より古い場合は `GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash --autostash "$base"` を使う（エディタを開かずに進める）
- 衝突した場合は `git rebase --abort` で元に戻し、状況を返す（自分で衝突を解消して進めない）
- 統合した結果（書き換わった commit の一覧）を報告する

---

## 出力形式

```markdown
## commit 結果
- 結果: 成功 / 中止（理由）
- commit: <短縮ハッシュ> <1行目>（fixup / autosquash の場合は、統合先の commit と統合後の commit 一覧）
- 含めたファイル: <件数>（主なもの）
- 除外したファイル: なし / <ファイルと理由>
- フックの出力: <中止時のみ、FAIL 項目の要約>
```
