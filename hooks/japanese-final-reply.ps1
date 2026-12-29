[Console]::InputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$raw = [Console]::In.ReadToEnd()
if (-not $raw) { exit 0 }
try { $o = $raw | ConvertFrom-Json } catch { exit 0 }
if ($o.stop_hook_active) { exit 0 }

function Get-FinalText($path) {
  if (-not $path -or -not (Test-Path -LiteralPath $path)) { return '' }
  $lines = [System.IO.File]::ReadAllLines($path, [System.Text.Encoding]::UTF8)
  $parts = New-Object System.Collections.Generic.List[string]
  for ($i = $lines.Count - 1; $i -ge 0; $i--) {
    if (-not $lines[$i]) { continue }
    try { $e = $lines[$i] | ConvertFrom-Json } catch { continue }
    if ($e.type -eq 'user') { break }
    if ($e.type -ne 'assistant') { continue }
    $content = @($e.message.content)
    $stop = $false
    for ($j = $content.Count - 1; $j -ge 0; $j--) {
      $b = $content[$j]
      if ($b.type -eq 'tool_use') { $stop = $true; break }
      if ($b.type -eq 'text') { $parts.Insert(0, [string]$b.text) }
    }
    if ($stop) { break }
  }
  return ($parts -join "`n")
}

$text = [string]$o.last_assistant_message
if (-not $text) { $text = Get-FinalText $o.transcript_path }
if (-not $text) { exit 0 }

$s = [regex]::Replace($text, '(?s)```.*?```', ' ')
$s = [regex]::Replace($s, '`[^`]*`', ' ')
$s = [regex]::Replace($s, '\[[^\]]*\]\([^)]*\)', ' ')
$s = [regex]::Replace($s, 'https?://\S+', ' ')
$ja = [regex]::Matches($s, '[぀-ヿ一-鿿]').Count
$en = [regex]::Matches($s, '[A-Za-z]{2,}').Count
if ($en -lt 5 -or $ja -ge $en) { exit 0 }

$checker = (Join-Path $PSScriptRoot 'plain-talk-check.py') -replace '\\', '/'
$reason = "最終返答が英語で書かれている。同じ内容を日本語で書き直して返す。" +
  "コード・識別子・ファイルパス・コマンドは原文のままでよい。書き直したことには触れない。" +
  "書き直した文も、出す前に下書きを Bash で " +
  "python $checker draft の標準入力に渡してチェックし、指摘を直してから出す。"
@{ decision = 'block'; reason = $reason } | ConvertTo-Json -Compress
exit 0
