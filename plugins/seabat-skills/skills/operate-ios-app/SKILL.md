---
name: operate-ios-app
description: iOS アプリをシミュレータ / 実機で操作し、動作確認や実装後の結合テストを行う。Maestro MCP（`maestro mcp`）経由で UI 階層取得・タップ・テキスト入力・スワイプを行う。起動手順・画面遷移はプロジェクトの操作レシピ（プロファイルで指定）から読む。受け入れテスト・リグレッションテストのスキルから呼ばれるほか、「iOS でこの画面を確認して」のような依頼で起動する。
---

# レシピ（プロジェクト固有の情報）

アプリの起動手順・画面遷移・機能別の確認手順はプロジェクトの**操作レシピ**に書かれている。本スキルにはアプリに依存しない操作の基準だけを置く。

1. プロファイル `.claude/seabat-skills/profile.md`（なければ、端末の準備（起動手順）を求められたときは作業を始めずに止まり、「プロファイルを `.claude/seabat-skills/profile.md` に置いてください。`/seabat-skills:sync-project-profile` で作れます（旧パス `.claude/seabat-skills-profile.md` などにある場合は移してください）」と伝える。旧パスのファイルは読まない。すでに起動しているアプリの画面を操作するだけの依頼なら、止まらずに以下の操作基準で操作する）の「プラットフォーム」節の表から、`ios` の行の「操作レシピ」列のパスを読み、レシピを読む。
   標準端末・物理端末の可否も同じ行から読む（標準端末はプロファイルの値を使う）
2. 端末の決定 → ビルド・インストール → アプリ起動は、レシピの「起動手順」節に従う（端末の決定では下の「デバイス選択」の順序を守る）。
   呼び出し元から**ビルド・インストール済み**と伝えられても、端末の決定（UDID の確定を含む）は省かずに行う。
   省くのはビルド・インストールの段階だけで、そのあとアプリ起動へ進む
   （並列実行時に、他のプラットフォームのビルドと同時に動かさないため）
3. 画面の探し方・操作のクセは、レシピの「画面遷移マップ」「機能別確認レシピ」と、レシピに書かれた操作の注意を先に読んで従う
4. 機能を追加・改修して動作確認したら、変更点をレシピに反映する。反映してよいか（直接更新か、提案して承認を得るか）はプロファイルの「更新運用」節に従う
5. レシピがない場合（プロファイルの「操作レシピ」列がない・空欄・そのファイルがない）:
   - 端末の準備（起動手順）を求められたら、どれが足りないかと、レシピのひな形 `${CLAUDE_SKILL_DIR}/recipe-template.md` の場所を示して止まる。
     ひな形をコピーしてプロファイルの「操作レシピ」列にそのパスを書くよう案内する。どのファイルも変更しない
   - すでに起動しているアプリの画面を操作するだけの依頼なら、止まらずに以下の操作基準で操作する

# 前提

- Maestro MCP サーバーがこの Mac に登録されていること（`claude mcp add -s user maestro -- maestro mcp`。サーバー名は `maestro` を前提とする。seabat-skills の `docs/skills-and-agents.md` の前提を参照）
- `mcp__maestro__*` ツールが deferred（未ロード）の場合は、使う前に必ず `ToolSearch` で読み込む：
  `ToolSearch({query: "select:mcp__maestro__list_devices,mcp__maestro__inspect_screen,mcp__maestro__take_screenshot,mcp__maestro__run,mcp__maestro__cheat_sheet"})`

# ツール

## デバイス選択

どのシミュレータを使うかは、次の手順で**必ず既存の起動状況を確認してから**決める。いきなりプロファイルの標準端末を起動しない（後述の事故を防ぐため）。

1. `xcrun simctl list devices booted`（または `list_devices`）で**現在起動中の iOS シミュレータ**を確認する
2. **起動中の iOS シミュレータが1台だけ** → それを使う。新たに他のデバイスを起動しない
3. **起動中の iOS シミュレータが複数** → どれを操作対象にすべきかユーザーに確認する（ユーザーが実際に見ているウィンドウが分からないため、憶測で選ばない）。サブエージェントとして動いていてユーザーに質問できない場合は、ここで停止し候補一覧を「要確認」として呼び出し元に返す
4. **起動中の iOS シミュレータが0台** → プロファイルの**標準端末**（なければレシピの起動手順の端末）を `xcrun simctl boot "<device name>"` で起動する
5. 対象が決まったら `device_id`（UDID）を確定し、以降の `inspect_screen` / `take_screenshot` / `run` はすべてこの `device_id` を渡す

**重要**：`xcrun simctl` や Maestro のコマンドはシミュレータの GUI ウィンドウ（Simulator.app）を開かなくても実行できてしまう（CoreSimulator デーモンに直接指示するため）。**ユーザーが操作の様子を目で追えるように、対象デバイスを確定した後に必ず以下を実行し、Simulator.app のウィンドウを表示・前面化すること。**

```bash
open -a Simulator
# Simulator.app が「最後に使った別のデバイス」をデフォルトで開いてしまうことがあるため、
# 必ず対象デバイスのウィンドウを明示的に前面化する（見た目上どれが対象か分からなくなるのを防ぐ）
osascript -e 'tell application "Simulator" to activate' \
  -e 'tell application "System Events" to tell process "Simulator" to perform action "AXRaise" of (first window whose name contains "<device name>")'
```

⚠️ **既知の事故**: `open -a Simulator` を対象デバイス確定前に実行すると、Simulator.app が独自の「前回使ったデバイス」をデフォルトで起動し、意図したデバイスが落ちてしまうことがある（実際に発生した事例：対象の機種を操作中に `open -a Simulator` を実行したら、前回使った別の機種が起動し、対象が停止した）。**必ず手順1〜4でデバイスを確定・起動してから `open -a Simulator` を実行する**こと。

