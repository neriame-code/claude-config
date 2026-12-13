[Console]::InputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$raw = [Console]::In.ReadToEnd()
if (-not $raw) { exit 0 }
try { $o = $raw | ConvertFrom-Json } catch { exit 0 }
$cmd = $o.tool_input.command
if (-not $cmd) { exit 0 }
if ($cmd -notmatch 'git\b[^|;&\r\n]*\bcommit\b') { exit 0 }

$home_claude = Join-Path $env:USERPROFILE '.claude'
$cwd = ''
if ($o.cwd) { $cwd = ($o.cwd -replace '/', '\').TrimEnd('\') }
$inRepo = ($cwd -ieq $home_claude) -or ($cmd -match '~/\.claude(["''\s/\\;&]|$)') -or ($cmd -match [regex]::Escape($home_claude))
if (-not $inRepo) { exit 0 }

$projects = Join-Path $home_claude 'projects'
if (-not (Test-Path $projects)) { exit 0 }

$names = New-Object System.Collections.Generic.HashSet[string]
foreach ($d in Get-ChildItem $projects -Directory) {
  $n = $d.Name -replace '^-+', ''
  $n = $n -replace '^[A-Za-z]--', ''
  $n = $n -replace '^(dev|Users-[^-]+)-+', ''
  foreach ($part in ($n -split '---|--')) {
    $p = $part.Trim('-')
    if ($p -match '^.*(?:RustProjects|Projects|home-[^-]+)-(.+)$') { $p = $Matches[1] }
    if ($p.Length -lt 3) { continue }
    if ($p -match '^(claude|claude-claude-config|OneDrive|Users)$') { continue }
    [void]$names.Add($p)
  }
}

$hits = @($names | Where-Object { $cmd.Contains($_) })
if ($hits.Count -eq 0) { exit 0 }

$reason = "~/.claude は公開リポジトリなので、コミットメッセージにプロジェクト名（" + ($hits -join '、') + "）を書かない。" +
  "きっかけになった出来事やプロジェクトには触れず、変えた中身だけを書き直してコミットする。"
$out = @{ hookSpecificOutput = @{ hookEventName = 'PreToolUse'; permissionDecision = 'deny'; permissionDecisionReason = $reason } }
$out | ConvertTo-Json -Compress -Depth 3
exit 0
