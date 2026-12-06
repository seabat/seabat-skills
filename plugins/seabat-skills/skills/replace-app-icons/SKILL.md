---
name: replace-app-icons
description: KMP / CMP プロジェクトの Android / iOS アプリアイコン・スプラッシュ・背景色を一括で差し替える。content_image・transparent_image・bg_color を受け取り、差し替え先はプロジェクトから自動検出して承認後に上書きする。Android・iOS 単独や React Native・Flutter は対象外。
disable-model-invocation: true
---

# アイコン差し替えスキル

KMP（Kotlin Multiplatform）/ CMP（Compose Multiplatform）プロジェクトの Android・iOS アプリアイコン、スプラッシュスクリーン、および関連する背景色を一括で差し替える。すべての出力は日本語で行う。

> **このスキルは開発者が明示的に実行する**もの（`/replace-app-icons`）。3つの入力パラメータと Android Studio での事前生成が必要なため、Claude が実装中に自動起動する類の作業ではない（frontmatter の `disable-model-invocation: true` で自動起動を止めている）。

## サポート範囲

| 種類 | サポート |
|---|---|
| KMP プロジェクト（Android アプリ ＋ iOS アプリ） | ✅ |
| CMP プロジェクト（Android アプリ ＋ iOS アプリ） | ✅ |
| Android 単独プロジェクト | ❌ |
| iOS 単独プロジェクト | ❌ |
| React Native・Flutter など KMP / CMP 以外のマルチプラットフォーム | ❌ |

サポート対象外のプロジェクトでは、ステップ 1 の判定で中断する。手順を読み替えて続行しないこと。Flutter や React Native、単独プロジェクトはアイコンの生成方法やスプラッシュの仕組み、ファイル構成がこの手順の前提と異なる。似た名前のファイルを上書きすると、表示が崩れたりビルドが通らなくなったりする。

**対象は差し替えだけ**: 画像と背景色を差し替える作業に限る。次のような**初回セットアップは完了している**前提で動作する。

- SplashScreen API の導入
- `AndroidManifest.xml` のテーマ設定
- `AppIcon.appiconset/Contents.json` の構造定義

未実施なら中断し、初回セットアップが先に必要であることを伝える。

## 前提：開発者が事前に行う作業

1. **コンテンツ画像**（1024×1024 PNG、背景あり）を用意
2. **背景透過画像**（1024×1024 PNG、背景透過）を用意
3. **背景カラーコード**（例: `#FBF2E9`）を用意
4. **Android Studio の Image Asset** でランチャーアイコンを生成
   - Icon type: `Launcher Icons (Adaptive and Legacy)`
   - Foreground Layer: 背景透過画像 / Background Layer: Color → 背景カラーコード
   - Options: Legacy Icon = No、Round Icon = No、Icon Format = PNG
   - Res Directory はアプリモジュールの既存の `res` があるソースセットに合わせる（例: `androidApp/src/main`、`composeApp/src/androidMain`）
   - 生成物: `<res>/mipmap-*/ic_launcher_foreground.png`

## 入力パラメータ

| パラメータ | 説明 | 例 |
|---|---|---|
| `content_image` | コンテンツ画像のパス（背景あり 1024×1024） | `~/Desktop/app_icon.png` |
| `transparent_image` | 背景透過画像のパス（1024×1024） | `~/Desktop/app_icon_transparent.png` |
| `bg_color` | 背景カラーコード（`#RRGGBB`） | `#FBF2E9` |

未指定のパラメータがあれば、実行前にユーザーに尋ねる（既定値は置かない）。

**呼び出し例:**

```
/replace-app-icons
content_image: ~/Desktop/app_icon.png
transparent_image: ~/Desktop/app_icon_transparent.png
bg_color: #FBF2E9
```

## 作業手順

### ステップ 0: 入力確認

1. `content_image`、`transparent_image` が実在するか `ls` で確認
2. 可能なら `sips -g pixelWidth -g pixelHeight <画像>` で 1024×1024 か確認（違えば警告し、続行するか尋ねる）
3. `bg_color` が `#RRGGBB` 形式か確認（`#` なしなら補完、大文字に正規化）
4. 不正な場合は中断してユーザーに確認

