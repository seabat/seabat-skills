#!/usr/bin/env bash
# =============================================================================
# check-detect-readme-change.sh
# feature-workflow の detect-readme-change.sh（README 更新のきっかけの判定）の回帰を防ぐ検査。
# 一時ディレクトリに git リポジトリとプロファイルを作り、差分ごとの出力を確かめる。
# パスの照合規則は detect-app-change.sh と同じなので、ここでは節の読み分けと出力を中心に確かめる。
# リポジトリのルートで実行する: bash tests/check-detect-readme-change.sh
# =============================================================================
set -uo pipefail

SCRIPT="$(pwd)/plugins/seabat-skills/skills/feature-workflow/scripts/detect-readme-change.sh"
[ -f "$SCRIPT" ] || { echo "✘ $SCRIPT が見つからない" >&2; exit 1; }

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
fails=0; total=0

# 期待する1行目と終了コードを確かめる
expect() {  # <名前> <期待の1行目> <期待の終了コード> [<出力に含まれるべき行>]
  local name=$1 want=$2 want_rc=$3 want_line=${4:-} out rc
  out=$(bash "$SCRIPT" develop 2>&1); rc=$?
  total=$((total + 1))
  if [ "$(printf '%s\n' "$out" | head -1 | cut -c1-${#want})" != "$want" ] || [ "$rc" -ne "$want_rc" ] \
     || { [ -n "$want_line" ] && ! printf '%s\n' "$out" | grep -qxF -- "$want_line"; }; then
    echo "✘ ${name}: 期待 '${want}'(${want_rc})${want_line:+ / $want_line}、実際 rc=${rc}:"; printf '  %s\n' "$out"
    fails=$((fails + 1))
  else
    echo "✔ ${name}"
  fi
}

# アプリのコード節にも別のパスを置き、README 更新のきっかけ節だけを読むことを確かめる
profile() {  # <パス行の値>
  mkdir -p .claude/seabat-skills
  printf '# p\n\n## アプリのコード\n\n| 項目 | 値 |\n|---|---|\n| パス | `app/src/` |\n\n## README 更新のきっかけ\n\n| 項目 | 値 |\n|---|---|\n| パス | %s |\n\n## 役割とスキル\n\n| パス | `docs/` |\n' "$1" > .claude/seabat-skills/profile.md
}
# 旧パスへの切り替えと、移動の案内が出ないことの確認
legacy() { mv .claude/seabat-skills/profile.md "$1"; }  # <旧パス>
note() { echo "注意: プロファイルが旧パス $1 にある。.claude/seabat-skills/profile.md に移す"; }  # <旧パス>
expect_no_note() {  # <名前>
  local name=$1 out
  out=$(bash "$SCRIPT" develop 2>&1); total=$((total + 1))
  if printf '%s\n' "$out" | grep -q '^注意:'; then echo "✘ ${name}: 移動の案内が出た:"; printf '  %s\n' "$out"; fails=$((fails + 1)); else echo "✔ ${name}"; fi
}


reset_repo() {
  rm -rf "$WORK/r"; mkdir -p "$WORK/r"; cd "$WORK/r" || exit 1
  git init -q -b develop && git config user.email t@example.com && git config user.name t
  mkdir -p app/src docs .claude/rules && echo a > app/src/A.kt && echo d > docs/a.md && echo b > build.gradle.kts \
    && echo r > .claude/rules/a.md
  git add -A && git commit -qm init && git switch -qc feature/x
}

