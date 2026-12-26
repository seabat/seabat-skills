#!/usr/bin/env bash
# =============================================================================
# check-detect-app-change.sh
# feature-workflow の detect-app-change.sh（アプリのコードの変更の判定）の回帰を防ぐ検査。
# 一時ディレクトリに git リポジトリとプロファイルを作り、差分ごとの出力を確かめる。
# リポジトリのルートで実行する: bash tests/check-detect-app-change.sh
# =============================================================================
set -uo pipefail

SCRIPT="$(pwd)/plugins/seabat-skills/skills/feature-workflow/scripts/detect-app-change.sh"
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
    echo "✘ $name: 期待 '$want'($want_rc)${want_line:+ / $want_line}、実際 rc=$rc:"; printf '  %s\n' "$out"
    fails=$((fails + 1))
  else
    echo "✔ $name"
  fi
}

profile() {  # <パス行の値>
  mkdir -p .claude/seabat-skills
  printf '# p\n\n## アプリのコード\n\n| 項目 | 値 |\n|---|---|\n| パス | %s |\n\n## 単体テスト\n\n| パス | `docs/` |\n' "$1" > .claude/seabat-skills/profile.md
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
  mkdir -p app/src docs && echo a > app/src/A.kt && echo d > docs/a.md && echo b > build.gradle.kts
  git add -A && git commit -qm init && git switch -qc feature/x
}

reset_repo
expect_missing "どこにもない（定型の ERROR で止まる）"
# 旧パスだけのとき: 中身は読めば APP_CHANGED になる内容にし、読まずに止まることを確かめる
echo y >> app/src/A.kt
for old in .claude/seabat-skills-profile.md .claude/feature-workflow.md .claude/dev-flow.md; do
  profile '`app/src/`' && legacy "$old"
  expect_missing "旧パス $old だけ（読まずに定型の ERROR で止まる）"
  rm "$old"
done
# 新旧が両方あれば新しいパスを読む（旧パスと結果が分かれるパスにする）
for old in .claude/seabat-skills-profile.md .claude/feature-workflow.md; do
  profile '`app/src/`' && legacy "$old" && profile '`docs/`'
  expect "新しいパスと $old が両方あれば新しいパスを読む" NO_APP_CHANGE 0
  expect_quiet "新しいパスと $old が両方あれば標準エラーに何も出さない"
  rm "$old"
done
expect "新しいパスだけなら判定する" NO_APP_CHANGE 0
expect_quiet "新しいパスだけなら標準エラーに何も出さない"
reset_repo
profile '<アプリの動作に関わるパス。例: `app/src/`>'
expect "テンプレートのまま" NO_LIST 0
profile ''
expect "空欄" NO_LIST 0

profile '`app/src/`、`build.gradle.kts`'
git add -A && git commit -qm profile
expect "プロファイルの変更だけ" NO_APP_CHANGE 0

echo x >> docs/a.md && git commit -qam doc
expect "ドキュメントだけ（commit 済み）" NO_APP_CHANGE 0

echo x >> app/src/A.kt && git commit -qam code
expect "ディレクトリ配下（commit 済み）" APP_CHANGED 0 app/src/A.kt

reset_repo; profile '`app/src/`'
echo y >> app/src/A.kt
expect "未 commit の変更" APP_CHANGED 0 app/src/A.kt
git checkout -q -- app/src/A.kt && echo n > app/src/New.kt
expect "untracked のファイル" APP_CHANGED 0 app/src/New.kt
rm app/src/New.kt && git mv app/src/A.kt docs/A.kt
expect "アプリのコードの外への移動" APP_CHANGED 0 app/src/A.kt

reset_repo; profile '`build.gradle.kts`'
mkdir -p sub && echo s > sub/build.gradle.kts
expect "ファイル名はどの階層でも一致" APP_CHANGED 0 sub/build.gradle.kts

reset_repo; profile '`src/`'
echo z >> app/src/A.kt
expect "ディレクトリはルートからだけ一致" NO_APP_CHANGE 0

reset_repo; profile '`app/src/A.kt`'
echo z >> app/src/A.kt
expect "ルートからのファイルパス" APP_CHANGED 0 app/src/A.kt

reset_repo; profile '`app/src/`'
out=$(bash "$SCRIPT" nosuch 2>&1); rc=$?; total=$((total + 1))
if [ $rc -eq 1 ] && [ "${out#ERROR:}" != "$out" ]; then echo "✔ 起点ブランチがない"; else echo "✘ 起点ブランチがない: rc=$rc $out"; fails=$((fails + 1)); fi
out=$(bash "$SCRIPT" 2>&1); rc=$?; total=$((total + 1))
if [ $rc -eq 1 ]; then echo "✔ 引数なし"; else echo "✘ 引数なし: rc=$rc $out"; fails=$((fails + 1)); fi

echo "---"
if [ $fails -eq 0 ]; then echo "✔ $total 件すべて通過"; else echo "✘ $fails / $total 件が失敗"; exit 1; fi
