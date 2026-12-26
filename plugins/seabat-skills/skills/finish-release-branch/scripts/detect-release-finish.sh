#!/usr/bin/env bash
# =============================================================================
# detect-release-finish.sh
# Git Flow の release ブランチ（<prefix><版>）を終える作業が、いまどこまで進んでいるかを調べる。
# finish-release-branch が使う。リモートの最新を fetch する以外は何も書き換えない（PR もタグも作らない）。
#
# 使い方: bash detect-release-finish.sh [<release ブランチ名 | 版 X.Y.Z>]   （リポジトリ内で実行する）
#   省略時は origin にある release ブランチが1本ならそれを使う。複数なら CANDIDATE を出して終了コード 3
#
# 出力（1行1件。<TAB> 区切り）:
#   VALUE: branch | version | production | develop | tip\t<値>
#   VALUE: tag\t<付けるタグ名>\t<前例 | none>          前例のタグに v が付いていれば v を付ける
#   VALUE: release_title\t<tag | other | none>          前回の GitHub Release の名前がタグと同じなら tag
#   VALUE: release_notes\t<generated | other | none>    前回の本文が GitHub の自動生成なら generated
#   VALUE: previous_release\t<前回の GitHub Release のタグ>
#   PR: <マージ先>\t<none | OPEN | MERGED | CLOSED>\t<番号>\t<URL>\t<マージ可否>
#   MERGED: <マージ先>\t<yes | no>
#   NEED_PR: <マージ先>                                  PR を作る必要がある
#   TAG_TARGET: <commit>                                 タグを付ける commit（本番ブランチへのマージ commit）
#   STOP: <理由>
#   CANDIDATE: <release ブランチ>                       （終了コード 3。どれを終えるか選んでもらう）
#   PHASE: CREATE_PRS | WAIT_MERGE | TAG | DELETE | DONE | STOP
#   ERROR: <理由>（終了コード 1）
# =============================================================================
set -uo pipefail

fail() { echo "ERROR: $1"; exit 1; }

git rev-parse --show-toplevel >/dev/null 2>&1 || fail "git リポジトリの中で実行する"
git remote get-url origin >/dev/null 2>&1 || fail "origin リモートがない"
command -v gh >/dev/null 2>&1 || fail "gh CLI が見つからない（PR とリリースの作成に使う）"
gh auth status >/dev/null 2>&1 || fail "gh が認証されていない（gh auth login）"
command -v python3 >/dev/null 2>&1 || fail "python3 が見つからない"
git fetch --quiet --prune --tags origin 2>/dev/null || fail "origin から取得できない（ネットワーク・認証を確かめる）"

develop=$(git config --get gitflow.branch.develop || true); develop=${develop:-develop}
prefix=$(git config --get gitflow.prefix.release || true); prefix=${prefix:-release/}
production=$(git config --get gitflow.branch.master || true)
if [ -z "$production" ]; then
  for b in main master; do
    git rev-parse --verify --quiet "refs/remotes/origin/${b}" >/dev/null && { production=$b; break; }
  done
fi
[ -n "$production" ] || fail "本番ブランチ（origin/main・origin/master）がない"
git rev-parse --verify --quiet "refs/remotes/origin/${develop}" >/dev/null || fail "開発ブランチ origin/${develop} がない"

# -I: カレントディレクトリやスクリプト位置のモジュールを読み込まない
exec python3 -I - "$prefix" "$production" "$develop" "${1:-}" <<'PY'
import json
import re
import subprocess
import sys

prefix, production, develop, arg = sys.argv[1:5]
SEMVER = re.compile(r"^\d+\.\d+\.\d+$")


def run(*cmd):
    r = subprocess.run(cmd, capture_output=True, text=True)
    return r.returncode, r.stdout.strip()


def ok(*cmd):
    return run(*cmd)[0] == 0


def rev(ref):
    code, out = run("git", "rev-parse", "--verify", "--quiet", ref + "^{commit}")
    return out if code == 0 else None


def ancestor(a, b):
    return ok("git", "merge-base", "--is-ancestor", a, b)


def gh_json(*args):
    code, out = run("gh", *args)
    if code != 0:
        print(f"ERROR: gh {' '.join(args[:2])} に失敗した")
        sys.exit(1)
    return json.loads(out or "null")


