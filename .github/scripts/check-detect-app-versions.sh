#!/usr/bin/env bash
# =============================================================================
# check-detect-app-versions.sh
# app-version-increment スキルの検出スクリプト（detect-app-versions.sh）の回帰を防ぐ検査。
#
# 一時ディレクトリにフィクスチャ（Android の build.gradle(.kts)・Xcode の project.pbxproj・
# xcconfig・Info.plist 等）を生成し、detect-app-versions.sh の終了コードと出力、
# --apply での書き換え結果を確かめる。
# リポジトリのルートで実行する: bash .github/scripts/check-detect-app-versions.sh
# =============================================================================
set -uo pipefail

SCRIPT="plugins/seabat-skills/skills/app-version-increment/scripts/detect-app-versions.sh"

if [ ! -f "$SCRIPT" ]; then
  echo "✘ $SCRIPT が見つからない" >&2
  exit 1
fi
for cmd in python3 git; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "✘ $cmd が見つからない" >&2; exit 1; }
done

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# -I: カレントディレクトリやスクリプト位置のモジュールを読み込まない
python3 -I - "$SCRIPT" "$WORK" <<'PY'
import itertools
import os
import re
import subprocess
import sys

script = os.path.abspath(sys.argv[1])
work = sys.argv[2]

# ---------------------------------------------------------------------------
# フィクスチャの生成
# ---------------------------------------------------------------------------
_ids = itertools.count(1)

def new_id():
    return f"{next(_ids):024X}"

def pbxproj(targets, project=None):
    """最小限の project.pbxproj を作る。
    targets: [{"name", "isa"（既定 PBXNativeTarget）, "ptype", "configs": {構成名: 構成}}]
    project: {構成名: 構成}（プロジェクトの構成。省略時は設定なしの Debug / Release）
    構成: {"settings": {キー: 値}, "xcconfig": xcodeproj の親からの相対パス,
           "xcconfig_style": "anchor"（既定。Xcode 16 形式）| "ref"（PBXFileReference とグループ）
                             | "name"（RelativePath だけ。場所を求められない）}"""
    project = project or {"Debug": {}, "Release": {}}
    conf_lines, list_lines, target_lines = [], [], {}
    main_id = new_id()
    groups = {"": main_id}            # ディレクトリ -> PBXGroup の id
    children = {main_id: []}          # グループ id -> 子 id
    group_paths = {}                  # グループ id -> path
    file_refs, sync_roots = {}, {}    # パス -> PBXFileReference の id、ディレクトリ -> 同期グループの id

    def group_for(d):
        if d not in groups:
            parent = group_for(os.path.dirname(d))
            gid = new_id()
            groups[d], children[gid], group_paths[gid] = gid, [], os.path.basename(d)
            children[parent].append(gid)
        return groups[d]

    def xcconfig_lines(path, style):
        if style == "ref":
            if path not in file_refs:
                file_refs[path] = new_id()
                children[group_for(os.path.dirname(path))].append(file_refs[path])
            return [f"\t\t\tbaseConfigurationReference = {file_refs[path]} /* {os.path.basename(path)} */;"]
        if style == "name":
            return [f"\t\t\tbaseConfigurationReferenceRelativePath = {path};"]
        d = os.path.dirname(path)
        if d not in sync_roots:
            sync_roots[d] = new_id()
            children[main_id].append(sync_roots[d])
        return [f"\t\t\tbaseConfigurationReferenceAnchor = {sync_roots[d]} /* {d} */;",
                f"\t\t\tbaseConfigurationReferenceRelativePath = {os.path.basename(path)};"]

    def add_list(owner_isa, owner_name, configs):
        list_id = new_id()
        members = []
        for cname, c in configs.items():
            cid = new_id()
            members.append(f"\t\t\t\t{cid} /* {cname} */,")
            conf_lines.append(f"\t\t{cid} /* {cname} */ = {{")
            conf_lines.append("\t\t\tisa = XCBuildConfiguration;")
            if c.get("xcconfig"):
                conf_lines.extend(xcconfig_lines(c["xcconfig"], c.get("xcconfig_style", "anchor")))
            conf_lines.append("\t\t\tbuildSettings = {")
            for k, v in c.get("settings", {}).items():
                conf_lines.append(f"\t\t\t\t{k} = {v};")
            conf_lines.append("\t\t\t};")
            conf_lines.append(f"\t\t\tname = {cname};")
            conf_lines.append("\t\t};")
        list_lines.append(f'\t\t{list_id} /* Build configuration list for {owner_isa} "{owner_name}" */ = {{')
        list_lines.append("\t\t\tisa = XCConfigurationList;")
        list_lines.append("\t\t\tbuildConfigurations = (")
        list_lines.extend(members)
        list_lines.append("\t\t\t);")
        list_lines.append("\t\t};")
        return list_id

    for t in targets:
        isa = t.get("isa", "PBXNativeTarget")
        list_id = add_list(isa, t["name"], t["configs"])
        lines = target_lines.setdefault(isa, [])
        lines.append(f"\t\t{new_id()} /* {t['name']} */ = {{")
        lines.append(f"\t\t\tisa = {isa};")
        lines.append(f'\t\t\tbuildConfigurationList = {list_id} /* Build configuration list for {isa} "{t["name"]}" */;')
        lines.append(f"\t\t\tname = {t['name']};")
        if t.get("ptype"):
            lines.append(f'\t\t\tproductType = "{t["ptype"]}";')
        lines.append("\t\t};")
    proj_list = add_list("PBXProject", "App", project)

    out = ["// !$*UTF8*$!", "{", "\tobjects = {"]
    out.append("/* Begin PBXFileReference section */")
    for path, fid in file_refs.items():
        out.append(f"\t\t{fid} /* {os.path.basename(path)} */ = {{isa = PBXFileReference; lastKnownFileType = text.xcconfig; "
                   f"path = {os.path.basename(path)}; sourceTree = \"<group>\"; }};")
    out.append("/* End PBXFileReference section */")
    out.append("/* Begin PBXFileSystemSynchronizedRootGroup section */")
    for d, sid in sync_roots.items():
        out += [f"\t\t{sid} /* {d} */ = {{", "\t\t\tisa = PBXFileSystemSynchronizedRootGroup;",
                f"\t\t\tpath = {d};", '\t\t\tsourceTree = "<group>";', "\t\t};"]
    out.append("/* End PBXFileSystemSynchronizedRootGroup section */")
    out.append("/* Begin PBXGroup section */")
    for gid, cs in children.items():
        out += [f"\t\t{gid} = {{", "\t\t\tisa = PBXGroup;", "\t\t\tchildren = ("]
        out += [f"\t\t\t\t{c} /* child */," for c in cs]
        out.append("\t\t\t);")
        if gid in group_paths:
            out.append(f"\t\t\tpath = {group_paths[gid]};")
        out += ['\t\t\tsourceTree = "<group>";', "\t\t};"]
    out.append("/* End PBXGroup section */")
    for isa, lines in sorted(target_lines.items()):
        out += [f"/* Begin {isa} section */", *lines, f"/* End {isa} section */"]
    out += ["/* Begin PBXProject section */", f"\t\t{new_id()} /* Project object */ = {{",
            "\t\t\tisa = PBXProject;",
            f'\t\t\tbuildConfigurationList = {proj_list} /* Build configuration list for PBXProject "App" */;',
            f"\t\t\tmainGroup = {main_id};", "\t\t};", "/* End PBXProject section */"]
    out += ["/* Begin XCBuildConfiguration section */", *conf_lines, "/* End XCBuildConfiguration section */"]
    out += ["/* Begin XCConfigurationList section */", *list_lines, "/* End XCConfigurationList section */"]
    out += ["\t};", "}"]
    return "\n".join(out) + "\n"

