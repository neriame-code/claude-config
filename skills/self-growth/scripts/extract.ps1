# .claude のセッション履歴(JSONL)から「人間の発話」「Skill/コマンド使用」を抽出し、
# 永続コーパス(~/.claude/growth/corpus)を生成する。self-growth スキルの前処理。
# 生履歴が自動クリーンアップで消えてもコーパスは残る。差分実行対応。
param(
    [string]$ProjectsDir = (Join-Path (Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent) 'projects'),
    [string]$GrowthDir   = (Join-Path (Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent) 'growth')
)

$ErrorActionPreference = 'Stop'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$corpusDir = Join-Path $GrowthDir 'corpus'
$statePath = Join-Path $GrowthDir 'state.json'
New-Item -ItemType Directory -Force $corpusDir | Out-Null

# state.json: 処理済みセッションの mtime。変わっていなければスキップする
$state = @{}
if (Test-Path $statePath) {
    $json = [System.IO.File]::ReadAllText($statePath) | ConvertFrom-Json
    if ($json.files) {
        foreach ($p in $json.files.PSObject.Properties) { $state[$p.Name] = $p.Value.mtime }
    }
}

function Clean-Utterance([string]$raw) {
    # ハーネスが差し込む付随ブロックを除去し、人間が打った本文だけ残す
    $t = [regex]::Replace($raw, '(?s)<system-reminder>.*?</system-reminder>', '')
    $t = [regex]::Replace($t, '(?s)<local-command-caveat>.*?</local-command-caveat>', '')
    $t = [regex]::Replace($t, '(?s)<ide_[a-z_]+>.*?</ide_[a-z_]+>', '')
    $t = $t.Trim()
    if ($t -eq '') { return $null }
    if ($t.StartsWith('Caveat: The messages below')) { return $null }
    if ($t.StartsWith('[Request interrupted')) { return $null }
    if ($t.StartsWith('This session is being continued from a previous')) { return $null }
    if ($t -match '^<local-command-stdout>') { return $null }
    if ($t.Length -gt 1500) {
        $full = $t.Length
        $t = $t.Substring(0, 1500) + ('...(省略、全{0}文字)' -f $full)
    }
    return $t
}

$processed = 0; $skippedFiles = 0

