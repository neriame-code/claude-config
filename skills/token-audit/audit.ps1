[CmdletBinding()]
param(
  [string]$ProjectsRoot = (Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'projects'),
  [string]$SkillsRoot   = (Split-Path $PSScriptRoot -Parent),
  [int]$SinceDays = 0,
  [int]$TopSessions = 15,
  [switch]$Json
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path $ProjectsRoot)) { throw "projects root not found: $ProjectsRoot" }

$files = Get-ChildItem $ProjectsRoot -Filter *.jsonl -Recurse -ErrorAction SilentlyContinue
if ($SinceDays -gt 0) {
  $cut = (Get-Date).AddDays(-$SinceDays)
  $files = $files | Where-Object { $_.LastWriteTime -ge $cut }
}
if (-not $files) { throw "no transcripts found (SinceDays=$SinceDays)" }

$sessions = New-Object System.Collections.ArrayList
$tools    = @{}
$exts     = @{}
$skills   = @{}
$buckets  = [ordered]@{ '<50K'=0.0; '50-100K'=0.0; '100-150K'=0.0; '150-200K'=0.0; '>200K'=0.0 }

$totalCtx = 0.0
$floorCtx = 0.0
$totalTurns = 0
$readFull = 0
$readPartial = 0
$dupReadCalls = 0
$dupReadChars = 0.0
$reReadFiles = @{}
$blockChars = @{ tool_result=0.0; tool_use=0.0; assistant_text=0.0; user_text=0.0; system_reminder=0.0 }

function Add-Text($role, $s) {
  if (-not $s) { return }
  if ($role -eq 'assistant') { $script:blockChars.assistant_text += $s.Length; return }
  $rem = 0
  foreach ($m in [regex]::Matches($s, '(?s)<system-reminder>.*?</system-reminder>')) { $rem += $m.Length }
  $script:blockChars.system_reminder += $rem
  $script:blockChars.user_text += ($s.Length - $rem)
}

function Add-Tool($key, $chars) {
  if (-not $tools.ContainsKey($key)) {
    $tools[$key] = [PSCustomObject]@{ Tool=$key; Calls=0; Chars=0.0; Max=0 }
  }
  $tools[$key].Calls++
  $tools[$key].Chars += $chars
  if ($chars -gt $tools[$key].Max) { $tools[$key].Max = $chars }
}

function Get-ShellKind($cmd) {
  if ($null -eq $cmd) { return 'shell:other' }
  if ($cmd -match 'Unity.*batchmode|-executeMethod') { return 'shell:unity' }
  if ($cmd -match '\bgrep\b|\brg\b|Select-String')    { return 'shell:grep' }
  if ($cmd -match '\bcat\b|Get-Content|\bhead\b|\btail\b') { return 'shell:cat' }
  if ($cmd -match '\bls\b|Get-ChildItem|\bdir\b')     { return 'shell:ls' }
  if ($cmd -match '^\s*git\b')                        { return 'shell:git' }
  return 'shell:other'
}

