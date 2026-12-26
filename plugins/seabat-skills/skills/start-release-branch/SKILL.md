---
name: start-release-branch
description: Git Flow のリリースの始まりとして、開発ブランチ（develop）の先頭から release ブランチ（release/X.Y.Z）を作って origin に push する。版は引数か、前回のリリースのマイナー +1 の案を確認して決める。版の更新とリリースノートは作らない（作成後に seabat-skills:create-pr-to-release で行う）。「release ブランチを作って」「リリースを始めて」「release/1.5.0 を切って」のような依頼で起動する。
allowed-tools: Bash, Read
---

# release ブランチの作成（Git Flow のリリースの開始）

開発ブランチの先頭から `release/X.Y.Z` を作り、origin に push する。すべての出力は日本語で行う。

- 作るのはブランチだけ。版の更新・リリースノート・PR は、作成後に `seabat-skills:create-pr-to-release` で行う
  （ブランチを作った push に版の更新を含めないため。作成の push でリリースのワークフローが動くプロジェクトでも、
  まだ版を上げていない commit を配信しないようにする）
- 判定は同梱の `scripts/detect-release-start.sh` が行う。結果を手で覆さない
- push は元に戻しにくいため、呼ばれ方に関係なく、実行前に内容を示して確認を取る（ステップ3）

## 引数

| 引数 | 意味 |
|---|---|
| なし | 前回のリリースのマイナー +1 を案として示す |
| `<X.Y.Z>` | その版で作る（先頭の `v` は外して扱う） |

## サポート範囲

`git` と `origin` リモートを前提とする。前回のリリースは GitHub Release（認証済みの `gh` があれば）か、
本番ブランチから届くタグから求める。hotfix ブランチは扱わない。

---

## 手順

### ステップ1: 調べる

```bash
cd "$(git rev-parse --show-toplevel)"
bash "${CLAUDE_SKILL_DIR}/scripts/detect-release-start.sh" [<X.Y.Z>]
```

| 結果 | 扱い |
|---|---|
| `RESULT: READY` | ステップ2へ |
| `RESULT: ASK_VERSION` | 前回のリリースが見つからない。版を尋ね、引数に付けて再実行する |
| `RESULT: STOP` | `STOP:` の理由を示して止まる |
| 終了コード 1（`ERROR:`） | 理由を示して止まる |

### ステップ2: 版と作りかけのブランチの確認

1. `VALUE: version` が `proposal` なら、前回のリリース（`VALUE: latest`）と案を示して版を確認する。
   別の版を答えられたら、その版を引数にしてステップ1をやり直す
2. `OPEN:` があれば、origin に作りかけの release ブランチがあることを伝え、それでも新しく作るかを確認する
   （Git Flow では同時に進める release は普通1本のため）

### ステップ3: 確認して作る

次を示して確認する。**確認が取れるまで push しない。**

```
次の release ブランチを作って origin に push します。
  ブランチ: <VALUE: branch>
  起点: <VALUE: base>（開発ブランチの先頭）
  版: <版>（前回のリリース: <VALUE: latest。なければ「なし」>）
よいですか？（y / 中止）
```

確認が取れたら、起点の commit を指すブランチを origin に作る（ローカルの作業ツリーは変えない）。

```bash
git push origin "refs/remotes/origin/<開発ブランチ>:refs/heads/<ブランチ>"
```

- 拒否されたら（保護ルールなど）、メッセージをそのまま示して止まる。設定を変えて回避しない
- push の後に `git fetch origin` し、`origin/<ブランチ>` が起点と同じ commit を指すことを確かめる

### ステップ4: 報告

作ったブランチと起点、次の作業を報告して終わる。

```markdown
## release ブランチの作成結果
- ブランチ: <ブランチ>（起点: origin/<開発ブランチ> @ <短縮ハッシュ>）
- 次の作業: release ブランチから作業ブランチ（版番号だけの名前・release/ 始まりの名前は避ける。例: prepare/<版>）を作り、
  `/seabat-skills:create-pr-to-release` で版の更新とリリースノートの PR を <ブランチ> へ出す。
  リリースが終わったら `/seabat-skills:finish-release-branch` で main・develop へマージしてタグを付ける
```
