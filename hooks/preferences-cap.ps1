[Console]::InputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$raw = [Console]::In.ReadToEnd()
if (-not $raw) { exit 0 }
try { $o = $raw | ConvertFrom-Json } catch { exit 0 }
$path = $o.tool_input.file_path
if (-not $path) { exit 0 }

$target = Join-Path (Split-Path $PSScriptRoot -Parent) 'preferences.md'
$norm = ($path -replace '/', '\')
if ($norm -notlike $target) { exit 0 }
if (-not (Test-Path $target)) { exit 0 }

$limit = 40
$count = @([System.IO.File]::ReadAllLines($target, [System.Text.Encoding]::UTF8)).Count
if ($count -le $limit) { exit 0 }

$reason = "preferences.md が $count 行で、上限の $limit 行を超えている。" +
  "似た好みを統合するか、効いていない・使われていない好みを消して $limit 行以内に戻す。" +
  "何を統合・削除したかはユーザーに一行で伝える。"
@{ decision = 'block'; reason = $reason } | ConvertTo-Json -Compress
exit 0
