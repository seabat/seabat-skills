---
name: free-disk-space
description: |
  Mac の SSD 空き容量を増やすために、開発環境（Xcode / iOS シミュレータ / Android SDK / Gradle /
  Kotlin Native / Rust など）のキャッシュ・ビルド成果物・古い版と、ゴミ箱・ダウンロードフォルダを洗い出し、
  ユーザーが選んだものだけを安全に削除する。
  簡易モード（既知の候補を同梱スクリプトで集計）と DEEP モード（ホーム全体・/Applications・アプリデータ・
  シミュレータランタイム等まで掘り下げる）があり、引数 `quick` / `deep` か依頼の言い方で決め、決まらなければ実行者に問い合わせる。
  削除前に「使用中の版」と「実行中のプロセス」を確認し、前後の空き容量を報告する。
  「ディスク容量を空けて」「SSD の空きを増やしたい」「ストレージがいっぱい」「不要なキャッシュを消して」
  「DerivedData を掃除して」「free-disk-space」「/free-disk-space quick」「/free-disk-space deep」のような依頼で起動する。
  特定のシミュレータランタイムを 1 つ消すだけなら、このスキルを使わず `xcrun simctl runtime delete` を直接使ってよい。
---

# ディスク容量を空けるスキル

開発環境が溜め込む「作り直せるファイル」を見つけて、ユーザーが選んだものだけを消す。
**消してよいかを決めるのはユーザー**。このスキルは候補・容量・影響を正確に示すことに責任を持つ。

## 0. モード判定

引数があれば引数で、なければ依頼の言い方でモードを決める。どちらからも決まらないときだけ実行者に問い合わせる。
聞き返すと集計の開始が遅れるので、意図が読み取れる依頼ではわざわざ聞かない。

| 引数・依頼の言い方 | モード |
|---|---|
| 引数 `quick` / `簡易`、または「DerivedData を掃除して」「キャッシュを消して」のように既知の対象を指す依頼 | **簡易モード** |
| 引数 `deep` / `DEEP`、または「徹底的に」「他にも消せるものは」「もっと探して」のように範囲を広げる依頼 | **DEEP モード**（簡易モードの A〜U も含めて提示する） |
| 上記のどちらとも取れない（`/free-disk-space` だけ、「容量を空けて」だけ等） | AskUserQuestion で問い合わせる |

問い合わせは次の 2 択で行う（集計はモードが決まってから始める）。実行者は記号 A〜U の意味を知らないので、
問い合わせの文面に「A〜U」と書かず、何を調べるかを言葉で示す。

- **簡易モード**（description）: 開発ツールが溜める既知のキャッシュ・ビルド成果物・古い版だけを集計する。2〜3 分で終わる。
- **DEEP モード**（description）: 簡易モードの対象に加えて、ホーム全体・/Applications・アプリデータ・
  シミュレータランタイム等を掘り下げて新しい候補を探す。時間がかかる。

各選択肢の `preview` に、調べる対象を次のように一覧で載せる（DEEP モードは簡易モードの一覧に追加分を足す）。

```
簡易モードで調べるもの
- Xcode: DerivedData・古い実機サポートファイル・テスト用端末の複製
- アプリが `~/Library/Caches` に置くキャッシュ・Swift Package のキャッシュ
- Android: 未使用のエミュレータイメージ・NDK・古い Android Studio の設定とキャッシュ・ログ・ヒープダンプ
- Gradle・Kotlin Native・Rust ツールチェーンの使われていない版
- 各リポジトリのビルド成果物（Rust の target、1G 以上の build / .build）
- 期限切れの git worktree・Homebrew の古いファイル・uv のキャッシュ
- ゴミ箱・ダウンロードフォルダ（中身をまるごと消す。元に戻せない）
```

```
DEEP モードで追加で調べるもの
- ホーム直下・~/Library 直下の大きいフォルダ
- アプリのキャッシュ・データ（Caches / Application Support / Containers）
- iOS シミュレータのランタイムと端末
- /Applications の大きいアプリ
- 1G 以上の単発ファイル・Docker
```

AskUserQuestion に回答がなかった場合は、上の 2 択を文章で示して指定を待つ（推測でモードを決めない）。

## 1. 共通の安全ルール（両モード必須）

1. **何も確認せずに削除しない**。候補表を出し、ユーザーが選んだ記号だけを削除する。
   AskUserQuestion に回答がなかった場合は、表を示して指定を待つ（推測で消さない）。
