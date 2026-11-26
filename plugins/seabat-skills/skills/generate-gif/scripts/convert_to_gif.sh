#!/bin/bash
# 動画ファイル(.mov/.mp4 等)を ffmpeg で GIF に変換する
# 使い方: convert_to_gif.sh <入力ファイル> [fps] [出力ファイルパス]
set -euo pipefail

if [ $# -lt 1 ]; then
  echo "使い方: $(basename "$0") <入力ファイル(.mov/.mp4)> [fps(デフォルト24)] [出力ファイルパス(省略時は入力と同じ場所に拡張子だけ.gifで保存)]" >&2
  exit 1
fi

INPUT="$1"
FPS="${2:-24}"
OUTPUT="${3:-}"

if ! command -v ffmpeg >/dev/null 2>&1; then
  echo "エラー: ffmpeg が見つかりません。'brew install ffmpeg' でインストールしてください。" >&2
  exit 1
fi

if [ ! -f "$INPUT" ]; then
  echo "エラー: 入力ファイルが見つかりません: $INPUT" >&2
  exit 1
fi

if [ -z "$OUTPUT" ]; then
  DIR=$(dirname "$INPUT")
  BASE=$(basename "$INPUT")
  NAME="${BASE%.*}"
  OUTPUT="$DIR/$NAME.gif"
fi

ffmpeg -i "$INPUT" -r "$FPS" -y "$OUTPUT"

SIZE=$(du -h "$OUTPUT" | cut -f1)
echo "変換完了: $OUTPUT (${SIZE})"