foreach ($projDir in Get-ChildItem $ProjectsDir -Directory) {
    foreach ($f in Get-ChildItem $projDir.FullName -Filter *.jsonl -File) {
        $key = "$($projDir.Name)|$($f.BaseName)"
        $mtime = $f.LastWriteTimeUtc.ToString('o')
        if ($state[$key] -eq $mtime) { $skippedFiles++; continue }

        $utter    = New-Object System.Collections.Generic.List[string]
        $skills   = @{}
        $commands = @{}
        $cwd = ''
        $sessionDate = $null

        foreach ($line in [System.IO.File]::ReadLines($f.FullName)) {
            # Skill呼び出し(assistantのtool_use)。全行のJSONパースは重すぎるため正規表現で拾う
            if ($line -match '"name":"Skill"' -and $line -match '"skill":"([\w:.-]+)"') {
                $name = $Matches[1]
                $skills[$name] = [int]$skills[$name] + 1
            }
            if ($line -notmatch '"type":"user"') { continue }
            if ($line -match '"isSidechain":true') { continue }    # サブエージェントへの入力は人間の発話ではない
            if ($line -match '"isMeta":true') { continue }
            if ($line -match '"type":"tool_result"') { continue }  # userロールだが機械生成のツール結果

            try { $j = $line | ConvertFrom-Json } catch { continue }
            if ($j.type -ne 'user') { continue }
            if ($cwd -eq '' -and $j.cwd) { $cwd = $j.cwd }

            $ts = $null
            if ($j.timestamp) {
                try {
                    $ts = [DateTimeOffset]::Parse($j.timestamp,
                        [Globalization.CultureInfo]::InvariantCulture).ToLocalTime()
                } catch {}
            }
            if ($ts -and -not $sessionDate) { $sessionDate = $ts }

            $c = $j.message.content
            $text = $null
            if ($c -is [string]) { $text = $c }
            elseif ($c -is [System.Array]) {
                $parts = foreach ($blk in $c) { if ($blk.type -eq 'text') { $blk.text } }
                if ($parts) { $text = $parts -join "`n" }
            }
            if (-not $text) { continue }

            # スラッシュコマンド実行は発話と区別して記録する
            if ($text -match '<command-name>([^<]+)</command-name>') {
                $cmd = $Matches[1].Trim()
                $commands[$cmd] = [int]$commands[$cmd] + 1
                $cmdArgs = ''
                if ($text -match '(?s)<command-args>(.*?)</command-args>') { $cmdArgs = $Matches[1].Trim() }
                if ($cmdArgs) {
                    $cleanArgs = Clean-Utterance $cmdArgs
                    if ($cleanArgs) {
                        $prefix = if ($ts) { '- [{0:MM-dd HH:mm}] ' -f $ts } else { '- ' }
                        $utter.Add($prefix + ('[コマンド] {0} {1}' -f $cmd, ($cleanArgs -replace "`r?`n", "`n  ")))
                    }
                }
                continue
            }

            $clean = Clean-Utterance $text
            if (-not $clean) { continue }
            $prefix = if ($ts) { '- [{0:MM-dd HH:mm}] ' -f $ts } else { '- ' }
            $utter.Add($prefix + ($clean -replace "`r?`n", "`n  "))
        }

        $state[$key] = $mtime
        if ($utter.Count -eq 0 -and $skills.Count -eq 0 -and $commands.Count -eq 0) { continue }

        $outDir = Join-Path $corpusDir $projDir.Name
        New-Item -ItemType Directory -Force $outDir | Out-Null
        $dateStr   = if ($sessionDate) { $sessionDate.ToString('yyyy-MM-dd') } else { $f.LastWriteTime.ToString('yyyy-MM-dd') }
        $skillStr  = (($skills.Keys   | Sort-Object | ForEach-Object { '{0}:{1}' -f $_, $skills[$_] })   -join ' ')
        $cmdStr    = (($commands.Keys | Sort-Object | ForEach-Object { '{0}:{1}' -f $_, $commands[$_] }) -join ' ')

        $sb = New-Object System.Text.StringBuilder
        [void]$sb.AppendLine('---')
        [void]$sb.AppendLine('project: ' + $(if ($cwd) { $cwd } else { $projDir.Name }))
        [void]$sb.AppendLine('session: ' + $f.BaseName)
        [void]$sb.AppendLine('date: ' + $dateStr)
        [void]$sb.AppendLine('utterances: ' + $utter.Count)
        [void]$sb.AppendLine('skills: ' + $skillStr)
        [void]$sb.AppendLine('commands: ' + $cmdStr)
        [void]$sb.AppendLine('---')
        foreach ($u in $utter) { [void]$sb.AppendLine($u) }

        [System.IO.File]::WriteAllText((Join-Path $outDir ($f.BaseName + '.md')), $sb.ToString(), $utf8NoBom)
        $processed++
    }
}

# state.json 保存
$filesOut = @{}
foreach ($k in $state.Keys) { $filesOut[$k] = @{ mtime = $state[$k] } }
$stateOut = @{ lastRun = (Get-Date).ToString('o'); files = $filesOut }
[System.IO.File]::WriteAllText($statePath, ($stateOut | ConvertTo-Json -Depth 4), $utf8NoBom)

# stats.md はコーパス全体から毎回作り直す(元のJSONLが消えた後もコーパスから集計できる)
$skillAgg = @{}; $cmdAgg = @{}; $projAgg = @{}
$totalUtter = 0; $totalSessions = 0

