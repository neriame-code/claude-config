---
name: decision-log
description: 設計判断・技術選定を ADR 形式で記録・管理する。/decision-log で起動する。
disable-model-invocation: true
---

# Decision Log

## 保存場所とファイル名

- プロジェクトの `docs/adr/` に保存する(なければ作成する。別の慣習が
  既にあるプロジェクトではそちらに従う)
- ファイル名: `NNNN-短いスラッグ.md`(連番は既存の最大+1、4桁ゼロ埋め)

## フォーマット

書式はC:/dev/claude-home/docs/knowledge-format.md の「Markdown 文書の書式（OKF）」に従う。

```markdown
---
type: Decision
title: "NNNN: <決定を一文で>"
description: <何についての決定か。開くべきかを判断できる1文>
---

# NNNN: <決定を一文で>

- 日付: YYYY-MM-DD

## 背景
どんな問題・制約があったか。

## 決定
何をすることにしたか。

## 検討した選択肢
- 案A: 概要 — 却下理由
- 案B: 概要 — 却下理由

## 影響
この決定で楽になること・引き受けたコスト・見直しの条件。
```

- 採用中の ADR には `status` を書かない（OKF では無いときは stable）。
- 廃止した ADR は消さず、frontmatter に `status: deprecated` と `superseded_by: NNNN-スラッグ.md`（置き換えた ADR）を足す。

## ワークフロー

1. 会話の流れから、背景・選択肢・却下理由を再構成する。
   **ユーザーが述べていない却下理由を捏造しない** — 不明な点は確認するか
   「未記録」と書く
2. 既存ADRを確認し、矛盾・置き換えがあれば旧ADRの frontmatter に
   `status: deprecated` と `superseded_by: <新ADRのファイル名>` を足す。旧ADRの本文は書き換えない
3. ADRを書く。docs/adr/ を新しく作ったときは、docs/index.md に adr/ を足す。
   本文は `node C:/dev/claude-home/skills/okf-migrate/scripts/okf-check.mjs docs --print-index` の出力を使う
4. 要点をユーザーに報告する

## 注意

- ADRは「決定」の記録であり、検討中のメモではない。決まっていないものは書かない
- 相対日付(「先週」「このあいだ」)は絶対日付に直して書く
- 1ファイル1決定。複数の決定が混ざっていたら分割する
