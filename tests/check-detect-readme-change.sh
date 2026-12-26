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
# プロファイルがない（新しいパスにない）ときの1行目。旧パスのファイルは読まずに止まる
MISSING="ERROR: プロファイルを .claude/seabat-skills/profile.md に置く（/seabat-skills:sync-project-profile で作れる。旧パス .claude/seabat-skills-profile.md などにある場合は移す）"
expect_missing() {  # <名前>
  local name=$1 out rc
  out=$(bash "$SCRIPT" develop 2>&1); rc=$?; total=$((total + 1))
  if [ "$(printf '%s\n' "$out" | head -1)" = "$MISSING" ] && [ "$rc" -eq 1 ]; then echo "✔ ${name}"
  else echo "✘ ${name}: 期待 '${MISSING}'(1)、実際 rc=${rc}:"; printf '  %s\n' "$out"; fails=$((fails + 1)); fi
}
# 新しいパスのプロファイルを旧パスへ移す
legacy() { mv .claude/seabat-skills/profile.md "$1"; }  # <旧パス>
# 標準エラー出力が空であることの確認
expect_quiet() {  # <名前>
  local name=$1 err
  err=$(bash "$SCRIPT" develop 2>&1 >/dev/null); total=$((total + 1))
  if [ -n "$err" ]; then echo "✘ ${name}: 標準エラーに出力があった:"; printf '  %s\n' "$err"; fails=$((fails + 1)); else echo "✔ ${name}"; fi
}

reset_repo() {
  rm -rf "$WORK/r"; mkdir -p "$WORK/r"; cd "$WORK/r" || exit 1
  git init -q -b develop && git config user.email t@example.com && git config user.name t
  mkdir -p app/src docs .claude/rules && echo a > app/src/A.kt && echo d > docs/a.md && echo b > build.gradle.kts \
    && echo r > .claude/rules/a.md
  git add -A && git commit -qm init && git switch -qc feature/x
}

reset_repo
expect_missing "どこにもない（定型の ERROR で止まる）"
# 旧パスだけのとき: 中身は読めば README_CHANGED になる内容にし、読まずに止まることを確かめる
echo x >> docs/a.md
for old in .claude/seabat-skills-profile.md .claude/feature-workflow.md .claude/dev-flow.md; do
  profile '`docs/`' && legacy "$old"
  expect_missing "旧パス $old だけ（読まずに定型の ERROR で止まる）"
  rm "$old"
done
# 新旧が両方あれば新しいパスを読む（旧パスと結果が分かれるパスにする）
for old in .claude/seabat-skills-profile.md .claude/feature-workflow.md; do
  profile '`docs/`' && legacy "$old" && profile '`build.gradle.kts`'
  expect "新しいパスと $old が両方あれば新しいパスを読む" NO_README_CHANGE 0
  expect_quiet "新しいパスと $old が両方あれば標準エラーに何も出さない"
  rm "$old"
done
expect "新しいパスだけなら判定する" NO_README_CHANGE 0
expect_quiet "新しいパスだけなら標準エラーに何も出さない"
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
