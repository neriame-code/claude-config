---
type: Reference
title: 記録の置き場所と Markdown 文書の書式
description: 記録をどこに置くか、知識文書を OKF v0.3 でどう書くか。memory・docs・Skill・計画書を書く・移す・検査するときに読む。
---

# 記録の置き場所と Markdown 文書の書式

## 記録の置き場所

- ユーザーが決めた全体の要求 → `C:/dev/claude-home/CLAUDE.md`。差分を提示して承認を得てから書く。
- 会話から読み取った全体の好み → `C:/dev/claude-home/preferences.md`。残す条件と上限は CLAUDE.md の「会話から何を残すか」。
- そのプロジェクトで毎回守る規則（振る舞い・制約）→ `<プロジェクト>/.claude/CLAUDE.md`。git の全体除外で除かれる。
  人間用のファイルなので、書くときは差分を提示して承認を得る。
  プロジェクト直下の CLAUDE.md は新規に作らない（既存のものはそのまま使う）。
- そのプロジェクトに閉じた決定・事実・経緯 → プロジェクトの memory。
- 再現したい手順 → Skill。参照するだけの資料 → リポジトリ内のドキュメント。
- 用が済めば消す作業文書（実装計画・引き継ぎ資料・途中経過・調査メモ）→ プロジェクトの .claude/work/。必要になったときに作る。
- Claude 用と人間用の区別、それぞれの承認の要否は CLAUDE.md の「変更の範囲」。
- CLAUDE.md・preferences.md・Skill・memory・docs・hook の構成を変えるとき（知識を足す・移す・まとめる、検証を足す）は、
  先に [document-as-code.md](document-as-code.md) を読む。

## Markdown 文書の書式（OKF）

- 原文: https://github.com/open-knowledge-format/open-knowledge-format/blob/main/SPEC.md
- 対象外: SKILL.md、CLAUDE.md、preferences.md、AGENTS.md、README.md、エージェント定義、MEMORY.md。
  これらは Claude Code や各ツールの書式に従う。
- 1ファイル1概念。frontmatter に `type`・`title`・`description` を必ず書く。
  - description は、そのファイルを開くべきかを判断できる1文。
  - `status` は draft / deprecated のときだけ書く。廃止する人間用の文書は消さず、
    `status: deprecated` と `superseded_by: <後継のパス>` を書く。Claude 用のファイルは消してよい。
  - 計画書・ステップ・引き継ぎ資料（Plan / Handoff）は .claude/work/ に置く。計画が閉じたら
    （公開とタグ付けが済んだら）決定と理由だけを docs の Decision 文書に移し（承認を得る）、残りは消す。
  - 知らないキーは消さない。独自キーは `x-<名前>-<キー>` にする。
  - `:` や `#` を含む値、数字・真偽値・日付に見える値はダブルクォートで囲む。
- type の語彙: Spec（仕様・ルール）/ Design（設計・方針・考察）/ Plan（実装計画）/
  Decision（決定記録）/ Handoff（引き継ぎ）/ Playbook（手順書）/ Idea（案）/ Reference（参照資料）。
  memory は metadata.type と同じ値（user / feedback / project / reference）を
  トップレベルの `type` にも書く。
- memory 同士の関連は `[[name]]` で張る。それ以外の文書間リンクは `[text](相対パス)` で張る。
- 文書ディレクトリの直下に `index.md`（frontmatter に `okf_version: "0.3"`）を置き、
  文書を足したら更新する。memory（MEMORY.md が索引）と .claude/work/ には置かない。
- 既存の文書を OKF に移すときは okf-migrate Skill を使う。