### ステップ 1: プロジェクト判定と差し替え対象の検出

プロジェクトルート（通常は `git rev-parse --show-toplevel`）を引数に、同梱スクリプトを実行する。スクリプトは読み取りのみで、ファイルは変更しない。

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/detect-targets.sh" <プロジェクトルート> [--old-color '#RRGGBB']
```

- **終了コード 2（`RESULT: UNSUPPORTED`）**: KMP / CMP プロジェクトではない。理由を表示して**中断する**
- **終了コード 0**: 以下の出力をもとにステップ 2 へ進む

**旧背景色の決まり方**: Image Asset は `ic_launcher_background.xml` を新しい色で上書きするため、作業ツリーの値は旧色として使えない。スクリプトは HEAD 時点の値を `OLD_COLOR` とし、作業ツリーの値を `CURRENT_COLOR` として別に出す。

`OLD_COLOR` が `bg_color` と同じなら、Image Asset の結果がすでにコミットされていて、旧色を特定できていない。この状態で進めると、旧色の使用箇所を 1 件も検出できない。次のどちらかの方法で旧色を決め、`--old-color` を付けて再実行する。

- ユーザーに尋ねる
- `[splash-bg]` / `[launch-bg]` に残っている色を候補として示し、ユーザーに確認する

| タグ | 意味 | 使う値 |
|---|---|---|
| `OLD_COLOR` | 旧背景色（HEAD 時点の `ic_launcher_background.xml`、または `--old-color`）。`[color]` の検索に使う | ― |
| `CURRENT_COLOR` | 作業ツリーの `ic_launcher_background.xml` の色 | ― |
| `IMAGE_ASSET` | Image Asset の実行状況（foreground が HEAD から変わっているか） | ― |
| `[launcher-bg]` | Android のランチャーアイコン背景色の XML | `bg_color` |
| `[splash-bg]` | Android SplashScreen の `windowSplashScreenBackground` | `bg_color` |
| `[foreground]` | Image Asset の生成物（このスキルでは変更しない）と HEAD からの変更有無 | ― |
| `[playstore]` | `ic_launcher-playstore.png`（存在する場合のみ） | `content_image` |
| `[appicon]` | iOS の `AppIcon.appiconset` 内画像。appearance なし → `content_image`、dark / tinted → `transparent_image` | 表示された役割 |
| `[launch-bg]` | iOS の `LaunchScreen.storyboard` 背景色 | `bg_color` |
| `[same-image]` | 旧アイコンとバイト単位で同一の画像（独自 imageset、スプラッシュ用 drawable など） | 表示された役割 |
| `[color]` / `[colorset]` | 旧背景色が書かれた箇所（Swift / Kotlin / XML / colorset など） | `bg_color` |

### ステップ 2: Android Studio Image Asset の完了確認

以下をユーザーに確認する（「はい」まで次に進まない）:

> Android Studio の Image Asset で `ic_launcher_foreground.png` の生成は完了していますか？
> （Icon type: Launcher Icons(Adaptive and Legacy)、Foreground: 背景透過画像、Background: bg_color、Legacy Icon: No、Round Icon: No、PNG形式）

確認後にスクリプトを再実行し、`IMAGE_ASSET` を確認する。更新日時は clone や checkout でも新しくなり、生成したかどうかの判断材料にならないため、HEAD からの変更有無で判定している。

- **`実行済み`**: 次へ進む
- **`未実行` / `一部のみ`**: 生成が終わっていないか、出力先（Res Directory）が違う可能性がある。中断してユーザーに再確認する。ただし Image Asset の結果をコミット済みの場合も `未実行` になるので、その旨をユーザーに確かめる
- **`不明`**（git 管理外）: `[foreground]` に表示される更新日時を参考にして、ユーザーに確認する
- **`CURRENT_COLOR`**: `bg_color` と違う場合は、Image Asset の Background に別の色を指定した可能性があるので、ユーザーに伝える（`[launcher-bg]` はステップ 6 で `bg_color` に書き換える）

### ステップ 3: 差し替え計画の提示と承認

検出結果を **差し替え計画** の表にまとめ、ユーザーの承認を得てから変更する。旧アイコンや旧色と値が一致するかどうかで推測した検出なので、テーマ色のように無関係な箇所も混ざる。画像は上書きすると元に戻しにくいため、承認の前にファイルを変更しない。

1. **アイコン・スプラッシュ系**（`[launcher-bg]` `[splash-bg]` `[playstore]` `[appicon]` `[launch-bg]` `[same-image]` と、それらに該当する `[color]`）は**差し替え対象**として提示する
2. それ以外の `[color]` / `[colorset]`（アプリのテーマ色定義、画面の背景色など）は**既定で変更しない**。旧背景色とたまたま同じ値なだけの可能性があるため、「変更しない（候補）」として列挙し、ユーザーが明示的に選んだものだけ対象に加える
   - 判断の目安: スプラッシュ・起動画面・タスクスイッチャー（`scenePhase` 等で表示するオーバーレイ）の背景に使われている色は対象、Material テーマのカラースキーム定義などは対象外
3. 計画の表は「ファイル / 変更内容（どの画像・どの色で上書きするか）/ 区分（対象・候補）」の列で示す
4. 対象が 1 件も見つからない区分（例: `[launch-bg]` がない）は「該当なし」と明記する

### ステップ 4: 色変換

`bg_color` を、書き換え先の表記に合わせた形式に変換する。

```bash
python3 -c "
c = '#RRGGBB'  # bg_color に置換
r = int(c[1:3], 16) / 255; g = int(c[3:5], 16) / 255; b = int(c[5:7], 16) / 255
print(f'r={r:.3f}, g={g:.3f}, b={b:.3f}')                                       # Swift / Kotlin の小数表記
print(f'red={r:.17f}'); print(f'green={g:.17f}'); print(f'blue={b:.17f}')  # storyboard 用高精度値
"
```

**表記の合わせ方**: 書き換える行の既存の表記（桁数・`#` / `0xFF` 接頭辞・大文字小文字）をそのまま保ち、値だけを置き換える。