2. **使用中の版は残す**。版が複数ある候補（Gradle / NDK / Kotlin Native / system-images / Rust / Studio 設定）は、
   リポジトリ置き場（§2-1 で確認する）配下の **全リポジトリ** の使用版を洗い出してから残す版を決める。
   作業中のリポジトリだけを見て判断しない（別のリポジトリが使っていた Gradle の版を消してしまった前例がある）。
3. **実行中のプロセスを確認する**。以下が動いているときは関連候補を後回しにし、終了を待ってから消す。
   - `xcodebuild`（pre-push の Unit テスト／スナップショットテスト等）→ A・B・I を待つ
   - Gradle デーモン → 稼働中の版のキャッシュ（D）は消さない
   - エミュレータ（`qemu-system-*`）→ F・AVD を待つ
   - Android Studio → H・P は今使っている版を消さない
   - `~/Downloads` 内のダウンロード途中のファイル（`*.crdownload` / `*.download`）やマウント中のディスクイメージ
     （`hdiutil info` に `~/Downloads` のパスが出るもの）→ U を待つ。ダウンロード中のものは消すと失敗し、
     マウント中の dmg はアプリのインストール途中の可能性がある
   終了待ちは `until ! pgrep -x xcodebuild >/dev/null; do sleep 15; done` をバックグラウンドで実行し、
   通知を受けてから削除する（push 中なら Unit テストのあとにスナップショットテストも続く点に注意）。
4. **前後の空き容量を測る**。削除前後に `df -k /` の空き量を取り、増えた分と残したものを表で報告する。
5. **アプリのデータ本体は消さない**。Chrome / Notion / Slack のプロファイル、Claude の `vm_bundles` など、
   消すとログインやり直し・データ破損・再ダウンロードになるものは「消さないほうがよい」として提示するに留める。
6. **シミュレータランタイムは `xcrun simctl runtime delete <ID>` で消す**（ディスクユーティリティの
   アンマウントや rm で消さない）。削除は非同期なので、`simctl runtime list` から消えるまで待って確認する。

## 2. 簡易モード

### 2-1. 集計

集計スクリプトは**リポジトリ置き場**（git リポジトリ群の親ディレクトリ）を引数に取る。環境ごとに異なるため
既定値は持たない。分からなければ実行前にユーザーに尋ねる（例: `~/src`、`~/Projects`）。

```bash
"${CLAUDE_SKILL_DIR}/scripts/scan-quick.sh" <リポジトリ置き場>   # 読み取り専用・2〜3 分かかる
```

出力は「空き容量」「使用中のもの」「削除候補 A〜U（版ごとの行。U はダウンロードの大きいもの上位 10 件も出す）」の 3 部構成。
du に時間がかかるので、待つ間にユーザーへ「集計中」と一言伝える。

### 2-2. 候補 A〜U の定義