$fileNo = 0
foreach ($f in $files) {
  $fileNo++
  Write-Progress -Activity 'token-audit' -Status "$fileNo / $($files.Count)  $($f.Name)" -PercentComplete ($fileNo / $files.Count * 100)

  $turns = 0; $cr = 0.0; $cw = 0.0; $out = 0.0; $peak = 0; $start = 0
  $toolName = @{}
  $shellCmd = @{}
  $readPath = @{}
  $seenPath = @{}

  foreach ($line in [System.IO.File]::ReadLines($f.FullName)) {

    if ($line -match '"usage"') {
      $a = 0; $b = 0
      if ($line -match '"cache_read_input_tokens":(\d+)')     { $a = [int]$Matches[1] }
      if ($line -match '"cache_creation_input_tokens":(\d+)') { $b = [int]$Matches[1] }
      if ($line -match '"output_tokens":(\d+)')               { $out += [int]$Matches[1] }
      $ctx = $a + $b
      if ($ctx -gt 0) {
        $turns++; $totalTurns++
        $cr += $a; $cw += $b
        $totalCtx += $ctx
        if ($start -eq 0) { $start = $ctx }
        $floorCtx += [math]::Min($ctx, $start)
        if ($ctx -gt $peak) { $peak = $ctx }
        if     ($ctx -lt 50000)  { $buckets['<50K']     += $ctx }
        elseif ($ctx -lt 100000) { $buckets['50-100K']  += $ctx }
        elseif ($ctx -lt 150000) { $buckets['100-150K'] += $ctx }
        elseif ($ctx -lt 200000) { $buckets['150-200K'] += $ctx }
        else                     { $buckets['>200K']    += $ctx }
      }
    }

    if ($line -notmatch '"message"') { continue }

    try { $o = $line | ConvertFrom-Json } catch { continue }
    if (-not $o.message) { continue }
    $content = $o.message.content
    if ($content -is [string]) { Add-Text $o.message.role $content; continue }

    foreach ($blk in $content) {
      switch ($blk.type) {

        'text' { Add-Text $o.message.role $blk.text }

        'tool_use' {
          $toolName[$blk.id] = $blk.name
          $blockChars.tool_use += ($blk.input | ConvertTo-Json -Depth 20 -Compress).Length
          if ($blk.name -eq 'Bash' -or $blk.name -eq 'PowerShell') { $shellCmd[$blk.id] = $blk.input.command }
          if ($blk.name -eq 'Skill') {
            $s = $blk.input.skill
            if ($s) { if ($skills.ContainsKey($s)) { $skills[$s]++ } else { $skills[$s] = 1 } }
          }
          if ($blk.name -eq 'Read') {
            $p = $blk.input.file_path
            $readPath[$blk.id] = $p
            if ($blk.input.offset -or $blk.input.limit) { $readPartial++ } else { $readFull++ }
            if ($seenPath.ContainsKey($p)) { $seenPath[$p]++ } else { $seenPath[$p] = 1 }
          }
        }

        'tool_result' {
          $t = $toolName[$blk.tool_use_id]
          if (-not $t) { $t = '(unknown)' }
          $chars = ($blk.content | ConvertTo-Json -Depth 20 -Compress).Length
          $blockChars.tool_result += $chars

          $key = $t
          if ($t -eq 'Bash' -or $t -eq 'PowerShell') { $key = Get-ShellKind $shellCmd[$blk.tool_use_id] }
          Add-Tool $key $chars

          if ($t -eq 'Read' -and $readPath.ContainsKey($blk.tool_use_id)) {
            $p = $readPath[$blk.tool_use_id]
            $e = [System.IO.Path]::GetExtension($p).ToLower()
            if (-not $e) { $e = '(none)' }
            if (-not $exts.ContainsKey($e)) { $exts[$e] = [PSCustomObject]@{ Ext=$e; Calls=0; Chars=0.0 } }
            $exts[$e].Calls++
            $exts[$e].Chars += $chars
            if ($seenPath[$p] -gt 1) { $dupReadCalls++; $dupReadChars += $chars }
          }
        }
      }
    }
  }

  foreach ($k in $seenPath.Keys) {
    if ($seenPath[$k] -gt 1) {
      $extra = $seenPath[$k] - 1
      if ($reReadFiles.ContainsKey($k)) { $reReadFiles[$k] += $extra } else { $reReadFiles[$k] = $extra }
    }
  }

  if ($turns -gt 0) {
    [void]$sessions.Add([PSCustomObject]@{
      Session = $f.BaseName.Substring(0, [math]::Min(8, $f.BaseName.Length))
      Project = $f.Directory.Name
      Date    = $f.LastWriteTime.ToString('yyyy-MM-dd')
      Turns   = $turns
      StartK  = [math]::Round($start / 1000)
      PeakK   = [math]::Round($peak / 1000)
      CtxM    = [math]::Round(($cr + $cw) / 1e6, 1)
      OutK    = [math]::Round($out / 1000)
    })
  }
}
Write-Progress -Activity 'token-audit' -Completed

$installed = @()
if (Test-Path $SkillsRoot) { $installed = Get-ChildItem $SkillsRoot -Directory | Select-Object -ExpandProperty Name }
$unused = $installed | Where-Object { -not $skills.ContainsKey($_) }

$descChars = 0
foreach ($n in $installed) {
  $p = Join-Path (Join-Path $SkillsRoot $n) 'SKILL.md'
  if (Test-Path $p) {
    $head = (Get-Content $p -TotalCount 15) -join ' '
    if ($head -match 'description:\s*(.*)') { $descChars += $Matches[1].Length }
  }
  $descChars += $n.Length
}

$avgCtx = if ($totalTurns) { $totalCtx / $totalTurns } else { 0 }
$sorted = $sessions | Sort-Object CtxM -Descending
$sumCtxM = ($sessions | Measure-Object CtxM -Sum).Sum
$blockTotal = ($blockChars.Values | Measure-Object -Sum).Sum

$bucketPct = [ordered]@{}
foreach ($k in '<50K','50-100K','100-150K','150-200K','>200K') {
  $bucketPct[$k] = if ($totalCtx) { [math]::Round($buckets[$k] / $totalCtx * 100, 1) } else { 0 }
}
$topTools = @($tools.Values | Sort-Object Chars -Descending | Select-Object -First 8 | ForEach-Object {
  [ordered]@{ Tool = $_.Tool; Calls = $_.Calls; MB = [math]::Round($_.Chars / 1MB, 2) } })
$readExts = @($exts.Values | Sort-Object Chars -Descending | Select-Object -First 5 | ForEach-Object {
  [ordered]@{ Ext = $_.Ext; Calls = $_.Calls; MB = [math]::Round($_.Chars / 1MB, 2) } })

