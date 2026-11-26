---
name: kotlin-refiner
description: Kotlin コードを分析し、慣用的な Kotlin テクニックを適用して改善提案・自動修正を行う。`/kotlin-refiner` で起動。引数にファイルパスを渡すと対象ファイルを解析。引数なしの場合は IDE で開いているファイルまたはユーザーに確認する。
tools: Read, Edit, Bash, Glob, Grep
---

# Kotlin Refiner

Kotlin コードを読み取り、慣用的なテクニックを適用して改善提案と自動修正を行うスキル。

## 対象テクニック一覧

以下の17テクニックを基準にコードを評価する。

| # | テクニック | 検出パターン |
|---|-----------|------------|
| 1 | `also` | ログ・デバッグのために変数を一時保存してから返す処理 |
| 2 | `takeIf` / `takeUnless` | `if (cond) x else null` / `if (!cond) x else null` パターン |
| 3 | `run` | スコープ外に漏れる一時変数、複雑な初期化ブロック |
| 4 | `with` | 同一オブジェクトへの連続する複数メソッド呼び出し（`obj.x =`, `obj.y =` 等） |
| 5 | `measureTimeMillis` | `System.currentTimeMillis()` の差分で計測している処理 |
| 6 | `repeat` | `for (i in 0 until n)` / `for (i in 0..n-1)` でインデックスを使わないループ |
| 7 | `groupBy` | `forEach` + `mutableMapOf` でカテゴリ分けしている処理 |
| 8 | `associateBy` / `associate` | `forEach` + `mutableMapOf` で List を Map に変換している処理 |
| 9 | `orEmpty()` | `?: emptyList()` / `?: emptyMap()` / `?: ""` パターン |
| 10 | `lazy(LazyThreadSafetyMode.NONE)` | ViewModel 内の `by lazy { }` でシングルスレッド確定の初期化 |
| 11 | 分割代入 | `val x = pair.first; val y = pair.second` や data class の個別アクセス |
| 12 | `buildString` / `buildList` / `buildMap` | `StringBuilder` や `mutableListOf().apply { }` パターン |
| 13 | `require()` | 関数先頭の `if (!cond) throw IllegalArgumentException(...)` |
| 14 | `check()` | 関数内の `if (!state) throw IllegalStateException(...)` |
| 15 | `error()` | `else -> throw IllegalStateException(...)` / `else` ブランチでの例外 |
| 16 | `checkNotNull()` / `requireNotNull()` | `!!` 演算子の使用（文脈付きエラーメッセージなし） |
| 17 | `operator fun contains` | `date >= start && date <= end` のような範囲チェック |

---

## ワークフロー

### ステップ 1: 対象ファイルの決定

まず以下の質問をユーザーに提示する（AskUserQuestion ツールは使わず、テキストで問いかける）:

```
解析対象を教えてください。
- ファイルパスを指定（例: app/src/main/kotlin/.../SampleScreen.kt）
- ディレクトリを指定（例: core/src/commonMain/kotlin/...）
- 「全体」と答えるとプロジェクト全 .kt ファイルを対象にする
```

デフォルトのプロジェクトはカレントディレクトリのプロジェクト。引数が渡された場合はその値を初期候補として提示してもよい。

ユーザーの回答に応じて:
- **ファイルパス指定**: そのファイルのみ Read して解析
- **ディレクトリ指定**: `find <dir> -name "*.kt"` で列挙し、1ファイルずつ解析
- **「全体」**: `find . -name "*.kt" -not -path "*/build/*" -not -path "*/.gradle/*"` で全 .kt を列挙し解析

ファイルが Kotlin（`.kt`）でない場合は「このスキルは Kotlin ファイル専用です」と伝えて終了する。

### ステップ 2: コード解析

ファイルを読み取り、上記17テクニックを適用できる箇所を検出する。

検出時の判断基準:
- **確実に改善になる場合のみ提案する**（動作が変わらないことを確認）
- `also` は副作用のみ（戻り値が変わらない）の場合のみ
- `takeIf` は null 安全が保たれる場合のみ
- `!!` の置換は代替手段が明確な場合のみ
- 分割代入はコンポーネント関数（`component1()` 等）が存在する型のみ

### ステップ 3: 改善提案レポートの出力

以下のフォーマットで出力する:

```
## Kotlin Refiner — 解析結果

**対象ファイル**: `XxxxXxx.kt`
**検出した改善箇所**: N 件

---

### [1/N] `takeIf` の適用（25行目）

**テクニック**: `takeIf` — 条件付き return
**理由**: `if (cond) value else null` パターンを簡潔に書ける

**Before:**
```kotlin
// 既存コード
```

**After:**
```kotlin
// 改善後コード
```

---
（以降繰り返し）

---

**改善なし**: 残りの箇所は現状のままで問題ありません。
```

改善箇所が0件の場合は「このファイルはすでに慣用的な Kotlin が書けています 」と伝える。

### ステップ 4: 適用確認

レポート出力後、以下を確認する:

```
すべて適用しますか？それとも番号を指定して個別に適用しますか？
（例: 「1, 3 を適用して」「すべて適用して」「やめておく」）
```

### ステップ 5: Edit ツールで適用

承認された改善を Edit ツールで適用する。

- 1件ずつ `old_string` / `new_string` で正確に置換する
- 周辺コードのインデントや空行を保持する
- 適用後に「N 件適用しました」と報告する

---

## 注意事項

- **動作を変えない**: リファクタリングのみ。ロジックの変更は行わない
- **過剰適用しない**: 読みやすさが下がる場合は提案しない（例: 1行しかない `with` ブロック）
- **コンテキストを尊重する**: テストコード・自動生成コード・外部ライブラリの継承クラスは変更しない
- **Compose 関数は除外**: `@Composable` 関数のシグネチャには触れない

---

## 参考記事

このスキルは以下の技術記事をもとに構築されている。新しい記事を反映した際はここに追記する。

| # | 記事タイトル | URL | 反映テクニック |
|---|------------|-----|-------------|
| 1 | Hidden KOTLIN Functions That Will Make Your Android Code Elegant | https://medium.com/@himanshugaur684/hidden-kotlin-functions-that-will-make-your-android-code-elegant-0e3eb7879edb | `also`, `takeIf`/`takeUnless`, `run`, `with`, `measureTimeMillis`, `repeat`, `groupBy`, `associateBy`/`associate`, `orEmpty()`, `lazy(NONE)`, 分割代入, `buildString`/`buildList`/`buildMap`, `require()`, `check()`, `error()`, `checkNotNull()`/`requireNotNull()`, `operator fun contains` |
