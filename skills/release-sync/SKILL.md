---
name: release-sync
description: Crabundance で release ブランチに修正・調整を入れ、開発ブランチへ取り込む。「release で直して」「リリース版に入れて」「release を取り込んで」で発動する。release が正、開発ブランチは追従する側。
---

# release で直して開発ブランチへ取り込む

Crabundance はリリース版（`release`）が正。修正・バランス調整は release で行い、
開発ブランチ（例: `shell-rebirth`）へマージで反映する。ブランチは切り替えず、worktree を使う。

| 場所 | ブランチ |
|---|---|
| `C:\dev\Crabundance-release` | release |
| `C:\dev\Crabundance` | 開発ブランチ |

## 1. 前提を確認する

```powershell
git -C C:\dev\Crabundance worktree list
git -C C:\dev\Crabundance-release fetch origin
git -C C:\dev\Crabundance-release status --short --branch
```

- worktree が無ければ `git -C C:\dev\Crabundance worktree add C:\dev\Crabundance-release release` で作る。
- release が `origin/release` より遅れていれば `git -C C:\dev\Crabundance-release pull --ff-only`。
  早送りできない（分岐している）ときは止めてユーザーに報告する。
- release の worktree に未コミットの変更があれば、何の変更かをユーザーに確認してから進む。

## 2. release で修正する

- ファイルの編集は `C:\dev\Crabundance-release` 配下に対して行う。開発側のパスを触らない。
- バランス調整の計測は balance-tune Skill を release に向けて使う（`BALSIM_PROJECT=C:/dev/Crabundance-release`）。
  release の BalanceSim は通常レポート（`progression`）だけで、多周回（`rebirth`）は無い。
  Unity で確かめるときは EditMode の `ProgressionSimulatorTests.RunProgressionSimulation` を Test Runner で回す。
- コミット前に `dotnet build C:\dev\Crabundance-release\Tools\BalanceSim` でロジック側のコンパイルが通るか確かめる。
- Unity での確認が要る作業は、ユーザーが Unity Hub で `C:\dev\Crabundance-release` を開いて行う。

## 3. release にコミットして push する

- 修正を報告し、ユーザーからコミットの指示を受けてからコミットする。
- コミットは commit-organize Skill の流儀で、release の worktree で行う。
- push（`git -C C:\dev\Crabundance-release push origin release`）の前に毎回ユーザーに確認する。

## 4. 開発ブランチへ取り込む

```powershell
git -C C:\dev\Crabundance status --short --branch
git -C C:\dev\Crabundance merge release -m "release を取り込む"
```

- マージメッセージは `release を取り込む` で固定（既存の履歴に合わせる）。
- 開発側の未コミットの変更と重なって merge が拒否されたら、止めて重なったファイルを報告する。
  stash や一時コミットを勝手にしない。
- 衝突したら解消せずに止め、衝突したファイルと両側の変更の要旨を報告する。
  解消方針はユーザーが決める。`git merge --abort` も確認してから。
- 開発ブランチの push はユーザーに確認してから。

## 5. 取り込み後の確認

- `dotnet build C:\dev\Crabundance\Tools\BalanceSim` でロジック側のコンパイルが通るか確かめる。
- Unity 側（シーン・プレハブ・EditMode テスト）はこの手順では確かめていない。報告に「未検証」と書く。