foreach ($md in Get-ChildItem $corpusDir -Recurse -Filter *.md -File) {
    $head = Get-Content $md.FullName -TotalCount 7 -Encoding UTF8
    $projName = $md.Directory.Name
    $date = ''; $u = 0; $skillToks = @(); $cmdToks = @()
    foreach ($l in $head) {
        if ($l -match '^date: (.+)$')       { $date = $Matches[1] }
        elseif ($l -match '^utterances: (\d+)$') { $u = [int]$Matches[1] }
        elseif ($l -match '^skills: (.+)$')   { $skillToks = $Matches[1] -split ' ' }
        elseif ($l -match '^commands: (.+)$') { $cmdToks = $Matches[1] -split ' ' }
    }
    $totalSessions++; $totalUtter += $u
    if (-not $projAgg[$projName]) { $projAgg[$projName] = @{ sessions = 0; utter = 0; min = $date; max = $date } }
    $pa = $projAgg[$projName]
    $pa.sessions++; $pa.utter += $u
    if ($date -and ($date -lt $pa.min -or -not $pa.min)) { $pa.min = $date }
    if ($date -gt $pa.max) { $pa.max = $date }

    foreach ($tok in $skillToks) {
        if ($tok -match '^(.+):(\d+)$') {
            $n = $Matches[1]; $cnt = [int]$Matches[2]
            if (-not $skillAgg[$n]) { $skillAgg[$n] = @{ count = 0; last = '' } }
            $skillAgg[$n].count += $cnt
            if ($date -gt $skillAgg[$n].last) { $skillAgg[$n].last = $date }
        }
    }
    foreach ($tok in $cmdToks) {
        if ($tok -match '^(.+):(\d+)$') {
            $n = $Matches[1]; $cnt = [int]$Matches[2]
            if (-not $cmdAgg[$n]) { $cmdAgg[$n] = @{ count = 0; last = '' } }
            $cmdAgg[$n].count += $cnt
            if ($date -gt $cmdAgg[$n].last) { $cmdAgg[$n].last = $date }
        }
    }
}

$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine('# 抽出コーパス統計')
[void]$sb.AppendLine('')
[void]$sb.AppendLine(('最終更新: {0} / セッション {1}件 / 発話 {2}件' -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), $totalSessions, $totalUtter))
[void]$sb.AppendLine('')
[void]$sb.AppendLine('## プロジェクト別')
[void]$sb.AppendLine('| プロジェクト | セッション | 発話 | 期間 |')
[void]$sb.AppendLine('|---|---|---|---|')
foreach ($k in ($projAgg.Keys | Sort-Object { $projAgg[$_].sessions } -Descending)) {
    $pa = $projAgg[$k]
    [void]$sb.AppendLine(('| {0} | {1} | {2} | {3}〜{4} |' -f $k, $pa.sessions, $pa.utter, $pa.min, $pa.max))
}
[void]$sb.AppendLine('')
[void]$sb.AppendLine('## Skill使用回数')
[void]$sb.AppendLine('| Skill | 回数 | 最終使用日 |')
[void]$sb.AppendLine('|---|---|---|')
foreach ($k in ($skillAgg.Keys | Sort-Object { $skillAgg[$_].count } -Descending)) {
    [void]$sb.AppendLine(('| {0} | {1} | {2} |' -f $k, $skillAgg[$k].count, $skillAgg[$k].last))
}
[void]$sb.AppendLine('')
[void]$sb.AppendLine('## コマンド使用回数')
[void]$sb.AppendLine('| コマンド | 回数 | 最終使用日 |')
[void]$sb.AppendLine('|---|---|---|')
foreach ($k in ($cmdAgg.Keys | Sort-Object { $cmdAgg[$_].count } -Descending)) {
    [void]$sb.AppendLine(('| {0} | {1} | {2} |' -f $k, $cmdAgg[$k].count, $cmdAgg[$k].last))
}
[System.IO.File]::WriteAllText((Join-Path $GrowthDir 'stats.md'), $sb.ToString(), $utf8NoBom)

'抽出完了: 新規/更新 {0}件, スキップ(変更なし) {1}件' -f $processed, $skippedFiles
'コーパス: {0}' -f $corpusDir
'統計:     {0}' -f (Join-Path $GrowthDir 'stats.md')
