# Side Games 展示页

两个副游戏的独立展示页：Stick World（世界地图切片）+ 微信小游戏（放置小城）。
不包含主游戏，不做整站作品集结构。

## 打开

直接双击 `index.html`，或在仓库根起静态服务：

```bash
python -m http.server 8765 --bind 127.0.0.1
```

访问 `http://127.0.0.1:8765/portfolio-sidegames/`。

## 素材来源

| 页面文件 | 来源 |
|---|---|
| `assets/stick-map-terrain.webp` | `docs/images/演示/战略图地形.png` |
| `assets/stick-map-political.webp` | `docs/images/演示/战略图政治.png` |
| `assets/stick-street-hd2d.webp` | `docs/images/演示/HD-2D主街.png` |
| `assets/stick-city-city.webp` | `temp/city8tier/final/pbr_city_city.png` |
| `assets/stick-battle.webp` | `docs/images/演示/战斗_大军压境.png` |
| `assets/stick-settlement.webp` | `temp/ui-polish/after/15_settlement_overview.png` |
| `assets/stick-scale-audit.webp` | `docs/images/gallery/05_scale_audit_45_sheet.png` |
| `assets/mini-main.webp` | `stick-minigame/temp/shots/main.png` |
| `assets/mini-org.webp` | `stick-minigame/temp/shots/org.png` |
| `assets/mini-build.webp` | `stick-minigame/temp/shots/build-crew.png` |

原图仍在仓库原路径；页面只用压缩后的 WebP，当前 `assets/` 约 1.4MB。
