[Console]::InputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$raw = [Console]::In.ReadToEnd()
if (-not $raw) { exit 0 }
try { $o = $raw | ConvertFrom-Json } catch { exit 0 }

$cmd = [string]$o.tool_input.command
if (-not $cmd) { exit 0 }

$dir = $env:CLAUDE_PROJECT_DIR
if (-not $dir) { $dir = [string]$o.cwd }
if (-not $dir) { exit 0 }
$settings = Join-Path $dir '.claude\settings.local.json'
if (-not (Test-Path -LiteralPath $settings)) { exit 0 }
try { $s = [IO.File]::ReadAllText($settings, [Text.Encoding]::UTF8) | ConvertFrom-Json } catch { exit 0 }

$hit = $null
foreach ($rule in @($s.permissions.deny)) {
  if ([string]$rule -notmatch '^Read\(//([A-Za-z])/([^*()]+?)(/\*\*)?\)$') { continue }
  $drive = $Matches[1]
  $path = $Matches[2].Trim('/')
  $rest = ($path -split '/' | ForEach-Object { [regex]::Escape($_) }) -join '[\\/]+'
  $pattern = '(?i)(?<![\w])(' + $drive + ':[\\/]+|[\\/]' + $drive + '[\\/]+)' + $rest + '(?![\w.-])'
  if ($cmd -match $pattern) { $hit = $drive.ToUpper() + ':\' + ($path -replace '/', '\'); break }
}
if (-not $hit) { exit 0 }

$reason = "'$hit' は settings.local.json の permissions.deny で読み取りを禁じている場所なので、shell からも触らない。" +
  "必要ならユーザーに頼み、ユーザーが deny ルールを外してから行う。"
$out = @{ hookSpecificOutput = @{ hookEventName = 'PreToolUse'; permissionDecision = 'deny'; permissionDecisionReason = $reason } }
$out | ConvertTo-Json -Compress -Depth 3
exit 0
