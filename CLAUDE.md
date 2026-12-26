# seabat-skills

生成AIエージェント向けのスキルを配置するリポジトリ。
Claude Code には**プラグイン**としてインストールする（marketplace = `seabat` / plugin = `seabat-skills`）。

## 構成

リポジトリ直下がマーケットプレース、プラグイン本体は `plugins/seabat-skills/` 配下。

- `.claude-plugin/marketplace.json` — マーケットプレース定義（`source: "./plugins/seabat-skills"`）
- `plugins/seabat-skills/.claude-plugin/plugin.json` — プラグイン定義（name / description / version / author）
- `plugins/seabat-skills/skills/<skill-name>/SKILL.md` — スキル本体
- `plugins/seabat-skills/agents/<agent-name>.md` — サブエージェント（`skills/` と同列に置く）

## スキル追加・修正の手順

1. `plugins/seabat-skills/skills/<skill-name>/SKILL.md` を作る（エージェントは `plugins/seabat-skills/agents/<agent-name>.md`）
   あわせて `docs/skills-and-agents.md` の表に行を足す（説明・前提・使い方の唯一の置き場所。README には一覧を書かない）
2. `claude plugin validate plugins/seabat-skills` で manifest を検証する
3. `bash tests/check-skills.sh` でスキル本体を検証する
   （`increment-app-version` の検出スクリプトを変えたら `bash tests/check-detect-app-versions.sh`、
   feature-workflow の `detect-app-change.sh` を変えたら `bash tests/check-detect-app-change.sh`、
   `detect-readme-change.sh` を変えたら `bash tests/check-detect-readme-change.sh`、
   sync-project-profile のスクリプトかプロファイルのテンプレートを変えたら `bash tests/check-sync-project-profile.sh`、
   feature-workflow の `check-environment.sh` を変えたら `bash tests/check-workflow-environment.sh`、
   start-release-branch・finish-release-branch のスクリプトを変えたら `bash tests/check-release-branch.sh` も実行する）
4. `claude plugin details seabat-skills@seabat` でスキル・エージェントが列挙されるか確認する
5. 実際に `/<skill-name>` で呼び出して動作確認する
6. `plugin.json` の `version` を上げる（main 追従運用なのでタグは打たない）

## 必ず守るルール

### ファイル名・frontmatter

- **`SKILL.md` は大文字**。macOS は大文字小文字を区別しないため小文字 `skill.md` でも手元では動くが、
  **Linux・CI ではスキルとして検出されない**
- frontmatter に `name` と `description` は必須。`name` はディレクトリ名と一致させる
- スキル名は動詞始まりの命令形にする（例: `commit-changes`・`verify-build`）。`/<name>` で呼んだとき、何をするかが読み取れるようにするため
  - 例外: 自分では作業せず、複数のスキル・エージェントを順に呼んで工程を進めるスキルは `<対象>-workflow` にする
- エージェント名は役割を表す名詞にする（例: `code-reviewer`）。スキル名と形を分け、名前だけでスキルかエージェントかが分かるようにするため
- `description` は起動条件（どんな依頼で発動するか）を含めて書く
- `description` は**毎セッションのコンテキストに常駐する**（always-on トークン）。
  必要な起動条件は落とさず、冗長な説明は避ける

### サブエージェント（`agents/`）の frontmatter

- プラグインのエージェントでは、`permissionMode`・`hooks`・`mcpServers`・`initialPrompt` は**無視される**
  （セキュリティのため。公式ドキュメント「Plugin components」）。使わないこと。
  使えるのは `name`・`description`・`model`・`effort`・`maxTurns`・`tools`・`disallowedTools`・`skills`・
  `memory`・`background`・`isolation`（`"worktree"` のみ）・`color` など
- 名前は `seabat-skills:<name>` になる。`<name>` は frontmatter の `name`、なければファイル名。
  `name` はファイル名と一致させる
- frontmatter が解析できないと全フィールドが無視される（`description` も既定の文言になる）。
  `claude plugin validate plugins/seabat-skills` で検出できる
- `tools` に MCP ツールを書く場合、その名前は利用者の MCP サーバー登録名に依存する（README に前提を書く）
- エージェント・スキルを改名したら、プラグイン内の参照（feature-workflow の参照表・他のスキルの description・`docs/skills-and-agents.md`）と、利用者の README の記述が古くなる。`grep -rn '<旧名>'` で残りがないことを確かめる

### プラグイン内の相互参照

- スキル・エージェントから他のスキル・エージェントを呼ぶ指示は、**`seabat-skills:<name>` の名前空間付き**で書く。
  名前空間なしの名前は、利用者のプロジェクトや他のプラグインに同名のものがあると別物に解決される

### commit の形式をスキル本文に固定しない

- commit を作るスキル・エージェントは、メッセージの形式（type・言語・トレーラー）を本文に固定しない。
  形式は `seabat-skills:commit-changes` のステップ2（呼び出し元の指示 → commit ルール → commit の前例）で決め、
  独自に commit するスキル（例: `increment-app-version`）もその順を参照する
- 例を書く場合は目的だけを書く（例: 「目的: 設計書の追加」）。`docs: …` のような形式つきの例は、
  ルールのないプロジェクトでも形式を決めてしまうため書かない

### スキルの設計方針（ハーネス設計）