def ver(name="1.4.1", code="24"):
    return {"MARKETING_VERSION": name, "CURRENT_PROJECT_VERSION": code}

def target(name, ptype="com.apple.product-type.application", debug=None, release=None, **common):
    """Debug / Release の構成を持つターゲット。debug / release は settings、common は構成共通の追加項目"""
    configs = {}
    for cname, settings in (("Debug", debug), ("Release", release)):
        c = dict(common)
        c["settings"] = dict(settings or {})
        configs[cname] = c
    return {"name": name, "ptype": ptype, "configs": configs}

CONFIG = "Configuration/Config.xcconfig"
PROJECT_XC = {"Debug": {"xcconfig": CONFIG}, "Release": {"xcconfig": CONFIG}}
APP_PLIST = {"INFOPLIST_FILE": "App/Info.plist"}
GRADLE = 'android {\n    defaultConfig {\n        versionCode = 24\n        versionName = "1.4.1"\n    }\n}\n'
XC_OLD = "CURRENT_PROJECT_VERSION = 1\nMARKETING_VERSION = 1.0\n"
XC_NEW = "MARKETING_VERSION = 1.4.1\nCURRENT_PROJECT_VERSION = 24\n"
PLIST_VAR = ("<plist><dict>\n<key>CFBundleShortVersionString</key>\n<string>$(MARKETING_VERSION)</string>\n"
             "</dict></plist>\n")
PLIST_LIT = "<plist><dict>\n<key>CFBundleShortVersionString</key>\n<string>1.4.1</string>\n</dict></plist>\n"

def base_files(pbx=None, gradle=GRADLE, extra=None):
    """標準構成: Android アプリ 1 つ + Xcode プロジェクト 1 つ（ターゲットに値、プロジェクトの xcconfig に古い値）"""
    files = {
        "app/build.gradle.kts": gradle,
        "ios/App.xcodeproj/project.pbxproj": pbx or pbxproj(
            [target("App", debug={**ver(), **APP_PLIST}, release={**ver(), **APP_PLIST})], project=PROJECT_XC),
        "ios/Configuration/Config.xcconfig": XC_NEW,
        "ios/App/Info.plist": PLIST_VAR,
    }
    files.update(extra or {})
    return files

