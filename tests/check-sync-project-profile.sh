#!/usr/bin/env bash
# =============================================================================
# check-sync-project-profile.sh
# sync-project-profile の同梱スクリプト（detect-project-profile.sh・diff-profile-sections.sh）の回帰を防ぐ検査。
# 一時ディレクトリにプロジェクトのフィクスチャを作り、出力の行と終了コードを確かめる。
# 通常のロケールと LC_ALL=C の両方で回す。
# リポジトリのルートで実行する: bash tests/check-sync-project-profile.sh
# =============================================================================
set -uo pipefail

DIR="$(pwd)/plugins/seabat-skills/skills/sync-project-profile/scripts"
DETECT="$DIR/detect-project-profile.sh"
DIFF="$DIR/diff-profile-sections.sh"
TEMPLATE="$(pwd)/plugins/seabat-skills/skills/feature-workflow/profile-template.md"
for f in "$DETECT" "$DIFF" "$TEMPLATE"; do [ -f "$f" ] || { echo "✘ $f が見つからない" >&2; exit 1; }; done

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
fails=0; total=0
# 端末の候補は環境に依存するため、Android の emulator は見つからないようにする（iOS の候補は確かめない）
export ANDROID_HOME="$WORK/no-sdk" ANDROID_SDK_ROOT="$WORK/no-sdk"

