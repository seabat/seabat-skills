#!/usr/bin/env bash
# =============================================================================
# detect-readme-change.sh
# 起点ブランチからの差分（commit 済み・未 commit・untracked）が、プロファイル（.claude/seabat-skills/profile.md）の
# 「README 更新のきっかけ」節のパスに触れるかを判定する。feature-workflow の進行役が工程 9 の前に実行する。
# パスの照合は detect-app-change.sh と同じ規則（節の名前と出力だけが違う）。
#
# 使い方: bash detect-readme-change.sh <起点ブランチ>   （リポジトリ内で実行する）
#
# 出力（1行目）と終了コード:
#   README_CHANGED    0  一覧に当たる変更がある（2行目以降に当たったパス）→ README を更新する
#   NO_README_CHANGE  0  一覧に当たる変更がない → 提案もなければ工程 9 を省く
#   NO_LIST           0  プロファイル・節・パスの一覧がない → 省かない
#   ERROR: <理由>     1  引数・git の失敗 → 省かない
#   （プロファイルが旧パス .claude/seabat-skills-profile.md・.claude/feature-workflow.md だけのときは、それを読み、
#    最後に標準エラー出力へ「注意: …移す」の1行を出す）
#
# 一覧の書き方: `/` で終わればルートからのディレクトリ、`/` を含まなければどの階層でも一致する
# ファイル名、それ以外はルートからのファイルパス。各パスはバッククォートで囲む。
# =============================================================================
set -uo pipefail

fail() { echo "ERROR: $1"; exit 1; }

[ $# -eq 1 ] || fail "引数は起点ブランチ1つ（例: develop）"
base_ref=$1

root=$(git rev-parse --show-toplevel 2>/dev/null) || fail "git リポジトリの中で実行する"
cd "$root" || fail "リポジトリのルートに移動できない"

profile=.claude/seabat-skills/profile.md
# 旧パス（.claude/seabat-skills-profile.md・.claude/feature-workflow.md）だけがある場合は、それを読んで続け、移動を促す。
# 1行目の判定を崩さないよう、案内は終了時に標準エラー出力の最後へ出す
if [ ! -f "$profile" ]; then
  for legacy in .claude/seabat-skills-profile.md .claude/feature-workflow.md; do
    if [ -f "$legacy" ]; then
      profile=$legacy
      trap 'echo "注意: プロファイルが旧パス ${profile} にある。.claude/seabat-skills/profile.md に移す" >&2' EXIT
      break
    fi
  done
fi
# さらに古い .claude/dev-flow.md だけがある場合は、設定を読まずに進まないよう止める
if [ ! -f "$profile" ] && [ -f .claude/dev-flow.md ]; then
  fail "プロファイルが旧パス .claude/dev-flow.md にある。.claude/seabat-skills/profile.md に移す"
fi
if [ ! -f "$profile" ]; then echo NO_LIST; exit 0; fi

# 「## README 更新のきっかけ」節の「| パス |」行から、バッククォートで囲んだパスを取り出す。
# 値が `<` で始まる（テンプレートのまま）なら一覧なしとみなす
patterns=$(awk '
  /^## / { in_sec = ($0 ~ /^## README 更新のきっかけ[[:space:]]*$/); next }
  in_sec && /^\|[[:space:]]*パス[[:space:]]*\|/ {
    sub(/^\|[[:space:]]*パス[[:space:]]*\|[[:space:]]*/, "")
    if ($0 ~ /^</) exit
    while (match($0, /`[^`]+`/)) { print substr($0, RSTART + 1, RLENGTH - 2); $0 = substr($0, RSTART + RLENGTH) }
    exit
  }' "$profile") || fail "プロファイルの読み取りに失敗した"
if [ -z "$patterns" ]; then echo NO_LIST; exit 0; fi

# 起点はローカルのブランチ、なければ origin/<起点>
if git rev-parse --verify --quiet "$base_ref^{commit}" >/dev/null; then
  base=$base_ref
elif git rev-parse --verify --quiet "origin/$base_ref^{commit}" >/dev/null; then
  base=origin/$base_ref
else
  fail "起点ブランチ $base_ref が見つからない"
fi

# --no-renames: 移動・改名の元のパスも一覧に出す（きっかけのパスから外へ移した場合を見落とさない）
committed=$(git diff --name-only --no-renames "$base...HEAD") || fail "git diff（$base...HEAD）に失敗した"
uncommitted=$(git diff --name-only --no-renames HEAD) || fail "git diff HEAD に失敗した"
untracked=$(git ls-files --others --exclude-standard) || fail "git ls-files に失敗した"
files=$(printf '%s\n%s\n%s\n' "$committed" "$uncommitted" "$untracked" | sed '/^$/d' | sort -u)

# パターンは環境変数で渡す（awk -v は改行を含む値を受け付けない実装があるため）
matched=$(printf '%s\n' "$files" | PATS="$patterns" awk '
  BEGIN { n = split(ENVIRON["PATS"], p, "\n") }
  NF {
    for (i = 1; i <= n; i++) {
      pat = p[i]
      if (pat == "") continue
      if (pat ~ /\/$/) { if (index($0, pat) == 1) { print; next } }
      else if (index(pat, "/") == 0) { m = split($0, seg, "/"); if (seg[m] == pat) { print; next } }
      else if ($0 == pat) { print; next }
    }
  }') || fail "パスの照合に失敗した"

if [ -n "$matched" ]; then
  echo README_CHANGED
  printf '%s\n' "$matched"
else
  echo NO_README_CHANGE
fi