def make(name, files):
    root = os.path.join(work, name)
    for rel, content in files.items():
        if content is None:      # None は「このファイルを置かない」
            continue
        path = os.path.join(root, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(content)
    subprocess.run(["git", "init", "-q", root], check=True)
    return root

# ---------------------------------------------------------------------------
# 検査
# ---------------------------------------------------------------------------
failures = 0

def check(name, files, code, has=(), has_not=(), args=(), after=None, unchanged=(), prepare=None):
    """detect-app-versions.sh を実行し、終了コードと出力（正規表現）を確かめる。
    has の要素は 正規表現 または (正規表現, 期待する行数)。
    after: {ファイル: [ファイルの内容に含まれるべき正規表現 / ("!", 含まれてはならない正規表現)]}（--apply 後の確認）
    unchanged: 内容が変わっていてはならないファイル"""
    global failures
    root = make(name, files)
    if prepare:
        prepare(root)
    r = subprocess.run(["bash", script, root, *args], capture_output=True, text=True)
    out = r.stdout + r.stderr
    errors = []
    if r.returncode != code:
        errors.append(f"終了コード {r.returncode}（期待 {code}）")
    for h in has:
        pattern, count = h if isinstance(h, tuple) else (h, None)
        n = len(re.findall(pattern, out, re.MULTILINE))
        if (count is None and n == 0) or (count is not None and n != count):
            errors.append(f"出力に /{pattern}/ が{'' if count is None else f' {count} 行'}ない（{n} 行）")
    for pattern in has_not:
        if re.search(pattern, out, re.MULTILINE):
            errors.append(f"出力に /{pattern}/ があってはならない")
    for rel, patterns in (after or {}).items():
        with open(os.path.join(root, rel), encoding="utf-8") as f:
            content = f.read()
        for p in patterns:
            if isinstance(p, tuple):
                if re.search(p[1], content, re.MULTILINE):
                    errors.append(f"{rel} に /{p[1]}/ があってはならない")
            elif not re.search(p, content, re.MULTILINE):
                errors.append(f"{rel} に /{p}/ がない")
    for rel in unchanged:
        with open(os.path.join(root, rel), encoding="utf-8") as f:
            if f.read() != files[rel]:
                errors.append(f"{rel} が変わっている")
    if errors:
        failures += 1
        print(f"✘ {name}")
        for e in errors:
            print(f"     - {e}")
        print("     --- 出力 ---")
        print("\n".join("     " + l for l in out.splitlines()))
    else:
        print(f"✔ {name}")

PBX = "ios/App.xcodeproj/project.pbxproj"

# 標準構成（ターゲットに値。プロジェクトの xcconfig の値は上書きされて使われないが、同じ値に揃える対象）
check("standard", base_files(), 0, has=[
    (r"^\[android\] ", 2), (r"^\[ios\] .*project\.pbxproj", 4),
    (r"^\[ios\] +ios/Configuration/Config\.xcconfig:\d+ .*使われない記載", 2), r"^CONSISTENT: yes", r"^RESULT: OK"],
    has_not=[r"^\[warn\]", r"^\[ignored\]"])
# 使われない xcconfig の値が違えば止まる
check("unused-xcconfig-mismatch", base_files(extra={"ios/Configuration/Config.xcconfig": XC_OLD}), 0,
      has=[r"^CONSISTENT: no"])

# 値のずれ
check("mismatch", base_files(pbx=pbxproj(
    [target("App", debug=ver(code="23"), release=ver())])), 0, has=[r"^CONSISTENT: no"])

# Android のみ（iOS がない）
check("android-only", {"app/build.gradle.kts": GRADLE}, 2,
      has=[r"^RESULT: UNSUPPORTED iOS の Xcode プロジェクト"])

# 変数参照
check("indirect", base_files(gradle=GRADLE.replace("versionCode = 24", "versionCode = libs.versions.code.get().toInt()")), 2,
      has=[r"^\[indirect\] app/build\.gradle\.kts:3", r"^RESULT: UNSUPPORTED .*versionCode がリテラルではない"])

# xcconfig にだけ値がある
check("xcconfig-only", base_files(pbx=pbxproj([target("App")], project=PROJECT_XC),
                                  extra={"ios/Configuration/Config.xcconfig": XC_NEW}),
      0, has=[(r"^\[ios\] .*Config\.xcconfig", 2), r"^CONSISTENT: yes"], has_not=[r"^\[warn\]"])

# Info.plist のリテラル値（INFOPLIST_FILE が指すファイルだけを見る。${…} は参照とみなす）
check("infoplist-literal", base_files(extra={"ios/App/Info.plist": PLIST_LIT, "ios/Other/Info.plist": PLIST_LIT}), 0,
      has=[(r"^\[warn\] +ios/App/Info\.plist", 1)], has_not=[r"ios/Other/Info\.plist"])
check("infoplist-brace-reference", base_files(extra={
    "ios/App/Info.plist": PLIST_VAR.replace("$(MARKETING_VERSION)", "${MARKETING_VERSION}")}), 0,
    has_not=[r"Info\.plist"])

# 候補が複数（選択が必要）と、引数での選択
multi = base_files(extra={
    "wear/build.gradle.kts": GRADLE,
    "other/Other.xcodeproj/project.pbxproj": pbxproj([target("Other", debug=ver(), release=ver())])})
check("select-needed", multi, 3, has=[(r"^\[candidate\] ", 4), r"^RESULT: SELECT android pbxproj"])
check("select-with-args", multi, 0, args=["--android", "app/build.gradle.kts", "--pbxproj", PBX],
      has=[(r"^\[android\] ", 2), r"^RESULT: OK"], has_not=[r"wear/", r"Other"])

# 構成ごとの優先順位（どの構成で使われるかの表示）: ターゲットの xcconfig が使われ、プロジェクトの値は使われない。
# プロジェクトの構成の値も同じ値に揃える対象で、違えば止まる
precedence_pbx = lambda n, c: pbxproj([target("App", xcconfig="Configuration/Target.xcconfig", xcconfig_style="ref")],
                                      project={"Debug": {"settings": ver(n, c), "xcconfig": CONFIG},
                                               "Release": {"settings": ver(n, c), "xcconfig": CONFIG}})
check("precedence", base_files(pbx=precedence_pbx("1.4.1", "24"), extra={"ios/Configuration/Target.xcconfig": XC_NEW}),
      0, has=[(r"^\[ios\] .*Target\.xcconfig:\d+ .*\(App / Debug, App / Release\)", 2),
              (r"^\[ios\] .*project\.pbxproj:\d+ .*使われない記載", 4),
              (r"^\[ios\] .*Config\.xcconfig:\d+ .*使われない記載", 2), r"^CONSISTENT: yes"], has_not=[r"^\[warn\]"])
check("project-level-mismatch", base_files(pbx=precedence_pbx("1.0", "1"), extra={"ios/Configuration/Target.xcconfig": XC_NEW}),
      0, has=[r"^CONSISTENT: no"])

# 構成によって使われる記載が違っても、すべて書き換え対象（表示に使われる構成が出る）
check("split-usage", base_files(pbx=pbxproj([target("App", debug=ver(), release={})], project=PROJECT_XC)),
      0, has=[(r"^\[ios\] .*Config\.xcconfig:\d+ .*\(App / Release\)", 2), r"^CONSISTENT: yes"],
      has_not=[r"^\[warn\]"])

# テストバンドル・集約ターゲットの値も書き換え対象（値が一致すれば揃って書き換わる / 違えば止まる）
all_targets = lambda n, c: pbxproj([
    target("App", debug=ver(), release=ver()),
    target("AppTests", "com.apple.product-type.bundle.unit-test", debug=ver(n, c), release=ver(n, c)),
    target("AppUITests", "com.apple.product-type.bundle.ui-testing", debug=ver(n, c), release=ver(n, c)),
    {**target("Lint", None, debug=ver(n, c), release=ver(n, c)), "isa": "PBXAggregateTarget"}])
check("test-bundles-are-targets", base_files(pbx=all_targets("1.4.1", "24")), 0, has=[
    (r"^\[ios\] .*project\.pbxproj:\d+ .*\(App(Tests|UITests)? / ", 12), (r"^\[ios\] .*\(Lint / ", 4),
    r"^CONSISTENT: yes"], has_not=[r"^\[ignored\]"])
check("test-bundles-mismatch", base_files(pbx=all_targets("1.0", "1")), 0, has=[r"^CONSISTENT: no"])
check("apply-test-bundles", base_files(pbx=all_targets("1.4.1", "24")), 0, args=["--apply", "1.5.0", "25"],
      has=[r"^RESULT: APPLIED"], after={"ios/App.xcodeproj/project.pbxproj": [("!", r"1\.4\.1"), ("!", r"= 24;")]})

# アプリ拡張は対象（値が一致 / 不一致）
ext = lambda n, c: pbxproj([target("App", debug=ver(), release=ver()),
                             target("Widget", "com.apple.product-type.app-extension", debug=ver(n, c), release=ver(n, c))])
check("extension-match", base_files(pbx=ext("1.4.1", "24")), 0,
      has=[(r"^\[ios\] .*\(Widget / ", 4), r"^CONSISTENT: yes"])
check("extension-mismatch", base_files(pbx=ext("1.0", "1")), 0,
      has=[(r"^\[ios\] .*\(Widget / ", 4), r"^CONSISTENT: no"])

# 値のないアプリ拡張は [warn]（構成ごと）
check("extension-without-value", base_files(pbx=pbxproj([
    target("App", debug=ver(), release=ver()),
    target("Widget", "com.apple.product-type.app-extension")])), 0,
    has=[(r"^\[warn\] +Widget / (Debug|Release): (MARKETING_VERSION|CURRENT_PROJECT_VERSION) の値がどの階層にもない", 4)])

# Flutter / React Native / CocoaPods の判定範囲
check("unrelated-subfolders", base_files(extra={
    "tools/site/package.json": '{"dependencies": {"react-native": "0.74.0"}}\n',
    "samples/flutter_demo/pubspec.yaml": "name: flutter_demo\n",
    "samples/pods_demo/Podfile": "platform :ios, '15.0'\n"}), 0, has=[r"^RESULT: OK"])
check("flutter-root", base_files(extra={"pubspec.yaml": "name: app\n"}), 2,
      has=[r"^RESULT: UNSUPPORTED Flutter プロジェクト"])
check("react-native-root", base_files(extra={"package.json": '{"dependencies": {"react-native": "0.74.0"}}\n'}), 2,
      has=[r"^RESULT: UNSUPPORTED React Native プロジェクト"])
check("cocoapods-podfile", base_files(extra={"ios/Podfile": "platform :ios, '15.0'\n"}), 2,
      has=[r"^RESULT: UNSUPPORTED CocoaPods を使うプロジェクトは対象外"])
check("cocoapods-xcconfig", base_files(pbx=pbxproj(
    [target("App", debug=ver(), release=ver(),
            xcconfig="Pods/Target Support Files/Pods-App/Pods-App.debug.xcconfig", xcconfig_style="ref")])), 2,
    has=[r"^RESULT: UNSUPPORTED CocoaPods を使うプロジェクトは対象外"])

# xcconfig の #include
inc_pbx = pbxproj([target("App", xcconfig="Configuration/Target.xcconfig")])
check("include", base_files(pbx=inc_pbx, extra={
    "ios/Configuration/Target.xcconfig": '#include "Shared/Version.xcconfig"\n#include? "Missing.xcconfig"\n',
    "ios/Configuration/Shared/Version.xcconfig": XC_NEW}), 0,
    has=[(r"^\[ios\] +ios/Configuration/Shared/Version\.xcconfig", 2), r"^CONSISTENT: yes"],
    has_not=[r"Missing\.xcconfig"])
check("include-missing", base_files(pbx=inc_pbx, extra={
    "ios/Configuration/Target.xcconfig": '#include "Nope.xcconfig"\n' + XC_NEW}),
    0, has=[r'^\[warn\] .*#include "Nope\.xcconfig" が見つからない'])
check("include-cycle", base_files(pbx=inc_pbx, extra={
    "ios/Configuration/Target.xcconfig": '#include "A.xcconfig"\n' + XC_NEW,
    "ios/Configuration/A.xcconfig": '#include "Target.xcconfig"\n'}),
    0, has=[r"^\[warn\] .*が循環している"])

# xcconfig の場所をグループの path から求める（同名の xcconfig を別フォルダに置き、ターゲットごとに参照する）
check("xcconfig-by-group-path", base_files(pbx=pbxproj([
    target("App", xcconfig="App/Shared.xcconfig", xcconfig_style="ref"),
    target("Widget", "com.apple.product-type.app-extension", xcconfig="Widget/Shared.xcconfig", xcconfig_style="ref")]),
    extra={"ios/App/Shared.xcconfig": XC_NEW, "ios/Widget/Shared.xcconfig": XC_NEW}), 0,
    has=[(r"^\[ios\] +ios/App/Shared\.xcconfig:\d+ .*\(App / Debug, App / Release\)", 2),
         (r"^\[ios\] +ios/Widget/Shared\.xcconfig:\d+ .*\(Widget / Debug, Widget / Release\)", 2),
         r"^CONSISTENT: yes"], has_not=[r"^\[warn\]"])

# ドット始まりのディレクトリにある xcconfig（./ 以外のドットを削らない。場所を求められずファイル名で探す経路）
check("dot-directory", base_files(pbx=pbxproj([target("App", xcconfig=".config/Base.xcconfig", xcconfig_style="name")]),
                                  extra={"ios/.config/Base.xcconfig": XC_NEW,
                                         "ios/config/Base.xcconfig": "MARKETING_VERSION = 9.9.9\nCURRENT_PROJECT_VERSION = 99\n"}), 0,
      has=[(r"^\[ios\] +ios/\.config/Base\.xcconfig", 2), r"^CONSISTENT: yes", r"ファイル名で探した"],
      has_not=[r"^\[ios\] +ios/config/Base\.xcconfig"])

# 条件付きの設定（pbxproj の "KEY[sdk=…]"、xcconfig の KEY[config=…]）も書き換え対象。値の一致確認にも含める
cond_pbx = lambda n: pbxproj([target("App", xcconfig="Configuration/Target.xcconfig",
                                     debug={**ver(), '"MARKETING_VERSION[sdk=iphoneos*]"': n},
                                     release={**ver(), '"MARKETING_VERSION[sdk=iphoneos*]"': n})])
XC_COND = "MARKETING_VERSION[config=Release] = 1.4.1\nCURRENT_PROJECT_VERSION[config=Release] = 24\n"
check("conditional-settings", base_files(pbx=cond_pbx("1.4.1"), extra={"ios/Configuration/Target.xcconfig": XC_COND}), 0,
      has=[(r"^\[ios\] .*MARKETING_VERSION\[sdk=iphoneos\*\] = 1\.4\.1", 2),
           (r"^\[ios\] .*Target\.xcconfig:\d+ +(MARKETING_VERSION|CURRENT_PROJECT_VERSION)\[config=Release\]", 2),
           r"^CONSISTENT: yes"])
check("conditional-mismatch", base_files(pbx=cond_pbx("1.0"), extra={"ios/Configuration/Target.xcconfig": XC_COND}), 0,
      has=[r"^CONSISTENT: no"])

# xcconfig の中で上書きされる記載（include 元のベースと、後から上書きする xcconfig の両方にバージョンがある）も揃える
override = lambda base: base_files(pbx=pbxproj([target("App", xcconfig="Configuration/Target.xcconfig")]), extra={
    "ios/Configuration/Target.xcconfig": '#include "Base.xcconfig"\n' + XC_NEW,
    "ios/Configuration/Base.xcconfig": base})
check("xcconfig-overridden", override(XC_NEW), 0,
      has=[(r"^\[ios\] +ios/Configuration/Base\.xcconfig:\d+ .*使われない記載", 2),
           (r"^\[ios\] +ios/Configuration/Target\.xcconfig:\d+ .*\(App / Debug, App / Release\)", 2), r"^CONSISTENT: yes"])
check("apply-xcconfig-overridden", override(XC_NEW), 0, args=["--apply", "1.5.0", "25"], has=[r"^RESULT: APPLIED"],
      after={"ios/Configuration/Base.xcconfig": [r"^MARKETING_VERSION = 1\.5\.0$", r"^CURRENT_PROJECT_VERSION = 25$"],
             "ios/Configuration/Target.xcconfig": [r"^MARKETING_VERSION = 1\.5\.0$", r"^CURRENT_PROJECT_VERSION = 25$"]})
check("xcconfig-overridden-mismatch", override(XC_OLD), 0, has=[r"^CONSISTENT: no"])

# 条件が2つ以上の設定（pbxproj・xcconfig）は書き換えずに止まる
check("multiple-conditions-stop", base_files(
    pbx=pbxproj([target("App", xcconfig="Configuration/Target.xcconfig",
                        debug={**ver(), '"MARKETING_VERSION[sdk=iphoneos*][arch=arm64]"': "1.4.1"}, release=ver())]),
    extra={"ios/Configuration/Target.xcconfig": "CURRENT_PROJECT_VERSION[sdk=iphoneos*][arch=arm64] = 24\n"}), 2,
    has=[(r"^\[indirect\] .*\[sdk=iphoneos\*\]\[arch=arm64\]", 2), r"^RESULT: UNSUPPORTED .*条件が2つ以上の設定"])

# コメント: 複数行の /* … */ と行末の /* … */ の中は検出しない（値が同じでも対象にしない）
GRADLE_COMMENT = ('android {\n    /*\n     versionCode = 10\n     versionCode = 24\n    */\n'
                  '    defaultConfig {\n        versionCode = 24 /* 次のリリースで 25 */\n'
                  '        versionName = "1.4.1" // versionName = "9"\n    }\n}\n')
check("gradle-comments", base_files(gradle=GRADLE_COMMENT), 0,
      has=[(r"^\[android\] ", 2), r"^\[android\] +app/build\.gradle\.kts:7 +versionCode = 24", r"^CONSISTENT: yes"])
check("xcconfig-trailing-comment", base_files(pbx=pbxproj([target("App")], project=PROJECT_XC), extra={
    "ios/Configuration/Config.xcconfig": "MARKETING_VERSION = 1.4.1 /* 製品版 */\nCURRENT_PROJECT_VERSION = 24 // 整数\n"}), 0,
    has=[r"^\[ios\] .*MARKETING_VERSION = 1\.4\.1 ", r"^\[ios\] .*CURRENT_PROJECT_VERSION = 24 ", r"^CONSISTENT: yes"])

# 1行に書いた defaultConfig（文字列の中・右辺での参照は対象外）
ONE_LINE = ('android { defaultConfig { versionCode = 24; versionName = "1.4.1" } }\n'
            'android { defaultConfig { buildConfigField("String", "versionName", "\\"x\\"") } }\n'
            'val code = android.defaultConfig.versionCode\n')
check("one-line-default-config", base_files(gradle=ONE_LINE), 0,
      has=[(r"^\[android\] +app/build\.gradle\.kts:1 ", 2), r"^CONSISTENT: yes"],
      has_not=[r"^\[(android|indirect)\] +app/build\.gradle\.kts:[23]"])

# 選択と中断理由の順序: 選択では解消しない中断理由があれば SELECT より先に 2 を返す
check("unsupported-before-select", {**multi, "pubspec.yaml": "name: app\n"}, 2,
      has=[r"^RESULT: UNSUPPORTED Flutter"], has_not=[r"^RESULT: SELECT"])
check("indirect-before-select", {**multi, "wear/build.gradle.kts": None,
                                 "app/build.gradle.kts": GRADLE.replace("versionCode = 24", "versionCode = code")}, 2,
      has=[r"^RESULT: UNSUPPORTED .*versionCode がリテラルではない"], has_not=[r"^RESULT: SELECT"])
check("select-when-only-one-candidate-is-flutter", {**multi, "wear/pubspec.yaml": "name: wear\n"}, 3,
      has=[r"^RESULT: SELECT android"])

# ---------------------------------------------------------------------------
# --apply（書き換え）
# ---------------------------------------------------------------------------
APPLY = ["--apply", "1.5.0", "25"]
check("apply-kts-pbxproj", base_files(), 0, args=APPLY,
      has=[r"^RESULT: APPLIED 1\.5\.0 \(25\)", r"^APPLY: 書き換え 8 箇所 / 再検出 8 箇所"],
      after={"app/build.gradle.kts": [r'^        versionCode = 25$', r'^        versionName = "1\.5\.0"$'],
             PBX: [(r"^\t\t\t\tMARKETING_VERSION = 1\.5\.0;$"), ("!", r"1\.4\.1"), ("!", r"= 24;")],
             "ios/Configuration/Config.xcconfig": [r"^MARKETING_VERSION = 1\.5\.0$", r"^CURRENT_PROJECT_VERSION = 25$"]})
check("apply-groovy", base_files(gradle="android {\n    defaultConfig {\n        versionCode 24\n        versionName '1.4.1'\n    }\n}\n",
                                 extra={"app/build.gradle.kts": None,
                                        "app/build.gradle": "android {\n    defaultConfig {\n        versionCode 24\n        versionName '1.4.1'\n    }\n}\n"}),
      0, args=APPLY, has=[r"^RESULT: APPLIED"],
      after={"app/build.gradle": [r"^        versionCode 25$", r"^        versionName '1\.5\.0'$"]})
check("apply-conditional-xcconfig-include", base_files(
    pbx=cond_pbx("1.4.1").replace("CURRENT_PROJECT_VERSION = 24;", "CURRENT_PROJECT_VERSION = \"24\";"),
    extra={"ios/Configuration/Target.xcconfig": '#include "Shared/Version.xcconfig"\n',
           "ios/Configuration/Shared/Version.xcconfig": XC_COND}), 0, args=APPLY,
    has=[r"^RESULT: APPLIED"],
    after={PBX: [r'^\t\t\t\t"MARKETING_VERSION\[sdk=iphoneos\*\]" = 1\.5\.0;$', r'^\t\t\t\tCURRENT_PROJECT_VERSION = "25";$'],
           "ios/Configuration/Shared/Version.xcconfig": [r"^MARKETING_VERSION\[config=Release\] = 1\.5\.0$",
                                                          r"^CURRENT_PROJECT_VERSION\[config=Release\] = 25$"]},
    unchanged=["ios/Configuration/Target.xcconfig", "ios/Configuration/Config.xcconfig"])
check("apply-one-line-and-comments", base_files(
    gradle='android { defaultConfig { versionCode = 24; versionName = "1.4.1" } } /* versionCode = 10 */\n/*\nversionCode = 10\n*/\n'),
    0, args=APPLY, has=[r"^RESULT: APPLIED"],
    after={"app/build.gradle.kts": [r'^android \{ defaultConfig \{ versionCode = 25; versionName = "1\.5\.0" \} \} /\* versionCode = 10 \*/$',
                                    r"^versionCode = 10$"]})

# 文字列の中の /* はコメントの開始とみなさない（後ろの productFlavors のバージョンも検出する）
META_INF = ('android {\n    packaging { resources { excludes += "META-INF/*.kotlin_module" } }\n'
            '    defaultConfig {\n        versionCode = 24\n        versionName = "1.4.1"\n    }\n'
            '    productFlavors {\n        create("free") {\n            versionCode = 24\n            versionName = "1.4.1"\n        }\n    }\n}\n')
check("string-with-comment-marker", base_files(gradle=META_INF), 0,
      has=[(r"^\[android\] ", 4), r"^\[android\] +app/build\.gradle\.kts:9 +versionCode = 24", r"^RESULT: OK"])
check("apply-string-with-comment-marker", base_files(gradle=META_INF), 0, args=APPLY,
      has=[r"^RESULT: APPLIED"], after={"app/build.gradle.kts": [("!", r"versionCode = 24"), r'"META-INF/\*\.kotlin_module"']})

# 残り確認: 検出から外れた記載（文の先頭にない代入）に古い値が残れば、元に戻して止まる
LEFTOVER = GRADLE.replace("    }\n}\n", "        if (true) versionCode = 24\n    }\n}\n")
check("apply-leftover-rolls-back", base_files(gradle=LEFTOVER), 6, args=APPLY,
      has=[r"^APPLY: 新しい値でない記載が残っている: app/build\.gradle\.kts:5: if \(true\) versionCode = 24",
           r"^APPLY: 書き換え前の内容に戻した", r"^RESULT: APPLY_LEFTOVER"],
      unchanged=["app/build.gradle.kts", PBX])

# コメントの中の別の値では、残り確認で止まらない
check("apply-comment-with-other-value-passes", base_files(gradle=GRADLE.replace(
    "android {\n", "android {\n    // 前回は versionCode = 23\n    /* versionName = \"1.3.0\" */\n")),
    0, args=APPLY, has=[r"^RESULT: APPLIED"],
    after={"app/build.gradle.kts": [r"前回は versionCode = 23", r'versionName = "1\.3\.0"']})

# UTF-8 として読めないファイルがあれば、何も書き換えずに止まる
def write_sjis(root):
    with open(os.path.join(root, "app/build.gradle.kts"), "wb") as f:
        f.write(GRADLE.replace("android {\n", "android {\n    // 日本語のコメント\n").encode("shift_jis"))
check("non-utf8-stops", base_files(), 2, args=APPLY, prepare=write_sjis,
      has=[r"^RESULT: UNSUPPORTED UTF-8 で読めないため止めた: app/build\.gradle\.kts"],
      unchanged=[PBX, "ios/Configuration/Config.xcconfig"])
check("apply-refused-inconsistent", base_files(pbx=pbxproj([target("App", debug=ver(code="23"), release=ver())])),
      4, args=APPLY, has=[r"^APPLY: 値が揃っていないため書き換えない"],
      unchanged=["app/build.gradle.kts", PBX])
check("apply-refused-select", multi, 3, args=APPLY, has=[r"^RESULT: SELECT"],
      unchanged=["app/build.gradle.kts", "wear/build.gradle.kts", PBX])
check("apply-refused-unsupported", base_files(gradle=GRADLE.replace("versionCode = 24", "versionCode = code")), 2,
      args=APPLY, has=[r"^RESULT: UNSUPPORTED"], unchanged=["app/build.gradle.kts", PBX])

# 空白を含むパス（検出と --apply の検算）
SPACE_PBX = "My App/My App.xcodeproj/project.pbxproj"
space = {"app/build.gradle.kts": GRADLE,
         SPACE_PBX: pbxproj([target("App", debug=ver(), release=ver())])}
check("space-in-path", space, 0, has=[(r"^\[ios\] +My App/My App\.xcodeproj/project\.pbxproj:", 4), r"^RESULT: OK"])
check("space-in-path-apply", space, 0, args=APPLY, has=[r"^RESULT: APPLIED 1\.5\.0 \(25\)"],
      after={SPACE_PBX: [r"^\t\t\t\tMARKETING_VERSION = 1\.5\.0;$", ("!", r"1\.4\.1")]})

# 同じ位置の二重書き換え（2つの Xcode プロジェクトが同じ xcconfig を参照し、両方を選んだ）は検算で失敗し、元に戻す
shared_pbx = lambda: pbxproj([target("App")], project={"Debug": {"xcconfig": "Configuration/Shared.xcconfig"},
                                                       "Release": {"xcconfig": "Configuration/Shared.xcconfig"}})
shared = {"app/build.gradle.kts": GRADLE.replace("24", "9").replace("1.4.1", "1.9.0"),
          "ios/A.xcodeproj/project.pbxproj": shared_pbx(), "ios/B.xcodeproj/project.pbxproj": shared_pbx(),
          "ios/Configuration/Shared.xcconfig": "MARKETING_VERSION = 1.9.0\nCURRENT_PROJECT_VERSION = 9\n"}
check("apply-double-rewrite-rolls-back", shared, 5,
      args=["--pbxproj", "ios/A.xcodeproj/project.pbxproj", "--pbxproj", "ios/B.xcodeproj/project.pbxproj",
            "--apply", "1.10.0", "10"],
      has=[r"^APPLY: 検算が合わない: .*Shared\.xcconfig", r"^APPLY: 書き換え前の内容に戻した", r"^RESULT: APPLY_MISMATCH"],
      unchanged=list(shared))

# 書き込みに失敗したら、書き込んだファイルを元に戻して止まる（書き込めないファイルを用意する）
def make_readonly(root):
    os.chmod(os.path.join(root, PBX), 0o444)
check("apply-write-failure-rolls-back", base_files(), 5, args=APPLY, prepare=make_readonly,
      has=[r"^APPLY: 書き換え前の内容に戻した", r"^RESULT: APPLY_MISMATCH 書き込みに失敗した"],
      unchanged=["app/build.gradle.kts", PBX])

print()
if failures:
    print(f"✘ {failures} 件の検査が失敗した")
    sys.exit(1)
print("✔ すべての検査を通過した")
PY