# どの release ブランチを終えるか
remote = [r for r in run("git", "for-each-ref", "--format=%(refname:strip=3)",
                         f"refs/remotes/origin/{prefix}")[1].splitlines() if r]
if arg:
    branch = arg if arg.startswith(prefix) else prefix + arg.removeprefix("v")
else:
    if len(remote) == 1:
        branch = remote[0]
    elif not remote:
        print(f"ERROR: origin に {prefix} で始まるブランチがない（終えるブランチを引数で渡す）")
        sys.exit(1)
    else:
        for r in remote:
            print(f"CANDIDATE: {r}")
        sys.exit(3)

version = branch[len(prefix):]
if not SEMVER.match(version):
    print(f"ERROR: {branch} の版が X.Y.Z の形でない")
    sys.exit(1)

# タグ名とリリースの形は、前回の GitHub Release（なければタグ）にならう
releases = gh_json("release", "list", "--limit", "1", "--exclude-drafts", "--exclude-pre-releases",
                   "--json", "tagName")
prev = releases[0]["tagName"] if releases else ""
title_mode = notes_mode = "none"
if prev:
    rel = gh_json("release", "view", prev, "--json", "name,tagName,body")
    title_mode = "tag" if rel.get("name") in ("", rel["tagName"]) else "other"
    body = rel.get("body") or ""
    notes_mode = "generated" if ("## What's Changed" in body or "**Full Changelog**" in body) else "other"
    example = prev
else:
    example = run("git", "describe", "--tags", "--abbrev=0", f"origin/{production}")[1]
tag = ("v" if example.startswith("v") else "") + version

tip = rev(f"refs/remotes/origin/{branch}")
print(f"VALUE: branch\t{branch}")
print(f"VALUE: version\t{version}")
print(f"VALUE: production\t{production}")
print(f"VALUE: develop\t{develop}")
print(f"VALUE: tip\t{tip[:7] if tip else 'なし（origin にない）'}")
print(f"VALUE: tag\t{tag}\t{example or 'none'}")
print(f"VALUE: release_title\t{title_mode}")
print(f"VALUE: release_notes\t{notes_mode}")
if prev:
    print(f"VALUE: previous_release\t{prev}")

tag_exists = rev(f"refs/tags/{tag}") is not None


def finish(phase):
    print(f"PHASE: {phase}")
    sys.exit(0)


if tip is None:
    if tag_exists:
        finish("DONE")
    print(f"STOP: origin/{branch} がなく、タグ {tag} もない（ブランチ名を確かめる）")
    finish("STOP")

stop = False
need, waiting, merge_commit = [], [], None
for base in (production, develop):
    prs = gh_json("pr", "list", "--head", branch, "--base", base, "--state", "all", "--limit", "1",
                  "--json", "number,state,url,mergeable,headRefOid,mergeCommit")
    pr = prs[0] if prs else None
    state = pr["state"] if pr else "none"
    if pr:
        print(f"PR: {base}\t{state}\t{pr['number']}\t{pr['url']}\t{pr.get('mergeable', '')}")
    else:
        print(f"PR: {base}\tnone")
    merged = ancestor(tip, f"refs/remotes/origin/{base}")
    if state == "MERGED":
        if pr["headRefOid"] != tip and not merged:
            print(f"STOP: {base} への PR #{pr['number']} のマージ後に {branch} へ commit が足されている")
            stop = True
        merged = True
        if base == production and pr.get("mergeCommit"):
            merge_commit = pr["mergeCommit"]["oid"]
    print(f"MERGED: {base}\t{'yes' if merged else 'no'}")
    if not merged:
        if state == "OPEN":
            waiting.append(base)
        else:
            need.append(base)
            print(f"NEED_PR: {base}")

if stop:
    finish("STOP")
if tag_exists and (need or waiting):
    print(f"STOP: タグ {tag} がもうあるのに、マージが終わっていない")
    finish("STOP")
if need:
    finish("CREATE_PRS")
if waiting:
    finish("WAIT_MERGE")
if not tag_exists:
    print(f"TAG_TARGET: {merge_commit or tip}")
    finish("TAG")
finish("DELETE")
PY
