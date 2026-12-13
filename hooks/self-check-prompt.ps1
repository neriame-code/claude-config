[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$null = [Console]::In.ReadToEnd()
$text = "返答で案・計画・差分・実施の可否を出すなら、出す前に自分に問う。" +
  "見落としはないか。もっとよい解はないか。自信を持って「はい」と言えるか。" +
  "言えないなら、確かめるか考え直してから出す。考え直して変わった点があれば、それだけを短く添える。"
$out = @{ hookSpecificOutput = @{ hookEventName = 'UserPromptSubmit'; additionalContext = $text } }
$out | ConvertTo-Json -Compress -Depth 3
exit 0
