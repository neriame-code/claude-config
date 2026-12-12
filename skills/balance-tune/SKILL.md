---
name: balance-tune
description: Crabundance のバランス値を、.NET のシミュレータ（Tools/BalanceSim）で振って比較する。「バランスを調整して」「進行を速く/遅くしたい」「滞在時間の配分を変えたい」で発動する。
---

# バランス調整（シミュレータ探索）

ツールは `C:/dev/tools/balance-sim/`。シミュレータ本体はリポジトリの `Tools/BalanceSim`（.NET）で、
Unity を使わずにコマンドラインで回す。1回の実行は通常レポートで約4秒（ビルド込み）。Unity は開いたままでよい。

## 測る対象

既定は開発ブランチ（`C:/dev/Crabundance`）。リリース版に入れる調整は release を測る（release-sync Skill の流儀）。

```bash
# release を測る。採用値の書き込みも C:/dev/Crabundance-release 側に行う
BALSIM_PROJECT=C:/dev/Crabundance-release bash /c/dev/tools/balance-sim/run_sim.sh rel_g52 GradeCostMult=52
```

- release の BalanceSim は通常レポートだけ。`BALSIM_MODE=rebirth`（多周回）は開発側でしか動かない。
- 出力先（`runs/`）は両者で共通なので、ラベルで区別する（例: release は `rel_` を付ける）。

## 実行

```bash
# 1本走らせる（引数なし = 現在の Balance.cs のまま実行）
bash /c/dev/tools/balance-sim/run_sim.sh <ラベル> [key=value ...]

# 結果を表にする（ペルソナ: 最適ボット / カジュアル / 放置専）
bash /c/dev/tools/balance-sim/summarize.sh 最適ボット <ラベル> <ラベル> ...
```

`key` は `Balance.cs` の `static readonly` 名をそのまま打つ。そこに無ければ
ProgressionSimulator.cs の `const` 定数として扱う。差し替えは写しに対して行い、リポジトリのファイルは書き換えない。

```bash
# 例: グレードコスト倍率と脱皮必要レベルを振る
bash /c/dev/tools/balance-sim/run_sim.sh g52p22 GradeCostMult=52 PrestigeLvPerGrade=22

# 例: 想定プレイヤー像を変える（ゲーム側の数値ではない）
bash /c/dev/tools/balance-sim/run_sim.sh sess4 SessionsPerDay=4 ActivePlayRatio=0.0625
```

ラベルが違えば並列に実行できる（写しとビルド出力をラベルごとに分けている）。

### 多周回（転生と殻の盤面）

```bash
# 既定は最適ボットだけ。全ペルソナは RebirthPersonaMask=7
BALSIM_MODE=rebirth bash /c/dev/tools/balance-sim/run_sim.sh <ラベル> RebirthPersonaMask=7 [key=value ...]

# ペルソナごとに1周1行へ縮め、終了行と「取り切り:」の行を出す（every で間引く）
bash /c/dev/tools/balance-sim/rebirth_summary.sh <ラベル> [every]
```

- 1周1行の中身: G*・f・殻・その周回の購入 Lv と累計・越えた関所の累計。周回を始めたセッションの中で転生した周回は末尾に ` *`
- spec のキー（`StageCosts=1,2,4` / `CostGrowth` / `GateCostMult` / `PerNodeStrength`）を渡すと、盤面を spec から生成して測る。env `BALSIM_SPEC`（spec の写しのパス）か `BALSIM_GENERATE=1` でも生成する。既定は `ShellBoardData.asset` を読む
- 最適ボットは1本40〜50分かかる（2026-11 時点）。カジュアルは約10分、放置専は約2分
- 見方と評価基準は `Assets/docs/decisions/shell_rebirth.md` の 2-8

```bash
# 例: 複数本を並列に走らせる
bash /c/dev/tools/balance-sim/run_sim.sh g15 GradeCostMult=15 &
bash /c/dev/tools/balance-sim/run_sim.sh g16 GradeCostMult=16 &
wait
```

## 結果の読み方

`summarize.sh` の出力は各グレードの滞在時間（Period）と、合計・伸び幅・形状判定。

| 形状 | 意味 |
|---|---|
| OK | 厳密単調増加（グレードが上がるほど長い） |
| EQ | 同じ長さが並ぶ箇所がある |
| DEC | 途中で短くなる箇所がある |
| SHORT | 最終グレードまで到達していない |

**形状の評価には「最適ボット」を使う。** カジュアル・放置専はセッション周期に量子化されるため、
バランス値とは無関係な凸凹が出る。1日3回起動なら8時間グリッド、1日2回なら12時間グリッドに
滞在時間が丸められ、真の所要時間がグリッド境界付近にあると前後する。

カジュアルの真の形状を見たいときは `SessionsPerDay=48` で走らせて量子化を外す（オンライン
合計時間は変えずに起動回数だけ増やす）。

## パラメータの役割

`GradeCostMult` と `BaseUpgrade` / `BaseFacility` はほぼ直交して効く。この2軸で探索すると速い。

| 目的 | 振る値 |
|---|---|
| 形状（後半の重さ・伸び幅） | `GradeCostMult` を上げる |
| 合計時間だけを圧縮（形状は保つ） | `BaseUpgrade` / `BaseFacility` を下げる |
| 全体の長さ | `PrestigeLvPerGrade`（ただし20以下では後半の形状が崩れる） |

## 評価基準

カジュアルの合計時間だけで候補を足切りしない。実プレイヤーは想定セッションをきっちり守らず
粘るため、シミュレータのカジュアル値は実際より遅く出る。最適ボットの形状と伸び幅（G8/G1）を
主指標として提示し、合計時間は判断材料の一つとして並べる。

## 確定後にやること

1. Balance.cs へ採用値を書き込む（Grep で `static readonly ... Key =` の行を特定し、Edit で値だけ差し替える）
2. 想定プレイヤー像を変えたなら ProgressionSimulator.cs の `const` も書き込む
3. Unity を閉じてから EditMode テスト全体を流す（`-testFilter` なしで `-runTests`）
4. `Assets/docs/balance_tuning_log.md` に採用値・変更前後の比較・根拠を追記する

**値を直接ハードコードしたテストを足さない。** 期待値は `BalanceRuntime.Instance` から引く。
過去に初期化子の値を直書きしたテストが、実値と乖離したまま通り続けた事故がある
（`ChainCostCalculator` は最後に切り上げるため、値によっては式だけ合わせても一致しない点にも注意）。

過去の調整の経緯と実測値は `Assets/docs/balance_tuning_log.md` にある。
