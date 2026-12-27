[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$null = [Console]::In.ReadToEnd()
$text = "返答で案・計画・差分・実施の可否を出すなら、出す前に自分に問う。" +
  "見落としはないか。もっとよい解はないか。自信を持って「はい」と言えるか。" +
  "言えないなら、確かめるか考え直してから出す。考え直して変わった点があれば、それだけを短く添える。" +
  "ユーザーの案に賛成するときや Claude の案を取り下げるときは、Claude が元の案を勧めた理由が今も当てはまるかを先に確認し、" +
  "まだ当てはまる理由とユーザーの案の欠点を、結論と一緒に書く。"
$out = @{ hookSpecificOutput = @{ hookEventName = 'UserPromptSubmit'; additionalContext = $text } }
$out | ConvertTo-Json -Compress -Depth 3
exit 0
