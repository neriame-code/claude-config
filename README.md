# claude-config

Claude Code の個人設定（`CLAUDE_CONFIG_DIR` で指す設定フォルダ）です。普段どうやって Claude を使っているかが見られます

## 構成

| パス | 中身 |
|---|---|
| `CLAUDE.md` | 全プロジェクト共通でClaudeに守らせる要求（会話から何を残すか、変更の範囲、報告の仕方、コミットの方針など）。変えるには自分の承認が要る |
| `preferences.md` | Claudeが会話から読み取った好み。Claudeが承認なしで書き換える（40行まで） |
| `settings.json` | モデル・言語・hook・ステータスラインの設定 |
| `skills/` | 作業ごとのSkill。Unity開発、コードレビュー、文書の推敲、記録の整理など |
| `agents/` | サブエージェントの定義 |
| `hooks/` | `settings.json` から呼ぶスクリプト（hook、ステータスラインなど） |
| `output-styles/` | 返答の文体の指定と見本 |
| `docs/` | 運用についての文書 |

memory・会話記録・キャッシュなど、このPCでしか使わないファイルは `.gitignore` で除外

## Claude を共同作成者に入れない理由

コミットや PR に Claude の名前（`Co-Authored-By: Claude` など）を付けていません。Claude がやったことも含めて、全責任は自分が負うという意思表明です。ほかのリポジトリでも同様
