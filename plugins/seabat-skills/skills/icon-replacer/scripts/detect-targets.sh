#!/usr/bin/env bash
# =============================================================================
# detect-targets.sh
# KMP / CMP プロジェクトから、アプリアイコン・スプラッシュ・背景色の差し替え候補を検出する。
# ファイルは一切変更しない（読み取り専用）。
#
# 使い方: detect-targets.sh <プロジェクトルート>
#
# 終了コード:
#   0 = 検出完了
#   1 = 引数・環境エラー
#   2 = KMP / CMP プロジェクトではない（サポート対象外）
# =============================================================================
set -euo pipefail

if [ $# -ne 1 ] || [ ! -d "$1" ]; then
  echo "使い方: $(basename "$0") <プロジェクトルート>" >&2
  exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "✘ python3 が見つからない" >&2
  exit 1
fi

# -I: カレントディレクトリやスクリプト位置のモジュールを読み込まない
exec python3 -I - "$1" <<'PY'
import hashlib
import json
import os
import re
import subprocess
import sys
import time

root = os.path.abspath(sys.argv[1])

# ---------------------------------------------------------------------------
# 対象ファイルの列挙（git 管理下なら .gitignore を尊重し、build 成果物を除外する）
# ---------------------------------------------------------------------------
EXCLUDE_DIRS = {".git", "build", ".gradle", ".idea", ".kotlin", "Pods",
                "DerivedData", "node_modules", ".build", "xcuserdata"}

def list_files():
    try:
        out = subprocess.run(
            ["git", "-C", root, "ls-files", "--cached", "--others", "--exclude-standard", "-z"],
            check=True, capture_output=True).stdout.decode()
        files = [f for f in out.split("\0") if f]
        return [f for f in files if os.path.isfile(os.path.join(root, f))]
    except Exception:
        files = []
        for d, dirs, names in os.walk(root):
            dirs[:] = [x for x in dirs if x not in EXCLUDE_DIRS]
            for n in names:
                files.append(os.path.relpath(os.path.join(d, n), root))
        return files

files = list_files()

def read(rel):
    try:
        with open(os.path.join(root, rel), encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""

def mtime(rel):
    return time.strftime("%Y-%m-%d %H:%M", time.localtime(os.path.getmtime(os.path.join(root, rel))))

# ---------------------------------------------------------------------------
# 1. KMP / CMP 判定
# ---------------------------------------------------------------------------
print("== プロジェクト判定 ==")
build_files = [f for f in files if f.endswith((".gradle.kts", ".gradle", "libs.versions.toml"))]
build_text = "\n".join(read(f) for f in build_files)

has_kmp = bool(re.search(r'org\.jetbrains\.kotlin\.multiplatform|kotlin\(\s*"multiplatform"\s*\)', build_text))
has_cmp = "org.jetbrains.compose" in build_text
has_xcode = any(".xcodeproj/" in f for f in files)
has_android = any(f.endswith("AndroidManifest.xml") for f in files)
is_flutter = any(os.path.basename(f) == "pubspec.yaml" for f in files)
is_rn = any(os.path.basename(f) == "package.json" and '"react-native"' in read(f) for f in files)

print(f"Kotlin Multiplatform プラグイン: {'あり' if has_kmp else 'なし'}")
print(f"Compose Multiplatform プラグイン: {'あり' if has_cmp else 'なし'}")
print(f"Android（AndroidManifest.xml）: {'あり' if has_android else 'なし'}")
print(f"iOS（*.xcodeproj）: {'あり' if has_xcode else 'なし'}")

reasons = []
if is_flutter:
    reasons.append("Flutter プロジェクト（pubspec.yaml）")
if is_rn:
    reasons.append("React Native プロジェクト（package.json に react-native）")
if not has_kmp:
    reasons.append("Kotlin Multiplatform プラグインが見つからない")
if not has_android:
    reasons.append("Android アプリがない")
if not has_xcode:
    reasons.append("iOS の Xcode プロジェクトがない")

if reasons:
    print("RESULT: UNSUPPORTED")
    for r in reasons:
        print(f"  - {r}")
    sys.exit(2)
print(f"RESULT: {'CMP' if has_cmp else 'KMP'}")
print()

# ---------------------------------------------------------------------------
# 2. 現在の背景色（旧色）の取得
# ---------------------------------------------------------------------------
print("== 旧背景色 ==")
old_hex = None
bg_files = [f for f in files if os.path.basename(f) == "ic_launcher_background.xml"]
for f in bg_files:
    m = re.search(r'<color\s+name="ic_launcher_background">\s*#(?:[0-9A-Fa-f]{2})?([0-9A-Fa-f]{6})\s*<', read(f))
    if m:
        old_hex = m.group(1).upper()
        print(f"取得元: {f}")
        break

if old_hex:
    r, g, b = (int(old_hex[i:i + 2], 16) / 255 for i in (0, 2, 4))
    print(f"OLD_COLOR: #{old_hex}  (r={r:.3f}, g={g:.3f}, b={b:.3f})")
else:
    print("OLD_COLOR: 不明（ic_launcher_background.xml から読み取れない）")
print()

# ---------------------------------------------------------------------------
# 3. Android の標準対象
# ---------------------------------------------------------------------------
print("== Android 標準対象 ==")
for f in bg_files:
    print(f"[launcher-bg] {f}")
for f in files:
    if not f.endswith(".xml") or "/res/values" not in f:
        continue
    for i, line in enumerate(read(f).splitlines(), 1):
        if "windowSplashScreenBackground" in line:
            print(f"[splash-bg]   {f}:{i}: {line.strip()}")
fg = sorted(f for f in files if re.search(r"/mipmap-[a-z]+dpi(-v\d+)?/ic_launcher_foreground\.(png|webp)$", f))
for f in fg:
    print(f"[foreground]  {f}  (更新: {mtime(f)})")
if not fg:
    print("[foreground]  見つからない（Android Studio の Image Asset で生成が必要）")
for f in files:
    if os.path.basename(f) == "ic_launcher-playstore.png":
        print(f"[playstore]   {f}  → content_image")
print()

# ---------------------------------------------------------------------------
# 4. iOS の標準対象
# ---------------------------------------------------------------------------
print("== iOS 標準対象 ==")
# AppIcon 内の画像と役割（appearance なし = content_image、dark/tinted = transparent_image）
icon_roles = {}  # 相対パス -> 役割
for f in files:
    if not re.search(r"/AppIcon\.appiconset/Contents\.json$", f):
        continue
    d = os.path.dirname(f)
    try:
        images = json.loads(read(f)).get("images", [])
    except json.JSONDecodeError:
        print(f"[appicon]     {f}: Contents.json を解析できない")
        continue
    for img in images:
        name = img.get("filename")
        if not name:
            continue
        rel = os.path.join(d, name)
        appearance = ",".join(a.get("value", "") for a in img.get("appearances", [])) or "default"
        role = "content_image" if appearance == "default" else "transparent_image"
        # 同じファイルが複数の appearance で使われる場合は default を優先する
        if icon_roles.get(rel) != "content_image":
            icon_roles[rel] = role
        print(f"[appicon]     {rel}  ({appearance})  → {role}")

for f in files:
    if f.endswith("LaunchScreen.storyboard"):
        for i, line in enumerate(read(f).splitlines(), 1):
            if 'key="backgroundColor"' in line:
                print(f"[launch-bg]   {f}:{i}: {line.strip()}")
print()

# ---------------------------------------------------------------------------
# 5. 旧アイコンとバイト単位で同一の画像（独自の imageset・スプラッシュ用 drawable など）
# ---------------------------------------------------------------------------
print("== 旧アイコンと同一の画像 ==")

def sha1(rel):
    h = hashlib.sha1()
    with open(os.path.join(root, rel), "rb") as fp:
        for chunk in iter(lambda: fp.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

role_by_hash = {}
for rel, role in icon_roles.items():
    if os.path.isfile(os.path.join(root, rel)):
        role_by_hash.setdefault(sha1(rel), (role, rel))

found = False
for f in sorted(files):
    if not f.lower().endswith(".png") or f in icon_roles:
        continue
    hit = role_by_hash.get(sha1(f))
    if hit:
        found = True
        print(f"[same-image]  {f}  (= {hit[1]})  → {hit[0]}")
if not found:
    print("（なし）")
print()

# ---------------------------------------------------------------------------
# 6. 旧背景色が書かれた箇所（Swift / Kotlin / XML / storyboard / colorset など）
# ---------------------------------------------------------------------------
print("== 旧背景色の使用箇所 ==")
if not old_hex:
    print("（旧背景色が不明のためスキップ）")
    sys.exit(0)

TOL = 0.003
target = (r, g, b)
hex_re = re.compile(r"(?:#|0x(?:[0-9A-Fa-f]{2})?)" + old_hex + r"(?![0-9A-Fa-f])", re.IGNORECASE)
comp_re = {k: re.compile(k + r'\W{0,4}([01](?:\.\d+)?|\.\d+)', re.IGNORECASE) for k in ("red", "green", "blue")}

def near(a, b_):
    return abs(a - b_) <= TOL

def rgb_match(line):
    vals = []
    for k in ("red", "green", "blue"):
        m = comp_re[k].search(line)
        if not m:
            return False
        vals.append(float(m.group(1)))
    return all(near(v, t) for v, t in zip(vals, target))

TEXT_EXT = (".xml", ".swift", ".kt", ".storyboard", ".xib", ".plist", ".m", ".h")
found = False
for f in sorted(files):
    if f.endswith(TEXT_EXT):
        for i, line in enumerate(read(f).splitlines(), 1):
            if hex_re.search(line) or rgb_match(line):
                found = True
                print(f"[color]       {f}:{i}: {line.strip()[:160]}")
    elif f.endswith(".colorset/Contents.json"):
        # colorset は成分が別行・16進表記（"0xF8"）の場合もあるため JSON として比較する
        try:
            colors = json.loads(read(f)).get("colors", [])
        except json.JSONDecodeError:
            continue
        for c in colors:
            comp = c.get("color", {}).get("components", {})
            try:
                vals = []
                for k in ("red", "green", "blue"):
                    v = str(comp[k])
                    vals.append(int(v, 16) / 255 if v.lower().startswith("0x") else float(v))
            except (KeyError, ValueError):
                continue
            if all(near(v, t) for v, t in zip(vals, target)):
                found = True
                print(f"[colorset]    {f}")
                break
if not found:
    print("（なし）")
PY
