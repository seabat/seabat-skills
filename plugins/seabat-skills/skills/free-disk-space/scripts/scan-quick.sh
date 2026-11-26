#!/usr/bin/env bash
# =============================================================================
# scan-quick.sh
# 簡易モードの削除候補 A〜U の容量と「使用中のもの」を集計して表示する。読み取り専用（何も削除しない）。
#
#   使い方: "${CLAUDE_SKILL_DIR}/scripts/scan-quick.sh" <リポジトリ置き場>
#     <リポジトリ置き場>: git リポジトリ群の親ディレクトリ（必須。例: ~/src）
#       環境によって異なるため既定値は持たない。未指定ならこのスクリプトは使い方を表示して終了する。
#
# 出力の「削除コマンド」はあくまで候補。実行前に「使用中」セクションと突き合わせて残す版を決めること。
# =============================================================================
set -uo pipefail

if [ $# -lt 1 ]; then
  echo "使い方: scan-quick.sh <リポジトリ置き場>" >&2
  echo "  <リポジトリ置き場>: git リポジトリ群の親ディレクトリ（例: ~/src）" >&2
  exit 2
fi
REPO_ROOT="$1"
SDK="$HOME/Library/Android/sdk"

size() { [ -e "$1" ] && du -sh "$1" 2>/dev/null | cut -f1 || echo "-"; }
fmt_kb() { if [ "$1" -ge 1048576 ]; then awk -v k="$1" 'BEGIN{printf "%.1fG", k/1048576}'; else echo "$(($1 / 1024))M"; fi; }

echo "=================================================================="
echo " ディスク空き容量"
echo "=================================================================="
df -h / | awk 'NR==2{print "  空き: "$4"（全体 "$2"）"}'

echo ""
echo "=================================================================="
echo " 使用中のもの（これらは削除対象から外す）"
echo "=================================================================="

echo "-- Gradle（各リポジトリの wrapper 指定）"
find "$REPO_ROOT" -maxdepth 5 -path '*/gradle/wrapper/gradle-wrapper.properties' -not -path '*/build/*' 2>/dev/null \
  | while read -r f; do v=$(grep -oE 'gradle-[0-9.]+' "$f" | head -1); echo "  $v  ← ${f%/gradle/wrapper/*}"; done | sort -u

echo "-- 稼働中の Gradle デーモン"
ps -axo command | grep -oE 'GradleDaemon [0-9.]+' | sort -u | sed 's/^/  /' || true

echo "-- NDK（ビルドスクリプトの指定）"
# build / target 等の成果物ディレクトリは grep が極端に遅くなるため除外する
find "$REPO_ROOT" -maxdepth 8 \( -name build -o -name .build -o -name target -o -name node_modules -o -name .gradle -o -name .git \) -prune \
  -o -type f \( -name '*.gradle.kts' -o -name '*.gradle' -o -name '*.sh' \) -print0 2>/dev/null \
  | xargs -0 grep -hoE 'ndkVersion *= *"[0-9.]+"|NDK_VERSION="[0-9.]+"' 2>/dev/null \
  | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | sort -u | sed 's/^/  /'

echo "-- Kotlin（各リポジトリの libs.versions.toml）"
find "$REPO_ROOT" -maxdepth 4 -name libs.versions.toml -path '*/gradle/*' 2>/dev/null \
  | while read -r f; do v=$(grep -E '^kotlin *=' "$f" | grep -oE '[0-9][0-9.]*'); [ -n "$v" ] && echo "  $v  ← ${f%/gradle/*}"; done | sort -u

echo "-- AVD が使う system-images"
grep -h 'image.sysdir.1' "$HOME"/.android/avd/*.avd/config.ini 2>/dev/null | sed 's/image.sysdir.1=/  /'

echo "-- Android Studio（インストール版）"
for a in /Applications/Android\ Studio*.app; do
  [ -d "$a" ] && echo "  $(basename "$a"): $(defaults read "$a/Contents/Info.plist" CFBundleShortVersionString 2>/dev/null)"
done

echo "-- 実行中のプロセス（いれば該当候補の削除を待つ）"
# 引数文字列ではなく実行ファイル名で判定する（-f だと無関係なシェルのコマンド行まで拾うため）
# 実行ファイルのパスは空白を含む（/Applications/Android Studio.app/...）ので、$2 ではなく行全体で照合する
procs=$(ps -axo pid=,comm= | awk '$0 ~ /(xcodebuild|qemu-system-[a-z0-9_]+|Contents\/MacOS\/studio)$/ {print "  "$0}')
echo "${procs:-  なし}"

echo "-- ~/Downloads で使用中のもの（いれば U の削除を待つ）"
# ダウンロード途中のファイルと、~/Downloads から開いてマウント中のディスクイメージ
busy=$( { find "$HOME/Downloads" -maxdepth 2 \( -name '*.crdownload' -o -name '*.download' \) 2>/dev/null | sed 's/^/  ダウンロード中: /'
          hdiutil info 2>/dev/null | grep -E '^image-path' | grep -F "$HOME/Downloads/" | sed 's/^image-path *: */  マウント中: /'; } )
echo "${busy:-  なし}"

echo ""
echo "=================================================================="
echo " 削除候補 A〜U"
echo "=================================================================="
printf "%-3s %-8s %s\n" "#" "容量" "対象"

c() { printf "%-3s %-8s %s\n" "$1" "$2" "$3"; }

c A "$(size "$HOME/Library/Developer/Xcode/DerivedData")" "Xcode の DerivedData"
# B: アプリが ~/Library/Caches 配下に置くキャッシュを動的に列挙する（1GB 超のみ）。
#    アプリ名は環境ごとに異なるため直書きせず、サイズの大きい順に拾う。
#    個別項目として扱う E（SwiftPM）と P（Android Studio）はここから除外する。
du -sk "$HOME/Library/Caches"/* 2>/dev/null | sort -rn \
  | while read -r k p; do
      case "$(basename "$p")" in org.swift.swiftpm | Google) continue ;; esac
      [ "${k:-0}" -ge 1048576 ] && c B "$(fmt_kb "$k")" "アプリ別キャッシュ: $(basename "$p")"
    done
for d in "$HOME/Library/Developer/Xcode/iOS DeviceSupport"/*; do [ -d "$d" ] && c C "$(size "$d")" "DeviceSupport: $(basename "$d")"; done
for d in "$HOME"/.gradle/caches/[0-9]* "$HOME"/.gradle/wrapper/dists/gradle-*; do [ -d "$d" ] && c D "$(size "$d")" "Gradle: ${d#"$HOME"/}"; done
c E "$(size "$HOME/Library/Caches/org.swift.swiftpm")" "SwiftPM キャッシュ"
for d in "$SDK"/system-images/*/*; do [ -d "$d" ] && c F "$(size "$d")" "system-image: ${d#"$SDK"/system-images/}"; done
for d in "$SDK"/ndk/*; do [ -d "$d" ] && c G "$(size "$d")" "NDK: $(basename "$d")"; done
for d in "$HOME/Library/Application Support/Google"/AndroidStudio*; do [ -d "$d" ] && c H "$(size "$d")" "Studio 設定: $(basename "$d")"; done
c I "$(size "$HOME/Library/Developer/XCTestDevices")" "XCTestDevices（テスト用シミュレータ複製の残骸）"
for f in "$HOME"/java_error_in_*.hprof "$HOME"/*.hprof; do [ -f "$f" ] && c J "$(size "$f")" "ヒープダンプ: $(basename "$f")"; done
for d in "$HOME"/.konan/kotlin-native-prebuilt-*; do [ -d "$d" ] && c K "$(size "$d")" "Kotlin/Native: $(basename "$d")"; done
for r in $(find "$REPO_ROOT" -maxdepth 3 -name .git -type d 2>/dev/null); do
  repo="${r%/.git}"; n=$(git -C "$repo" worktree list 2>/dev/null | grep -c prunable)
  [ "$n" -gt 0 ] && c L "-" "期限切れ worktree ${n} 件: $repo"
done
command -v brew >/dev/null && c M "$(brew cleanup -n 2>/dev/null | grep -oE 'approximately [0-9.]+[KMG]B' | awk '{print $2}' | grep . || echo 0)" "Homebrew の古いファイル（brew cleanup）"
for d in "$REPO_ROOT"/*/*/target "$REPO_ROOT"/*/target; do [ -d "$d" ] && c N "$(size "$d")" "Rust target: ${d#"$REPO_ROOT"/}"; done
c O "$(size "$HOME/.cache/uv")" "uv キャッシュ（uv cache prune）"
for d in "$HOME/Library/Caches/Google"/AndroidStudio*; do [ -d "$d" ] && c P "$(size "$d")" "Studio キャッシュ: $(basename "$d")"; done
for d in "$HOME"/.rustup/toolchains/*; do [ -d "$d" ] && c Q "$(size "$d")" "Rust toolchain: $(basename "$d")"; done
find "$REPO_ROOT" -maxdepth 6 -type d \( -name build -o -name .build \) -prune -not -path '*/node_modules/*' -print 2>/dev/null \
  | while read -r d; do k=$(du -sk "$d" 2>/dev/null | cut -f1); [ "${k:-0}" -ge 1048576 ] && c R "$(size "$d")" "ビルド成果物: ${d#"$REPO_ROOT"/}"; done
c S "$(size "$HOME/Library/Logs/Google")" "Android Studio のログ"
# ゴミ箱はフルディスクアクセスのないシェルからは読めない（Operation not permitted）ので、その場合は「読めない」と出す
if du -sk "$HOME/.Trash" >/dev/null 2>&1; then c T "$(size "$HOME/.Trash")" "ゴミ箱（~/.Trash）"; else c T "読めない" "ゴミ箱（~/.Trash、容量は Finder で確認）"; fi
c U "$(size "$HOME/Downloads")" "ダウンロード（~/Downloads）"
# ダウンロードは中身をまるごと消すので、何が消えるか分かるよう大きいもの上位 10 件も出す
find "$HOME/Downloads" -mindepth 1 -maxdepth 1 -not -name .DS_Store -not -name .localized -exec du -sk {} + 2>/dev/null \
  | sort -rn | head -10 | while read -r k p; do printf "%-3s %-8s %s\n" "" "$(fmt_kb "$k")" "  └ ${p#"$HOME"/}"; done
