#!/usr/bin/env bash
# =============================================================================
# detect-project-profile.sh
# プロジェクトを調べ、seabat-skills のプロファイル（.claude/seabat-skills/profile.md）と
# 操作レシピの「起動手順」に書く値のうち、プロジェクトから調べられるものを出力する。読み取り専用（何も書き換えない）。
#
# 使い方: detect-project-profile.sh <プロジェクトルート>
#
# 対象: KMP / CMP（Gradle の Kotlin Multiplatform）・Android（Gradle）・iOS（Xcode）。
# それ以外（Flutter・React Native・Gradle も Xcode プロジェクトもない等）は RESULT: UNSUPPORTED で止まる。
#
# 出力（1行1件）:
#   KIND: kmp|android|ios
#   VALUE: <キー>\t<値>\t<根拠>      調べて分かった値
#   ASK: <キー>\t<理由>               調べても1つに決まらない値（スキル側で利用者に尋ねる）
#   CANDIDATE: <キー>\t<値>          ASK の候補、または端末名の候補（その環境で見つかったもの）
#   RESULT: OK | UNSUPPORTED <理由>
#
# キー:
#   branch.develop / branch.prefix / branch.default（develop がないときだけ。develop を作る起点）
#   rules.index / rules.dir / design.dir / readme.files
#   command.format / command.lint / command.unit_test / command.build.android / command.build.ios / command.quick_check
#   app_code.paths / unit_test.dirs
#   android.module / android.application_id / android.install / android.apk_dir
#   ios.container / ios.scheme / ios.bundle_id / ios.app_name
#   device.android / device.ios（CANDIDATE のみ。その環境の端末名。プロファイルは共有されるため確認に回す）
#
# 終了コード: 0 = RESULT: OK、1 = 引数・環境エラー、2 = RESULT: UNSUPPORTED
# =============================================================================
set -euo pipefail

usage() {
  echo "使い方: $(basename "$0") <プロジェクトルート>" >&2
  exit 1
}

