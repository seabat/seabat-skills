---
name: app-version-increment
description: KMP / CMP プロジェクトの Android（versionName / versionCode）と iOS（MARKETING_VERSION / CURRENT_PROJECT_VERSION）のアプリバージョンを同じ値に更新し、対象ファイルだけを commit する。対象はプロジェクトから自動検出する。「バージョンを上げて」「versionName を 1.5.0 にして」のような依頼や、リリース準備のスキルから呼ばれたときに起動する。バージョン更新を求められていない作業の途中では起動しない。
allowed-tools: Bash, Read, Skill
---

# アプリバージョンの更新

Android と iOS のアプリバージョンを同じ値に更新し、対象ファイルだけを commit する。すべての出力は日本語で行う。

- ユーザーの依頼（`/app-version-increment` やバージョン更新の依頼）か、他のスキル（リリース準備など）から呼ばれたときに使う。
  バージョン更新を求められていない作業の途中で、自分から起動しない
- **書き換えの前に必ず1回、ユーザーの確認を取る**（ステップ4）。引数の有無・呼ばれ方に関係なく省略しない
  （モデルが引数を推測して呼んだ場合の歯止め）
- 対象の検出・書き換え・検算は同梱の `scripts/detect-app-versions.sh` が行う。検出の規則（コメント・xcconfig・
  ターゲットの扱いなど）はスクリプト冒頭のコメントにある。**ファイルを手で書き換えない。** スクリプトが止まったら、
  その出力（理由）を示してユーザーに委ねる

```
/app-version-increment 1.5.0    # versionName を指定
/app-version-increment          # マイナー +1 の案を示して確認
```

## サポート範囲

KMP / CMP プロジェクト（Android アプリと iOS アプリの両方を持つもの）に限る。Android・iOS 単独、Flutter・React Native、
CocoaPods を使うプロジェクト、変数参照で書かれたバージョンは対象外で、スクリプトが理由を示して止まる（終了コード 2）。

## スクリプトの結果の読み方

| 出力 | 意味 | 扱い |
|---|---|---|
| `[android]` / `[ios]` | 書き換え対象（ファイル:行 キー = 値）。対象ファイルにあるバージョンの記載はすべて同じ値に揃える | ステップ4で書き換える |
| `[warn]` | 確認が必要な箇所（理由つき） | 内容を示し、続けるかユーザーに確認する |
| `[candidate]` | 対象の候補（Android のモジュールや Xcode プロジェクトが複数） | ユーザーに選ばせる |
| `CONSISTENT: yes / no` | 書き換え対象の値が揃っているか | `no` なら止まる（ステップ1） |

| 終了コード | 意味 | 扱い |
|---|---|---|
| 0 | `RESULT: OK`（検出）/ `RESULT: APPLIED`（書き換えと検算が完了） | 次へ進む |
| 2 | `RESULT: UNSUPPORTED <理由>` | 理由を示して止まる |
| 3 | `RESULT: SELECT` | `[candidate]` から選ばせ、`--android` / `--pbxproj` を付けて再実行する。以降も同じ引数を付ける |
| 4 / 5 | `--apply` で書き換えなかった（値が揃っていない）/ 検算が合わない・書き込みに失敗した（書き換え前の内容に戻してある） | 出力を示して止まる |
| 6 | `--apply` の後に新しい値でない記載が残っていた（書き換え前の内容に戻してある） | 残っていた行がなぜ書き換わらなかったのかを調べ、ユーザーに報告して止まる（自分で手直ししない） |

---

## 手順

### ステップ0: 対象の検出

```bash
cd "$(git rev-parse --show-toplevel)"     # スクリプトはルートからの相対パスを出す
bash "${CLAUDE_SKILL_DIR}/scripts/detect-app-versions.sh" . [--android <file>]... [--pbxproj <file>]...
```

上の表に従って進むか止まるかを決める。`[warn]` があれば内容を示して確認する。

### ステップ1: 整合の確認

`CONSISTENT: no` なら、全箇所の値を一覧で示して止まる。どちらかに自動で寄せない。
揃っていれば、その値を現在のバージョンとする。

### ステップ2: 新しいバージョンの決定

- 引数があれば、それを新しい versionName とする。`X.Y.Z`（各要素は数字）でなければ形式エラーで止まる
- 引数がなければ、マイナー +1・パッチ 0 を案にする（確認はステップ4でまとめて行う）。現在値が `X.Y.Z` でなければ、案を出さずに入力を求める
- 現在値以下なら警告して続けるか確認する。比べるときは `.` で区切った各要素を数値として先頭から比べる（`1.10.0` > `1.9.0`）。
  現在値が `X.Y.Z` でなく比べられないときは、その旨を伝えて確認する
- versionCode は常に現在値 +1（引数では受け付けない）

### ステップ3: 前提の確認

- 対象ファイル（`[android]` / `[ios]` のファイル）に commit していない変更があれば（`git status --porcelain -- <対象ファイル>`）、
  diff を示して止まる
- 既定ブランチ（`git symbolic-ref --short refs/remotes/origin/HEAD | sed 's#^origin/##'`。取れなければ main / master）の上なら、続けてよいか確認する

### ステップ4: 書き換え前の確認と書き換え

次を示して確認する。**確認が取れるまで書き換えない。** 別の versionName が入力されたらステップ2の検査からやり直す。

```
バージョンを更新します。
  versionName: 1.4.1 → 1.5.0
  versionCode: 24 → 25
  書き換え対象: <ファイルごとの箇所数（[android] / [ios] から作る）>
  よいですか？（y / 別の versionName を入力 / 中止）
```

確認が取れたら、ステップ0と同じ引数に `--apply` を付けて書き換える。スクリプトが書き換え・検算・失敗時の巻き戻しまで行う。

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/detect-app-versions.sh" . [--android <file>]... [--pbxproj <file>]... --apply <versionName> <versionCode>
```

### ステップ5: commit

diff を示してから、`seabat-skills:commit-changes` に `--only <対象ファイル>...` を付けて commit を任せる
（指定したファイルだけを commit し、すでにステージされている別のファイルを巻き込まない）。

- 目的として「アプリバージョンの更新（現在 → 新）」を伝える
- メッセージの前例として、対象ファイルの過去のバージョン更新 commit（`git log -5 --format='%H%n%B' -- <対象ファイル>`）を渡す。
  渡すときは「commit ルールがあればそちらに従い、ルールがない事項の前例として、これを最優先にする」と伝える
- pre-commit フックがあれば（`git config core.hooksPath` か `.git/hooks/pre-commit`）、時間がかかることがあると先に伝える。
  中止の扱いは commit-changes に従い、中止されたら「書き換えたファイルが未 commit のまま残っている」ことも報告する

### ステップ6: 報告

新しいバージョンと commit を報告して終わる。push と PR 作成はしない（`/seabat-skills:pr-create` を案内する）。
