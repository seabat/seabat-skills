#!/usr/bin/env bash
# =============================================================================
# detect-release-start.sh
# Git Flow の release ブランチ（<prefix><版>）を作る前に、起点・版・名前のぶつかりを調べる。
# start-release-branch が使う。リモートの最新を fetch する以外は何も書き換えない（ブランチも作らない）。
#
# 使い方: bash detect-release-start.sh [<版 X.Y.Z>]   （リポジトリ内で実行する）
#
# 出力（1行1件。<TAB> 区切り）:
#   VALUE: develop\t<開発ブランチ>              gitflow.branch.develop。なければ develop
#   VALUE: prefix\t<release のプレフィックス>   gitflow.prefix.release。なければ release/
#   VALUE: base\torigin/<開発ブランチ>\t<短縮ハッシュ>
#   VALUE: latest\t<前回のリリースのタグ>\t<github-release | git-tag>   見つからなければ出さない
#   VALUE: version\t<版>\t<argument | proposal>  proposal は前回のマイナー +1
#   VALUE: branch\t<prefix><版>
#   OPEN: <origin にある release ブランチ>     作りかけの release が残っている（止めはしない）
#   STOP: <理由>                               この版では作れない
#   RESULT: READY | ASK_VERSION | STOP
#     ASK_VERSION: 引数がなく、前回のリリースも見つからないため版の案を出せない
#   ERROR: <理由>（終了コード 1）
# =============================================================================
set -uo pipefail

fail() { echo "ERROR: $1"; exit 1; }

git rev-parse --show-toplevel >/dev/null 2>&1 || fail "git リポジトリの中で実行する"
git remote get-url origin >/dev/null 2>&1 || fail "origin リモートがない"
git fetch --quiet --prune --tags origin 2>/dev/null || fail "origin から取得できない（ネットワーク・認証を確かめる）"

develop=$(git config --get gitflow.branch.develop || true); develop=${develop:-develop}
prefix=$(git config --get gitflow.prefix.release || true); prefix=${prefix:-release/}
git rev-parse --verify --quiet "refs/remotes/origin/${develop}" >/dev/null \
  || fail "開発ブランチ origin/${develop} がない（Git Flow の develop を用意する）"

production=$(git config --get gitflow.branch.master || true)
if [ -z "$production" ]; then
  for b in main master; do
    git rev-parse --verify --quiet "refs/remotes/origin/${b}" >/dev/null && { production=$b; break; }
  done
fi

echo "VALUE: develop	${develop}"
echo "VALUE: prefix	${prefix}"
echo "VALUE: base	origin/${develop}	$(git rev-parse --short "origin/${develop}")"

# 前回のリリース: GitHub Release の最新 → なければ本番ブランチから届く最新のタグ
latest=""; source=""
if command -v gh >/dev/null 2>&1; then
  latest=$(gh release list --limit 1 --exclude-drafts --exclude-pre-releases --json tagName --jq '.[0].tagName // empty' 2>/dev/null || true)
  [ -n "$latest" ] && source=github-release
fi
if [ -z "$latest" ] && [ -n "$production" ]; then
  latest=$(git describe --tags --abbrev=0 "origin/${production}" 2>/dev/null || true)
  [ -n "$latest" ] && source=git-tag
fi
[ -n "$latest" ] && echo "VALUE: latest	${latest}	${source}"

semver='^[0-9]+\.[0-9]+\.[0-9]+$'
version="${1:-}"
if [ -n "$version" ]; then
  version=${version#v}
  [[ $version =~ $semver ]] || fail "版は X.Y.Z の形で渡す（渡された値: ${1}）"
  echo "VALUE: version	${version}	argument"
else
  plain=${latest#v}
  if [[ $plain =~ $semver ]]; then
    IFS=. read -r major minor _ <<<"$plain"
    version="${major}.$((minor + 1)).0"
    echo "VALUE: version	${version}	proposal"
  else
    echo "RESULT: ASK_VERSION"
    exit 0
  fi
fi

branch="${prefix}${version}"
echo "VALUE: branch	${branch}"

# 作りかけの release ブランチ（Git Flow では同時に1本が普通。止めずに知らせる）
git for-each-ref --format='%(refname:strip=3)' "refs/remotes/origin/${prefix}" | while read -r b; do
  [ -n "$b" ] && echo "OPEN: ${b}"
done

stop=0
if git rev-parse --verify --quiet "refs/remotes/origin/${branch}" >/dev/null; then
  echo "STOP: origin/${branch} はもうある（作り直さない。続きなら、そのブランチで作業する）"; stop=1
fi
for t in "$version" "v${version}"; do
  if git rev-parse --verify --quiet "refs/tags/${t}" >/dev/null; then
    echo "STOP: タグ ${t} がもうある（この版はリリース済み）"; stop=1
  fi
done
plain=${latest#v}
if [[ $plain =~ $semver ]]; then
  # 前回より新しい版か（sort -V で比べる）
  newest=$(printf '%s\n%s\n' "$plain" "$version" | sort -V | tail -1)
  if [ "$version" = "$plain" ] || [ "$newest" != "$version" ]; then
    echo "STOP: 版 ${version} が前回のリリース ${latest} より新しくない"; stop=1
  fi
fi

[ $stop -eq 1 ] && echo "RESULT: STOP" || echo "RESULT: READY"
exit 0