# 出力に、期待する行がすべて含まれ、含まれてはならない行がなく、終了コードが一致するかを確かめる
#   <名前> <期待の終了コード> <コマンド...> -- <期待の行>... [!<含まれてはならない行>]...
check() {
  local name=$1 want_rc=$2; shift 2
  local cmd=() out rc line ok=1 why=""
  while [ $# -gt 0 ] && [ "$1" != "--" ]; do cmd+=("$1"); shift; done
  shift
  out=$("${cmd[@]}" 2>&1); rc=$?
  total=$((total + 1))
  [ "$rc" -eq "$want_rc" ] || { ok=0; why="rc=$rc（期待 $want_rc）"; }
  for line in "$@"; do
    if [ "${line#!}" != "$line" ]; then
      printf '%s\n' "$out" | grep -qxF -- "${line#!}" && { ok=0; why="$why / 含まれてはならない: ${line#!}"; }
    else
      printf '%s\n' "$out" | grep -qxF -- "$line" || { ok=0; why="$why / ない: $line"; }
    fi
  done
  if [ $ok -eq 1 ]; then echo "✔ ${name}"; else
    echo "✘ ${name}: ${why}"; printf '  %s\n' "$out"; fails=$((fails + 1)); fi
}

T=$'\t'

new_repo() {  # <ディレクトリ名>
  rm -rf "${WORK:?}/$1"; mkdir -p "$WORK/$1"; cd "$WORK/$1" || exit 1
  git init -q -b main && git config user.email t@example.com && git config user.name t
  git commit -q --allow-empty -m init
}

# KMP（Android アプリ + 共有モジュール + iOS アプリ）
kmp_fixture() {
  new_repo kmp
  git branch develop
  cat > settings.gradle.kts <<'E'
rootProject.name = "x"
include(":androidApp")
include(":shared")
// include(":old")
E
  echo 'plugins { alias(libs.plugins.kotlinMultiplatform) apply false; id("org.jlleitschuh.gradle.ktlint") version "12" }' > build.gradle.kts
  mkdir -p gradle androidApp shared/src/commonTest iosApp/iosApp.xcodeproj/xcshareddata/xcschemes iosApp/iosAppTests .claude/rules old
  printf '[versions]\nk = "2"\n[plugins]\nkotlinMultiplatform = { id = "org.jetbrains.kotlin.multiplatform", version.ref = "k" }\nandroid-application = { id = "com.android.application", version = "8" }\n' > gradle/libs.versions.toml
  printf 'plugins { alias(libs.plugins.android.application) }\nandroid { defaultConfig { applicationId = "com.example.app" }\n  buildTypes { debug { applicationIdSuffix = ".debug" } } }\n' > androidApp/build.gradle.kts
  echo 'plugins { alias(libs.plugins.kotlinMultiplatform) }' > shared/build.gradle.kts
  echo 'plugins { id("com.android.application") }' > old/build.gradle.kts
  touch gradlew CLAUDE.md README.md iosApp/iosApp.xcodeproj/xcshareddata/xcschemes/iosApp.xcscheme
  cat > iosApp/iosApp.xcodeproj/project.pbxproj <<'E'
		A1 /* iosApp */ = {
			isa = PBXNativeTarget;
			name = iosApp;
			productType = "com.apple.product-type.application";
		};
				PRODUCT_BUNDLE_IDENTIFIER = com.example.app.ios;
				PRODUCT_BUNDLE_IDENTIFIER = com.example.app.iosTests;
E
}

run_all() {
  # ---- detect-project-profile.sh -------------------------------------------
  kmp_fixture
  check "KMP: 種類と主な値" 0 bash "$DETECT" . -- \
    "KIND: kmp" \
    "VALUE: branch.develop${T}develop${T}develop ブランチがある" \
    "VALUE: rules.index${T}CLAUDE.md${T}CLAUDE.md がある" \
    "VALUE: rules.dir${T}.claude/rules/${T}.claude/rules/ がある" \
    "VALUE: command.format${T}./gradlew ktlintFormat${T}整形のプラグイン（ktlint / spotless）" \
    "VALUE: command.unit_test${T}./gradlew allTests${T}Kotlin Multiplatform のモジュールがある" \
    "VALUE: android.module${T}androidApp${T}com.android.application を使うモジュール" \
    "VALUE: android.install${T}./gradlew :androidApp:installDebug${T}Android アプリのモジュール" \
    "VALUE: android.application_id${T}com.example.app.debug${T}androidApp の applicationId（debug の applicationIdSuffix を足した値）" \
    "VALUE: ios.container${T}-project iosApp/iosApp.xcodeproj${T}.xcodeproj がある" \
    "VALUE: ios.scheme${T}iosApp${T}共有スキーム（xcshareddata/xcschemes）" \
    "VALUE: ios.bundle_id${T}com.example.app.ios${T}project.pbxproj の PRODUCT_BUNDLE_IDENTIFIER" \
    "VALUE: command.quick_check${T}./gradlew :androidApp:assembleDebug${T}ビルドコマンドのうち1つ" \
    "VALUE: unit_test.dirs${T}\`shared/src/commonTest/\`、\`iosApp/iosAppTests/\`${T}テストのソースセット・テストのディレクトリ" \
    "VALUE: branch.prefix${T}feature/${T}gitflow.prefix.feature がなく、seabat-skills:create-feature-branch の既定" \
    "!VALUE: branch.default${T}main${T}既定ブランチらしい名前" \
    "!ASK: android.module${T}Android アプリのモジュールが複数ある" \
    "RESULT: OK"

  git config gitflow.branch.develop dev && git config gitflow.prefix.feature feat/
  check "gitflow の設定を優先する" 0 bash "$DETECT" . -- \
    "VALUE: branch.develop${T}dev${T}git config gitflow.branch.develop" \
    "VALUE: branch.prefix${T}feat/${T}git config gitflow.prefix.feature"

  echo 'include(":old")' >> settings.gradle.kts
  check "Android アプリが複数なら尋ねる" 0 bash "$DETECT" . -- \
    "ASK: android.module${T}Android アプリのモジュールが複数ある" \
    "CANDIDATE: android.module${T}androidApp" "CANDIDATE: android.module${T}old"

  kmp_fixture
  sed -i.bak 's/com.example.app.ios;/"$(BUNDLE_ID)";/' iosApp/iosApp.xcodeproj/project.pbxproj
  check "バンドル ID が変数参照なら尋ねる" 0 bash "$DETECT" . -- \
    "ASK: ios.bundle_id${T}PRODUCT_BUNDLE_IDENTIFIER が1つに決まらない、または変数参照（xcconfig 等）"

  new_repo android
  echo 'include(":app")' > settings.gradle
  mkdir -p app/src/test
  echo "apply plugin: 'com.android.application'" > app/build.gradle
  printf "android { defaultConfig { applicationId 'com.example.a' } }\n" >> app/build.gradle
  check "Android だけ（Groovy）" 0 bash "$DETECT" . -- \
    "KIND: android" \
    "VALUE: command.unit_test${T}gradle testDebugUnitTest${T}Android アプリのモジュールがある" \
    "VALUE: android.application_id${T}com.example.a${T}app の applicationId" \
    "ASK: command.format${T}整形のプラグイン（ktlint / spotless）が見つからない" \
    "VALUE: unit_test.dirs${T}\`app/src/test/\`${T}テストのソースセット・テストのディレクトリ"

  new_repo ios
  mkdir -p App.xcodeproj
  printf '\t\tisa = PBXNativeTarget;\n\t\tname = App;\n\t\tproductType = "com.apple.product-type.application";\n\t\tPRODUCT_BUNDLE_IDENTIFIER = com.example.i;\n' > App.xcodeproj/project.pbxproj
  check "iOS だけ（共有スキームなし）" 0 bash "$DETECT" . -- \
    "KIND: ios" \
    "VALUE: ios.scheme${T}App${T}共有スキームがなく、アプリのターゲット名（Xcode が自動で作るスキーム）" \
    "ASK: branch.develop${T}develop がない（既定のブランチ作成スキルは develop を起点にするため、作るか、自前のスキルにするかを決める）" \
    "VALUE: branch.default${T}main${T}既定ブランチらしい名前" \
    "!VALUE: branch.develop${T}main${T}develop がなく、既定ブランチらしい名前" \
    "!VALUE: command.unit_test${T}./gradlew allTests${T}Kotlin Multiplatform のモジュールがある"

  mkdir -p .claude && touch .claude/CLAUDE.md
  check ".claude/CLAUDE.md もルール索引にする" 0 bash "$DETECT" . -- \
    "VALUE: rules.index${T}.claude/CLAUDE.md${T}.claude/CLAUDE.md がある"

  new_repo flutter; touch pubspec.yaml
  check "Flutter は対象外" 2 bash "$DETECT" . -- "RESULT: UNSUPPORTED Flutter プロジェクト（pubspec.yaml がある）"
  new_repo empty
  check "何もなければ対象外" 2 bash "$DETECT" . -- \
    "RESULT: UNSUPPORTED Gradle の Android アプリ・KMP のモジュールも Xcode プロジェクトも見つからない"
  check "引数なし" 1 bash "$DETECT" --

  # ---- diff-profile-sections.sh --------------------------------------------
  cd "$WORK" || exit 1
  check "テンプレートどうしは差がない（プレースホルダーだけ）" 0 bash "$DIFF" "$TEMPLATE" "$TEMPLATE" -- \
    "PLACEHOLDER: 基本${T}言語" "PLACEHOLDER: レビュー${T}/code-review のレベル" "RESULT: DIFF" \
    "!MISSING_SECTION: README 更新のきっかけ"

  awk '/^## README 更新のきっかけ/{s=1} /^## 役割とスキル/{s=0} !s' "$TEMPLATE" | grep -v '^| 追加検証' > old.md
  check "消えた節と項目を出す" 0 bash "$DIFF" old.md "$TEMPLATE" -- \
    "MISSING_SECTION: README 更新のきっかけ" "MISSING_ITEM: コマンド${T}追加検証" \
    "!MISSING_SECTION: リグレッション > 影響範囲の求め方"

  # プレースホルダーを埋めた（`<…>` を空欄にした）プロファイルは差がない。インラインコードの中の `<起点>` は数えない
  sed -E '/^\|/ s/<[^|]*>//g' "$TEMPLATE" | sed -E 's/^(\| リグレッション \|[^|]*\|).*$/\1 `--base <起点>` |/' > filled.md
  check "埋めたプロファイルは SAME（インラインコードの <…> は数えない）" 0 bash "$DIFF" filled.md "$TEMPLATE" -- "RESULT: SAME"
  # `<未決定>` は UNDECIDED として出し、RESULT には数えない。ほかの `<…>` と並ぶ行は PLACEHOLDER にする
  sed -E 's/^(\| 整形 \|)[^|]*\|/\1 <未決定> |/; s/^(\| lint \|)[^|]*\|/\1 <未決定> <例> |/' filled.md > undecided.md
  check "<未決定> は UNDECIDED で、SAME のまま" 0 bash "$DIFF" undecided.md "$TEMPLATE" -- \
    "UNDECIDED: コマンド${T}整形" "PLACEHOLDER: コマンド${T}lint" "!UNDECIDED: コマンド${T}lint" "RESULT: DIFF"
  sed -E 's/^(\| 整形 \|)[^|]*\|/\1 <未決定> |/' filled.md > undecided2.md
  check "<未決定> だけなら SAME" 0 bash "$DIFF" undecided2.md "$TEMPLATE" -- \
    "UNDECIDED: コマンド${T}整形" "RESULT: SAME"
  check "引数が足りない" 1 bash "$DIFF" filled.md --
}

echo "== 通常のロケール"
run_all
echo "== LC_ALL=C"
LC_ALL=C run_all

echo "---"
if [ $fails -eq 0 ]; then echo "✔ $total 件すべて通過"; else echo "✘ $fails / $total 件が失敗"; exit 1; fi