reset_repo
expect "プロファイルなし" NO_LIST 0
mkdir -p .claude && echo old > .claude/dev-flow.md
out=$(bash "$SCRIPT" develop 2>&1); rc=$?; total=$((total + 1))
if [ $rc -eq 1 ] && [ "${out#ERROR:}" != "$out" ]; then echo "✔ 旧パスのプロファイルだけ"; else echo "✘ 旧パスのプロファイルだけ: rc=$rc $out"; fails=$((fails + 1)); fi
rm .claude/dev-flow.md
profile '`docs/`' && legacy .claude/seabat-skills-profile.md && echo x >> docs/a.md
expect "旧パス .claude/seabat-skills-profile.md だけ（読んで続け、移動を促す）" README_CHANGED 0 "$(note .claude/seabat-skills-profile.md)"
mv .claude/seabat-skills-profile.md .claude/feature-workflow.md
expect "旧パス .claude/feature-workflow.md だけ（読んで続け、移動を促す）" README_CHANGED 0 "$(note .claude/feature-workflow.md)"
# 旧パス2つが同時にあれば .claude/seabat-skills-profile.md を読む（.claude/feature-workflow.md と結果が分かれるパスにする）
profile '`build.gradle.kts`' && legacy .claude/seabat-skills-profile.md
expect "旧パス2つが両方あれば .claude/seabat-skills-profile.md を読み、移動を促す" NO_README_CHANGE 0 "$(note .claude/seabat-skills-profile.md)"
# 新しいパスと .claude/seabat-skills-profile.md が同時にあれば新しいパスを読む
rm .claude/seabat-skills-profile.md
profile '`docs/`' && legacy .claude/seabat-skills-profile.md && profile '`build.gradle.kts`'
expect "新しいパスと .claude/seabat-skills-profile.md が両方あれば新しいパスを読む" NO_README_CHANGE 0
expect_no_note "新しいパスと .claude/seabat-skills-profile.md が両方あれば移動の案内を出さない"
rm .claude/seabat-skills-profile.md
profile '`build.gradle.kts`'
expect "新旧が両方あれば新しいパスを読む" NO_README_CHANGE 0
expect_no_note "新旧が両方あれば移動の案内を出さない"
rm .claude/feature-workflow.md
expect_no_note "新しいパスだけなら移動の案内を出さない"
reset_repo
profile '<README の情報源のパス。例: `.claude/`>'
expect "テンプレートのまま" NO_LIST 0
profile ''
expect "空欄" NO_LIST 0

reset_repo; profile '`docs/`、`build.gradle.kts`'
git add -A && git commit -qm profile
echo x >> app/src/A.kt && git commit -qam code
expect "アプリのコードだけ（アプリのコード節のパスは読まない）" NO_README_CHANGE 0

echo x >> docs/a.md && git commit -qam doc
expect "ディレクトリ配下（commit 済み）" README_CHANGED 0 docs/a.md

reset_repo; profile '`.claude/`'
expect "プロファイル自身の追加（untracked）" README_CHANGED 0 .claude/seabat-skills/profile.md
git add -A && git commit -qm profile
echo y >> .claude/rules/a.md
expect "未 commit の変更" README_CHANGED 0 .claude/rules/a.md

reset_repo; profile '`build.gradle.kts`'
git add -A && git commit -qm profile
mkdir -p sub && echo s > sub/build.gradle.kts
expect "ファイル名はどの階層でも一致" README_CHANGED 0 sub/build.gradle.kts

reset_repo; profile '`docs/`'
out=$(bash "$SCRIPT" nosuch 2>&1); rc=$?; total=$((total + 1))
if [ $rc -eq 1 ] && [ "${out#ERROR:}" != "$out" ]; then echo "✔ 起点ブランチがない"; else echo "✘ 起点ブランチがない: rc=$rc $out"; fails=$((fails + 1)); fi
out=$(bash "$SCRIPT" 2>&1); rc=$?; total=$((total + 1))
if [ $rc -eq 1 ]; then echo "✔ 引数なし"; else echo "✘ 引数なし: rc=$rc $out"; fails=$((fails + 1)); fi

echo "---"
if [ $fails -eq 0 ]; then echo "✔ $total 件すべて通過"; else echo "✘ $fails / $total 件が失敗"; exit 1; fi
