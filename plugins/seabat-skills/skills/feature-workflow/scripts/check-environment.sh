#!/usr/bin/env bash
# =============================================================================
# check-environment.sh
# feature-workflow の途中（テスト工程・差戻し）で初めて必要になる、このマシンの道具と端末がそろっているかを確かめる。
# feature-workflow の進行役が工程 0 で毎回実行する。読み取り専用（何も書き換えない。端末も起動しない）。
#
# 使い方: bash check-environment.sh   （リポジトリ内で実行する）
#
# 確かめるもの（プロファイル .claude/seabat-skills/profile.md の「プラットフォーム」節の行の分だけ）:
#   共通     git 2.44 以降（差戻しの修正を原因の commit に統合する autosquash に使う）
#   android  操作スキルが seabat-skills:operate-android-app なら android（Android CLI）・adb。標準端末の AVD があるか、
#            なければ同じモデル名の実機が接続中か（adb devices -l の状態が device のもの）
#   ios      操作スキルが seabat-skills:operate-ios-app なら xcodebuild・xcrun・maestro。標準端末のシミュレータがあるか
#   標準端末は、セルの中のバッククォートで囲んだ名前（なければセル全体）で探す。空欄なら確かめない
#   実機は adb サーバーの起動直後だと一覧に出るまで数秒かかるため、見つからないときだけ、上限つきで待って確かめ直す
#   （上限の秒数は環境変数 CHECK_ENV_ADB_WAIT。既定 12。adb サーバーが動いていなければ adb が起動する）
#
# 出力（1行1件）:
#   OK: <項目>
#   MISSING: <項目>\t<影響>\t<直し方>
#   NEEDS_MCP: <サーバー名>\t<ツール名の接頭辞>    MCP サーバーの登録はスクリプトから確かめられないため、進行役が確かめる
#   RESULT: READY | MISSING
#   ERROR: <理由>（終了コード 1。プロファイルがない・読めない）
# =============================================================================
set -uo pipefail

fail() { echo "ERROR: $1"; exit 1; }

root=$(git rev-parse --show-toplevel 2>/dev/null) || fail "git リポジトリの中で実行する"
cd "$root" || fail "リポジトリのルートに移動できない"

profile=.claude/seabat-skills/profile.md
[ -f "$profile" ] || fail "プロファイルを .claude/seabat-skills/profile.md に置く（/seabat-skills:sync-project-profile で作れる。旧パス .claude/seabat-skills-profile.md などにある場合は移す）"
command -v python3 >/dev/null 2>&1 || fail "python3 が見つからない"

# -I: カレントディレクトリやスクリプト位置のモジュールを読み込まない
exec python3 -I - "$profile" <<'PY'
import json
import os
import re
import shutil
import subprocess
import sys
import time

out, missing = [], False


def ok(item):
    out.append(f"OK: {item}")


def miss(item, effect, fix):
    global missing
    missing = True
    out.append(f"MISSING: {item}\t{effect}\t{fix}")


def run(cmd, timeout=60):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return r.stdout if r.returncode == 0 else None
    except (OSError, subprocess.SubprocessError):
        return None


# ---- プロファイルの「プラットフォーム」節の表を読む ------------------------------------
try:
    with open(sys.argv[1], encoding="utf-8") as f:
        text = re.sub(r"<!--.*?-->", "", f.read(), flags=re.S)
except (OSError, UnicodeDecodeError) as e:
    print(f"ERROR: プロファイルを読めない（{e}）")
    sys.exit(1)

rows, in_sec, header = [], False, None
for line in text.splitlines():
    if line.startswith("## "):
        in_sec = line[3:].strip() == "プラットフォーム"
        continue
    if not in_sec or not line.lstrip().startswith("|"):
        if in_sec and header and rows and not line.strip():
            break  # 最初の表だけを読む
        continue
    cells = [c.strip() for c in line.strip().strip("|").split("|")]
    if all(re.fullmatch(r":?-{3,}:?", c) for c in cells):
        continue
    if header is None:
        header = cells
        continue
    rows.append(dict(zip(header, cells)))


def name_in(cell):
    m = re.findall(r"`([^`]+)`", cell or "")
    if m:
        return m[0].strip()
    cell = (cell or "").strip()
    return "" if not cell or cell.startswith("<") else cell


