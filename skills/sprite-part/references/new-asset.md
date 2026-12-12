# 新しい素材で始めるとき

データディレクトリを作り、`sprite-parts.json` を置く。

```json
{
  "asepriteFile": "../AssetSprite.aseprite",
  "unit": 16
}
```

`asepriteFile` はデータディレクトリからの相対でよい。あとは `palette.json` と
`reference-parts.json` を用意して `profile.js` を回すと基準ができる。
素材固有の決まりごとは `STYLE.md` に書く。