- スキル本文には目的・手順の骨格・判断の基準だけを書き、起こりうる例外を列挙しない
- 確実さはスクリプトによる検出・検算・失敗時の巻き戻しで担保する。想定外の入力ではスクリプトが理由を示して止まり、人に委ねる
- レビューで見つかった例外は、黙って誤った結果になるものだけ仕組みで塞ぎ、止まるだけ・確認が増えるだけのものは既知の制約として扱う
- モデルから起動できるスキルが、push・PR の作成・削除など元に戻せない操作をする場合は、呼ばれ方に関係なく、実行前の確認を手順に必ず置く（ファイルの書き換え・commit は git で戻せるため対象外）

### 同梱スクリプトの参照

- スキル内のスクリプトは **`"${CLAUDE_SKILL_DIR}/scripts/<name>.sh"`** で参照する
- **`~/.claude/skills/...` の絶対パスを書いてはならない**。
  プラグインとして配布するとそのパスには存在せず、動かなくなる

### スクリプトの書き方

- awk・grep・sed のブラケット式（`[...]`）に全角文字を入れない。半角と全角のどちらも受けるときは `(:|：)` のような選択で書く
  （バイト単位で動く awk（mawk・`LC_ALL=C`）では、全角文字のバイトが他の文字の一部と一致して誤るため）
- bash で `${var…}` の直後に全角文字を続けない（`$kind）` は全角文字までが変数名とみなされ、`set -u` で止まる。`${kind}）` と書く）
- 日本語を扱うスクリプトの検査は、通常のロケールと `LC_ALL=C` の両方で回す

### 公開リポジトリとして書いてはならないもの

このリポジトリは public。以下を SKILL.md・スクリプト・ドキュメントに書かない。

- **業務・個人のプロジェクト名**（アプリ名、バンドル ID、リポジトリ名、キャッシュディレクトリ名など）
- **個人の環境構成**（リポジトリ置き場のディレクトリ名、`/Users/<名前>` の絶対パス、ホスト名、
  端末管理ツールの製品名など所属が推測できるもの）
- **個人マシンの実測値**（「約 14G」のような具体的な容量・件数）

環境に依存する値は**ハードコードせず引数化し、既定値も置かない**。
未指定なら SKILL.md 側の手順でユーザーに尋ねる。

`~/Library/Caches` や `~/.gradle` のような **macOS・開発ツール標準のパスは問題ない**（誰の環境にも存在する）。
固有名が必要になる処理は、ディレクトリを**動的に列挙してサイズの大きいものを検出する**形に一般化する。

> 禁止したい固有名そのものを CI の検査リストに書くと、消したい文字列をリポジトリに残すことになる。
> 自動チェックには載せず、このルールに従って書くこと。

### このリポジトリに入れないもの

- **プロジェクト固有のスキル** — 特定アプリの画面構成や実装規約に依存するものは、
  そのリポジトリの `.claude/skills/` に置く。ここは「どのプロジェクトでも使えるスキル」の置き場
  - 手順が汎用でプロジェクト固有のデータ（テストケース集・規則の表など）だけが固有なら、データをプロジェクトに置き、
    プロファイルの節で場所を指定させて読む形にして入れてよい。プラグインにデータの置き場所を固定しない
- **他者が作成したスキル** — 再配布になるため入れない
  （公式マーケットプレースや配布元から直接インストールする）

### 外部記事を参考にした場合

SKILL.md の末尾に「参考記事」表（記事タイトル・URL・反映した内容）を書く。
記事を追加で反映したらこの表に追記する（`refine-kotlin` が参考実装）。

## 検証

```bash
# manifest の検証
claude plugin validate .                      # マーケットプレース定義
claude plugin validate plugins/seabat-skills  # プラグイン定義

# スキル本体の検証（validate は manifest しか見ないため必要）
bash tests/check-skills.sh

# increment-app-version の検出スクリプトの回帰検査（一時ディレクトリにフィクスチャを生成して確かめる）
bash tests/check-detect-app-versions.sh

# feature-workflow のユーザー向け報告の形の検査スクリプトの回帰検査（エージェント定義の雛形との一致も確かめる）
bash tests/check-user-report.sh

# feature-workflow の README 更新のきっかけの判定スクリプトの回帰検査（一時リポジトリで確かめる）
bash tests/check-detect-readme-change.sh

# sync-project-profile の同梱スクリプト（プロジェクトの検出・テンプレートとの差）の回帰検査（一時ディレクトリにフィクスチャを生成して確かめる）
bash tests/check-sync-project-profile.sh

# feature-workflow の環境の確認スクリプトの回帰検査（PATH を偽のコマンドにして確かめる）
bash tests/check-workflow-environment.sh

# start-release-branch・finish-release-branch の判定スクリプトの回帰検査（一時リポジトリと偽の gh で確かめる）
bash tests/check-release-branch.sh

# 手元での動作確認（ローカル clone をマーケットプレースとして登録済みの場合）
claude plugin details seabat-skills@seabat
```

## 手元の運用

このリポジトリの clone 自体をマーケットプレースとして登録しているため、
編集した内容がそのまま手元の Claude Code に反映される。

```bash
claude plugin marketplace add <このリポジトリのパス>
claude plugin install seabat-skills@seabat
```

`~/.claude/skills/` に同じスキルを置くと二重にロードされるので置かない。
