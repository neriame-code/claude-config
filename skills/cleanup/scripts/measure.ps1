$b = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
$rows = @()
foreach ($f in "preferences.md", "CLAUDE.md") {
    $rows += [pscustomobject]@{ Item = $f; Chars = (Get-Content (Join-Path $b $f) -Raw -Encoding utf8).Length }
}
$total = 0
foreach ($s in Get-ChildItem (Join-Path $b "skills\*\SKILL.md")) {
    $d = Get-Content $s.FullName -Encoding utf8 | Where-Object { $_ -like "description:*" } | Select-Object -First 1
    $n = if ($d) { $d.Length } else { 0 }
    $total += $n
    $rows += [pscustomobject]@{ Item = "skill:" + $s.Directory.Name; Chars = $n }
}
foreach ($a in Get-ChildItem (Join-Path $b "agents\*.md") -ErrorAction SilentlyContinue) {
    $d = Get-Content $a.FullName -Encoding utf8 | Where-Object { $_ -like "description:*" } | Select-Object -First 1
    $n = if ($d) { $d.Length } else { 0 }
    $total += $n
    $rows += [pscustomobject]@{ Item = "agent:" + $a.BaseName; Chars = $n }
}
$rows += [pscustomobject]@{ Item = "(descriptions total)"; Chars = $total }
$rows | Sort-Object Chars -Descending | Format-Table -AutoSize
