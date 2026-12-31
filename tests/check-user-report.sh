#!/usr/bin/env bash
# =============================================================================
# check-user-report.sh（検査）
# feature-workflow の check-user-report.sh（ユーザー向け報告の形の検査）の回帰を防ぐ。
# 一時ディレクトリにフィクスチャを作り、種類ごとの OK / MISSING / ERROR を確かめる。
# リポジトリのルートで実行する: bash tests/check-user-report.sh
# =============================================================================
set -uo pipefail

SCRIPT="$(pwd)/plugins/seabat-skills/skills/feature-workflow/scripts/check-user-report.sh"
[ -f "$SCRIPT" ] || { echo "✘ $SCRIPT が見つからない" >&2; exit 1; }

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
fails=0; total=0

expect() {  # <名前> <種類> <期待の1行目> <期待の終了コード> [<出力に含まれるべき文字列>]  （本文は標準入力）
  local name=$1 kind=$2 want=$3 want_rc=$4 want_sub=${5:-} out rc
  cat > "$WORK/in.md"
  # 通常のロケールと、awk がバイト単位で動く LC_ALL=C の両方で確かめる（全角文字の扱いの差を検出するため）
  local loc sfx
  for loc in "" C; do
    if [ -n "$loc" ]; then
      out=$(LC_ALL=$loc bash "$SCRIPT" "$kind" "$WORK/in.md" 2>&1); rc=$?
    else
      out=$(bash "$SCRIPT" "$kind" "$WORK/in.md" 2>&1); rc=$?
    fi
    total=$((total + 1))
    sfx=""; [ -n "$loc" ] && sfx=" [LC_ALL=$loc]"
    if [ "$(printf '%s\n' "$out" | head -1 | cut -c1-${#want})" != "$want" ] || [ "$rc" -ne "$want_rc" ] \
       || { [ -n "$want_sub" ] && ! printf '%s\n' "$out" | grep -qF -- "$want_sub"; }; then
      echo "✘ ${name}${sfx}: 期待 '$want'($want_rc)${want_sub:+ / $want_sub}、実際 rc=$rc:"; printf '  %s\n' "$out"
      fails=$((fails + 1))
    else
      echo "✔ ${name}${sfx}"
    fi
  done
}

expect "review: そろっている" review OK 0 <<'EOF'
## レビュー結果
<!-- user-report:review -->
### R-1 README の誤削除
- 区分: 推奨
- 起きること: 情報源で確かめられない行を消す
- 原因: update-readme の判断の基準に定めがない
- 直すと: 確かめられない行は残る
<!-- /user-report -->
EOF

expect "review: 欄の欠け" review MISSING 1 "R-1: 「原因」の欄がない" <<'EOF'
<!-- user-report:review -->
### R-1 README の誤削除
- 区分: 推奨
- 起きること: 消す
- 直すと: 残る
<!-- /user-report -->
EOF

expect "review: 欄の本文が空" review MISSING 1 "「原因」の欄がない、または空" <<'EOF'
<!-- user-report:review -->
### R-1 名前
- 区分: 推奨
- 起きること: 消す
- 原因:
- 直すと: 残る
<!-- /user-report -->
EOF

expect "review: 名前がない" review MISSING 1 "R-1: ID の後ろに名前がない" <<'EOF'
<!-- user-report:review -->
### R-1
- 区分: 推奨
- 起きること: a
- 原因: b
- 直すと: c
<!-- /user-report -->
EOF

expect "review: ブロックがない" review MISSING 1 "のブロックがない" <<'EOF'
| ID | 区分 | 内容 |
| R-1 | 推奨 | 表だけ |
EOF

expect "review: 終わりの印がない" review MISSING 1 "終わりの印" <<'EOF'
<!-- user-report:review -->
### R-1 README の誤削除
- 区分: 推奨
- 起きること: 消す
- 原因: b
- 直すと: 残る
## 次の節
EOF

expect "test: 終わりの印に同じ種類が付いている" test OK 0 <<'EOF'
<!-- user-report:test -->
### AT-1 ブロックの検査
- 確かめたこと: 種類付きの終わりの印
- 期待: OK
- 起きたこと: OK
- 判定: 合格
<!-- /user-report:test -->
EOF

expect "test: 終わりの印が別の種類" test MISSING 1 "終わりの印がない" <<'EOF'
<!-- user-report:test -->
### AT-1 ブロックの検査
- 確かめたこと: 別の種類の終わりの印
- 期待: MISSING
- 起きたこと: MISSING
- 判定: 合格
<!-- /user-report:review -->
EOF

expect "review: ID と名前の区切りが全角空白" review OK 0 <<'EOF'
<!-- user-report:review -->
### R-1　README の誤削除
- 区分: 推奨
- 起きること: 消す
- 原因: b
- 直すと: 残る
<!-- /user-report -->
EOF

expect "review: なし" review OK 0 <<'EOF'
<!-- user-report:review -->
なし
<!-- /user-report -->
EOF

