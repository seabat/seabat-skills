#!/usr/bin/env bash
# =============================================================================
# detect-app-versions.sh
# KMP / CMP プロジェクトから、Android（versionCode / versionName）と
# iOS（CURRENT_PROJECT_VERSION / MARKETING_VERSION）のアプリバージョンの記載箇所を検出する。
# 既定ではファイルを一切変更しない（読み取り専用）。--apply を付けたときだけ、検出した箇所を書き換える。
#
# 使い方: detect-app-versions.sh <プロジェクトルート> [--android <build.gradle(.kts)>]... [--pbxproj <project.pbxproj>]...
#                                 [--apply <versionName> <versionCode>]
#
#   --android  対象にする Android の build ファイル（ルートからの相対パス。複数指定可）
#   --pbxproj  対象にする Xcode プロジェクトの project.pbxproj（ルートからの相対パス。複数指定可）
#   候補が1つなら指定は不要。候補が複数で指定がなければ、候補の一覧を出して RESULT: SELECT で終わる
#   --apply    検出した書き換え対象（[android] / [ios]）の値だけを、キーごとに書式を保って書き換え、
#              もう一度検出して位置と値を検算する。検算が合わない・書き込みに失敗したときは、書き換え前の内容に戻して止まる。
#              中断理由がある・CONSISTENT: no・選択が必要な状態では書き換えない
#
# 出力のタグ:
#   [android]   Android の書き換え対象（ファイル:行  キー = 値）
#   [ios]       iOS の書き換え対象（pbxproj と、そこから参照される xcconfig（include 先を含む）にあるバージョンの記載すべて。
#               条件付きの設定（MARKETING_VERSION[sdk=iphoneos*] 等）、テストバンドル・プロジェクトの構成の値、
#               上書きされて実際には使われない値も含め、すべて同じ値に揃える）
#   [indirect]  変数参照などリテラルでない記載、条件が2つ以上の設定（自動では書き換えられない）
#   [warn]      確認が必要な箇所（Info.plist のリテラル値、構成によって使われ方が分かれる値 等）
#   [candidate] 対象の候補（候補が複数で未選択のとき）
#
# iOS の優先順位（ターゲットの構成ごとに判定し、表示（どの構成で使われるか）と、値のない構成の [warn] に使う）:
#   ターゲットの buildSettings > ターゲットの xcconfig > 同名のプロジェクトの構成の buildSettings > その xcconfig
#
# xcconfig の場所は、baseConfigurationReference（PBXFileReference とグループの path）または
# Xcode 16 形式の baseConfigurationReferenceAnchor + RelativePath から求める。求められなければファイル名で探し [warn] を出す。
# xcconfig は #include / #include? をたどる（include 先のパスは書いたファイルのディレクトリ基準。後に書いた値が有効）
#
# 終了コード:
#   0 = 検出完了（RESULT: OK）、または書き換えと検算が完了（RESULT: APPLIED）
#   1 = 引数・環境エラー
#   2 = 対象外・自動で書き換えられない形式（RESULT: UNSUPPORTED <理由>）
#   3 = 対象の候補が複数あり、選択が必要（RESULT: SELECT <android|pbxproj>）
#       ただし選択では解消しない中断理由（Flutter / React Native / CocoaPods、選択済みの側の変数参照等）があれば 2 を優先する
#   4 = --apply を指定したが、値が揃っていない（CONSISTENT: no）ため書き換えなかった
#   5 = --apply で検算が合わない・書き込みに失敗した（RESULT: APPLY_MISMATCH。書き換え前の内容に戻してある）
#   6 = --apply の後の残り確認で、読んだファイルに新しい値以外のリテラルの値を持つキーの記載があった
#       （RESULT: APPLY_LEFTOVER。検出から外れた記載がある。書き換え前の内容に戻してある。コメントの中は見ない）
#
# UTF-8 として読めないファイルがあれば、何も書き換えずに理由を示して止まる（終了コード 2）
# =============================================================================
set -euo pipefail

usage() {
  echo "使い方: $(basename "$0") <プロジェクトルート> [--android <file>]... [--pbxproj <file>]... [--apply <versionName> <versionCode>]" >&2
  exit 1
}

