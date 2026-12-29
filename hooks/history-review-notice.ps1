[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
if ($env:HISTORY_REVIEW_RUN) { exit 0 }
$dir = Join-Path (Split-Path $PSScriptRoot -Parent) 'work\history-review'
$latest = Get-ChildItem $dir -Filter '20*.md' -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -Last 1
if (-not $latest) { exit 0 }
$seen = Join-Path $dir '.seen'
if ((Test-Path $seen) -and ((Get-Content $seen -Raw -Encoding utf8).Trim() -eq $latest.Name)) { exit 0 }
Set-Content -Path $seen -Value $latest.Name -Encoding utf8
$msg = "未読の週次の履歴分析レポートがある: $($latest.FullName) 。このセッションの最初の返答の末尾に、このパスを添えて一行で知らせる。中身は聞かれるまで読まない。"
@{ hookSpecificOutput = @{ hookEventName = 'SessionStart'; additionalContext = $msg } } | ConvertTo-Json -Compress -Depth 3
exit 0