| # | 対象 | 消してよい範囲 | 影響 | 削除方法 |
|---|---|---|---|---|
| A | `~/Library/Developer/Xcode/DerivedData` | 全体 | 次回フルビルド | `rm -rf` |
| B | `~/Library/Caches/<アプリ>`（アプリ別キャッシュ。1G 超のものを集計スクリプトが列挙する） | 全体 | そのアプリの次回処理が遅くなり、キャッシュは作り直される | `rm -rf` |
| C | `~/Library/Developer/Xcode/iOS DeviceSupport/*` | 今つないでいる実機の OS 版 **以外** | なし | `rm -rf` |
| D | `~/.gradle/caches/<版>` と `~/.gradle/wrapper/dists/gradle-<版>-bin` | どのリポジトリも使っていない版 | 使うリポジトリがあれば再ダウンロード | `rm -rf` |
| E | `~/Library/Caches/org.swift.swiftpm` | 全体 | 次の Package 解決が遅くなる | `rm -rf` |
| F | `~/Library/Android/sdk/system-images/*/*` | AVD の `image.sysdir.1` が指していないもの | なし | `rm -rf`（空になった API レベルのディレクトリも消す） |
| G | `~/Library/Android/sdk/ndk/<版>` | どのビルドスクリプトも指定していない版 | 使うリポジトリがあれば再ダウンロード | `rm -rf` |
| H | `~/Library/Application Support/Google/AndroidStudio*` | インストール中の Studio の版 **以外**（Preview も同様） | なし | `rm -rf` |
| I | `~/Library/Developer/XCTestDevices` | 全体（**xcodebuild・pre-push 実行中は不可**） | なし（必要時に xcodebuild が作り直す）。**中身は元端末の APFS クローンで、du の値ほどは空かない**（表示容量の大半が元端末との共有ブロックのことがある） | `rm -rf` |
| J | `~/*.hprof`（Android Studio のヒープダンプ） | 全体 | なし | `rm -f` |
| K | `~/.konan/kotlin-native-prebuilt-*` | どのリポジトリの Kotlin 版とも一致しないもの | なし | `rm -rf` |
| L | 期限切れ git worktree（`git worktree list` の `prunable`） | 全件 | なし（登録の片付けのみ） | `git -C <repo> worktree prune -v` |
| M | Homebrew の古いファイル | 全体 | なし | `brew cleanup` |
| N | 各リポジトリの `target`（Rust のビルド成果物） | 全体 | 次回フルビルド（長い） | `rm -rf`（または `cargo clean`） |
| O | `~/.cache/uv` | 未使用分 | 次回の Python パッケージ取得が遅くなる | `uv cache prune`（全消しは `uv cache clean`） |
| P | `~/Library/Caches/Google/AndroidStudio*` | 全体（Studio を終了してから） | 次回起動時にインデックス再作成 | `rm -rf` |
| Q | `~/.rustup/toolchains/<版>` | `stable` と `rust-toolchain(.toml)` で固定された版 **以外** | 固定しているリポジトリがあれば再ダウンロード | `rustup toolchain uninstall <版>` |
| R | 各リポジトリの `build` / `.build`（1G 以上） | 全体 | 次回フルビルド・Package 再解決 | `rm -rf`（Gradle は `./gradlew clean` でも可） |
| S | `~/Library/Logs/Google` | 全体 | なし | `rm -rf` |
| T | ゴミ箱（`~/.Trash`） | 全体 | **元に戻せない** | `osascript -e 'tell application "Finder" to empty trash'`（シェルにフルディスクアクセスがないと `~/.Trash` は読めず rm もできないため Finder に空にさせる。初回は自動化の許可を求められる） |
| U | `~/Downloads` | 中身すべて（隠しファイル・フォルダも含む。`.localized` だけ残す） | **元に戻せない**（ゴミ箱を経由せず消える） | `find ~/Downloads -mindepth 1 -maxdepth 1 -not -name .localized -exec rm -rf {} +` |

### 2-3. 提示

候補表は次の 4 グループに分けて出す。各行に **容量・消した後の影響** を書き、残す版も明記する。

1. **ほぼ影響なし**: C・F・H・I・J・K・L・M・S（使用中の版を除いたもの）
2. **作り直しで遅くなるだけ**: A・B・E・N・O・P・R
3. **他プロジェクトの再ダウンロードが起きうる**: D・G・Q
4. **個人のファイル（元に戻せない）**: T・U。U は何が消えるか分かるよう、中身の大きいもの上位 10 件を添える（項目ごとには選ばせない）。
   ゴミ箱の容量が「読めない」ときは Finder で確認してもらう

最後に「おすすめ」（原則グループ 1。グループ 4 は必ず本人に選ばせ、おすすめに入れない）とその合計容量を 1 行で示し、
AskUserQuestion で選んでもらう。AskUserQuestion の選択肢は 1 問 4 つまでで、21 個の記号は並べられないため、
1 回の呼び出しで次の 2 問を出す。

| 問 | multiSelect | 選択肢 |
|---|---|---|
| 開発環境の候補 | する | グループ 1・2・3（各 description に含む記号と合計容量を書く。1 には「(Recommended)」を付ける） |
| 個人のファイル | する | ゴミ箱を空にする（T）・ダウンロードの中身をすべて消す（U） |

グループを選んだら、そのグループの行（使用中の版は除く）をすべて消す。記号単位で選びたい人は
「Other」に記号を書けばよい（例: `A C F`）と、質問文で伝える。候補が 1 行もないグループは選択肢から外す。

### 2-4. 削除と報告

1. 選ばれた記号について、§1 の安全ルール 2・3 をもう一度確認する（集計から時間が経っていればプロセスを再確認）。
2. 削除前の空き量を取り、1 つの Bash 呼び出しにまとめて削除する。
   ただし T（ゴミ箱）は別の呼び出しにする。初回は Finder の自動化を許可するダイアログが出て止まり、
   拒否されると `-1743`（Not authorized）で失敗するため、他の削除を巻き込まないようにする。
   失敗したら、Finder の「ゴミ箱を空にする」を使うようユーザーに案内する。