[ $# -ge 1 ] && [ -d "$1" ] || usage

if ! command -v python3 >/dev/null 2>&1; then
  echo "✘ python3 が見つからない" >&2
  exit 1
fi

# -I: カレントディレクトリやスクリプト位置のモジュールを読み込まない
exec python3 -I - "$@" <<'PY'
import functools
import os
import re
import subprocess
import sys

root = os.path.abspath(sys.argv[1])
sel_android, sel_pbx = [], []
apply_to = None   # (versionName, versionCode)
args = sys.argv[2:]
while args:
    opt = args.pop(0)
    if opt in ("--android", "--pbxproj") and args:
        (sel_android if opt == "--android" else sel_pbx).append(os.path.normpath(args.pop(0)))
    elif opt == "--apply" and len(args) >= 2:
        apply_to = (args.pop(0), args.pop(0))
        if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", apply_to[0]) or not re.fullmatch(r"[0-9]+", apply_to[1]):
            print(f"✘ --apply の値が不正: {apply_to[0]} {apply_to[1]}（X.Y.Z と数字）", file=sys.stderr)
            sys.exit(1)
    else:
        print(f"✘ 不明な引数: {opt}", file=sys.stderr)
        sys.exit(1)

# ---------------------------------------------------------------------------
# 対象ファイルの列挙（git 管理下なら .gitignore を尊重する。ビルド成果物・依存は除外する）
# ---------------------------------------------------------------------------
EXCLUDE_DIRS = {".git", "build", ".gradle", ".idea", ".kotlin", "Pods", "Carthage",
                "DerivedData", "node_modules", ".build", "xcuserdata"}

def excluded(rel):
    return any(part in EXCLUDE_DIRS for part in rel.split("/")[:-1])

def list_files():
    try:
        out = subprocess.run(
            ["git", "-C", root, "ls-files", "--cached", "--others", "--exclude-standard", "-z"],
            check=True, capture_output=True).stdout.decode()
        files = [f for f in out.split("\0") if f]
    except Exception:
        files = []
        for d, dirs, names in os.walk(root):
            dirs[:] = [x for x in dirs if x not in EXCLUDE_DIRS]
            for n in names:
                files.append(os.path.relpath(os.path.join(d, n), root))
    return sorted(f for f in files
                  if not excluded(f) and os.path.isfile(os.path.join(root, f)))

files = list_files()
file_set = set(files)

bad_encoding = set()   # UTF-8 として読めなかったファイル

def read_lines(rel):
    try:
        with open(os.path.join(root, rel), "rb") as f:
            data = f.read()
    except OSError:
        return []
    try:
        return data.decode("utf-8").splitlines()
    except UnicodeDecodeError:
        bad_encoding.add(rel)
        return data.decode("utf-8", errors="replace").splitlines()

def strip_comments(lines):
    """// と /* … */ のコメントを、桁位置を保ったまま空白に置き換える。
    文字列（"…"・'…'。行をまたがないもの）の中の記号はコメントの開始とみなさない（三重引用符の完全対応はしない）"""
    out, in_block = [], False
    for line in lines:
        chars, i = list(line), 0
        while i < len(line):
            if in_block:
                end = line.find("*/", i)
                stop = len(line) if end < 0 else end + 2
                chars[i:stop] = " " * (stop - i)
                i, in_block = stop, end < 0
            elif line[i] in "\"'":
                q, j = line[i], i + 1
                while j < len(line) and line[j] != q:
                    j += 2 if line[j] == "\\" else 1
                i = j + 1
            elif line.startswith("//", i):
                chars[i:] = " " * (len(line) - i)
                break
            elif line.startswith("/*", i):
                chars[i:i + 2] = "  "
                i, in_block = i + 2, True
            else:
                i += 1
        out.append("".join(chars))
    return out


def detect(emit):
    """対象を検出し、表示を emit に渡す。戻り値: 状態（選択待ち・中断理由・書き換え対象・値の一致）"""
    unsupported = []   # 中断の理由（選んだ対象だけで集計する）
    read_files = set()  # 書き換え対象を探すために読んだ build ファイル・pbxproj・xcconfig（include 先を含む）
    names = []         # 検出した versionName 系の値（ラベル, 値）
    codes = []         # 検出した versionCode 系の値（ラベル, 値）
    need_select = []   # 選択が必要な種類
    targets = []       # 書き換え対象: (ファイル, 行, 値の開始桁, 値の終了桁, "name" | "code")

    def choose(kind, candidates, selected):
        """選択された対象を返す。候補が複数で未選択なら None"""
        for s in selected:
            if s not in candidates:
                print(f"✘ --{kind} {s} は候補にない（候補: {', '.join(candidates) or 'なし'}）", file=sys.stderr)
                sys.exit(1)
        if selected:
            return selected
        if len(candidates) > 1:
            need_select.append(kind)
            return None
        return candidates

    # ---------------------------------------------------------------------------
    # 0. 対象外のプロジェクト（Flutter / React Native / CocoaPods）の判定
    #    Android・iOS の対象ファイルのディレクトリとその祖先（ルートまで）だけを見る。
    #    無関係なサブフォルダ（サンプル・ツール等）のファイルでは対象外にしない
    # ---------------------------------------------------------------------------
    def ancestors(path):
        """path のディレクトリとその祖先（ルート = ""）の集合"""
        dirs = set()
        d = os.path.dirname(path)
        while True:
            dirs.add(d)
            if d == "":
                return dirs
            d = os.path.dirname(d)

    def framework_reasons(dirs, ios_dirs):
        reasons = []
        for d in sorted(dirs):
            pub = os.path.join(d, "pubspec.yaml") if d else "pubspec.yaml"
            pkg = os.path.join(d, "package.json") if d else "package.json"
            if pub in file_set:
                reasons.append(f"Flutter プロジェクト（{pub}）は対象外")
            if pkg in file_set and '"react-native"' in "\n".join(read_lines(pkg)):
                reasons.append(f"React Native プロジェクト（{pkg} に react-native）は対象外")
        for d in sorted(ios_dirs):
            pod = os.path.join(d, "Podfile") if d else "Podfile"
            if pod in file_set:
                reasons.append(f"CocoaPods を使うプロジェクトは対象外（{pod}）")
        return reasons

    # ---------------------------------------------------------------------------
    # 1. Android: build.gradle(.kts) の versionCode / versionName
    # ---------------------------------------------------------------------------
    emit("== Android ==")
    # kts: versionCode = 24 / versionName = "1.4.1"
    # groovy: versionCode 24 / versionName "1.4.1"（versionCode = 24 の形も許す）
    # 1行に複数の文がある書き方（defaultConfig { versionCode = 24; versionName = "1.4.1" }）や、
    # レシーバ付き（defaultConfig.versionCode = 24）も検出する。文の先頭にない出現（右辺での参照・
    # 文字列の中・if の条件など）とコメント（// と、複数行にまたがるものを含む /* … */）は対象にしない
    KEY_ANY = re.compile(r'\b(versionCode|versionName)\b')
    CODE_VAL = re.compile(r'^(\d+)$')
    NAME_VAL = re.compile(r'^(["\'])([^"\'$\\]+)\1$')


    def in_string(text, pos):
        """pos より前の引用符が閉じていなければ、文字列の中とみなす（簡易判定）"""
        head = text[:pos].replace('\\"', "").replace("\\'", "")
        return head.count('"') % 2 == 1 or head.count("'") % 2 == 1

    def scan_android(f):
        """(行, キー, 値 or None, 元の記載, 値の開始桁, 値の終了桁) の一覧。値が None はリテラルでない記載"""
        entries = []
        for i, body in enumerate(strip_comments(read_lines(f)), 1):
            for m in KEY_ANY.finditer(body):
                key = m.group(1)
                if in_string(body, m.start()):
                    continue
                # レシーバ（defaultConfig. 等）を除いた直前の文字が、文の先頭（行頭・{・;）でなければ対象外
                before = re.sub(r'[\w.]*\.$', "", body[:m.start()]).rstrip()
                if before[-1:] not in ("", "{", ";"):
                    continue
                seg = re.split(r'[;}]', body[m.end():], maxsplit=1)[0]   # この文の残り
                sm = re.match(r'^(\s*=(?!=)\s*|\s*)(.*?)\s*$', seg)
                assign = "=" in sm.group(1)
                rest, start = sm.group(2), m.end() + sm.start(2)
                lit = (CODE_VAL if key == "versionCode" else NAME_VAL).match(rest)
                if lit and key == "versionCode":
                    value, span = lit.group(1), (start, start + len(rest))
                elif lit:
                    value, span = lit.group(2), (start + 1, start + len(rest) - 1)
                else:
                    value, span = None, None
                raw = f"{key}{' =' if assign else ''} {rest}".rstrip()
                entries.append((i, key, value, raw) + (span or (None, None)))
        return entries

    android_scan = {f: scan_android(f) for f in files
                    if os.path.basename(f) in ("build.gradle.kts", "build.gradle")}
    android_cands = [f for f, e in android_scan.items() if e]
    android_sel = choose("android", android_cands, sel_android)

    if not android_cands:
        emit("（なし）")
        unsupported.append("Android の versionCode / versionName が build.gradle(.kts) に見つからない")
    elif android_sel is None:
        for f in android_cands:
            summary = ", ".join(f"{e[1]} = {e[2] if e[2] is not None else '（リテラルでない）'}"
                                for e in android_scan[f])
            emit(f"[candidate] {f}  ({summary})")
    else:
        for f in android_sel:
            keys = set()
            for i, key, value, raw, s0, s1 in android_scan[f]:
                keys.add(key)
                if value is not None:
                    emit(f"[android]  {f}:{i}  {key} = {value}")
                    (codes if key == "versionCode" else names).append((f"android {f}", value))
                    targets.append((f, i, s0, s1, "code" if key == "versionCode" else "name"))
                else:
                    emit(f"[indirect] {f}:{i}  {raw}")
                    unsupported.append(f"{f}:{i} の {key} がリテラルではない（変数参照等）")
            for key in ("versionCode", "versionName"):
                if key not in keys:
                    unsupported.append(f"{f} に {key} が見つからない")
    emit()

    # ---------------------------------------------------------------------------
    # 2. iOS: project.pbxproj / xcconfig の MARKETING_VERSION / CURRENT_PROJECT_VERSION
    # ---------------------------------------------------------------------------
    emit("== iOS ==")
    IOS_KEYS = ("MARKETING_VERSION", "CURRENT_PROJECT_VERSION")
    IOS_NAME_KEY = IOS_KEYS[0]
    # 条件付きの設定（"MARKETING_VERSION[sdk=iphoneos*]" = 1.0;）も含める。行末の /* … */ は除く
    PBX_SETTING = re.compile(
        r'^\s*"?(?P<key>MARKETING_VERSION|CURRENT_PROJECT_VERSION)(?P<cond>(?:\[[^\]]*\])+)?"?\s*=\s*'
        r'(?P<q>"?)(?P<val>[^";]*?)(?P=q)\s*(?:/\*.*?\*/\s*)?;\s*$')
    XC_SETTING = re.compile(
        r'^\s*(?P<key>MARKETING_VERSION|CURRENT_PROJECT_VERSION)(?P<cond>(?:\[[^\]]*\])+)?\s*=\s*'
        r'(?P<q>"?)(?P<val>[^"]*?)(?P=q)\s*(?:/\*.*?\*/\s*)?(?://.*)?$')
    OBJ_START = re.compile(r'^\s*([0-9A-Fa-f]{24})\b[^=]*=\s*\{\s*$')
    OBJ_ONELINE = re.compile(r'^\s*([0-9A-Fa-f]{24})\b[^=]*=\s*\{(.*)\};\s*$')
    LIST_COMMENT = re.compile(r'^\s*([0-9A-Fa-f]{24})\s*/\*\s*Build configuration list for (\w+) "([^"]*)"\s*\*/')
    LIST_MEMBER = re.compile(r'^\s*([0-9A-Fa-f]{24})\s*/\*')
    FIELD = re.compile(r'(\w+)\s*=\s*("(?:[^"\\]|\\.)*"|[^;]*);')

    def unquote(v):
        v = v.strip()
        return v[1:-1] if len(v) >= 2 and v[0] == v[-1] == '"' else v

    def is_literal(v):
        return "$" not in v and v != ""

    def parse_pbxproj(f):
        """XCBuildConfiguration ごとの構成、ターゲット名 -> productType、オブジェクト（グループ・ファイル参照）を返す。
        構成: {name, owner_type, owner, settings{(キー, 条件): (行, 値, 開始桁, 終了桁)}, xcconfig_ref, xcconfig_name,
               xcconfig_anchor, xcconfig_rel, infoplist, generate_plist}"""
        lines = read_lines(f)
        configs, owner_of = {}, {}
        objs, children_of = {}, {}       # id -> {isa, path, sourceTree, name}、グループ id -> 子 id の一覧
        section = None
        cur = cur_list = None
        obj, depth, in_children = None, 0, False
        for i, line in enumerate(lines, 1):
            m = re.match(r'^/\* (Begin|End) (\w+) section \*/', line)
            if m:
                section = m.group(2) if m.group(1) == "Begin" else None
                cur = obj = None
                continue
            # グループ・ファイル参照（xcconfig の場所を求めるため）
            if section in ("PBXFileReference", "PBXGroup", "PBXFileSystemSynchronizedRootGroup", "PBXVariantGroup"):
                m = OBJ_ONELINE.match(line)
                if m:
                    objs[m.group(1)] = {k: unquote(v) for k, v in FIELD.findall(m.group(2))}
                    continue
                m = OBJ_START.match(line)
                if m and obj is None:
                    obj, depth, in_children = m.group(1), 1, False
                    objs[obj] = {}
                    continue
                if obj is not None:
                    s = line.strip()
                    if in_children:
                        if s.startswith(")"):
                            in_children = False
                        else:
                            cm = LIST_MEMBER.match(line)
                            if cm:
                                children_of.setdefault(obj, []).append(cm.group(1))
                        continue
                    if s.startswith("children = ("):
                        in_children = True
                        continue
                    if s.endswith("= {") or s.endswith("= ("):
                        depth += 1
                        continue
                    if s in ("};", ");"):
                        depth -= 1
                        if depth == 0:
                            obj = None
                        continue
                    if depth == 1:
                        for k, v in FIELD.findall(s):
                            objs[obj][k] = unquote(v)
                continue
            if section == "XCBuildConfiguration":
                m = OBJ_START.match(line)
                if m:
                    cur = configs.setdefault(m.group(1), {
                        "name": "?", "settings": {}, "xcconfig_ref": None, "xcconfig_name": None,
                        "xcconfig_anchor": None, "xcconfig_rel": None, "infoplist": None, "generate_plist": False})
                    continue
                if cur is None:
                    continue
                m = re.match(r'^\s*name\s*=\s*"?([^";]+)"?;', line)
                if m:
                    cur["name"] = m.group(1)
                m = re.search(r'baseConfigurationReference\s*=\s*([0-9A-Fa-f]{24})\s*/\*\s*(.*?)\s*\*/', line)
                if m:
                    cur["xcconfig_ref"], cur["xcconfig_name"] = m.group(1), m.group(2)
                m = re.search(r'baseConfigurationReferenceAnchor\s*=\s*([0-9A-Fa-f]{24})', line)
                if m:
                    cur["xcconfig_anchor"] = m.group(1)
                m = re.search(r'baseConfigurationReferenceRelativePath\s*=\s*"?([^";]+)"?;', line)
                if m:
                    cur["xcconfig_rel"] = cur["xcconfig_name"] = m.group(1)
                m = PBX_SETTING.match(line)
                if m:
                    cur["settings"][(m.group("key"), m.group("cond") or "")] = \
                        (i, m.group("val"), m.start("val"), m.end("val"))
                m = re.match(r'^\s*INFOPLIST_FILE\s*=\s*(.*?);\s*$', line)
                if m:
                    cur["infoplist"] = unquote(m.group(1))
                if re.match(r'^\s*GENERATE_INFOPLIST_FILE\s*=\s*YES;', line):
                    cur["generate_plist"] = True
                continue
            if section == "XCConfigurationList":
                m = LIST_COMMENT.match(line)
                if m:
                    cur_list = (m.group(2), m.group(3))
                    continue
                m = LIST_MEMBER.match(line)
                if m and cur_list:
                    owner_of[m.group(1)] = cur_list
        for cid, c in configs.items():
            c["owner_type"], c["owner"] = owner_of.get(cid, ("?", "?"))
        parent_of = {child: g for g, cs in children_of.items() for child in cs}
        return configs, objs, parent_of

    def object_path(oid, base_dir, objs, parent_of, seen=()):
        """グループ・ファイル参照の実際のパス（ルートからの相対）。求められなければ None"""
        o = objs.get(oid)
        if o is None or oid in seen:
            return None
        tree, path = o.get("sourceTree", "<group>"), o.get("path", "")
        if tree == "SOURCE_ROOT":
            return os.path.normpath(os.path.join(base_dir, path)) if path else base_dir
        if tree != "<group>":
            return None
        parent = parent_of.get(oid)
        base = base_dir if parent is None else object_path(parent, base_dir, objs, parent_of, seen + (oid,))
        if base is None:
            return None
        return os.path.normpath(os.path.join(base, path)) if path else base

    @functools.lru_cache(maxsize=None)
    def find_xcconfig(base_dir, ref):
        """参照名（パスまたはファイル名）に一致する xcconfig を、Xcode プロジェクトの親ディレクトリ配下から探す"""
        ref = ref[2:] if ref.startswith("./") else ref
        cands = [f for f in files if f.endswith(".xcconfig")
                 and (base_dir == "" or f.startswith(base_dir + "/"))]
        exact = [f for f in cands if f == ref or f.endswith("/" + ref)]
        return tuple(exact or [f for f in cands if os.path.basename(f) == os.path.basename(ref)])

    INCLUDE_RE = re.compile(r'^\s*#include(\?)?\s+"([^"]+)"')

    @functools.lru_cache(maxsize=None)
    def xcconfig_settings(xc):
        """xcconfig の設定を #include / #include? をたどって集める（include 先のパスは書いたファイルのディレクトリ基準）。
        後に書かれた値が有効。戻り値: ({(キー, 条件): 有効な記載}, (警告, ...), (すべての記載, ...))。
        記載は (キー, 条件, path, line, 値, 開始桁, 終了桁)。上書きされる記載も、値を揃える対象としてすべてに含める"""
        out, warns, records = {}, [], []

        def walk(path, stack):
            read_files.add(path)
            for i, line in enumerate(read_lines(path), 1):
                m = INCLUDE_RE.match(line)
                if m:
                    optional, inc = m.group(1), m.group(2)
                    target = None if inc.startswith(("/", "<")) else \
                        os.path.normpath(os.path.join(os.path.dirname(path), inc))
                    if target is None or target not in file_set:
                        if not optional:
                            warns.append(f"{path}:{i} の #include \"{inc}\" が見つからない（include 先の値は検出されない）")
                    elif target in stack:
                        warns.append(f"{path}:{i} の #include \"{inc}\" が循環している")
                    else:
                        walk(target, stack + (target,))
                    continue
                m = XC_SETTING.match(line)
                if m:
                    cond = m.group("cond") or ""
                    out[(m.group("key"), cond)] = (path, i, m.group("val"), m.start("val"), m.end("val"))
                    records.append((m.group("key"), cond, path, i, m.group("val"), m.start("val"), m.end("val")))

        walk(xc, (xc,))
        return out, tuple(warns), tuple(records)

    def label_key(key, cond):
        return f"{key}{cond}"

    def analyze_pbxproj(pbx):
        """ターゲットの構成ごとに、各キーで実際に使われる記載を判定する"""
        base_dir = os.path.dirname(os.path.dirname(pbx))   # *.xcodeproj の親
        configs, objs, parent_of = parse_pbxproj(pbx)
        warns, reasons = set(), []
        # 記載箇所: (ファイル, 行) -> {key, cond, val, span, used: [ラベル], unused: [(ラベル, 理由)]}
        locs = {}

        def loc(path, line, key, cond, val, s0, s1):
            return locs.setdefault((path, line), {"key": key, "cond": cond, "val": val, "span": (s0, s1),
                                                  "used": [], "unused": []})

        def xcconfig_paths(c):
            name = c["xcconfig_name"]
            if not name:
                return ()
            if "Pods-" in os.path.basename(name) or name.startswith("Pods/") or "/Pods/" in name:
                reasons.append(f"CocoaPods を使うプロジェクトは対象外（{pbx} が {name} を参照している）")
                return ()
            path = None
            if c["xcconfig_ref"]:
                path = object_path(c["xcconfig_ref"], base_dir, objs, parent_of)
            elif c["xcconfig_anchor"]:
                anchor = object_path(c["xcconfig_anchor"], base_dir, objs, parent_of)
                path = os.path.normpath(os.path.join(anchor, c["xcconfig_rel"])) if anchor is not None else None
            if path and "/Pods/" in "/" + path:
                reasons.append(f"CocoaPods を使うプロジェクトは対象外（{pbx} が {path} を参照している）")
                return ()
            if path and path in file_set:
                return (path,)
            paths = find_xcconfig(base_dir, name)
            if not paths:
                warns.add(f"xcconfig「{name}」が見つからない（参照元: {c['owner']} / {c['name']}）")
                return ()
            warns.add(f"xcconfig「{name}」の場所をプロジェクトの構成から求められなかったため、ファイル名で探した: "
                      f"{', '.join(paths)}（参照元: {c['owner']} / {c['name']}）")
            return paths

        def levels_of(c, kind):
            """構成 c の buildSettings と xcconfig を、優先順に (説明, {(key, cond): (path, line, val, s0, s1)}) で返す"""
            out = [(f"{kind}の buildSettings",
                    {k: (pbx,) + v for k, v in c["settings"].items()})]
            for p in xcconfig_paths(c):
                settings, xc_warns, xc_records = xcconfig_settings(p)
                warns.update(xc_warns)
                xc_all.update(xc_records)
                out.append((f"{kind}の xcconfig", dict(settings)))
            return out

        projects = {c["name"]: c for c in configs.values() if c["owner_type"] == "PBXProject"}
        xc_all = set()   # 読んだ xcconfig のすべての記載（上書きされて使われないものを含む）

        tgts = [c for c in configs.values() if c["owner_type"] != "PBXProject"]
        effective = {k: 0 for k in IOS_KEYS}
        # ターゲットの構成ごとに優先順位を判定する（どの構成で使われるかの表示と、値のない構成の [warn] のため）。
        # 条件付きの設定（キー[条件]）は、同じキー・条件の記載どうしで同じ優先順位を当てはめる
        for t in sorted(tgts, key=lambda c: (c["owner"], c["name"])):
            label = f"{t['owner']} / {t['name']}"
            levels = levels_of(t, "ターゲット")
            if t["name"] in projects:
                levels += levels_of(projects[t["name"]], "プロジェクト")
            variants = sorted({k for _, settings in levels for k in settings} | {(k, "") for k in IOS_KEYS})
            for key, cond in variants:
                winner = None
                for desc, settings in levels:
                    if (key, cond) not in settings:
                        continue
                    path, line, val, s0, s1 = settings[(key, cond)]
                    entry = loc(path, line, key, cond, val, s0, s1)
                    if winner is None:
                        winner = desc
                        entry["used"].append(label)
                        if not cond:
                            effective[key] += 1
                    else:
                        entry["unused"].append((label, f"{winner}の値が優先される"))
                if winner is None and not cond:
                    warns.add(f"{label}: {key} の値がどの階層にもない（このターゲットの構成のバージョンは更新されない）")
        # xcconfig の中で上書きされる記載（同じファイルの後の行や include 元で同じキーが書かれているもの）も載せる
        for key, cond, path, line, val, s0, s1 in sorted(xc_all):
            loc(path, line, key, cond, val, s0, s1)
        # どのターゲットの構成からも評価されなかった記載（ターゲットに同名の構成がないプロジェクトの構成等）
        for c in configs.values():
            for desc, settings in levels_of(c, ""):
                for (key, cond), (path, line, val, s0, s1) in settings.items():
                    entry = loc(path, line, key, cond, val, s0, s1)
                    if not entry["used"] and not entry["unused"]:
                        entry["unused"].append((f"{c['owner']} / {c['name']}", "どのターゲットの構成からも使われない"))
        # Info.plist: 対象ターゲットの INFOPLIST_FILE が指すファイルを見る。解決できない構成があれば従来の範囲も見る
        plists, fallback = set(), False
        for c in tgts:
            v = c["infoplist"]
            if v is None:
                fallback = fallback or not c["generate_plist"]
                continue
            v = re.sub(r'^\$[({]SRCROOT[)}]/', "", v)
            path = os.path.normpath(os.path.join(base_dir, v)) if "$" not in v else None
            if path and path in file_set:
                plists.add(path)
            else:
                fallback = True
        if fallback:
            plists |= {f for f in files if os.path.basename(f) == "Info.plist"
                       and (base_dir == "" or f.startswith(base_dir + "/"))}
        return base_dir, locs, effective, sorted(warns), bool(tgts), sorted(plists), sorted(set(reasons))

    pbx_cands = [f for f in files if re.search(r'\.xcodeproj/project\.pbxproj$', f)]
    plist_seen = set()
    pbx_sel = choose("pbxproj", pbx_cands, sel_pbx)

    if not pbx_cands:
        emit("（project.pbxproj なし）")
        unsupported.append("iOS の Xcode プロジェクト（*.xcodeproj/project.pbxproj）が見つからない")
    elif pbx_sel is None:
        for pbx in pbx_cands:
            locs = analyze_pbxproj(pbx)[1]
            used = sorted({f"{label_key(e['key'], e['cond'])} = {e['val']}" for e in locs.values() if e["used"]})
            emit(f"[candidate] {pbx}  ({', '.join(used) or '使われる値なし'})")
    else:
        for pbx in pbx_sel:
            emit(f"PBXPROJ: {pbx}")
            base_dir, locs, effective, warns, has_app, plists, pod_reasons = analyze_pbxproj(pbx)
            unsupported.extend(pod_reasons)
            for (path, line), e in sorted(locs.items()):
                key, value = label_key(e["key"], e["cond"]), e["val"]
                if e["cond"].count("[") > 1:   # 条件が2つ以上の設定は、優先順位を判定できないため書き換えない
                    emit(f"[indirect] {path}:{line}  {key} = {value}  （条件が2つ以上の設定）")
                    unsupported.append(f"{path}:{line} の {key} は条件が2つ以上の設定で、自動では書き換えられない")
                    continue
                # 使われる記載も、上書きされて使われない記載も、すべて同じ値に揃える
                labels = ", ".join(e["used"]) if e["used"] else "使われない記載。値を揃える"
                if is_literal(value):
                    emit(f"[ios]      {path}:{line}  {key} = {value}  ({labels})")
                    (names if e["key"] == IOS_NAME_KEY else codes).append((f"ios {path}:{line}", value))
                    targets.append((path, line, e["span"][0], e["span"][1],
                                    "name" if e["key"] == IOS_NAME_KEY else "code"))
                else:
                    emit(f"[indirect] {path}:{line}  {key} = {value}  ({labels})")
                    unsupported.append(f"{path}:{line} の {key} がリテラルではない（{value}）")
            for w in warns:
                emit(f"[warn]     {w}")
            if not has_app:
                unsupported.append(f"{pbx}: ターゲットが見つからない")
            for key in IOS_KEYS:
                if has_app and effective[key] == 0:
                    unsupported.append(f"{pbx}: どのターゲットの構成にも {key} の値がない（pbxproj にも参照先の xcconfig にもない）")

            # Info.plist のリテラルのバージョン（走査済みのファイルは重複して出さない。$(…) と ${…} は参照とみなす）
            for f in plists:
                if f in plist_seen:
                    continue
                plist_seen.add(f)
                lines = read_lines(f)
                for i, line in enumerate(lines):
                    m = re.search(r'<key>(CFBundleShortVersionString|CFBundleVersion)</key>', line)
                    if not m:
                        continue
                    rest = line[m.end():] + (lines[i + 1] if i + 1 < len(lines) else "")
                    v = re.search(r'<string>([^<]*)</string>', rest)
                    if v and "$(" not in v.group(1) and "${" not in v.group(1):
                        emit(f"[warn]     {f}:{i + 1}  {m.group(1)} = {v.group(1)}  "
                              f"（Info.plist にリテラルで書かれている。ビルド設定の値が反映されない）")
    emit()

    # Flutter / React Native / CocoaPods の判定。理由は先頭に置く。
    # 選んだ（または候補が1つの）対象はそのディレクトリと祖先を、選択待ちの側は全候補に共通する祖先だけを見る
    # （選択によって結果が変わりうる判定を、選択より先に中断理由にしないため）
    def fw_dirs(selected, candidates, to_path):
        if selected is not None:
            return set().union(*[ancestors(to_path(t)) for t in selected]) if selected else set()
        sets = [ancestors(to_path(t)) for t in candidates]
        return set.intersection(*sets) if sets else set()

    ios_dirs = fw_dirs(pbx_sel, pbx_cands, lambda p: os.path.dirname(p))
    unsupported[:0] = framework_reasons(fw_dirs(android_sel, android_cands, lambda f: f) | ios_dirs, ios_dirs)

    # 選択では解消しない中断理由があれば、選択より先に終了コード 2 で返す
    if need_select and not unsupported:
        emit(f"RESULT: SELECT {' '.join(need_select)}  "
             f"（候補から対象を選び、--android / --pbxproj を付けて再実行する）")
        return {"select": True, "unsupported": unsupported, "targets": targets, "consistent": False,
                "android_sel": android_sel, "pbx_sel": pbx_sel}

    # ---------------------------------------------------------------------------
    # 3. 値の一覧（整合チェック用。選んだ対象だけで集計する）
    # ---------------------------------------------------------------------------
    emit("== 値の一覧 ==")
    name_values = sorted({v for _, v in names})
    code_values = sorted({v for _, v in codes})
    consistent = len(name_values) <= 1 and len(code_values) <= 1
    emit(f"versionName / MARKETING_VERSION: {', '.join(name_values) or '（なし）'}")
    emit(f"versionCode / CURRENT_PROJECT_VERSION: {', '.join(code_values) or '（なし）'}")
    emit(f"CONSISTENT: {'yes' if consistent else 'no'}")

    read_files.update(android_sel or [])
    read_files.update(pbx_sel or [])
    for f in sorted(read_files & bad_encoding):
        unsupported.insert(0, f"UTF-8 で読めないため止めた: {f}")
    return {"select": False, "unsupported": unsupported, "targets": targets, "consistent": consistent,
            "read_files": sorted(read_files), "name_values": name_values, "code_values": code_values,
            "android_sel": android_sel, "pbx_sel": pbx_sel}


state = detect(print)
if state["select"]:
    sys.exit(3)
unsupported, targets, consistent = state["unsupported"], state["targets"], state["consistent"]

if unsupported:
    print(f"RESULT: UNSUPPORTED {unsupported[0]}")
    for r in unsupported[1:]:
        print(f"  - {r}")
    sys.exit(2)

if apply_to is None:
    print("RESULT: OK")
    sys.exit(0)

# ---------------------------------------------------------------------------
# 4. 書き換え（--apply）: 検出した値の位置だけを置き換え、再検出で検算する
# ---------------------------------------------------------------------------
print()
print("== 書き換え ==")
if not consistent:
    print("APPLY: 値が揃っていないため書き換えない")
    sys.exit(4)
new_value = {"name": apply_to[0], "code": apply_to[1]}
by_file = {}
for path, line, s0, s1, kind in targets:
    by_file.setdefault(path, {}).setdefault(line, []).append((s0, s1, kind))

# 全ファイルの新しい内容をメモリ上で作ってから書き込む（同じ位置が2回あれば2回置き換わり、検算で失敗になる）
originals, updated = {}, {}
for path, line_map in sorted(by_file.items()):
    with open(os.path.join(root, path), encoding="utf-8", newline="") as fp:
        originals[path] = fp.read()
    lines = originals[path].splitlines(keepends=True)
    for line, spans in line_map.items():
        text = lines[line - 1]
        body = text.rstrip("\r\n")
        eol = text[len(body):]
        for s0, s1, kind in sorted(spans, reverse=True):   # 後ろから置き換えて桁位置をずらさない
            body = body[:s0] + new_value[kind] + body[s1:]
        lines[line - 1] = body + eol
    updated[path] = "".join(lines)

written = []   # 書き込みを始めたファイル（巻き戻しの対象）

def write_all(contents, record):
    for path, content in contents.items():
        with open(os.path.join(root, path), "w", encoding="utf-8", newline="") as fp:
            if record:
                written.append(path)   # 開けた（中身が消えた）時点で巻き戻しの対象にする
            fp.write(content)

def restore_and_exit(reason):
    """書き込んだファイルを書き換え前の内容に戻してから止まる"""
    try:
        write_all({path: originals[path] for path in written}, record=False)
        print("APPLY: 書き換え前の内容に戻した")
    except OSError as e:
        print(f"APPLY: 書き換え前の内容に戻せなかった（{e}）。git diff で確かめて手で戻すこと")
    print(f"RESULT: APPLY_MISMATCH {reason}")
    sys.exit(5)

try:
    write_all(updated, record=True)
except OSError as e:
    restore_and_exit(f"書き込みに失敗した（{e}）")
for path, line_map in sorted(by_file.items()):
    print(f"APPLY: {path}  {sum(len(s) for s in line_map.values())} 箇所")

# 検算: 同じ対象の指定で検出をもう一度行い、書き換えた位置と値を直接比べる
after = detect(lambda *a, **k: None)
expected = {"name": apply_to[0], "code": apply_to[1]}
problems = []
if after["select"] or after["unsupported"]:
    problems.append("再検出で中断理由が出た: " + "、".join(after["unsupported"] or ["選択が必要"]))
if sorted((t[0], t[1], t[4]) for t in after["targets"]) != sorted((t[0], t[1], t[4]) for t in targets):
    problems.append("書き換え対象の位置が書き換え前と一致しない")
contents = {}
for path, line, s0, s1, kind in after["targets"]:
    if path not in contents:
        with open(os.path.join(root, path), encoding="utf-8", newline="") as fp:
            contents[path] = fp.read().splitlines()
    value = contents[path][line - 1][s0:s1]
    if value != expected[kind]:
        problems.append(f"{path}:{line} の値が {value}（期待 {expected[kind]}）")
print(f"APPLY: 書き換え {len(targets)} 箇所 / 再検出 {len(after['targets'])} 箇所")
if problems:
    for pr in problems:
        print(f"APPLY: 検算が合わない: {pr}")
    restore_and_exit("検算が合わない")
# 残り確認: 検出とは独立に、読んだファイル（コメントを除く）を行単位の検索で調べ、キーの後ろにリテラルの値があって
# 新しい値でない記載がないかを見る（検出をすり抜けた記載で、別のバージョンが黙って残るのを防ぐ）
NEW = {"code": apply_to[1], "name": apply_to[0]}
KEY_VALUE = re.compile(r'\b(versionCode|CURRENT_PROJECT_VERSION|versionName|MARKETING_VERSION)\b(?:\[[^\]]*\])*"?'
                       r'\s*=?\s*(["\']?)([0-9][^"\';\s}),]*)\2')
leftovers = []
for path in state["read_files"]:
    for i, line in enumerate(strip_comments(read_lines(path)), 1):
        for km in KEY_VALUE.finditer(line):
            kind = "code" if km.group(1) in ("versionCode", "CURRENT_PROJECT_VERSION") else "name"
            if km.group(3) != NEW[kind]:
                leftovers.append(f"{path}:{i}: {line.strip()}")
                break
if leftovers:
    for l in leftovers:
        print(f"APPLY: 新しい値でない記載が残っている: {l}")
    try:
        write_all({path: originals[path] for path in written}, record=False)
        print("APPLY: 書き換え前の内容に戻した")
    except OSError as e:
        print(f"APPLY: 書き換え前の内容に戻せなかった（{e}）。git diff で確かめて手で戻すこと")
    print("RESULT: APPLY_LEFTOVER 書き換えた後も新しい値でない記載が残っている（検出から外れた記載がある）")
    sys.exit(6)
print(f"RESULT: APPLIED {apply_to[0]} ({apply_to[1]})")
PY
