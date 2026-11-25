# 01 地面材质

> 替换 HD-2D 街景的地面（城内石板 / 城外草地 / 土路 / 脏旧遮罩）。
> 垫图：`refs/ref_stone_road.png`（现有石板 128px）、`refs/ref_grass.png`（现有草地 128px）。

## 目标观感

- 中世纪欧洲城镇，写实偏手绘（与 PBR 建筑卡同光源：左上方日光、柔和阴影）。
- **不要**卡通平涂、不要像素风、不要明显重复纹理。
- 顶视正交（不是透视），可平铺。

## Prompt A：城内石板路（主街）

```
seamless tileable texture, top-down orthographic, medieval European cobblestone street,
irregular grey granite setts with worn rounded edges, dark mortar joints with dirt and
sparse moss in the gaps, uneven wear from cart traffic, subtle puddle stains,
neutral overcast-to-sunlight albedo, PBR diffuse albedo only, no shadows baked,
no perspective, no text, 2048x2048, photorealistic hand-painted style
```

负面：`perspective, vanishing point, cartoon, pixel art, text, watermark, border, vignette, strong color cast`

## Prompt B：城外草地

```
seamless tileable texture, top-down orthographic, temperate grassland ground,
mixed short grass with patches of bare soil and small stones, clover and weeds,
slight color variation between fresh green and dry yellow-green, trampled paths,
PBR diffuse albedo, no shadows baked, no perspective, no text, 2048x2048,
photorealistic hand-painted style
```

## Prompt C：土路（城外道路）

```
seamless tileable texture, top-down orthographic, medieval dirt road,
packed earth with cart ruts, embedded gravel and small stones, dry cracked edges,
blends toward grass at the borders, PBR diffuse albedo, no shadows baked,
no perspective, no text, 2048x2048, photorealistic hand-painted style
```

## Prompt D：脏旧遮罩（可选）

```
grayscale grunge mask, large-scale soot and wear blotches, soft irregular edges,
mostly black with 30-50% mid-grey patches, no texture detail (low frequency only),
seamless tileable, 1024x1024
```

## 接线说明

- 放进本目录后我替换 `ground_tiles/` 对应文件并按需重烘 mip；贴图会以世界坐标平铺。
- 石板与草地是**单材质**（城内一个材质、城外草地，创始人定稿），不要做混铺。

## 生成登记

| 日期 | 模型 | 参数 | 文件 |
|---|---|---|---|
| — | — | — | — |
