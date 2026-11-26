#!/usr/bin/env bash
# =============================================================================
# check-skills.sh
# skills/ 配下の各スキルが Claude Code に認識される形になっているかを検査する。
#
# `claude plugin validate` は manifest（plugin.json / marketplace.json）しか見ないため、
# スキル本体の不備（SKILL.md の名前違い・frontmatter 欠落など）はここで検出する。
# =============================================================================
set -uo pipefail

SKILLS_DIR="plugins/seabat-skills/skills"
status=0

fail() { echo "     ✘ $1" >&2; status=1; }

if [ ! -d "$SKILLS_DIR" ]; then
  echo "✘ $SKILLS_DIR が見つからない" >&2
  exit 1
fi

for d in "$SKILLS_DIR"/*/; do
  name=$(basename "$d")
  echo "-- $name"

  # 1) SKILL.md は大文字でないと Linux 上でスキルとして検出されない
  #    （macOS は大文字小文字を区別しないため手元では気づけない）
  if [ ! -f "${d}SKILL.md" ]; then
    found=$(ls "$d" | grep -i '^skill\.md$' | head -1)
    if [ -n "$found" ]; then
      fail "SKILL.md が大文字でない（検出: $found）"
    else
      fail "SKILL.md がない"
    fi
    continue
  fi

  # 2) frontmatter の必須項目
  fm=$(awk '/^---$/{c++; next} c==1' "${d}SKILL.md")
  if [ -z "$fm" ]; then
    fail "frontmatter がない"
    continue
  fi
  echo "$fm" | grep -qE '^name:' || fail "frontmatter に name がない"
  echo "$fm" | grep -qE '^description:' || fail "frontmatter に description がない"

  # 3) name がディレクトリ名と一致しているか
  n=$(echo "$fm" | grep -E '^name:' | head -1 | sed 's/^name: *//' | tr -d '"' | tr -d "'")
  [ "$n" = "$name" ] || fail "frontmatter の name（$n）がディレクトリ名（$name）と一致しない"

  # 4) 手元の絶対パス参照が残っていないか
  #    プラグインとして配布すると ~/.claude/skills には存在せず動かなくなる
  if grep -rq '\.claude/skills' "$d"; then
    fail "~/.claude/skills への絶対パス参照がある（\${CLAUDE_SKILL_DIR} を使う）"
  fi

  # 5) 同梱スクリプトに実行可能な shebang があるか
  for sh in "${d}scripts/"*.sh; do
    [ -f "$sh" ] || continue
    head -1 "$sh" | grep -q '^#!' || fail "$(basename "$sh") に shebang がない"
    bash -n "$sh" 2>/dev/null || fail "$(basename "$sh") に構文エラーがある"
  done
done

if [ $status -eq 0 ]; then
  echo "✔ すべてのスキルが検査を通過した"
fi
exit $status
