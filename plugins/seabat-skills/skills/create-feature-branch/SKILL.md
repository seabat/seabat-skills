---
name: create-feature-branch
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
| `<prefix>*`（feature ブランチ）で、`<develop>` に**マージされていない** | **現在のブランチを使い続ける**。機能名はブランチ名から `<prefix>` を除いた部分 |
| `<prefix>*`（feature ブランチ）で、`<develop>` に**マージ済み** | 使い続けず、`<develop>` を起点に**新規作成**する。「現在の `<名前>` は `<develop>` にマージ済みのため使わない」と注意に書く |
| それ以外（`<develop>`・`main`・`release/*`・プレフィックスのない作業ブランチなど） | `<develop>` を起点に**新規作成**する。`<develop>` 以外にいた場合は「現在 `<名前>` にいる（feature ブランチではない）」と注意に書く |

**マージ済みの判定**: ブランチの先端が `<develop>` に含まれ、かつ `<develop>` の first-parent 履歴（`<develop>` 自身が
過去に指していた commit の列）に載っていなければマージ済みとみなす
（PR をマージした後のブランチで次の作業を始めると、別の作業が同じブランチに混ざるため）。
比較先はローカルの `<develop>` とリモートの `origin/<develop>` の**両方**（存在するもの）とし、
**どちらかで**マージ済みと判定されればマージ済みとする（ローカルの `<develop>` にだけマージして、まだ push して
いない場合も検出するため）。

判定は次のスニペットを**まとめて1回で**実行する（`&&` でつないでいるため、どれかが失敗すれば `merged` は出ない。
途中の行だけを単独で実行すると、`!` により ref がなくても成功扱いになるので分けて実行しない）。

```bash
# <ref>: 判定するブランチ。ローカルにあればその名前、リモートにしかなければ origin/<prefix><機能名> を渡す
for base in <develop> origin/<develop>; do
  git rev-parse --verify --quiet "$base^{commit}" >/dev/null || continue   # 存在しない比較先は飛ばす
  tip=$(git rev-parse --verify --quiet "<ref>^{commit}") \
    && git merge-base --is-ancestor "$tip" "$base" \
    && ! git rev-list --first-parent "$base" | grep -x "$tip" >/dev/null \
    && { echo "merged ($base)"; break; }
done
```

- `merged (<比較先>)` が出力されればマージ済み（どの比較先で判定したかを注意に書く）。出力がなければ
  マージされていない（ref が存在しない場合も出ない）
- **リモートにしかないブランチにローカル名を渡さない**（`rev-parse` が失敗して未マージ扱いになり、マージ済みの
  リモートブランチを再利用してしまう）
- 作成後に commit のないブランチは、先端が `<develop>` の過去（または現在）の先端なので first-parent 履歴に載る。
  その後 `<develop>` が進んでも、作業を始める直前の状態なのでマージ済みとしない
- Git Flow の `--no-ff` マージや GitHub の merge commit では、feature の先端は merge commit の第2親になり
  first-parent 履歴に載らないため、マージ済みとして検出できる
- `grep -x "$tip" >/dev/null` を `grep -qxF` にしない。`-q` だと一致した時点で grep が終了し、`git rev-list` が
  SIGPIPE で失敗して、pipefail の環境では判定が崩れるため。一致した後も最後まで読み続けるのは許容する

**検出できないケース（制約）**: 次の場合はマージ済みでも「マージされていない」と判定され、ブランチを使い続ける。
疑わしいとき（PR がマージ済みと分かっている等）は、ユーザーに確認するよう注意に書く。

- squash マージ・rebase マージ（feature の先端が `<develop>` に含まれない）
- fast-forward マージ（feature の先端が first-parent 履歴に載る）。git-flow の `git flow feature finish` は
  feature の commit が1件だけだと fast-forward になるため起きやすい
- マージ後に feature ブランチへ追加の commit をした（先端が `<develop>` に含まれない）

逆に、次の場合はマージされていないのに「マージ済み」と誤判定することがある。

