# 战略图 WebGL 切片

作品集用的地图切片：只导出 **L3 全大陆 + 核心 L2/L1 下钻**，不导出整包游戏。
入口场景 `modules/world_map/scenes/map_web_demo.tscn`，导出工装
`tools/dev/export_map_web.sh`。

## 切片边界

- L3：全大陆 13 个地区，数据为 `config/strategic_map` 根目录的 `l3_*.bin` 与贴图。
- L2：只带核心地区包；清单以 `tools/dev/export_map_web.sh` 的 `L2_PACKS` 数组为准。
- L1：只带上述地区下的核心地块包；清单以同脚本的 `L1_PACKS` 数组为准。出生 L1 仍在
  根目录单份数据里，不占 `l1_packs`。
- 可点击的地区由 `map_web_demo.gd` 的 `SUPPORTED_REGIONS` 与 `L3MapController.supported_regions`
  控制；它必须与导出脚本的 `L2_PACKS` 保持一致，否则会出现「描边说能点、包却没带」或反之。

## LOD：不导全局 4096 底图

生产源码里 L1/L2/L3 共用 `modules/world_map/assets/style/world_style_4096.png` 与
`world_relief_4096.png`（lossless，两张 ctex 合计二十多 MB）。Web 切片反过来：

- L3 用 `l3_terrain.png`（2048）做地形底；
- L2 用各包 `l2_terrain.png`（地区 context 原分辨率；Web 加载时 >2048 的降到 2048 并生成 mipmap）；
- L1 用各包 `l1_terrain.png`（地块 context 原分辨率）；
- L3 政治层用 `l3_political_mesh.bin` 矢量填充；L2 政治层用各包 `l2_political_id` + 矢量边界。

这样核心区按级取贴图，L1/L2 保持原分辨率，同时省掉整张全局底图。代价是 Web 政治模式的
地形/浮雕层次比源码全局底图平一些——这是作品集切片的取舍，不影响生产包。

### 政治层为什么必须走矢量 mesh

L3 的 `l3_political_id_8192.png` 是 8192² 的 ID mask，运行时解码后约 268MB；在没有硬件
加速的 WebGL 环境里，单是上传成纹理就能把主线程堵上几分钟。`l3_political_mesh.bin`
原始 26MB、gzip 后约 4MB，运行时只建顶点缓冲，不碰大图，是 Web 上可接受的路线。
因此导出预设**不排除**这个 `.bin`；渲染器在 mesh 就绪时走 `_build_political_fill_parts`，
mask 分支只作为生产/桌面环境的兜底。

同理，`l3_l1_index_8192.png`（hover 索引）与 `l3_city_preview_8192.png`（城市模式栅格）
在切片里既不预载也不进包：Web 上 `L3MapRenderer` 的 `_ensure_*` 直接跳过对应后台线程，
hover 静默降级、城市模式无底图，不影响政治/地形两种主模式。

## Web 单线程适配

Web 构建用 `variant/thread_support=false`，以下路径必须绕开 `Thread`：

- `map_renderer_tex_jobs.gd`：L1 底图/建成区在 Web 上走 `ResourceLoader` 同步加载。
  导出包只有 `.ctex`，`FileAccess` 直读源 PNG 读不到；同步加载单包 1MB 级可接受。
- `l3_map_renderer.gd`：`_ensure_l1_index` / `_ensure_city_preview` / `_ensure_political`
  在 Web 上直接返回，不启动 `Thread`；L3 地形底图由装配场景经 `ResourceLoader` 预载。
- `map_web_demo.gd`：启动时把默认 clear color 设为海洋色，作为全屏海洋底之外的兜底。

导出包不含全局 `WorldStyle` 底图时，`WorldStyle.ensure()` 必须把「资源缺失」当一次失败
回调派发出去，渲染器才会回头补走本包 `l1_terrain` 的旧底图路径。漏派发这个回调，L1
会一直等 `supplying()`，底图队列不入队，画面整片露灰。Web 上另有一条同步加载分支，
避免 `load_threaded_request` 在没有线程的构建里停在 PENDING。

下钻链返回时，L1 打开会触发 L3 `close()`（视图互斥）并收起海洋底；L3 的
`_on_l2_back` / `show_l3` 负责把全屏海洋底补回来，否则会露出引擎默认灰底。

## 性能：软件 WebGL 下的三处专项