$result = [ordered]@{
  GeneratedAt      = (Get-Date).ToString('s')
  SinceDays        = $SinceDays
  Sessions         = $sessions.Count
  Turns            = $totalTurns
  TotalCtxTokens   = [long]$totalCtx
  AvgCtxPerTurnK   = [math]::Round($avgCtx / 1000, 1)
  MedianStartK     = if ($sessions.Count) { ($sessions | Sort-Object StartK)[[int]($sessions.Count/2)].StartK } else { 0 }
  MedianPeakK      = if ($sessions.Count) { ($sessions | Sort-Object PeakK)[[int]($sessions.Count/2)].PeakK } else { 0 }
  PreamblePct      = if ($totalCtx) { [math]::Round($floorCtx / $totalCtx * 100, 1) } else { 0 }
  Over200KPct      = if ($totalCtx) { [math]::Round($buckets['>200K'] / $totalCtx * 100, 1) } else { 0 }
  ReadFull         = $readFull
  ReadPartial      = $readPartial
  DupReadCalls     = $dupReadCalls
  DupReadMB        = [math]::Round($dupReadChars / 1MB, 2)
  SkillDescChars   = $descChars
  UnusedSkills     = @($unused)
  BucketPct        = $bucketPct
  TopTools         = $topTools
  ReadExts         = $readExts
}

if ($Json) { $result | ConvertTo-Json -Depth 5; return }

"=============================================="
"  token-audit   $((Get-Date).ToString('yyyy-MM-dd HH:mm'))"
if ($SinceDays -gt 0) { "  range: last $SinceDays days" } else { "  range: all transcripts" }
"=============================================="
""
"--- ベースライン指標 ---"
"  セッション数                  : {0}" -f $result.Sessions
"  assistant ターン数            : {0}" -f $result.Turns
"  累計処理コンテキスト          : {0:N2}B トークン" -f ($totalCtx / 1e9)
"  1ターンあたり平均コンテキスト : {0}K" -f $result.AvgCtxPerTurnK
"  開始文脈の中央値              : {0}K" -f $result.MedianStartK
"  ピーク文脈の中央値            : {0}K" -f $result.MedianPeakK
"  固定前置きが占める割合        : {0}%" -f $result.PreamblePct
"  文脈>200K のターンが占める割合: {0}%" -f $result.Over200KPct
"  全文Read : 部分Read           : {0} : {1}" -f $result.ReadFull, $result.ReadPartial
"  同一ファイル再読み込み        : {0}回 / {1}MB" -f $result.DupReadCalls, $result.DupReadMB
"  Skill description 合計        : {0}字 (約{1}Kトークン)" -f $descChars, [math]::Round($descChars/3000.0,1)
""
"--- 文脈サイズ別の消費割合 ---"
foreach ($k in $buckets.Keys) {
  "  {0,-9} {1,6}%   ({2:N2}B)" -f $k, [math]::Round($buckets[$k] / $totalCtx * 100, 1), ($buckets[$k] / 1e9)
}
""
"--- 会話内容の内訳 ---"
$blockChars.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object {
  "  {0,-15} {1,7:N2}MB  {2,5}%" -f $_.Key, ($_.Value / 1MB), [math]::Round($_.Value / $blockTotal * 100, 1)
}
""
"--- ツール別 tool_result 実量 ---"
$tools.Values | Sort-Object Chars -Descending | Select-Object -First 15 |
  Format-Table @{n='Tool';e={$_.Tool}}, @{n='Calls';e={$_.Calls}},
               @{n='MB';e={[math]::Round($_.Chars/1MB,2)}},
               @{n='AvgChars';e={[math]::Round($_.Chars/$_.Calls)}},
               @{n='MaxChars';e={$_.Max}} -AutoSize | Out-String
""
"--- Read の拡張子別 ---"
$exts.Values | Sort-Object Chars -Descending | Select-Object -First 10 |
  Format-Table @{n='Ext';e={$_.Ext}}, @{n='Calls';e={$_.Calls}},
               @{n='MB';e={[math]::Round($_.Chars/1MB,2)}},
               @{n='AvgChars';e={[math]::Round($_.Chars/$_.Calls)}} -AutoSize | Out-String
""
"--- 再読み込みが多いファイル（初回を除く回数）---"
$reReadFiles.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 10 |
  ForEach-Object { "  {0,4}x  {1}" -f $_.Value, (Split-Path $_.Key -Leaf) }
""
"--- コンテキスト消費が大きいセッション 上位$TopSessions ---"
$sorted | Select-Object -First $TopSessions | Format-Table -AutoSize | Out-String
if ($sumCtxM -gt 0) {
  "  上位10セッションの占有率 : {0}%" -f [math]::Round((($sorted | Select-Object -First 10 | Measure-Object CtxM -Sum).Sum / $sumCtxM * 100), 1)
  "  上位25セッションの占有率 : {0}%" -f [math]::Round((($sorted | Select-Object -First 25 | Measure-Object CtxM -Sum).Sum / $sumCtxM * 100), 1)
}
""
"--- 起動実績のある Skill ---"
$skills.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { "  {0,3}x  {1}" -f $_.Value, $_.Key }
""
"--- 起動実績ゼロの Skill（毎ターン description だけ読まれている）---"
if ($unused) { $unused | ForEach-Object { "  $_" } } else { "  (なし)" }
""