- `<develop>` 上で `git pull` によるマージ commit が作られた場合（ローカルの `<develop>` だけでも、push して
  `origin/<develop>` に載った場合でも）は、first-parent 履歴がリモート側の commit を外れるため、まだ作業を始めていない
  （commit のない）ブランチをマージ済みと誤判定する
- 別の feature ブランチの上に作り、まだ commit のないブランチは、土台の feature が `<develop>` に `--no-ff` で
  マージされると、先端（＝土台の feature の先端）が merge commit の第2親になるため、マージ済みと誤判定する

### 3. 機能名の生成（新規作成の場合）

要件（日本語でもよい）の内容を英語にし、機能名の規則に従って機能名を作る。

- 英小文字・数字・ハイフンのみの kebab-case（日本語・大文字・`_`・`/` を含めない）
- 動詞で始める（例: `add-shop-sort`、`fix-history-scroll`、`improve-login-error`）
- 2〜5単語、最大 40 文字。要件の中心となる「何をするか」だけを残し、修飾語は削る

feature ブランチ名は `<prefix><機能名>`（例: `feature/add-shop-sort`）。

### 4. 同名ブランチの確認

`<prefix><機能名>` がローカルまたはリモート（`origin/<prefix><機能名>`）に既にあれば、
**同じ作業の続きとみなし、そのブランチに切り替える**（新規作成しない）。その旨を注意に書く。

判定に渡す ref は、ローカルにあれば `<prefix><機能名>`、リモートにしかなければ `origin/<prefix><機能名>` とする。

ただし、そのブランチが `<develop>` に**マージ済み**（2. と同じ判定）なら、同じ作業の続きではないため再利用しない。
機能名を変え（例: 末尾に `-2`、`-3` … を付ける、要件の別の側面を表す語にする）、**新しい名前でもこの 4. の確認を
繰り返す**。同名ブランチが存在しない名前（新規作成）か、存在してもマージ済みでない名前（再利用）が見つかるまで続ける。
名前を変えたことと、ユーザーが名前を確認・変更できることを注意に書く。

### 出力

```markdown
## feature ブランチの推定
- 現在のブランチ: <現在のブランチ>
- 起点: <develop>
- 機能名: <機能名>
- feature ブランチ: 現在のブランチを使用 / 新規作成 `<prefix><機能名>` / 既存ブランチを再利用 `<prefix><機能名>`
- 注意: <feature ブランチ以外にいた・現在の feature ブランチはマージ済み・既存ブランチを再利用・未 commit の変更あり（持ち越される） など。なければ「なし」>
```

---

## create: 作成・切り替え

`create` で渡されたブランチ名について、estimate と同じ判定（現在のブランチ・同名ブランチの有無・
`<develop>` へのマージ済みかどうか）を行い直してから実行する。

1. **渡された名前のブランチが既にあり `<develop>` にマージ済み**なら、何も変更せずに中断する
   （ローカルの `<develop>` の fast-forward より前にこの判定を行う）。判定の直前に
   `git fetch --quiet 2>/dev/null || true` でリモートの最新を取得する（estimate の後にリモートでマージされた場合も
   `origin/<develop>` で検出するため。失敗しても続行する。fetch はローカルのブランチを変えない）。
   「マージ済みのブランチと同名のため、別の名前で estimate からやり直す」と報告する。
   判定に渡す ref は estimate の 4. と同じ（リモートにしかなければ `origin/<feature ブランチ名>`）
2. **現在のブランチが渡された名前と同じ**（マージされていない）なら何もしない
3. **同名のブランチが既にあり**、マージされていなければ切り替える

   ```bash
   git switch <feature ブランチ名>   # リモートにしかない場合も、追跡ブランチが作られて切り替わる
   ```

   - リモートにしかないブランチを再利用する場合（別の環境で作られた feature ブランチ等）は、切り替えの前に
     ローカルの `<develop>` があることを確認し、なければ作る（以降の工程が `<develop>` を起点として参照するため）

     ```bash
     git rev-parse --verify --quiet refs/heads/<develop> || git branch --track <develop> origin/<develop>
     ```

4. **新規作成**の場合は、ローカルの `<develop>` を最新にしてから切る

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
