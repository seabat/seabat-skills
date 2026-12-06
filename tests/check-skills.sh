#!/usr/bin/env bash
# =============================================================================
# check-skills.sh
# skills/ 配下の各スキルが Claude Code に認識される形になっているかを検査する。
#
# `claude plugin validate` は manifest（plugin.json / marketplace.json）しか見ないため、
# スキル本体の不備（SKILL.md の名前違い・frontmatter 欠落など）はここで検出する。
# スキル・エージェントの frontmatter が厳密な YAML として読めるかも確かめる（ruby を使う）。
# =============================================================================
set -uo pipefail

SKILLS_DIR="plugins/seabat-skills/skills"
AGENTS_DIR="plugins/seabat-skills/agents"
status=0

fail() { echo "     ✘ $1" >&2; status=1; }

# frontmatter が厳密な YAML として読めるかを確かめる（標準入力で受け取る）。
# Claude Code は「値の途中の `: `」のような書き方も読めてしまうが、プレビュー等の厳密なパーサーでは失敗する
check_yaml() {
  local err
  err=$(ruby -ryaml -e 'd = YAML.safe_load($stdin.read); exit(d.is_a?(Hash) ? 0 : 2)' 2>&1)
  case $? in
    0) ;;
    2) fail "frontmatter がキーと値の組になっていない" ;;
    *) fail "frontmatter が YAML として読めない（${err##*: }）" ;;
  esac
}

if ! command -v ruby >/dev/null 2>&1; then
  echo "✘ ruby が見つからない（frontmatter の YAML 検査に使う）" >&2
  exit 1
fi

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
  echo "$fm" | check_yaml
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

# 6) エージェントの frontmatter も、厳密な YAML として読めるか
for a in "$AGENTS_DIR"/*.md; do
  [ -f "$a" ] || continue
  echo "-- agents/$(basename "$a")"
  fm=$(awk '/^---$/{c++; next} c==1' "$a")
  if [ -z "$fm" ]; then
    fail "frontmatter がない"
    continue
  fi
  echo "$fm" | check_yaml
done

if [ $status -eq 0 ]; then
  echo "✔ すべてのスキルが検査を通過した"
fi
exit $status
