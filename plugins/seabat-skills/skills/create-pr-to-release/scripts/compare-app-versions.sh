#!/usr/bin/env bash
# =============================================================================
# compare-app-versions.sh
# 現在の作業ツリーと、本番ブランチ（Git Flow の main / master）のアプリバージョンを比べ、
# 現在のブランチでバージョンを上げ済みかを判定する。ファイルは変更しない（読み取り専用）。
#
# 使い方: compare-app-versions.sh <本番の ref（例: origin/main）> [--android <file>]... [--pbxproj <file>]...
#   プロジェクトルート（git rev-parse --show-toplevel）で実行すること。
#   --android / --pbxproj は increment-app-version の detect-app-versions.sh にそのまま渡す。
#
# 検出は increment-app-version の detect-app-versions.sh に任せる（検出規則を二重に持たないため）。
# 本番の ref は一時的な worktree に取り出して同じ検出をかけ、終了時に worktree を取り除く。
#
# 出力:
#   CURRENT: versionName=<値> versionCode=<値>
#   PRODUCTION: versionName=<値（揃っていなければ記載の一覧）> versionCode=<記載の最大値>
#   RESULT: NEEDS_BUMP      現在の versionCode が本番以下（まだ上げていない）
#   RESULT: ALREADY_BUMPED  現在の versionCode が本番より大きい（上げ済み）
#
# 終了コード:
#   0 = 判定できた（RESULT: NEEDS_BUMP / ALREADY_BUMPED）
#   1 = 引数・環境エラー（ref が解決できない、検出スクリプトが見つからない等）
#   2 = どちらかの検出が判定に使えない（UNSUPPORTED・現在のブランチの CONSISTENT: no・値が取れない）。検出結果を添えて止まる
#   3 = 対象の候補が複数あり、選択が必要（detect-app-versions.sh の RESULT: SELECT をそのまま返す）
# =============================================================================
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DETECT="$SCRIPT_DIR/../../increment-app-version/scripts/detect-app-versions.sh"

if [ $# -lt 1 ]; then
  echo "使い方: compare-app-versions.sh <本番の ref> [--android <file>]... [--pbxproj <file>]..." >&2
  exit 1
fi
PROD_REF="$1"; shift
DETECT_ARGS=("$@")

if [ ! -f "$DETECT" ]; then
  echo "RESULT: ERROR 検出スクリプトが見つからない（$DETECT）" >&2
  exit 1
fi
if ! git rev-parse --verify --quiet "${PROD_REF}^{commit}" >/dev/null; then
  echo "RESULT: ERROR 本番の ref を解決できない（${PROD_REF}）" >&2
  exit 1
fi

WT="$(mktemp -d)"
cleanup() {
  git worktree remove --force "$WT" >/dev/null 2>&1 || rm -rf "$WT"
  git worktree prune >/dev/null 2>&1 || true
}
trap cleanup EXIT

if ! git worktree add --detach --quiet "$WT" "$PROD_REF" >/dev/null 2>&1; then
  echo "RESULT: ERROR 本番の ref を worktree に取り出せない（${PROD_REF}）" >&2
  exit 1
fi

# 検出を実行し、"<versionName> <versionCode>" を返す。使えなければ出力を示して終了コードを返す
# strict=1（現在のブランチ）: 値が揃っていること（CONSISTENT: yes）を求める（揃っていないと更新できないため）
# strict=0（本番）: 揃っていなくてよい。使われない古い記載が残っていても判定できるよう、versionCode は最大値を、
#                   versionName は記載の一覧をそのまま返す
detect() {
  local label="$1" root="$2" strict="$3" out rc name code
  out=$(bash "$DETECT" "$root" ${DETECT_ARGS[@]+"${DETECT_ARGS[@]}"} 2>&1)
  rc=$?
  if [ $rc -eq 3 ]; then
    echo "== ${label} の検出結果 ==" >&2; echo "$out" >&2
    echo "RESULT: SELECT"
    exit 3
  fi
  if [ $rc -ne 0 ] || { [ "$strict" = 1 ] && ! grep -q '^CONSISTENT: yes' <<<"$out"; }; then
    echo "== ${label} の検出結果 ==" >&2; echo "$out" >&2
    echo "RESULT: UNUSABLE ${label} のバージョンを判定に使えない（上の検出結果を参照）"
    exit 2
  fi
  name=$(sed -n 's#^versionName / MARKETING_VERSION: ##p' <<<"$out" | head -1)
  code=$(sed -n 's#^versionCode / CURRENT_PROJECT_VERSION: ##p' <<<"$out" | head -1 \
    | tr ',' '\n' | tr -d ' ' | grep -E '^[0-9]+$' | sort -n | tail -1)
  if [ -z "$name" ] || ! [[ "$code" =~ ^[0-9]+$ ]]; then
    echo "== ${label} の検出結果 ==" >&2; echo "$out" >&2
    echo "RESULT: UNUSABLE ${label} の versionName / versionCode を読み取れない"
    exit 2
  fi
  echo "$code $name"
}

cur=$(detect "現在のブランチ" "." 1); rc=$?
[ $rc -eq 0 ] || { echo "$cur"; exit $rc; }
prod=$(detect "本番（${PROD_REF}）" "$WT" 0); rc=$?
[ $rc -eq 0 ] || { echo "$prod"; exit $rc; }

read -r cur_code cur_name <<<"$cur"
read -r prod_code prod_name <<<"$prod"
echo "CURRENT: versionName=$cur_name versionCode=$cur_code"
echo "PRODUCTION: versionName=$prod_name versionCode=$prod_code"
if [ "$cur_code" -gt "$prod_code" ]; then
  echo "RESULT: ALREADY_BUMPED"
else
  echo "RESULT: NEEDS_BUMP"
fi
exit 0
