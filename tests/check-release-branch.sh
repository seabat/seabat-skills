#!/usr/bin/env bash
# =============================================================================
# check-release-branch.sh
# start-release-branch の detect-release-start.sh と finish-release-branch の detect-release-finish.sh の回帰を防ぐ検査。
# 一時ディレクトリに origin（bare）と clone を作り、gh を偽のコマンドにして（環境変数で返す JSON を決める）、
# 状態ごとの判定を確かめる。通常のロケールと LC_ALL=C の両方で回す。
# リポジトリのルートで実行する: bash tests/check-release-branch.sh
# =============================================================================
set -uo pipefail

START="$(pwd)/plugins/seabat-skills/skills/start-release-branch/scripts/detect-release-start.sh"
FINISH="$(pwd)/plugins/seabat-skills/skills/finish-release-branch/scripts/detect-release-finish.sh"
for f in "$START" "$FINISH"; do [ -f "$f" ] || { echo "✘ $f が見つからない" >&2; exit 1; }; done
command -v jq >/dev/null 2>&1 || { echo "✘ jq が見つからない（偽の gh の --jq に使う）" >&2; exit 1; }

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
fails=0; total=0
T=$'\t'

# 偽の gh。FAKE_RELEASES（release list の JSON）・FAKE_VIEW（release view の JSON）・
# FAKE_PR_<マージ先>（pr list の JSON）を返す。--jq があれば jq に通す
mkdir -p "$WORK/bin"
cat > "$WORK/bin/gh" <<'EOF'
#!/bin/bash
jqexpr=""; args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do [ "${args[$i]}" = --jq ] && jqexpr=${args[$((i + 1))]}; done
case "$1 $2" in
  "auth status") exit 0 ;;
  "release list") out=${FAKE_RELEASES:-[]} ;;
  "release view") out=${FAKE_VIEW:-null} ;;
  "pr list")
    base=""; for ((i = 0; i < ${#args[@]}; i++)); do [ "${args[$i]}" = --base ] && base=${args[$((i + 1))]}; done
    var="FAKE_PR_${base}"; out=${!var:-[]} ;;
  *) echo "unexpected: $*" >&2; exit 1 ;;
esac
if [ -n "$jqexpr" ]; then printf '%s' "$out" | jq -r "$jqexpr"; else printf '%s\n' "$out"; fi
EOF
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"

# origin（bare）と clone を作る。main と develop、タグ 1.4.1、develop に1件先行する commit
setup() {
  rm -rf "$WORK/origin.git" "$WORK/clone"
  git init -q --bare "$WORK/origin.git"
  git init -q -b main "$WORK/clone"
  cd "$WORK/clone" || exit 1
  git config user.email t@example.com; git config user.name t
  git commit -q --allow-empty -m init
  git tag 1.4.1
  git branch develop
  git switch -q develop; git commit -q --allow-empty -m feature; git switch -q main
  git remote add origin "$WORK/origin.git"
  git push -q origin main develop --tags
  git fetch -q origin
  unset FAKE_RELEASES FAKE_VIEW FAKE_PR_main FAKE_PR_develop
}

expect() {  # <説明> <出力> <含むべき行（正規表現）>...
  local name=$1 out=$2; shift 2
  total=$((total + 1))
  local p
  for p in "$@"; do
    if ! grep -qE -- "$p" <<<"$out"; then
      echo "  ✘ $name: 「$p」がない" >&2; echo "$out" | sed 's/^/      | /' >&2; fails=$((fails + 1)); return
    fi
  done
  echo "  ✔ $name"
}

expect_not() {  # <説明> <出力> <含まないべき行>
  total=$((total + 1))
  if grep -qE -- "$3" <<<"$2"; then echo "  ✘ $1: 「$3」がある" >&2; fails=$((fails + 1)); else echo "  ✔ $1"; fi
}

release_branch() {  # <名前> develop の先頭から origin にブランチを作る
  git push -q origin "refs/remotes/origin/develop:refs/heads/$1"; git fetch -q origin
}

run_all() {
  echo "== start（ロケール: ${LC_ALL:-既定}）"
  setup
  export FAKE_RELEASES='[{"tagName":"1.4.1"}]'
  out=$(bash "$START")
  expect "前回のマイナー +1 を案にする" "$out" "^VALUE: version${T}1\.5\.0${T}proposal" "^VALUE: branch${T}release/1\.5\.0$" "^VALUE: latest${T}1\.4\.1${T}github-release" "^RESULT: READY"
  out=$(bash "$START" v1.6.0)
  expect "引数の先頭の v を外す" "$out" "^VALUE: version${T}1\.6\.0${T}argument" "^RESULT: READY"
  out=$(bash "$START" 1.4.0)
  expect "前回より古い版は止まる" "$out" "^STOP: .*新しくない" "^RESULT: STOP"
  out=$(bash "$START" 1.4.1)
  expect "リリース済みの版は止まる" "$out" "^STOP: タグ 1\.4\.1" "^RESULT: STOP"
  release_branch release/1.5.0
  out=$(bash "$START" 1.5.0)
  expect "同名のブランチがあれば止まる" "$out" "^OPEN: release/1\.5\.0$" "^STOP: origin/release/1\.5\.0" "^RESULT: STOP"
  export FAKE_RELEASES='[]'
  out=$(bash "$START")
  expect "Release がなければ本番ブランチのタグを使う" "$out" "^VALUE: latest${T}1\.4\.1${T}git-tag" "^VALUE: version${T}1\.5\.0${T}proposal"
  git push -q origin --delete release/1.5.0; git push -q origin :refs/tags/1.4.1; git tag -d 1.4.1 >/dev/null; git fetch -q --prune --prune-tags origin
  out=$(bash "$START")
  expect "前回が見つからなければ版を尋ねる" "$out" "^RESULT: ASK_VERSION"

  echo "== finish（ロケール: ${LC_ALL:-既定}）"
  setup
  export FAKE_RELEASES='[{"tagName":"1.4.1"}]'
  export FAKE_VIEW='{"name":"1.4.1","tagName":"1.4.1","body":"## What'"'"'s Changed\n* x"}'
  release_branch release/1.5.0
  git switch -q -c rel origin/release/1.5.0; git commit -q --allow-empty -m bump; git push -q origin HEAD:release/1.5.0; git fetch -q origin
  tip=$(git rev-parse origin/release/1.5.0)
  out=$(bash "$FINISH")
  expect "PR がなければ両方へ作る" "$out" "^VALUE: tag${T}1\.5\.0${T}1\.4\.1" "^VALUE: release_title${T}tag" "^VALUE: release_notes${T}generated" "^NEED_PR: main$" "^NEED_PR: develop$" "^PHASE: CREATE_PRS"
  export FAKE_PR_main='[{"number":1,"state":"OPEN","url":"u1","mergeable":"MERGEABLE","headRefOid":"'"$tip"'","mergeCommit":null}]'
  export FAKE_PR_develop='[{"number":2,"state":"OPEN","url":"u2","mergeable":"CONFLICTING","headRefOid":"'"$tip"'","mergeCommit":null}]'
  out=$(bash "$FINISH" 1.5.0)
  expect "PR が開いていればマージを待つ" "$out" "^PR: develop${T}OPEN${T}2${T}u2${T}CONFLICTING" "^PHASE: WAIT_MERGE"
  expect_not "開いている PR は作り直さない" "$out" "^NEED_PR:"
  # 人がマージした状態を作る（main・develop とも merge commit）
  for b in main develop; do
    git switch -q -C "$b" "origin/$b"; git merge -q --no-ff -m "merge $b" origin/release/1.5.0; git push -q origin "$b"
  done
  git fetch -q origin
  mc=$(git rev-parse origin/main)
  export FAKE_PR_main='[{"number":1,"state":"MERGED","url":"u1","mergeable":"UNKNOWN","headRefOid":"'"$tip"'","mergeCommit":{"oid":"'"$mc"'"}}]'
  export FAKE_PR_develop='[{"number":2,"state":"MERGED","url":"u2","mergeable":"UNKNOWN","headRefOid":"'"$tip"'","mergeCommit":{"oid":"x"}}]'
  out=$(bash "$FINISH")
  expect "マージ後はタグを付ける" "$out" "^MERGED: main${T}yes" "^MERGED: develop${T}yes" "^TAG_TARGET: ${mc}$" "^PHASE: TAG"
  git tag 1.5.0 "$mc"; git push -q origin 1.5.0
  out=$(bash "$FINISH")
  expect "タグの後はブランチを消す" "$out" "^PHASE: DELETE"
  git push -q origin --delete release/1.5.0; git fetch -q --prune origin
  out=$(bash "$FINISH" release/1.5.0)
  expect "ブランチもなくタグがあれば終わり" "$out" "^PHASE: DONE"

  setup
  export FAKE_RELEASES='[{"tagName":"v1.4.1"}]'
  export FAKE_VIEW='{"name":"Version 1.4.1","tagName":"v1.4.1","body":"手で書いた本文"}'
  release_branch release/1.5.0
  out=$(bash "$FINISH")
  expect "前例の v と形にならう" "$out" "^VALUE: tag${T}v1\.5\.0${T}v1\.4\.1" "^VALUE: release_title${T}other" "^VALUE: release_notes${T}other"
  export FAKE_PR_main='[{"number":1,"state":"MERGED","url":"u1","mergeable":"UNKNOWN","headRefOid":"0000000000000000000000000000000000000000","mergeCommit":{"oid":"x"}}]'
  git switch -q -c rel2 origin/release/1.5.0; git commit -q --allow-empty -m late; git push -q origin HEAD:release/1.5.0; git fetch -q origin
  out=$(bash "$FINISH")
  expect "マージ後に commit が足されていれば止まる" "$out" "^STOP: main への PR #1 のマージ後" "^PHASE: STOP"
  release_branch release/1.6.0
  out=$(bash "$FINISH"); code=$?
  total=$((total + 1))
  if [ $code -eq 3 ] && grep -q '^CANDIDATE: release/1.5.0$' <<<"$out" && grep -q '^CANDIDATE: release/1.6.0$' <<<"$out"; then
    echo "  ✔ 複数あれば候補を出す（終了コード 3）"
  else
    echo "  ✘ 複数あれば候補を出す（終了コード 3）: code=$code" >&2; echo "$out" | sed 's/^/      | /' >&2; fails=$((fails + 1))
  fi
  cd "$WORK" || exit 1
}

run_all
LC_ALL=C run_all

if [ $fails -eq 0 ]; then
  echo "✔ ${total} 件すべて通過した"
else
  echo "✘ ${total} 件中 ${fails} 件が失敗した" >&2
  exit 1
fi