## UI 階層取得
`inspect_screen` は、現在の画面の UI 階層をコンパクトな JSON で返す。トップレベルは `ui_schema`（このプラットフォームでの略語定義とデフォルト値）と `elements`（`c` で子要素をネストしたツリー）の2キー。

要素のキーは省略形で表される：
- `b` = bounds
- `txt` = text
- `rid` = resource-id
- `a11y` = accessibilityText / content-desc
- `hint` = hintText
- `cls` = class
- `val` = value
- `scroll` = scrollable

`clickable` / `checked` / `focused` / `selected` / `enabled` などの真偽値フラグは、`ui_schema.defaults` に対して非デフォルトの場合のみ出力される。サイズ0の要素や空のコンテナは除外される。

**重要**：
- 上記の省略キー（`a11y` など）はそのまま Maestro のセレクタキーとして使えない。`tapOn` などのセレクタでは `a11y` の値を `text:` として指定する（`accessibilityText` をそのまま `text:` の値として使う）
- `txt` の値は**必ずこの出力から逐語コピー**すること。スクリーンショットを見て文字起こししない（例：ハート型アイコンを見て「お気に入り」ボタンだと決め打ちするのは、実際のテキストと異なる典型的な幻覚パターン）
- Android アプリの動作確認と同様に、画面が変化したら都度 `inspect_screen` を呼び直すこと

**トークン節約**：
- `inspect_screen` の abbreviated JSON は Maestro CLI の `hierarchy` コマンドの生出力より簡潔なので、
  MCP ツールが正常に動作する場合はこちらを優先する
- `mcp__maestro__*` が疎通しない場合のフォールバックとして CLI（`maestro --device <id> hierarchy --compact`）
  を使うが、Android の `layout --diff` に相当する差分モードが無いため、**特定の要素を探すだけの場合は
  出力を `| grep -i "<キーワード>"` で絞り込んでから読むこと**。フルダンプを毎回そのまま読み込むのは避ける
- 結果確認が不要な連続操作（タップ→入力→キーボードを閉じる、等）は、可能な限り1つの Maestro フロー
  YAML にまとめて1回の `run`（または CLI `maestro test`）呼び出しで実行し、都度の Bash 呼び出しを減らす

## スクリーンショット
`take_screenshot` は現在のデバイス画面の画像を返す。WebView や画像の内容を目視確認したい場合、または `inspect_screen` だけでは要素が特定できない場合の補助手段として使う。

**画像1枚あたりのトークンコストは高いため、`inspect_screen` だけでは判断できない場合に限って使用し、単なる
動作確認の記録目的では多用しないこと**（デグレテスト等で FAIL の証跡として保存する場合を除く）。

## 操作の実行
`run` は Maestro のコマンドを実行する。`yaml`（インライン文字列）・`files`（YAMLファイルのパス配列）・`dir`（フォルダ）のいずれか1つを指定する。

**探索・デバッグ目的では `yaml` によるインライン1コマンドが推奨**：

```json
{ "device_id": "...", "yaml": "- tapOn: \"<表示文字列>\"" }
```

複数ステップをまとめた完全なフローを一度に渡すことも可能。`env` で環境変数を注入できる。構文はこの呼び出し内で検証される。

代表的なコマンド（詳細な構文は `cheat_sheet` を参照）：
- `tapOn: "<text>"` — テキスト（表示文字列 or アクセシビリティラベル）に一致する要素をタップ
- `tapOn: { point: "50%,50%" }` — 座標（絶対値 or 相対%）でタップ。テキストを持たない要素へのフォールバック
- `inputText: "<text>"` — フォーカス中のフィールドにテキスト入力
- `scroll` / `swipe` — スクロール・スワイプ
- `back` — 戻る操作
- `launchApp` — アプリ起動（`appId` はフローの1行目で宣言する）

`text:` セレクタは**完全一致の正規表現（IGNORE_CASE）**であり、部分一致しない。長い文字列の一部だけを渡すと一致しないため、`inspect_screen` で得た文字列全体を使うか、`"〇〇.*"` のような正規表現でアンカーすること。

## コマンド構文リファレンス
未知のコマンド・必須引数・ネストしたプロパティ・条件分岐・複数画面のフローを書く前に `cheat_sheet` を呼び出して構文を確認する。

# 操作の進め方

Android 版（`seabat-skills:operate-android-app`）と同じ考え方で、次のループを繰り返す：

```
inspect_screen（今の画面を見る）→ 判断する → run（1手だけ実行する）→ inspect_screen（結果を確認する）→ ...
```

事前に固定の `.yaml` フローファイルを用意する必要はない。レシピには画面遷移や確認手順を口語で記載してあるので、それをもとに毎回その場で `inspect_screen` の結果から次の1手（`run` に渡す inline YAML）を組み立てること。機種やレイアウトが変わっても、都度その場の階層を見て判断すれば対応できる。

# 操作ルール

1. テキスト入力の前に、対象フィールドが `focused` になっているか `inspect_screen` で確認する
2. `scroll` が可能な要素（`scroll` 属性を持つ要素）配下に目的の要素が見当たらない場合は、スクロールしてから再度 `inspect_screen` する
3. コンテンツの読み込みに時間がかかる場合がある。操作直後に情報が不足していたら、数秒待ってから `inspect_screen` をやり直す
4. `text:` セレクタは完全一致・正規表現である点に注意し、`inspect_screen` の `txt`/`a11y` を逐語コピーして使う