3. 残したものの一覧（`ls`）と、前後の空き量を出す。
4. 報告は「記号 / 削除したもの / 残したもの」の表と、空き容量の変化。実行中プロセスのために後回しにした記号があれば
   その旨と、終了後に消すことを書く。

## 3. DEEP モード

簡易モードの集計（§2-1）を実行したうえで、以下を追加で掘り下げる。調査範囲が広いので、
重い du は並列に流すか、親ディレクトリから順に絞り込む（いきなり全体を深く du しない）。

### 3-1. 探す場所

| 観点 | 調べ方 |
|---|---|
| ホーム直下・`~/Library` 直下の大きいもの | `du -sh ~/.[!.]* ~/* ~/Library/* \| sort -rh \| head` → 大きいものを 1 段ずつ掘る |
| `~/Library/Caches` / `~/Library/Application Support` / `~/Library/Containers` / `~/Library/Group Containers` | 上位 15 件をアプリ単位で確認 |
| `~/.cache`（uv / puppeteer / prisma / copilot 等）、`~/.npm`、`~/.nodebrew`、`~/.cargo`、`~/.m2`、`~/.vscode/extensions` | ツールのキャッシュか本体かを区別する |
| iOS シミュレータランタイム | `xcrun simctl runtime list`。**テストで固定している OS 版**（pre-push フックやスナップショットテストのスクリプトで版を固定している場合はその版）と **選択中 Xcode の標準ランタイム** は残す |
| シミュレータ端末 | `~/Library/Developer/CoreSimulator/Devices` を du し、`simctl list devices` と照合。`xcrun simctl delete unavailable` で消える分を示す |
| `/Library/Developer/CoreSimulator/Caches` | dyld キャッシュ。消しても作り直される |
| Xcode のその他 | `~/Library/Developer/Xcode/Archives`・`DocumentationCache`・`DeviceLogs`・watchOS DeviceSupport |
| `/Applications` | 大きいアプリと、使っていなさそうなもの（Preview 版・重複版）。**アプリの削除は提案に留める** |
| 巨大な単発ファイル | `find ~ -xdev -type f -size +1G -not -path '*/Library/Developer/CoreSimulator/Volumes/*' 2>/dev/null` |
| Docker | `docker system df`（入っていれば）→ `docker system prune` を候補に |
| Homebrew | `brew cleanup -n --prune=all` |

### 3-2. 見間違えやすい点

- **マウント中のディスクイメージは du に容量が出るが、実体は別の場所にある**。
  `/Library/Developer/CoreSimulator/Volumes/*` や Cryptex のマウント先を「消せる容量」に数えない。
- **「iOS 18.6 Simulator Bundle」はランタイム本体の外側のイメージ**。ランタイム（`simctl runtime list -j` の
  `parentMountPath`）がこの Bundle の中にあるため、Bundle だけを外したり消したりできない。
- **APFS クローンは du が実際より大きく数える**。`XCTestDevices` やシミュレータ端末の複製は元端末とブロックを共有しており、
  du の合計を「空く容量」として案内しない。効果は「最大 ◯G（クローンなら大幅に少ない）」と書き、削除後の `df` の差分で報告する。
- **ディスクイメージの容量表示はイメージの空き領域込み**。実際に空くのは `simctl runtime list` の `Total Disk Images` の差分。
- 端末管理ツール（MDM）がマウントしたインストーラ（アプリ更新用の `.dmg` など）は
  更新途中の可能性があるので外さない。アプリを終了すれば管理ツールが更新を終えて外す。

### 3-3. 提示

A〜U に当たらない新しい候補には、続きの記号（V, W, …）を振る。§2-3 と同じ 4 グループに入れて提示し、
さらに **「消さないほうがよい」** グループ（アプリのデータ本体・テストや Xcode が使うランタイム・普段使いの端末など）を
理由付きで出す。選び方・削除・報告は §2-3・§2-4 と同じ（新しい候補も該当するグループの選択肢に含める）。

## 4. このスキルを育てる

DEEP モードで見つけた候補のうち、別の Mac や別の時期にも繰り返し出そうなものは、
ユーザーの了承を得て簡易モードの表（§2-2）と `scripts/scan-quick.sh` に追加する。