[ $# -eq 1 ] && [ -d "$1" ] || usage

if ! command -v python3 >/dev/null 2>&1; then
  echo "✘ python3 が見つからない" >&2
  exit 1
fi

# -I: カレントディレクトリやスクリプト位置のモジュールを読み込まない
exec python3 -I - "$@" <<'PY'
import json
import os
import re
import shutil
import subprocess
import sys

root = os.path.abspath(sys.argv[1])
SKIP_DIRS = {".git", "build", ".gradle", "node_modules", "Pods", "DerivedData", ".idea", ".build", "Carthage"}
out = []
vals = {}  # これまでに出した VALUE（キー -> 値）


def value(key, val, why):
    vals[key] = val
    out.append(f"VALUE: {key}\t{val}\t{why}")


def ask(key, why):
    out.append(f"ASK: {key}\t{why}")


def cand(key, val):
    out.append(f"CANDIDATE: {key}\t{val}")


def read(rel):
    try:
        with open(os.path.join(root, rel), encoding="utf-8") as f:
            return f.read()
    except (OSError, UnicodeDecodeError):
        return ""


def exists(rel):
    return os.path.exists(os.path.join(root, rel))


def git(*args):
    try:
        r = subprocess.run(["git", "-C", root, *args], capture_output=True, text=True, timeout=30)
        return r.stdout.strip() if r.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        return ""


def finish(result, code):
    for line in out:
        print(line)
    print(f"RESULT: {result}")
    sys.exit(code)


def walk(max_depth):
    """SKIP_DIRS を除いてたどる。(相対ディレクトリ, ディレクトリ名一覧, ファイル名一覧) を返す"""
    for d, dirs, files in os.walk(root):
        rel = os.path.relpath(d, root)
        depth = 0 if rel == "." else rel.count(os.sep) + 1
        dirs[:] = sorted(x for x in dirs if x not in SKIP_DIRS and not x.endswith((".xcodeproj", ".xcworkspace"))
                         and depth < max_depth)
        yield ("" if rel == "." else rel), dirs, sorted(files)


# ---- 対象外の判定 ----------------------------------------------------------
if exists("pubspec.yaml"):
    finish("UNSUPPORTED Flutter プロジェクト（pubspec.yaml がある）", 2)
pkg = read("package.json")
if pkg and re.search(r'"react-native"\s*:', pkg):
    finish("UNSUPPORTED React Native プロジェクト（package.json に react-native がある）", 2)

# ---- Gradle ---------------------------------------------------------------
settings = next((f for f in ("settings.gradle.kts", "settings.gradle") if exists(f)), None)
gradle_files = {}  # モジュールのパス（"" はルート）-> build ファイルの中身
modules = []       # ":a:b" 形式
if settings:
    text = read(settings)
    # コメントを除いてから include(...) / include '...' の中の文字列を拾う
    text_nc = re.sub(r"//[^\n]*|/\*.*?\*/", "", text, flags=re.S)
    for m in re.finditer(r"\binclude\s*\(?([^\n)]*)", text_nc):
        modules += re.findall(r"[\"'](:?[A-Za-z0-9_.\-:]+)[\"']", m.group(1))
    modules = [m if m.startswith(":") else ":" + m for m in modules]
    for path in [""] + [m[1:].replace(":", "/") for m in modules]:
        for name in ("build.gradle.kts", "build.gradle"):
            p = os.path.join(path, name) if path else name
            if exists(p):
                gradle_files[path] = read(p)
                break

catalog = read("gradle/libs.versions.toml")
# バージョンカタログの plugin のエイリアス（libs.plugins.<alias>）-> plugin ID
alias_ids = {}
m = re.search(r"^\[plugins\]\s*$(.*?)(?=^\[|\Z)", catalog, flags=re.M | re.S)
if m:
    for line in m.group(1).splitlines():
        a = re.match(r'\s*([A-Za-z0-9_.\-]+)\s*=\s*(?:\{[^}]*id\s*=\s*"([^"]+)"|"([^":]+))', line)
        if a:
            alias_ids[a.group(1).replace("-", ".").replace("_", ".")] = a.group(2) or a.group(3)


def plugin_ids(text):
    """build ファイルの中で使われている plugin ID の集合（id(...)・kotlin(...)・alias(libs.plugins....)・apply plugin）"""
    ids = set(re.findall(r'\bid\s*\(?\s*["\']([A-Za-z0-9_.\-]+)["\']', text))
    ids |= {"org.jetbrains.kotlin." + k for k in re.findall(r'\bkotlin\s*\(\s*"([A-Za-z0-9_.\-]+)"\s*\)', text)}
    ids |= set(re.findall(r'apply\s+plugin\s*:\s*["\']([A-Za-z0-9_.\-]+)["\']', text))
    for a in re.findall(r"alias\s*\(\s*libs\.plugins\.([A-Za-z0-9_.]+)\s*\)", text):
        ids.add(alias_ids.get(a, "alias:" + a))
    return ids


mod_plugins = {p: plugin_ids(t) for p, t in gradle_files.items()}
all_ids = set().union(*mod_plugins.values()) if mod_plugins else set()
android_apps = sorted(p for p, ids in mod_plugins.items() if p and "com.android.application" in ids)
kmp_mods = sorted(p for p, ids in mod_plugins.items() if p and "org.jetbrains.kotlin.multiplatform" in ids)

# ---- Xcode ----------------------------------------------------------------
xcodeprojs, workspaces = [], []
for d, dirs, files in walk(3):
    full = os.path.join(root, d)
    for x in sorted(os.listdir(full)):
        if x.endswith(".xcodeproj") and os.path.isdir(os.path.join(full, x)):
            xcodeprojs.append(os.path.join(d, x) if d else x)
        elif x.endswith(".xcworkspace") and os.path.isdir(os.path.join(full, x)):
            workspaces.append(os.path.join(d, x) if d else x)

if not android_apps and not kmp_mods and not xcodeprojs:
    why = "Gradle の Android アプリ・KMP のモジュールも Xcode プロジェクトも見つからない"
    finish(f"UNSUPPORTED {why}", 2)

kind = "kmp" if kmp_mods else ("android" if android_apps else "ios")
out.append(f"KIND: {kind}")
gradlew = "./gradlew" if exists("gradlew") else "gradle"

# ---- ブランチ ---------------------------------------------------------------
# feature-workflow の既定のブランチ作成スキル（create-feature-branch）はプロファイルを読まず、
# git config の gitflow.* か既定値（develop / feature/）を使う。プロファイルの値をそれと揃えるため、同じ決め方で出す
gf_dev = git("config", "gitflow.branch.develop")
gf_pre = git("config", "gitflow.prefix.feature")
branches = set(git("branch", "-a", "--format=%(refname:short)").splitlines())
if gf_dev:
    value("branch.develop", gf_dev, "git config gitflow.branch.develop")
elif "develop" in branches or "origin/develop" in branches:
    value("branch.develop", "develop", "develop ブランチがある")
else:
    # develop がないと create-feature-branch は止まる。作るか、自前のブランチ作成スキルにするかを尋ねる
    ask("branch.develop", "develop がない（既定のブランチ作成スキルは develop を起点にするため、作るか、自前のスキルにするかを決める）")
    head = git("symbolic-ref", "--short", "refs/remotes/origin/HEAD").replace("origin/", "", 1)
    if head:
        value("branch.default", head, "リモートの既定ブランチ（origin/HEAD）")
    else:
        cur = [b for b in ("main", "master") if b in branches]
        if cur:
            value("branch.default", cur[0], "既定ブランチらしい名前")
if gf_pre:
    value("branch.prefix", gf_pre, "git config gitflow.prefix.feature")
else:
    value("branch.prefix", "feature/", "gitflow.prefix.feature がなく、seabat-skills:create-feature-branch の既定")

# ---- ルール・設計書・README ----------------------------------------------------
# Claude Code はルート直下と .claude/ の下の CLAUDE.md を読む
for f in ("CLAUDE.md", ".claude/CLAUDE.md"):
    if exists(f):
        value("rules.index", f, f"{f} がある")
        break
if exists(".claude/rules"):
    value("rules.dir", ".claude/rules/", ".claude/rules/ がある")
for d in ("docs/design", "docs/designs", "doc/design"):
    if exists(d):
        value("design.dir", d + "/", f"{d}/ がある")
        break
readmes = [f for f in ("README.md", "README.ja.md", "README_ja.md", "README.en.md") if exists(f)]
if readmes:
    value("readme.files", "、".join(f"`{f}`" for f in readmes), "ルートにある")

# ---- コマンド ---------------------------------------------------------------
def has_plugin(*ids):
    return any(any(i == x or i.startswith(x) for x in ids) for i in all_ids) or any(x in catalog for x in ids)


fmt, lint = [], []
if has_plugin("org.jlleitschuh.gradle.ktlint"):
    fmt.append(f"{gradlew} ktlintFormat"); lint.append(f"{gradlew} ktlintCheck")
if has_plugin("com.diffplug.spotless"):
    fmt.append(f"{gradlew} spotlessApply"); lint.append(f"{gradlew} spotlessCheck")
if has_plugin("io.gitlab.arturbosch.detekt", "dev.detekt"):
    lint.append(f"{gradlew} detekt")
if fmt:
    value("command.format", " && ".join(fmt), "整形のプラグイン（ktlint / spotless）")
elif settings:
    ask("command.format", "整形のプラグイン（ktlint / spotless）が見つからない")
if android_apps:
    lint.append(f"{gradlew} :{android_apps[0].replace('/', ':')}:lintDebug")
if lint:
    value("command.lint", " && ".join(lint), "lint のプラグイン・Android アプリのモジュール")

if kmp_mods:
    value("command.unit_test", f"{gradlew} allTests", "Kotlin Multiplatform のモジュールがある")
elif android_apps:
    value("command.unit_test", f"{gradlew} testDebugUnitTest", "Android アプリのモジュールがある")

if len(android_apps) > 1:
    ask("android.module", "Android アプリのモジュールが複数ある")
    for a in android_apps:
        cand("android.module", a)
elif android_apps:
    app = android_apps[0]
    gmod = ":" + app.replace("/", ":")
    value("android.module", app, "com.android.application を使うモジュール")
    value("command.build.android", f"{gradlew} {gmod}:assembleDebug", "Android アプリのモジュール")
    value("android.install", f"{gradlew} {gmod}:installDebug", "Android アプリのモジュール")
    value("android.apk_dir", f"{app}/build/outputs/apk/debug/", "Android Gradle Plugin の出力先")
    t = gradle_files.get(app, "")
    ids = re.findall(r'\bapplicationId\s*=?\s*["\']([A-Za-z0-9_.]+)["\']', t)
    suffix = re.search(r'debug\s*\{[^}]*applicationIdSuffix\s*=?\s*["\']([A-Za-z0-9_.]+)["\']', t, flags=re.S)
    if len(set(ids)) == 1:
        appid = ids[0] + (suffix.group(1) if suffix else "")
        value("android.application_id", appid,
              f"{app} の applicationId" + ("（debug の applicationIdSuffix を足した値）" if suffix else ""))
    else:
        ask("android.application_id", "applicationId がリテラルで1つに決まらない（変数参照・flavor 等）")
        for i in sorted(set(ids)):
            cand("android.application_id", i)

# ---- iOS ------------------------------------------------------------------
# CocoaPods 等のワークスペースがあればワークスペースを使う（xcodeproj の中の project.xcworkspace は数えない）
if xcodeprojs:
    if len(workspaces) == 1:
        value("ios.container", f"-workspace {workspaces[0]}", ".xcworkspace がある")
        cpath = workspaces[0]
    elif len(xcodeprojs) == 1 and not workspaces:
        value("ios.container", f"-project {xcodeprojs[0]}", ".xcodeproj がある")
        cpath = xcodeprojs[0]
    else:
        ask("ios.container", "Xcode のプロジェクト・ワークスペースが複数ある")
        for c in workspaces + xcodeprojs:
            cand("ios.container", c)
        cpath = None

    if len(xcodeprojs) == 1:
        proj = xcodeprojs[0]
        schemes = []
        for base in (os.path.join(proj, "xcshareddata", "xcschemes"),
                     os.path.join(cpath, "xcshareddata", "xcschemes") if cpath and cpath.endswith(".xcworkspace") else None):
            if base and os.path.isdir(os.path.join(root, base)):
                schemes += [f[:-len(".xcscheme")] for f in sorted(os.listdir(os.path.join(root, base))) if f.endswith(".xcscheme")]
        pbx = read(os.path.join(proj, "project.pbxproj"))
        # アプリのターゲット（productType が application）の名前
        app_targets = re.findall(
            r"isa = PBXNativeTarget;.*?name = \"?([^\";]+)\"?;.*?productType = \"com\.apple\.product-type\.application\";",
            pbx, flags=re.S)
        app_targets = sorted(set(app_targets))
        sch = [s for s in schemes if s in app_targets] or schemes
        if len(sch) == 1:
            value("ios.scheme", sch[0], "共有スキーム（xcshareddata/xcschemes）")
        elif not schemes and len(app_targets) == 1:
            value("ios.scheme", app_targets[0], "共有スキームがなく、アプリのターゲット名（Xcode が自動で作るスキーム）")
        else:
            ask("ios.scheme", "スキームが1つに決まらない")
            for s in (sch or app_targets):
                cand("ios.scheme", s)
        if len(app_targets) == 1:
            value("ios.app_name", app_targets[0] + ".app", "アプリのターゲット名（PRODUCT_NAME が既定のとき）")
        bids = sorted(set(b.strip('"') for b in re.findall(r"PRODUCT_BUNDLE_IDENTIFIER = ([^;]+);", pbx)))
        bids_app = [b for b in bids if not re.search(r"(?i)tests?$", b)]
        if len(bids_app) == 1 and "$(" not in bids_app[0] and "${" not in bids_app[0]:
            value("ios.bundle_id", bids_app[0], "project.pbxproj の PRODUCT_BUNDLE_IDENTIFIER")
        else:
            ask("ios.bundle_id", "PRODUCT_BUNDLE_IDENTIFIER が1つに決まらない、または変数参照（xcconfig 等）")
            for b in bids_app:
                cand("ios.bundle_id", b)
        if cpath and "ios.scheme" in vals:
            scheme = vals["ios.scheme"]
            flag = "-workspace" if cpath.endswith(".xcworkspace") else "-project"
            value("command.build.ios",
                  f"xcodebuild {flag} {cpath} -scheme {scheme} -configuration Debug "
                  f"-destination 'generic/platform=iOS Simulator' build",
                  "Xcode のプロジェクトとスキーム")

# 実装担当の引き渡し前に通す簡易検証は、最も軽いビルドにする（Android があれば Android）
qc = vals.get("command.build.android") or vals.get("command.build.ios")
if qc:
    value("command.quick_check", qc, "ビルドコマンドのうち1つ")

# ---- アプリのコードのパス・テストの置き場所 -----------------------------------------
paths = [p + "/" for p in sorted(set(android_apps + kmp_mods +
         [p for p, ids in mod_plugins.items() if p and any(i.startswith(("com.android.", "org.jetbrains.kotlin.")) for i in ids)]))]
for x in xcodeprojs:
    d = os.path.dirname(x)
    paths.append((d + "/") if d else x + "/")
for f in ("build.gradle.kts", "build.gradle", "settings.gradle.kts", "settings.gradle", "libs.versions.toml", "gradle.properties"):
    if exists(f) or (f == "libs.versions.toml" and catalog):
        paths.append(f)
paths = list(dict.fromkeys(paths))
if paths:
    value("app_code.paths", "、".join(f"`{p}`" for p in paths), "Gradle のモジュール・Xcode プロジェクトのディレクトリ・ビルド設定")

tdirs = []
for p in sorted(mod_plugins):
    if not p:
        continue
    for t in ("src/commonTest", "src/test", "src/androidUnitTest", "src/jvmTest"):
        if exists(os.path.join(p, t)):
            tdirs.append(f"{p}/{t}/")
for x in xcodeprojs:
    d = os.path.dirname(x)
    for e in sorted(os.listdir(os.path.join(root, d) if d else root)):
        if e.endswith("Tests") and not e.endswith("UITests") and os.path.isdir(os.path.join(root, d, e)):
            tdirs.append(f"{d + '/' if d else ''}{e}/")
if tdirs:
    value("unit_test.dirs", "、".join(f"`{t}`" for t in tdirs), "テストのソースセット・テストのディレクトリ")

# ---- 端末の候補（その環境で見つかったもの。プロファイルは共有されるため、スキル側で確認に回す） --------------
if android_apps:
    sdk = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or os.path.expanduser("~/Library/Android/sdk")
    emu = os.path.join(sdk, "emulator", "emulator")
    emu = emu if os.path.exists(emu) else shutil.which("emulator")
    if emu:
        try:
            r = subprocess.run([emu, "-list-avds"], capture_output=True, text=True, timeout=30)
            for a in r.stdout.split():
                if re.fullmatch(r"[A-Za-z0-9_.\-]+", a):
                    cand("device.android", a)
        except (OSError, subprocess.SubprocessError):
            pass
if xcodeprojs and shutil.which("xcrun"):
    try:
        r = subprocess.run(["xcrun", "simctl", "list", "devices", "available", "-j"], capture_output=True, text=True, timeout=60)
        names = set()
        for rt, devs in json.loads(r.stdout or "{}").get("devices", {}).items():
            if "iOS" in rt:
                names |= {d["name"] for d in devs if d.get("name", "").startswith("iPhone")}
        for n in sorted(names):
            cand("device.ios", n)
    except (OSError, subprocess.SubprocessError, ValueError):
        pass

finish("OK", 0)
PY
