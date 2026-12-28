#!/usr/bin/env bash
# =============================================================================
# diff-profile-sections.sh
# プロファイルとテンプレートを比べ、テンプレートにあってプロファイルにない節・表の項目と、
# プロファイルの表に残ったプレースホルダー（`<…>`）と、まだ決めていない項目（`<未決定>`）を出力する。読み取り専用（何も書き換えない）。
#
# 使い方: diff-profile-sections.sh <プロファイル> <テンプレート>
#
# 比べるもの:
#   節      `## ` と `### ` の見出し（`### ` は直前の `## ` の下の節として比べる）
#   項目    各節の表の1列目（見出し行・区切り行を除く）。テンプレートで `<` から始まるセル（例の行）は比べない
#   見出し・項目は、前後の空白とバッククォートを除いて比べる。HTML コメント（<!-- … -->）の中は読まない
#
# 出力（1行1件）:
#   MISSING_SECTION: <節>                テンプレートにあってプロファイルにない節
#   MISSING_ITEM: <節>\t<項目>          テンプレートにあってプロファイルにない表の項目（節はある）
#   PLACEHOLDER: <節>\t<項目>           プロファイルの表のセルに `<…>`（`<未決定>` 以外）が残っている行
#   UNDECIDED: <節>\t<項目>             プロファイルの表のセルが `<未決定>`（まだ決めていない項目）の行。
#                                       人が決めて残した状態なので、RESULT には数えない
#   RESULT: SAME | DIFF                 MISSING_* か PLACEHOLDER があれば DIFF
#
# 終了コード: 0 = SAME / DIFF、1 = 引数・環境エラー
# =============================================================================
set -euo pipefail

usage() {
  echo "使い方: $(basename "$0") <プロファイル> <テンプレート>" >&2
  exit 1
}

[ $# -eq 2 ] && [ -f "$1" ] && [ -f "$2" ] || usage

if ! command -v python3 >/dev/null 2>&1; then
  echo "✘ python3 が見つからない" >&2
  exit 1
fi

# -I: カレントディレクトリやスクリプト位置のモジュールを読み込まない
exec python3 -I - "$@" <<'PY'
import re
import sys


def norm(s):
    return s.replace("`", "").strip()


def parse(path):
    """節の順序付き一覧と、節 -> [(項目, 行のセル一覧)] を返す"""
    with open(path, encoding="utf-8") as f:
        text = f.read()
    text = re.sub(r"<!--.*?-->", "", text, flags=re.S)
    sections, rows = [], {}
    h2 = None
    cur = None
    in_code = False
    for line in text.splitlines():
        if line.startswith("```"):
            in_code = not in_code
            continue
        if in_code:
            continue
        m = re.match(r"^(##|###)\s+(.*)$", line)
        if m:
            title = norm(m.group(2))
            if m.group(1) == "##":
                h2 = title
                cur = title
            else:
                cur = f"{h2} > {title}" if h2 else title
            sections.append(cur)
            rows.setdefault(cur, [])
            continue
        if cur is None or not line.lstrip().startswith("|"):
            continue
        cells = [c for c in line.strip().strip("|").split("|")]
        if all(re.fullmatch(r"\s*:?-{3,}:?\s*", c) for c in cells):
            rows[cur].append(None)  # 区切り行（この前の行が見出し行）
            continue
        rows[cur].append(cells)
    # 見出し行（区切り行の直前）と区切り行を除き、データ行だけを残す
    data = {}
    for sec, rs in rows.items():
        out = []
        for i, r in enumerate(rs):
            if r is None:
                continue
            if i + 1 < len(rs) and rs[i + 1] is None:
                continue
            out.append((norm(r[0]), r))
        data[sec] = out
    return sections, data


UNDECIDED = "<未決定>"  # まだ決めていない項目の目印（空欄は、わざと空にした項目）
prof_secs, prof = parse(sys.argv[1])
tmpl_secs, tmpl = parse(sys.argv[2])
lines, undecided = [], []
for sec in tmpl_secs:
    if sec not in prof:
        lines.append(f"MISSING_SECTION: {sec}")
        continue
    have = {item for item, _ in prof[sec]}
    for item, _ in tmpl[sec]:
        if item.startswith("<") or not item:
            continue
        if item not in have:
            lines.append(f"MISSING_ITEM: {sec}\t{item}")
for sec in prof_secs:
    for item, cells in prof.get(sec, []):
        # インラインコード（`…`）の中の `<…>` は、呼び方の書式（例: `--base <起点>`）なので数えない
        plain = [re.sub(r"`[^`]*`", "", c) for c in cells]
        marks = [m for c in plain for m in re.findall(r"<(?!br\b)[^<>|]+>", c)]
        if any(m != UNDECIDED for m in marks):
            lines.append(f"PLACEHOLDER: {sec}\t{item}")
        elif marks:
            undecided.append(f"UNDECIDED: {sec}\t{item}")
for line in dict.fromkeys(lines + undecided):
    print(line)
print("RESULT: " + ("DIFF" if lines else "SAME"))
PY
