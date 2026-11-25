# 03 攻城器械贴图

> 替换攻城战里的器械纯色几何（攻城塔/冲车/投石车/云梯）。垫图：`refs/ref_siege_lineup.png`
> （现游戏内列阵截图，含城门楼与器械——注意器械当前是纯色块，要替换的就是它）。

## 目标观感

- 中世纪木质攻城器械，与城门楼的 PBR 写实度对齐：深色旧木 + 铁箍/铁钉 + 麻绳。
- 3/4 视角、左上日光，与建筑卡同光源；不要卡通描边。
- 可做成**无缝木纹贴图**（一段木材表面）或**整件透明背景 PNG**，两种都收。

## Prompt A：旧木纹（无缝，给器械几何贴面）

```
seamless tileable texture, weathered dark oak wood planks, medieval siege engine timber,
visible grain and knots, iron nail heads along plank edges, rope wear marks,
sun-bleached highlights on upper surfaces, PBR diffuse albedo, no shadows baked,
no perspective, no text, 2048x2048, photorealistic hand-painted style
```

## Prompt B：攻城塔（整件，透明背景）

```
medieval wooden siege tower, three-level timber frame with ladders inside,
hide-covered front panels, iron-banded corners, rope bindings, four solid wooden wheels,
3/4 view from front-left, soft daylight, photorealistic hand-painted style,
transparent background, no ground shadow, no text, 1024x1024
```

## Prompt C：冲车（整件）

```
medieval battering ram under a wooden penthouse roof, iron-reinforced ram head,
hanging chains and ropes, four wheels, hide roof covering, 3/4 view, soft daylight,
photorealistic hand-painted style, transparent background, no ground shadow, no text, 1024x1024
```

## Prompt D：投石车（整件）

```
medieval trebuchet, long throwing arm with sling and counterweight box, heavy timber frame,
iron fittings and rope winch, two large wheels, 3/4 view, soft daylight,
photorealistic hand-painted style, transparent background, no ground shadow, no text, 1024x1024
```

## 接线说明

- 木纹无缝图：替换 `siege_visuals.gd` 的 TextureGen 木纹输出。
- 整件 PNG：作为器械 billboard 卡挂到对应结构节点（尺寸按现有几何包围盒，我接线）。
- 透明背景图不要带地面阴影（阴影由游戏光照投）。

## 生成登记

| 日期 | 模型 | 参数 | 文件 |
|---|---|---|---|
| — | — | — | — |
