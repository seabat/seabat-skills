#!/usr/bin/env bash
# =============================================================================
# check-user-report.sh
# エージェントの返答に含まれる「ユーザー向け報告」ブロックが、決まった形式（項目ごとの必須の欄）を
# そろえているかを検査する。feature-workflow の進行役が、ユーザーに表示・記録する前に実行する。
# 中身が判断に足りるかは判定しない（形だけを見る）。
#
# 使い方: bash check-user-report.sh <種類> <ファイル>
#   <種類>    design / review / test / proposal
#   <ファイル> エージェントの返答（またはブロック部分）を保存したファイル
#
# ブロックの形式:
#   <!-- user-report:<種類> -->
#   ### <ID> <名前>
#   - <欄>: <本文>
#   …
#   <!-- /user-report -->
#   項目がないときは、ブロック内に「なし」とだけ書く。
#   終わりの印は、開始と同じ種類を付けた <!-- /user-report:<種類> --> も認める。
#   別の種類を付けた終わりの印（例: test のブロックを <!-- /user-report:review --> で閉じる）は、
#   終わりの印がないものとして欠けとする。
#
# 種類ごとの必須の欄（項目の ID の形 / 欄）:
#   design    変更の要点（ID は「要点」）: 内容・理由
#             受け入れ条件（ID は AC-n）: 条件
#             未決事項（ID は 未決-n）: 決めること・選択肢・推奨・理由
#   review    R-n: 区分・起きること・原因・直すと
#   test      任意の ID: 確かめたこと・期待・起きたこと・判定
#   proposal  提案-n: 対象・区分・変更内容・理由
#
# 出力（1行目）と終了コード:
#   OK               0  ブロックがあり、すべての項目が必須の欄をそろえている（「なし」も含む）
#   MISSING          1  ブロックがない・終わりの印がない・項目に欄の欠けがある（2行目以降に欠けの一覧）
#   ERROR: <理由>    2  引数の誤り・ファイルがない
# =============================================================================
set -uo pipefail

fail() { echo "ERROR: $1"; exit 2; }

[ $# -eq 2 ] || fail "使い方: check-user-report.sh <design|review|test|proposal> <ファイル>"
kind=$1; file=$2
case "$kind" in design|review|test|proposal) ;; *) fail "種類が不正: $kind" ;; esac
[ -f "$file" ] || fail "ファイルがない: $file"

# ブロックの中身だけを取り出す（最初に現れた該当種類のブロック）
# 終わりの印がないブロック（書き忘れ・出力の途中切れ）は、表示・記録する範囲が決まらないため欠けとする
# 終わりの印は種類なし、または開始と同じ種類のもの。別の種類の終わりの印に出会ったら、閉じていないものとして止める
block=$(awk -v k="$kind" '
  $0 ~ "<!-- user-report:" k " -->" { inb = 1; found = 1; next }
  inb && /<!-- \/user-report -->/ { inb = 0; closed = 1; exit }
  inb && $0 ~ "<!-- /user-report:" k " -->" { inb = 0; closed = 1; exit }
  inb && /<!-- \/user-report:[^ ]* -->/ { wrong = 1; exit }
  inb { print }
  END { if (!found) exit 3; if (wrong) exit 5; if (!closed) exit 4 }
' "$file"); rc=$?
if [ "$rc" -eq 3 ]; then
  echo "MISSING"; echo "- <!-- user-report:${kind} --> のブロックがない"; exit 1
fi
if [ "$rc" -eq 4 ]; then
  echo "MISSING"; echo "- <!-- user-report:${kind} --> のブロックに終わりの印（<!-- /user-report --> または <!-- /user-report:${kind} -->）がない"; exit 1
fi
if [ "$rc" -eq 5 ]; then
  echo "MISSING"; echo "- <!-- user-report:${kind} --> のブロックに終わりの印がない（別の種類の終わりの印で閉じている。<!-- /user-report --> または <!-- /user-report:${kind} --> で閉じる）"; exit 1
fi

# 空行を除いて「なし」だけなら OK
if [ "$(printf '%s\n' "$block" | grep -v '^[[:space:]]*$')" = "なし" ]; then
  echo "OK"; exit 0
fi

# 項目の ID の形から必須の欄を決める（awk に渡す）
printf '%s\n' "$block" | awk -v kind="$kind" '
  function required(id) {
    if (kind == "design") {
      if (id == "要点") return "内容|理由"
      if (id ~ /^AC-[0-9]+$/) return "条件"
      if (id ~ /^未決-[0-9]+$/) return "決めること|選択肢|推奨|理由"
      return "?"
    }
    if (kind == "review")   return (id ~ /^R-[0-9]+$/)    ? "区分|起きること|原因|直すと" : "?"
    if (kind == "test")     return "確かめたこと|期待|起きたこと|判定"
    if (kind == "proposal") return (id ~ /^提案-[0-9]+$/) ? "対象|区分|変更内容|理由" : "?"
  }
  function finish(   n, i, f) {
    if (cur == "") return
    if (req == "?") { miss[++m] = "- " cur ": ID の形が「" kind "」の項目に当たらない"; return }
    n = split(req, f, "|")
    for (i = 1; i <= n; i++)
      if (!(f[i] in have)) miss[++m] = "- " cur ": 「" f[i] "」の欄がない、または空"
  }
  /^### / {
    finish()
    delete have
    pending = ""
    line = substr($0, 5)
    # ID と名前の区切りは全角空白も認める（半角に置き換えてから分ける。ブラケット式に全角文字を入れない）
    gsub(/　/, " ", line)
    split(line, w, /[[:space:]]+/)
    cur = w[1]; req = required(cur); items++
    # ID の後ろに名前がない項目は、ID だけで中身が分からないため欠けとする
    if (line !~ /^[^[:space:]]+[[:space:]]+[^[:space:]]/) miss[++m] = "- " cur ": ID の後ろに名前がない"
    next
  }
  # 欄は行頭の箇条書き（字下げなし）だけ。字下げした行は直前の欄の続き
  # 区切りのコロンは半角・全角の選択（:|：）で探す。ブラケット式に全角文字を入れると、
  # バイト単位で動く awk（mawk・LC_ALL=C）では全角のバイトが他の文字の一部と一致して誤る
  /^- / && cur != "" && match(substr($0, 3), /(:|：)/) && RSTART > 1 {
    # 前の空の欄の印は、別の欄が始まった時点で消す（後ろの欄の字下げ行で前の欄を「ある」としないため）
    pending = ""
    s = substr($0, 3)
    match(s, /(:|：)/)
    label = substr(s, 1, RSTART - 1)
    body = substr(s, RSTART + RLENGTH); sub(/^[[:space:]]*/, "", body)
    if (body != "") have[label] = 1
    # 本文が次の行に続く形（「- 選択肢:」の下に、字下げした箇条書きか番号付きの一覧）も欄があるとみなす
    else pending = label
    next
  }
  pending != "" && /^[[:space:]]+(-|[0-9]+\.) / { have[pending] = 1; pending = ""; next }
  # 空行は読み飛ばす（「- 選択肢:」の後に空行を挟んで箇条書きが続く形でも、欄の続きとみなすため）
  /^[[:space:]]*$/ { next }
  { pending = "" }
  END {
    finish()
    if (items == 0) miss[++m] = "- 項目（### <ID> <名前>）がなく、「なし」とも書かれていない"
    if (m == 0) { print "OK"; exit 0 }
    print "MISSING"
    for (i = 1; i <= m; i++) print miss[i]
    exit 1
  }
'
