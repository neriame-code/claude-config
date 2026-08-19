#!/usr/bin/env bash
# 設問ファイルと文書を連結して読み手モデルに N 回並列で投げ、回答をテキストで保存する。
# 読み手は --safe-mode で起動する。CLAUDE.md・Skills・Hooks・MCP を読み込ませないことが
# このプローブの前提であり、これを外すと「素の読み手」ではなくなり測定が無効になる。
set -u

usage() {
  echo "usage: probe.sh -q <question_file> -d <doc_file> -o <out_dir> [-n 3] [-m haiku]" >&2
  exit 2
}

N=3; MODEL=haiku; Q=""; D=""; O=""
while getopts "q:d:o:n:m:" opt; do
  case "$opt" in
    q) Q=$OPTARG ;; d) D=$OPTARG ;; o) O=$OPTARG ;;
    n) N=$OPTARG ;; m) MODEL=$OPTARG ;;
    *) usage ;;
  esac
done
[ -n "$Q" ] && [ -n "$D" ] && [ -n "$O" ] || usage
[ -f "$Q" ] || { echo "question file not found: $Q" >&2; exit 1; }
[ -f "$D" ] || { echo "doc file not found: $D" >&2; exit 1; }

CLI="${CLAUDE_CODE_EXECPATH:-}"
if [ -n "$CLI" ] && command -v cygpath >/dev/null 2>&1; then
  CLI=$(cygpath -u "$CLI" 2>/dev/null || printf '%s' "$CLI")
fi
if [ -z "$CLI" ] || [ ! -x "$CLI" ]; then
  CLI=$(command -v claude || true)
fi
[ -n "$CLI" ] || { echo "claude CLI not found. set CLAUDE_CODE_EXECPATH or put claude on PATH" >&2; exit 1; }

mkdir -p "$O"
for i in $(seq 1 "$N"); do
  cat "$Q" "$D" | "$CLI" -p --model "$MODEL" --safe-mode --no-session-persistence \
      --output-format text \
      --disallowed-tools "Bash Read Edit Write Glob Grep WebFetch WebSearch Task" \
      > "$O/run_${MODEL}_$i.txt" 2> "$O/run_${MODEL}_$i.err" &
done
wait

fail=0
for i in $(seq 1 "$N"); do
  if [ ! -s "$O/run_${MODEL}_$i.txt" ]; then
    fail=1
    echo "WARN: empty output run_${MODEL}_$i.txt" >&2
    sed -n '1,5p' "$O/run_${MODEL}_$i.err" >&2
  fi
done
echo "done: ${N} runs (${MODEL}) -> ${O}"
exit $fail
