---
name: unity-refactor
description: Unity特有の制約を踏まえた安全なリファクタリング・実装変更。SerializeFieldのリネーム、クラス・ファイルの移動や改名、メソッド名変更などで、シーン・プレハブのシリアライズ参照やUnityEventの配線を壊さないための調査と手順。Unityプロジェクトで「リネームして」「整理して」「リファクタリングして」と依頼されたときに発動する。
---

# Unity Refactor

C# として正しいリファクタリングでも、Unityではシーン/プレハブ側の
シリアライズデータや文字列ベースの配線を壊すことがある。
変更前に壊れうる参照を調べ、互換維持策を添えて実行するワークフロー。

## 壊れ方の早見表

| 変更 | 壊れるもの | 対策 |
| :--- | :--- | :--- |
| SerializeField のリネーム | シーン/プレハブに保存された値が消える | `[FormerlySerializedAs("旧名")]` を付けてリネーム |
| MonoBehaviour / ScriptableObject のクラス名変更 | ファイル名と不一致だと Missing Script | ファイル名も同時に変更する |
| ファイル移動 | .meta が消えると GUID が変わり全参照が切れる | .meta を必ず一緒に移動する |
| UnityEvent で配線されたメソッドのリネーム | インスペクタの配線が Missing になる | `m_MethodName:` で Grep して配線箇所を特定し、再配線手順を提示 |
| public / SerializeField フィールドのプロパティ化 | シリアライズされなくなり値が消える | backing field を `[SerializeField]` + `[FormerlySerializedAs]` で残す |
| enum メンバーの並び替え・削除 | シリアライズは int 値なので意味がズレる | 各メンバーに値を明示的に割り当て、既存の値は変えない |

## ワークフロー

### 1. 参照を調査する

対象シンボルごとに、シーン/プレハブ/アセットからの参照を Grep で確認する:

- フィールド名: `.unity` `.prefab` `.asset` 内の `フィールド名:`
- UnityEvent 配線: `m_MethodName: メソッド名`
- Animation Event、タグ・レイヤー名などの文字列参照

### 2. 互換維持策を決める

早見表に従い、`FormerlySerializedAs` や enum 値の明示などを変更に組み込む。

### 3. 実行する

コード変更は通常どおり行う。アセットの再保存やエディタでの再配線が必要な場合は、
番号付き手順で提示する。

### 4. 確認する

対象シーンを開き、インスペクタの値・配線が残っていることを確認する手順を提示する。
Missing (Mono Script) や None になっている参照がないかを見る。

## 注意

- `FormerlySerializedAs` は「シーン・プレハブが新名で再保存されるまで」必要。
  外すタイミングを安易に約束しない。
- ファイルの移動・リネームは .meta とセットで行う(GUID を維持する)。
