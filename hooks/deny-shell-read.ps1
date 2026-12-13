[Console]::InputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$raw = [Console]::In.ReadToEnd()
if (-not $raw) { exit 0 }
try { $o = $raw | ConvertFrom-Json } catch { exit 0 }
$cmd = $o.tool_input.command
if (-not $cmd) { exit 0 }

$readers = '^(cat|head|tail|grep|egrep|fgrep|rg|more|less|Get-Content|gc|type|Select-String|sls)(\s|$)'
$sedRead = '^sed\s+(-n|--quiet|--silent)(\s|$)'

$commands = $cmd -split '(?:\|\||&&|;|\r?\n)'
foreach ($c in $commands) {
  $first = ($c -split '\|')[0].Trim()
  if (-not $first) { continue }
  if ($first -match $readers -or $first -match $sedRead) {
    $tok = $Matches[1]
    $reason = "シェルの '$tok' でファイルを読まない（出力に上限が効かず文脈を圧迫する）。" +
      "内容を見るなら Read（offset/limit で範囲を絞る）、検索は Grep（-n、output_mode=content、head_limit）、" +
      "ファイル探索は Glob を使う。件数だけ要るなら Grep の output_mode=count。" +
      "ツールの出力を絞る用途（… | grep）はパイプの後ろに置けば通る。"
    $out = @{ hookSpecificOutput = @{ hookEventName = 'PreToolUse'; permissionDecision = 'deny'; permissionDecisionReason = $reason } }
    $out | ConvertTo-Json -Compress -Depth 3
    exit 0
  }
}
exit 0
