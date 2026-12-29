[Console]::InputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$raw = [Console]::In.ReadToEnd()
if (-not $raw) { exit 0 }
try { $o = $raw | ConvertFrom-Json } catch { exit 0 }
$cmd = $o.tool_input.command
if (-not $cmd) { exit 0 }

$del = '(^|[\s;&|(])(?<!git\s)(rm\s+(-[a-zA-Z]*[rR][a-zA-Z]*|--recursive)\b|Remove-Item\b[^;|&\r\n]*-Recurse|(rmdir|rd)\s+/s\b)|rmtree\s*\('
$safe = '(?i)(AppData[\\/]+Local[\\/]+Temp[\\/]+claude|[\\/](\.claude|claude-home)[\\/]+(work|plans|projects[\\/]+[^\\/\s]+[\\/]+memory)[\\/])'

function Out-Decision($decision, $reason) {
  $out = @{ hookSpecificOutput = @{ hookEventName = 'PreToolUse'; permissionDecision = $decision; permissionDecisionReason = $reason } }
  $out | ConvertTo-Json -Compress -Depth 3
  exit 0
}

$parts = $cmd -split '(?:\|\||&&|;|\r?\n)'
foreach ($c in $parts) {
  if ($c -notmatch $del) { continue }
  $rest = $c.Substring($c.IndexOf($Matches[0]) + $Matches[0].Length)
  if ($rest -match '\$|%[A-Za-z_]|\*|\?|`') {
    Out-Decision 'deny' ('再帰の削除で、変数・ワイルドカード・コマンド置換を使わない。条件の書き間違いで意図しないフォルダまで消える。' +
      '消すものは、作ったときに出たパスをそのまま名指しする。一時的な出力は scratchpad に作る。')
  }
  if ($rest -notmatch $safe) {
    Out-Decision 'ask' ('Claude 用の置き場所（scratchpad・.claude/work・.claude/plans・memory）の外を再帰で消そうとしている。消す対象をユーザーに確かめる。')
  }
}
exit 0