def adb_model(name):
    # adb devices -l は、モデル名の英数字以外を1バイトずつ _ に置き換えて出す（Pixel 7a → Pixel_7a）
    return re.sub(rb"[^A-Za-z0-9]", b"_", name.encode()).decode()


def connected_device(name):
    """同じモデル名の実機が接続中か。見つからなければ上限まで待って確かめ直す"""
    if not shutil.which("adb"):
        return False
    try:
        limit = float(os.environ.get("CHECK_ENV_ADB_WAIT") or 12)
    except ValueError:
        limit = 12
    deadline = time.monotonic() + limit
    while True:
        for line in (run(["adb", "devices", "-l"], timeout=10) or "").splitlines():
            # 状態が device の行だけを見る（unauthorized・offline は使えない。シリアルは空白を含むことがある）
            m = re.search(r"\sdevice\s(?:.*\s)?model:(\S+)", line)
            if m and adb_model(m.group(1)) == adb_model(name):
                return True
        if time.monotonic() >= deadline:
            return False
        time.sleep(1)


# ---- 共通: git のバージョン ----------------------------------------------------------
v = run(["git", "--version"]) or ""
m = re.search(r"(\d+)\.(\d+)", v)
if m and (int(m.group(1)), int(m.group(2))) >= (2, 44):
    ok(f"git {m.group(1)}.{m.group(2)}")
else:
    miss("git 2.44 以降", "差戻しの修正を原因の commit に統合（autosquash）できない", "git を更新する（例: brew upgrade git）")

# ---- プラットフォームごと ------------------------------------------------------------
for row in rows:
    plat = name_in(row.get("プラットフォーム", "")).lower()
    skill = row.get("操作スキル", "")
    device = name_in(row.get("標準端末", ""))

    if plat == "android":
        sdk = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or os.path.expanduser("~/Library/Android/sdk")
        if "seabat-skills:operate-android-app" in skill:
            for cmd, fix in (("android", "Android CLI を入れて PATH に通す"),
                             ("adb", "Android SDK の platform-tools を入れて PATH に通す")):
                if shutil.which(cmd):
                    ok(f"android: {cmd}")
                else:
                    miss(f"android: {cmd}", "工程 6・7 で Android の端末を操作できない", fix)
        if device:
            emu = os.path.join(sdk, "emulator", "emulator")
            emu = emu if os.path.exists(emu) else shutil.which("emulator")
            avds = (run([emu, "-list-avds"]) or "").split() if emu else []
            if device in avds or connected_device(device):
                ok(f"android: 標準端末 {device}")
            else:
                miss(f"android: 標準端末 {device}", "工程 6・7 で Android の標準端末を使えない",
                     "エミュレータなら Android Studio の Device Manager で同名の AVD を作る。実機なら USB でつなぐか、同じ Wi-Fi でつないでワイヤレスデバッグをオンにし、端末でデバッグを許可する（または、プロファイルの標準端末を直す）")

    elif plat == "ios":
        if "seabat-skills:operate-ios-app" in skill:
            for cmd, fix in (("xcodebuild", "Xcode を入れる（xcode-select で選ぶ）"),
                             ("xcrun", "Xcode を入れる（xcode-select で選ぶ）"),
                             ("maestro", "Maestro CLI を入れる")):
                if shutil.which(cmd):
                    ok(f"ios: {cmd}")
                else:
                    miss(f"ios: {cmd}", "工程 6・7 で iOS の端末を操作できない", fix)
            out.append("NEEDS_MCP: maestro\tmcp__maestro__")
        if device:
            names = set()
            try:
                data = json.loads(run(["xcrun", "simctl", "list", "devices", "available", "-j"]) or "{}")
                for devs in data.get("devices", {}).values():
                    names |= {d.get("name", "") for d in devs}
            except ValueError:
                pass
            if device in names:
                ok(f"ios: 標準端末 {device}")
            else:
                miss(f"ios: 標準端末 {device}", "工程 6・7 で iOS の標準端末を起動できない",
                     "Xcode の Devices and Simulators で同名のシミュレータを作る（または、プロファイルの標準端末を直す）")

for line in out:
    print(line)
print("RESULT: " + ("MISSING" if missing else "READY"))
PY
