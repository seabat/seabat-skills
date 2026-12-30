#!/usr/bin/env bash
# =============================================================================
# check-workflow-environment.sh
# feature-workflow の check-environment.sh（工程 0 の環境の確認）の回帰を防ぐ検査。
# PATH を偽のコマンド（git・android・adb・xcodebuild・xcrun・maestro・emulator）だけにして、
# そろっている場合・足りない場合の出力を確かめる。通常のロケールと LC_ALL=C の両方で回す。
# リポジトリのルートで実行する: bash tests/check-workflow-environment.sh
# =============================================================================
set -uo pipefail

SCRIPT="$(pwd)/plugins/seabat-skills/skills/feature-workflow/scripts/check-environment.sh"
[ -f "$SCRIPT" ] || { echo "✘ $SCRIPT が見つからない" >&2; exit 1; }
REAL_GIT=$(command -v git); REAL_PY=$(command -v python3)

export CHECK_ENV_ADB_WAIT=0  # 実機を待つ上限。待つことを確かめるケースだけ延ばす

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
fails=0; total=0
T=$'\t'

# 偽のコマンドを置く。<名前>... を作る（git はバージョンだけ偽り、他は本物に渡す）
stubs() {
  rm -rf "$WORK/bin" "$WORK/sdk"; mkdir -p "$WORK/bin" "$WORK/sdk/emulator"
  ln -s "$REAL_PY" "$WORK/bin/python3"
  printf '#!/bin/bash\n[ "$1" = --version ] && { echo "git version ${FAKE_GIT:-2.50.0}"; exit 0; }\nexec "%s" "$@"\n' "$REAL_GIT" > "$WORK/bin/git"
  local c
  for c in "$@"; do
    case $c in
      emulator) printf '#!/bin/bash\necho Pixel_9\necho Tablet\n' > "$WORK/sdk/emulator/emulator"; chmod +x "$WORK/sdk/emulator/emulator" ;;
      xcrun) printf '#!/bin/bash\necho %s\n' "'{\"devices\":{\"com.apple.CoreSimulator.SimRuntime.iOS-26-0\":[{\"name\":\"iPhone 17\"}]}}'" > "$WORK/bin/xcrun" ;;
      *) printf '#!/bin/bash\nexit 0\n' > "$WORK/bin/$c" ;;
    esac
    [ -f "$WORK/bin/$c" ] && chmod +x "$WORK/bin/$c"
  done
  chmod +x "$WORK/bin/git"
}

