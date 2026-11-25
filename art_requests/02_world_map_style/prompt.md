# 02 世界地图风格化

> 替换战略图地表（L3/L2 底图）。现有烘焙器产物见垫图
> `refs/ref_world_style.png`（4096 缩略），完整图在
> `stick-world/modules/world_map/assets/style/world_style_4096.png`（世界文化线生成，未合并时在
> `.temp/world-culture/.../style/`）。

## 目标观感

- **漫画式手绘地图**（参考《王国保卫战》地图层次 + 《杰克驴铁匠铺》手绘感），不是 GIS 数据图。
- 9 种气候群系色块：温带平原/荒漠/湿热森林/高山雪地/极地冰原/群岛/干草原/火山/河湖。
- 海岸线有手绘墨线，浅滩有分层水色与浪线，山脉有山形笔触，河流有粗细变化。
- 不要文字、不要地名、不要网格、不要图例（地名由游戏 UI 叠）。

## 生成方式（img2img，必须保持地形轮廓）

用垫图做底（`refs/ref_world_style.png` 或完整 4096 原图），**denoise 0.4~0.55**：
地形轮廓（海岸线/河网/山脉位置）必须与垫图一致，只重绘质感与笔触。

```
hand-drawn comic style fantasy world map, top-down, high saturation gouache illustration,
stylized terrain color blocks per climate biome, inked coastline with varying line weight,
layered shallow water with wave lines, painterly mountain ridges with hatching,
winding rivers with width variation, soft paper texture, warm sunlight from upper-left,
no text, no labels, no grid, no legend, no border, 4096x4096
```

负面：`text, labels, letters, grid, legend, compass, border frame, photorealistic, satellite, 3d render, blurry`

## 接线说明

- 产物替换 `modules/world_map/assets/style/world_style_4096.png`，`style_params.json` 里的
  群系色表可按新图微调（我处理）。
- 旗帜/政权色块叠在底图之上，不需要画在底图里。

## 生成登记

| 日期 | 模型 | 参数（denoise 等） | 文件 |
|---|---|---|---|
| — | — | — | — |