expect "review: 空のブロック" review MISSING 1 "項目（### <ID> <名前>）がなく" <<'EOF'
<!-- user-report:review -->
<!-- /user-report -->
EOF

expect "design: 要点・条件・未決事項（選択肢は次の行に続く）" design OK 0 <<'EOF'
<!-- user-report:design -->
### 要点 何を変えるか
- 内容: スキルを移す
- 理由: 他のプロジェクトでも使うため
### AC-1 移行後に使える
- 条件: プラグインから呼べる
### 未決-1 旧名を残すか
- 決めること: 旧名の扱い
- 選択肢:
  - 削除する: 参照は今回すべて直す
  - 残す: 使われない定義が残る
- 推奨: 削除する
- 理由: 呼び出し元がない
<!-- /user-report -->
EOF

expect "design: 空の欄の次に別の欄と字下げ行が続く" design MISSING 1 "未決-1: 「選択肢」の欄がない、または空" <<'EOF'
<!-- user-report:design -->
### 未決-1 テスト
- 決めること: a
- 選択肢:
- 推奨: b
  - 補足
- 理由: c
<!-- /user-report -->
EOF

expect "design: 空の欄の後に空行を挟んで箇条書きが続く" design OK 0 <<'EOF'
<!-- user-report:design -->
### 未決-1 旧名を残すか
- 決めること: 旧名の扱い
- 選択肢:

  - 削除する: 参照は今回すべて直す
  - 残す: 使われない定義が残る
- 推奨: 削除する
- 理由: 呼び出し元がない
<!-- /user-report -->
EOF

expect "design: 空の欄・空行・別の欄と字下げ行が続く" design MISSING 1 "未決-1: 「選択肢」の欄がない、または空" <<'EOF'
<!-- user-report:design -->
### 未決-1 テスト
- 決めること: a
- 選択肢:

- 推奨: b
  - 補足
- 理由: c
<!-- /user-report -->
EOF

expect "design: ID の形が違う" design MISSING 1 "Q-1: ID の形が" <<'EOF'
<!-- user-report:design -->
### Q-1 旧名を残すか
- 決めること: a
<!-- /user-report -->
EOF

expect "test: 全角コロンも欄とみなす" test OK 0 <<'EOF'
<!-- user-report:test -->
### AT-18 提案と README を別 commit にする
- 確かめたこと：提案と README のずれを同時に与える
- 期待：別々の commit になる
- 起きたこと：提案の commit だけ
- 判定：実装の誤り
<!-- /user-report -->
EOF

expect "proposal: 欠け" proposal MISSING 1 "提案-1: 「理由」の欄がない" <<'EOF'
<!-- user-report:proposal -->
### 提案-1 確かめられない記述は消さない
- 対象: update-readme
- 区分: プラグイン側で対応
- 変更内容: 判断の基準に1行足す
<!-- /user-report -->
EOF

expect "proposal: 区分の欠け" proposal MISSING 1 "提案-1: 「区分」の欄がない" <<'EOF'
<!-- user-report:proposal -->
### 提案-1 確かめられない記述は消さない
- 対象: update-readme
- 変更内容: 判断の基準に1行足す
- 理由: 確かめられない記述を消してしまったため
<!-- /user-report -->
EOF

expect "proposal: 表だけでは欠け" proposal MISSING 1 "項目（### <ID> <名前>）がなく" <<'EOF'
<!-- user-report:proposal -->
| ID | 対象 | 内容 | 理由 |
|---|---|---|---|
| 提案-1 | update-readme | 判断の基準に1行足す | 確かめられない記述を消してしまったため |
<!-- /user-report -->
EOF

expect "proposal: 変更内容が番号付きの一覧" proposal OK 0 <<'EOF'
<!-- user-report:proposal -->
### 提案-1 画像の大きさを指定する
- 対象: compose-kmp.md
- 区分: 承認要
- 変更内容:
  1. 本文に節を足す
  2. 判定基準の表に行を足す
- 理由: スクロール中に表示がずれたため
<!-- /user-report -->
EOF

expect "種類の誤り" unknown "ERROR:" 2 </dev/null

# エージェント・スキルの定義に書いたブロックの雛形が、スクリプトの形に合っていること
# （定義とスクリプトの一方だけを直して食い違うのを防ぐ）
P="$(pwd)/plugins/seabat-skills"
# 提案の節は全担当が書くため、各エージェントの雛形（提案がないときの「なし」のブロック）も確かめる
for pair in "design:agents/feature-designer.md" "review:agents/code-reviewer.md" \
            "test:agents/tester.md" "proposal:skills/propose-agent-doc-updates/SKILL.md" \
            "proposal:agents/feature-designer.md" "proposal:agents/feature-implementer.md" \
            "proposal:agents/code-reviewer.md" "proposal:agents/tester.md"; do
  kind=${pair%%:*}; def=${pair#*:}
  expect "雛形（${kind}）: ${def}" "$kind" OK 0 < "$P/$def"
done

echo
echo "$((total - fails)) / $total 件 通過"
[ "$fails" -eq 0 ]