| 既存の表記 | 書き換え後の例 |
|---|---|
| `#F5F5F5` | `#FBF2E9` |
| `Color(0xFFF5F5F5)` | `Color(0xFFFBF2E9)` |
| `Color(red: 1.000, ...)` | 小数 3 桁 |
| storyboard の `red="..."` | 高精度値（17 桁） |
| colorset | 既存の成分表記（`0xF8` か `0.973` か）に合わせる |

### ステップ 5: 画像の差し替え

承認された計画に従い、各ファイルを `cp` で**上書き**する（ファイル名は変えない）。

- `content_image` の役割のファイル → `content_image` をコピー
- `transparent_image` の役割のファイル → `transparent_image` をコピー

### ステップ 6: 色の差し替え

承認された計画に従い、各ファイルの該当行の色の値だけを Edit で書き換える。周辺の構造（属性・キー・他の行）は変更しない。

### ステップ 7: 検証

スクリプトを再実行し、以下を確認する（ステップ 1 で `--old-color` を使った場合は同じ指定で再実行する）。

- `CURRENT_COLOR` が `bg_color` になっている（`OLD_COLOR` は HEAD 時点の値なので、コミットするまで変わらない）
- 差し替えた画像のハッシュが入力画像と一致する（`shasum` で比較）
- 計画で「対象」とした箇所に旧背景色が残っていない（「候補」として残したものは除く）

## 完了報告

- ✅ 変更したファイルの一覧（画像 / 色）
- ⏭️ 候補として提示したが変更しなかった箇所
- ⚠️ 変更できなかったファイルがあれば理由とともに報告
- 開発者への次のアクション（Android Studio でのビルド確認、Xcode でのビルド確認。iOS はアイコンがキャッシュされるため、シミュレータ上のアプリ削除→再インストールで確認）

## 注意事項

- `mipmap-*/ic_launcher_foreground.png` は Android Studio で生成済みのため、このスキルでは変更しない
- スプラッシュ用 drawable の XML や `themes.xml` の構造は変更しない。色だけ更新する
- `AppIcon.appiconset/Contents.json` と各 imageset の `Contents.json` は変更しない（画像ファイル名を変えないため）
- 既存ファイルを削除しない。必ず上書きコピーする
- 同梱スクリプトは読み取り専用。検出漏れが疑われる場合は、ユーザーに追加の差し替え対象を尋ねる
