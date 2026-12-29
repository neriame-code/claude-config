---
name: okf-migrate
description: 既存プロジェクトの memory と docs などの知識文書を OKF v0.3（Open Knowledge Format）の書式に移す。走査し、変換表で合意を取り、frontmatter だけを書き足し、スクリプトで検証する。「OKF にして」「OKF 仕様に揃えて」「ドキュメントを OKF に変換」「memory を OKF に」で発動する。
---

# okf-migrate

書式の規定（対象、必須キー、type の語彙、リンク、index.md）は、C:/dev/claude-home/docs/knowledge-format.md の「Markdown 文書の書式（OKF）」節が正。この Skill は、既存のファイルをそれに合わせる手順だけを持つ。

## OKF v0.3 の要点

原文: https://github.com/open-knowledge-format/open-knowledge-format/blob/main/SPEC.md
（GoogleCloudPlatform/open-knowledge-format は廃止され、上に移った）

- バンドル = `.md` のディレクトリ木。1ファイル1概念。概念 ID はバンドルルートからのパス（`.md` を除く）。
- frontmatter はファイル1行目の `---` から次の `---` まで。YAML のマッピング。仕様上の必須は `type` だけで、値は自由。
- frontmatter の無い `.md` は違反ではなく「概念ではない」扱いになる。
- 知らないキーは消さない。独自キーは `x-<producer>-<name>` にする。
- リンクは `[text](path)`。`/` 始まりはバンドルルートから、それ以外はそのファイルの場所から解決する。`[[...]]` はリンクとして扱われない。
- `index.md` と `log.md` は予約名で、概念には使えない。frontmatter を持てるのはルートの `index.md` だけ（`okf_version: "0.3"`、`title`、`description`）。
- 廃止は `status: deprecated` と `superseded_by: <パス>`。ファイルは消さない。

## バンドルの単位

別々のバンドルとして扱う。

- 文書ディレクトリ（通常は `docs/`）。どれが文書ディレクトリか分からないときは確認する。
- memory: `C:/dev/claude-home/projects/<project>/memory/`

## 触らないもの

- SKILL.md、CLAUDE.md、preferences.md、AGENTS.md、README.md、エージェント定義、MEMORY.md。frontmatter を足さない。
- 本文。この Skill で書き換えるのは frontmatter と、新しく作る文書ディレクトリの `index.md` だけ。
  - 例外: 予約名（`index.md` / `log.md`）を概念として使っているファイルのリネーム。承認を得てから行い、参照も追従させる。
- memory の `[[name]]`。Markdown リンクに置き換えない。

## ワークフロー

### 1. 走査

バンドルごとに実行する。

```
node C:/dev/claude-home/skills/okf-migrate/scripts/okf-check.mjs <bundle-root>
```

- 既定では `type,title,description` を必須として調べる。変えるときは `--require type` のように渡す。
- 区分の意味:
  - 概念 = `type` あり
  - typeなし = frontmatter はあるが `type` が無い
  - 非概念 = frontmatter が無い
  - 予約 = `index.md` / `log.md`
- `E` はエラー、`W` は警告。

### 2. 変換表を作り、合意を取る

ファイルごとに「パス｜今の区分｜足す type｜title｜description（案）」を表にして、本文に出す。文書の分は承認を AskUserQuestion で取る。memory は Claude 用なので、承認を待たずに手順3へ進み、報告で件数と例外を挙げる。

- **memory**
  - `type`: `metadata.type` と同じ値（user / feedback / project / reference）。
  - `title`: MEMORY.md でそのファイルを指しているリンク文字列。
  - `description`: 既存のものをそのまま使う。
  - `name` と `metadata` は残す。
  - ここは判断が要らないので、表は件数と例外だけにしてよい。
- **文書**
  - `type`: 本文を読み、docs/knowledge-format.md の「Markdown 文書の書式（OKF）」の語彙から選ぶ。判断が要るのでスクリプトにしない。
  - `title`: 先頭の `#` 見出し。見出しが無ければ内容から付ける。
  - `description`: そのファイルを開くべきかを判断できる1文。
  - 語彙に合わないファイル、2つの type にまたがるファイルは、表で挙げて確認する。
- 予約名との衝突があれば、ここで挙げる。

### 3. 書き足す

- memory は `node C:/dev/claude-home/skills/okf-migrate/scripts/okf-mem.mjs <memory-dir>` で書き足す。
  - `metadata.type` をトップレベルの `type` に、MEMORY.md のリンク文字列を `title`（ダブルクォート付き）にして、frontmatter の先頭に足す。改行コードはファイルに合わせる。
  - 出力: `OK` 書き足した / `SKIP` トップレベルに `type` か `title` が既にある / `MISSING` `metadata.type` か MEMORY.md の行が無い / `NOFM` frontmatter が無い。
  - `MISSING` と `NOFM` は手で足す。
- frontmatter が無いファイルには、先頭に新しいブロックを足す。
- 既に frontmatter があるファイルでは、既存のキーの値・順序・書き方を変えない。足りないキーをブロックの先頭に足し、再整形はしない。
- `:` や `#` を含む値、数字・真偽値・日付に見える値は、ダブルクォートで囲む。
- 文書ディレクトリに `index.md` を作る。
  - 本文は `node C:/dev/claude-home/skills/okf-migrate/scripts/okf-check.mjs <bundle-root> --print-index` の出力を使う（type ごとの見出しと `* [title](path) - description`）。
  - frontmatter は `okf_version: "0.3"`、`title`、`description`。
  - 既に `index.md` があれば、frontmatter を保ったまま本文だけ差し替える。
- memory には `index.md` を作らない。

### 4. 検証

手順1と同じコマンドで再走査し、エラーが 0 であることを確かめる。警告は一覧にして報告する。リンク切れは本文側の問題なので、ここでは直さない。

## スクリプトが見ないこと

- YAML の完全な構文検査ではない。見るのは次の項目だけ。
  - トップレベルのキーの形と重複
  - 引用符・括弧の閉じ
  - 引用符なしの値に含まれる `: `
  - 記号で始まる値
  - タブ字下げ
- 入れ子の中身は、1段の `key: value` と `- 値` しか見ない。
- `[[...]]` は数えるだけで、切れは見ない。memory の `[[name]]` の切れは cleanup（対象 memory）で見る。
- `type` の値が語彙に入っているかは見ない。手順2で人が見る。

## 報告

- 変えたファイルの一覧（バンドルごと）
- 検証の結果（エラー数、警告の内訳）
- スクリプトが見ないことのうち、今回手で確かめていないもの