- **地块描边烘网格**：L2 一个地区有 3.7 万条地块边界段，逐段 `draw_line` 或
  抗锯齿 `draw_multiline` 在软件 GL 下每帧数百毫秒。Web 端把描边段烘成四边形网格，
  一次 `draw_mesh` 画完（线宽变化超 10% 才重烘）；L1/L3 的线宽与段数小，保持矢量。
- **大底图 mipmap + LOD**：L2 底图 4312²，Web 加载时降到 2048 并生成 mipmap；L1 底图
  与 L3 地形也在 Web 加载时补 mipmap。桌面/生产不降分辨率。
- **切掉无主流动描边**：L3 渲染器默认 `player_region_label = 13`，切片没有玩家位置，
  会把整张图每帧重绘。装配时 `set_player_region(0)` 清空，idle 不再逐帧重绘。

默认地形视图的实测帧率（headless Chrome 软件 GL，仅供回归对照，绝对值随机器变化）：
L3 约 30fps、L2 60fps、L1 约 55fps；政治视图因 210k 顶点填充更重，桌面 GPU 下正常。

## 构建

前置：

- 初始化 `config/strategic_map` submodule；
- worktree 首次跑前把主工作区的 `stick-world/.godot/` 导入缓存拷进来（否则全量资产导入
  十分钟起步）。

```bash
bash tools/dev/export_map_web.sh
```

脚本会临时把 L1/L2 包收窄到核心地块（只留 `.bin`、贴图与 `.import`，去掉源 JSON 和
`l1_travel`），导出 Web 构建到 `stick-world/build/web-map/`，结束后无条件还原。产物大小与
gzip 后大小由脚本末行打印；pck 不内压，正式托管需要服务器开 gzip/Brotli。

本机验收：

```bash
python tools/dev/serve_web_gzip.py
# http://127.0.0.1:8770/
```

## 验收路径

浏览器打开后，可用 URL 参数直接复现下钻，不必靠手点：

- `?drill=region_006`：就绪后自动进 L2；
- `?drill=region_006&l1=27`：再进 L1；
- `?political=1`：直接进政治视图（默认地形视图）；
- `?debug=1`：加载页显示逐阶段耗时（默认只显示阶段词）。

1. L3 打开后是地形视图；可下钻地区不额外描边，点击有效地区进入 L2；
2. 点 `region_006` → L2「地区 6」；
3. 点地块 27 → L1「地块 #27」；
4. ESC 返回 L2，再 ESC 返回 L3；返回后四周仍是海洋色，不出现引擎灰底；
5. 点未打包地区不进入 L2（L3 保持可见）。

无头冒烟（不渲染，只验装配/下钻数据）：

```bash
MAP_WEB_DRILL=region_006 MAP_WEB_L1=27 \
  godot --headless --path stick-world res://modules/world_map/scenes/map_web_demo.tscn
```

`MAP_WEB_SHOT=<绝对 png 路径>` 可经 `tools/dev/shot.sh` 在不可见桌面上抓一张图，供验收。

## 无头浏览器验收

IAB 面板被系统判定遮挡时 `requestAnimationFrame` 会被节流，游戏主循环停摆，不能用来量
Web 性能。用 headless Chrome 探测：

```bash
node tools/dev/probe_web_map.mjs --out temp/webprobe "http://127.0.0.1:8770/?drill=region_006&l1=27"
```

脚本输出 `window.__stickMapReadyMs`（页面侧首屏就绪时刻）、各阶段耗时
（`window.__stickMapSteps`）、下钻结果（`window.__stickMapDrill`）、控制台错误与截图。
`--click x,y` / `--key Escape` / `--shot name` 可继续验交互，例如：

```bash
node tools/dev/probe_web_map.mjs --out temp/webprobe/back \
  --shot l1 --key Escape --shot l2 --key Escape --shot l3 \
  "http://127.0.0.1:8770/?drill=region_006&l1=27"
```

`__stickMapReadyMs` 含 wasm 加载/编译时间；`__stickMapSteps` 最后一项才是引擎内装配耗时，
判断地图本身快慢看后者。

## 作品集页面嵌入

作品集页面把切片作为 hero 区块，用 `<iframe src="map/index.html">` 嵌入；交付目录布局：

```
stickworld-作品集网页/
  index.html
  assets/
  map/            ← stick-world/build/web-map/ 的拷贝
```

`serve_web_gzip.py` 可直接以该目录为根起服务，子目录里的 `.pck` / `.wasm` 同样走 gzip。
