---
name: feature-branch
description: Git Flow を導入したリポジトリで、要件から feature ブランチ名を作り、起点（開発ブランチ develop）を決めて（estimate）、feature ブランチを作成または既存のものに切り替える（create）。hotfix・release は扱わない。「この要件で feature ブランチを作って」「どのブランチから切ればいい？」のような依頼で起動する。
allowed-tools: Bash, Read
---

# Git Flow の feature ブランチ作成

Git Flow の **feature ブランチ**だけを扱う。hotfix・release ブランチの作成やマージは扱わない。
作成には git-flow CLI を使わず、素の git を使う（`git flow init` やインストールが不要）。

## 設定値

開発ブランチ名と feature ブランチのプレフィックスは、git-flow 標準の設定キーがあればそれを使い、
なければ既定値を使う（`git flow init` 済みのリポジトリの設定を尊重するため）。

```bash
git config --get gitflow.branch.develop   # なければ develop
git config --get gitflow.prefix.feature   # なければ feature/
```

以下、開発ブランチを `<develop>`、プレフィックスを `<prefix>` と書く。

**機能名の規則**: 英小文字・数字・ハイフンの kebab-case、動詞始まり、2〜5単語、最大 40 文字。

## 引数

| 引数 | 意味 |
|---|---|
| `estimate <要件>` | 要件から機能名を作り、起点と feature ブランチ名を返す（ブランチは作らない） |
| `create <feature ブランチ名>` | estimate の結果に従い、feature ブランチを作成する、または既存のものに切り替える |

**引数なしで依頼されたとき**: 「作って」と依頼されたら、確認を挟まず estimate → create まで続けて実行し、
結果を報告する（名前を変えたければ push 前に `git branch -m` で変えられる）。「どこから切ればいい？」のような
問い合わせだけなら estimate のみ行う。

---

## estimate: 起点とブランチ名の決定

### 1. 状態の取得

```bash
git fetch --quiet 2>/dev/null || true    # リモートの最新を知るため（失敗しても続行）
git branch --show-current
git branch -a --format='%(refname:short)'
git status --porcelain
```

`<develop>` がローカルにもリモートにもない場合は、ここで中断して
「Git Flow の開発ブランチ `<develop>` がありません。既定ブランチ（`main` 等）から作成してください」と返す。

### 2. 現在のブランチで場合分け

| 現在のブランチ | 結果 |
|---|---|
| `<prefix>*`（feature ブランチ） | **現在のブランチを使い続ける**。機能名はブランチ名から `<prefix>` を除いた部分 |
| それ以外（`<develop>`・`main`・`release/*`・プレフィックスのない作業ブランチなど） | `<develop>` を起点に**新規作成**する。`<develop>` 以外にいた場合は「現在 `<名前>` にいる（feature ブランチではない）」と注意に書く |

### 3. 機能名の生成（新規作成の場合）

要件（日本語でもよい）の内容を英語にし、機能名の規則に従って機能名を作る。

- 英小文字・数字・ハイフンのみの kebab-case（日本語・大文字・`_`・`/` を含めない）
- 動詞で始める（例: `add-shop-sort`、`fix-history-scroll`、`improve-login-error`）
- 2〜5単語、最大 40 文字。要件の中心となる「何をするか」だけを残し、修飾語は削る

feature ブランチ名は `<prefix><機能名>`（例: `feature/add-shop-sort`）。

### 4. 同名ブランチの確認

`<prefix><機能名>` がローカルまたはリモート（`origin/<prefix><機能名>`）に既にあれば、
**同じ作業の続きとみなし、そのブランチに切り替える**（新規作成しない）。その旨を注意に書く。

### 出力

```markdown
## feature ブランチの推定
- 現在のブランチ: <現在のブランチ>
- 起点: <develop>
- 機能名: <機能名>
- feature ブランチ: 現在のブランチを使用 / 新規作成 `<prefix><機能名>` / 既存ブランチを再利用 `<prefix><機能名>`
- 注意: <feature ブランチ以外にいた・既存ブランチを再利用・未 commit の変更あり（持ち越される） など。なければ「なし」>
```

---

## create: 作成・切り替え

`create` で渡されたブランチ名について、estimate と同じ判定（現在のブランチ・同名ブランチの有無）を
行い直してから実行する。

1. **現在のブランチが渡された名前と同じ**なら何もしない
2. **同名のブランチが既にある**場合は切り替える

   ```bash
   git switch <feature ブランチ名>   # リモートにしかない場合も、追跡ブランチが作られて切り替わる
   ```

3. **新規作成**の場合は、ローカルの `<develop>` を最新にしてから切る

   ```bash
   git fetch --quiet origin <develop>        # 失敗した場合（オフライン等）はローカルのまま続け、注意に書く
   # ローカルに <develop> がない場合
   git branch --track <develop> origin/<develop>
   # 現在 <develop> にいない場合（fast-forward できなければ失敗する）
   git fetch origin <develop>:<develop>
   # 現在 <develop> にいる場合
   git merge --ff-only origin/<develop>
   # 作成して切り替える
   git switch -c <feature ブランチ名> <develop>
   ```

   - **fast-forward できない**（ローカルの `<develop>` にリモートにない commit がある）場合は、
     ブランチを作らずに中断し、`git log --oneline origin/<develop>..<develop>` の結果を添えて報告する
     （ローカルの `<develop>` を勝手に書き換えない）

### 未 commit の変更

- 作成・切り替えのどちらでも、未 commit の変更はそのまま持ち越す。持ち越したことを報告に含める
- 変更が切り替え先と競合して `git switch` / `git merge --ff-only` が失敗した場合は中断して報告する
  （`git stash` などで勝手に退避しない）

### 出力

```markdown
## feature ブランチ
- 結果: 新規作成 / 既存ブランチに切り替え / 変更なし（現在のブランチを使用） / 中断
- ブランチ: <feature ブランチ名>（起点: <develop> @ <短縮ハッシュ>）
- 注意: <持ち越した変更、develop の更新に失敗した理由など。なければ「なし」>
```