profile() {  # <android の標準端末> <ios の標準端末>
  mkdir -p .claude/seabat-skills
  cat > .claude/seabat-skills/profile.md <<E
# p

## プラットフォーム

| プラットフォーム | 標準端末 | 物理端末 | 操作スキル | 操作レシピ |
|---|---|---|---|---|
| android | $1 | 非対応 | \`seabat-skills:operate-android-app\` | r.md |
| ios | $2 | 非対応 | \`seabat-skills:operate-ios-app\` | r.md |

- 失敗時スクリーンショットの保存先: x

| android | \`NotRead\` | | | |
E
}

check() {  # <名前> <期待の終了コード> -- <期待の行>... [!<含まれてはならない行>]...
  local name=$1 want_rc=$2 out rc line ok=1 why=""; shift 3
  out=$(PATH="$WORK/bin" ANDROID_HOME="$WORK/sdk" ANDROID_SDK_ROOT="$WORK/sdk" "$REAL_BASH" "$SCRIPT" 2>&1); rc=$?
  total=$((total + 1))
  [ "$rc" -eq "$want_rc" ] || { ok=0; why="rc=$rc（期待 $want_rc）"; }
  for line in "$@"; do
    if [ "${line#!}" != "$line" ]; then
      printf '%s\n' "$out" | grep -qxF -- "${line#!}" && { ok=0; why="$why / 含まれてはならない: ${line#!}"; }
    else
      printf '%s\n' "$out" | grep -qxF -- "$line" || { ok=0; why="$why / ない: $line"; }
    fi
  done
  if [ $ok -eq 1 ]; then echo "✔ ${name}"; else echo "✘ ${name}: ${why}"; printf '  %s\n' "$out"; fails=$((fails + 1)); fi
}
REAL_BASH=$(command -v bash)

# 偽の adb。呼ばれるたびに回数を記録し、<空を返す回数> を過ぎたら <端末の行> を返す
fake_adb() {  # <空を返す回数> <端末の行>
  rm -f "$WORK/adb-calls"
  printf '%s\n' "$2" > "$WORK/adb-line"
  cat > "$WORK/bin/adb" <<E
#!$REAL_BASH
echo x >> "$WORK/adb-calls"
n=0; while read -r _; do n=\$((n + 1)); done < "$WORK/adb-calls"
echo "List of devices attached"
[ \$n -gt $1 ] && echo "\$(< "$WORK/adb-line")"
exit 0
E
  chmod +x "$WORK/bin/adb"
}

run_all() {
  rm -rf "$WORK/r"; mkdir -p "$WORK/r"; cd "$WORK/r" || exit 1
  "$REAL_GIT" init -q

  stubs android adb emulator xcodebuild xcrun maestro
  check "プロファイルがない" 1 -- \
    "ERROR: プロファイルを .claude/seabat-skills/profile.md に置く（/seabat-skills:sync-project-profile で作れる。旧パス .claude/seabat-skills-profile.md などにある場合は移す）"

  profile '`Pixel_9` AVD' '`iPhone 17` シミュレータ'
  check "すべてそろっている" 0 -- \
    "OK: git 2.50" "OK: android: adb" "OK: android: 標準端末 Pixel_9" "OK: ios: maestro" "OK: ios: 標準端末 iPhone 17" \
    "NEEDS_MCP: maestro${T}mcp__maestro__" "RESULT: READY" "!OK: android: 標準端末 NotRead"

  stubs adb xcodebuild xcrun
  FAKE_GIT=2.39.5 check "道具と端末が足りない" 0 -- \
    "MISSING: git 2.44 以降${T}差戻しの修正を原因の commit に統合（autosquash）できない${T}git を更新する（例: brew upgrade git）" \
    "MISSING: android: android${T}工程 6・7 で Android の端末を操作できない${T}Android CLI を入れて PATH に通す" \
    "MISSING: android: 標準端末 Pixel_9${T}工程 6・7 で Android の標準端末を使えない${T}エミュレータなら Android Studio の Device Manager で同名の AVD を作る。実機なら USB でつなぐか、同じ Wi-Fi でつないでワイヤレスデバッグをオンにし、端末でデバッグを許可する（または、プロファイルの標準端末を直す）" \
    "MISSING: ios: maestro${T}工程 6・7 で iOS の端末を操作できない${T}Maestro CLI を入れる" \
    "OK: ios: 標準端末 iPhone 17" "RESULT: MISSING"

  stubs android adb emulator xcodebuild xcrun maestro
  profile 'Tablet' '`iPhone 99`'
  check "バッククォートなしの端末名・ないシミュレータ" 0 -- \
    "OK: android: 標準端末 Tablet" \
    "MISSING: ios: 標準端末 iPhone 99${T}工程 6・7 で iOS の標準端末を起動できない${T}Xcode の Devices and Simulators で同名のシミュレータを作る（または、プロファイルの標準端末を直す）"

  local d='product:lynx model:Pixel_7a device:lynx transport_id:1' no_device
  no_device="MISSING: android: 標準端末 Pixel 7a${T}工程 6・7 で Android の標準端末を使えない${T}エミュレータなら Android Studio の Device Manager で同名の AVD を作る。実機なら USB でつなぐか、同じ Wi-Fi でつないでワイヤレスデバッグをオンにし、端末でデバッグを許可する（または、プロファイルの標準端末を直す）"
  profile '`Pixel 7a` 実機（ワイヤレス接続）' '`iPhone 17`'
  fake_adb 0 "adb-X-Y (2)._adb-tls-connect._tcp device $d"
  check "実機が接続中" 0 -- "OK: android: 標準端末 Pixel 7a" "RESULT: READY"

  fake_adb 2 "X  device usb:1-1 $d"
  CHECK_ENV_ADB_WAIT=10 check "実機が遅れて一覧に出る" 0 -- "OK: android: 標準端末 Pixel 7a" "RESULT: READY"

  fake_adb 0 "X  unauthorized usb:1-1 $d"
  check "実機が unauthorized" 0 -- "$no_device" "RESULT: MISSING"
  fake_adb 0 "X  offline $d"
  check "実機が offline" 0 -- "$no_device" "RESULT: MISSING"
  fake_adb 0 "X  device product:p model:Pixel_7 device:Pixel_7a transport_id:1"
  check "別のモデルの実機だけが接続中" 0 -- "$no_device" "RESULT: MISSING"

  profile '`SM-A000X`' '`iPhone 17`'
  fake_adb 0 "X  device product:p model:SM_A000X device:p transport_id:1"
  check "モデル名の記号の違いを吸収する" 0 -- "OK: android: 標準端末 SM-A000X" "RESULT: READY"

  profile '`Pixel_9` AVD' '`iPhone 17`'
  fake_adb 99 ""
  check "AVD がある" 0 -- "OK: android: 標準端末 Pixel_9" "RESULT: READY"
  total=$((total + 1))
  if [ -e "$WORK/adb-calls" ]; then echo "✘ AVD があるのに adb を呼んだ"; fails=$((fails + 1)); else echo "✔ AVD があれば adb を呼ばない（待たない）"; fi

  profile '' '<標準端末>'
  sed -i.bak 's/operate-ios-app/my-ios-skill/' .claude/seabat-skills/profile.md
  check "標準端末が空欄・自前の操作スキルなら確かめない" 0 -- \
    "RESULT: READY" "!NEEDS_MCP: maestro${T}mcp__maestro__" "!OK: ios: maestro"
}

echo "== 通常のロケール"
run_all
echo "== LC_ALL=C"
LC_ALL=C run_all

echo "---"
if [ $fails -eq 0 ]; then echo "✔ $total 件すべて通過"; else echo "✘ $fails / $total 件が失敗"; exit 1; fi
