$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

$claudeHome = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$outDir = Join-Path $claudeHome 'work\history-review'
New-Item -ItemType Directory -Force $outDir | Out-Null
$log = Join-Path $outDir 'run.log'

function Write-RunLog($msg) { Add-Content -Path $log -Value ("{0:yyyy-MM-dd HH:mm} {1}" -f (Get-Date), $msg) -Encoding utf8 }

$exe = $null
$cmd = Get-Command claude -ErrorAction SilentlyContinue
if ($cmd) { $exe = $cmd.Source }
if (-not $exe) {
  $best = $null
  foreach ($d in Get-ChildItem (Join-Path $env:USERPROFILE '.vscode\extensions') -Directory -Filter 'anthropic.claude-code-*' -ErrorAction SilentlyContinue) {
    if ($d.Name -notmatch 'anthropic\.claude-code-(\d+\.\d+\.\d+)') { continue }
    $p = Join-Path $d.FullName 'resources\native-binary\claude.exe'
    if (-not (Test-Path $p)) { continue }
    $v = [version]$Matches[1]
    if (-not $best -or $v -gt $best.Version) { $best = @{ Version = $v; Path = $p } }
  }
  if ($best) { $exe = $best.Path }
}
if (-not $exe) { Write-RunLog 'claude.exe が見つからない'; exit 1 }

$env:HISTORY_REVIEW_RUN = '1'
Set-Location $claudeHome
$prompt = '[history-review-weekly] history-review Skill を週次モードで使い、直近7日の会話履歴を分析してレポートを出す。'
$tools = @('Skill', 'Read', 'Grep', 'Glob', 'Bash(python:*)', 'Bash(git -C:*)', 'Bash(git log:*)')

$target = Join-Path $outDir ((Get-Date -Format 'yyyy-MM-dd') + '.md')
$tmp = "$target.part"
try {
  & $exe -p $prompt --permission-mode manual --allowedTools $tools | Out-File -FilePath $tmp -Encoding utf8
  if ($LASTEXITCODE -ne 0) { throw "claude の終了コード $LASTEXITCODE" }
  if ((Get-Item $tmp).Length -lt 200) { throw 'レポートが空に近い' }
  Move-Item -Force $tmp $target
  Write-RunLog "完了 $target"
} catch {
  Write-RunLog "失敗 $($_.Exception.Message)"
  exit 1
}
