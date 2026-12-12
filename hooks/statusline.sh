#!/usr/bin/env bash

input=$(cat)

if command -v jq >/dev/null 2>&1; then
  tokens=$(echo "$input" | jq -r '.context_window.total_input_tokens // empty')
  model=$(echo "$input" | jq -r '.model.display_name // empty')
  cwd=$(echo "$input" | jq -r '.cwd // .workspace.current_dir // empty')
else
  tokens=$(echo "$input" | grep -o '"total_input_tokens"[[:space:]]*:[[:space:]]*[0-9]*' | head -1 | grep -o '[0-9]*$')
  model=$(echo "$input" | grep -o '"display_name"[[:space:]]*:[[:space:]]*"[^"]*"' | head -1 | sed 's/.*: *"//; s/"$//')
  cwd=$(echo "$input" | grep -o '"cwd"[[:space:]]*:[[:space:]]*"[^"]*"' | head -1 | sed 's/.*: *"//; s/"$//')
fi

dirname_base=""
if [ -n "$cwd" ]; then
  dirname_base=$(basename "$cwd" 2>/dev/null)
fi
[ -z "$dirname_base" ] && dirname_base="?"
[ -z "$model" ] && model="?"

if [ -n "$tokens" ] && [ "$tokens" -eq "$tokens" ] 2>/dev/null; then
  k=$(( (tokens + 500) / 1000 ))
  pct=$(( (tokens * 100 + 75000) / 150000 ))
  if [ "$tokens" -ge 150000 ]; then
    prefix="HANDOFF "
  else
    prefix=""
  fi
  ctx_str="${prefix}ctx ${k}K (${pct}% of 150K)"
else
  ctx_str="ctx ?"
fi

printf '%s | %s | %s\n' "$ctx_str" "$model" "$dirname_base"
