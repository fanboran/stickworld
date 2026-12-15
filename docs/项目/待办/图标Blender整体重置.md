# 图标 Blender 整体重置


## 创始人要的（2026-11-28）

- **整个推翻、系统性重做**：旧建模不保留、不当参考。账本上的「定稿」指向的就是这批占位货，一并作废。
- **发挥现在的建模能力直接重置一份**——不是补缺，不是返工，不是把旧的修一修。
- **这是很轻量的小建模**：以前一个子代理一口气就全做出来了，这次也是一个子代理一口气做完，怎么排批自己做主。
- **这是 Q 版建模，不追求细节，重点是漫画感。**

## 范围

- 图标库的**全部母题**：`tools/optional/icon_modeling/motifs.py` 注册表里的全部，连同没走装饰器的锻造锤。五枚基本体（立方体、圆柱、圆锥、圆环、正球）本来就是占位用的几何体，不动。
- 小游戏用到的母题**最先做、先提交一笔**；清单不用自己维护：`python tools/optional/icon_modeling/minigame_sheet.py` 从小游戏源码读出在用的母题并列出来。其余母题接着做完。
- 每枚的中文名不变：成品文件名就是它，正片与小游戏都按中文名取图。
- **保留不改：齿轮**——创始人交代「旧的那个设置的齿轮挺好看的，不用改」。模型与成品保持原样；小游戏的设置钮与设置面板用的就是它。

## 质量方向：Q版、漫画感

「漫画感」落成建模上的做法——这是主会话对创始人原话的翻译，拿不准的以你的判断为准，方向别偏：

- **比例夸张**：关键部位放大、次要部位缩短缩粗——锤头占一半、剑柄粗短带大配重球、桶矮胖带腰、小人两头身。
- **大块圆厚**：一枚三五个饱满的体块，倒角大、少尖角，没有碎面。
- **有动势**：不轴线对齐地死摆——斜放、微倾、带点弹性（绳盘得俏、旗子飘起来、火苗跳一下）。
- **一眼认出、有性格**：剪影独特；能带神态的带一点（火柴人、人口）。
- **平涂大色块**：三档色干净，主体亮。
- **不堆细节**：铆钉、板缝、木纹这类写实件不要；细节只在 20 像素也看得见时才留。

## 硬杠（小游戏的显示条件，改不了）

- 小游戏把图标缩到 18~30 逻辑像素摆在近黑的深色界面上：**20 像素下的剪影认得出、同屏分得开**是硬杠。细长物件天生吃亏（管线把母题的外接框撑满方格）——加粗、斜放占对角线、或捆成一束。
- 主体别用比中灰还暗的颜色；炭黑一类靠亮面立住。小游戏界面会给图标垫一圈浅色边，深色图标不至于沉底，但自己也要立得住。
- 同族料靠剪影分得开；色带按类走（木料棕、铁料灰、布草米白、叶绿、金、蓝），看颜色就知道是哪一类。
- 窄缝留够：界面垫的浅色边占边长 3%，64 档上不到 4 像素的缝（弓弦与弓臂之间、胳膊与身体之间）会被边搭上——要么留到 6 像素以上，要么不留。

## 工位

- 独立 worktree：`F:\VSCode\stickworld\.temp\icons-blender`，分支 `agent/icons-blender`。**只在这个目录里干活。**
- 提交进这个分支，中文提交信息（`feat(图标): …`），不 push。排批你自己定，每完成一批就提交。

## 管线——复用正片现成的，不另起炉灶

| 步骤 | 命令（在 worktree 根跑） | 产物 |
|---|---|---|
| 建模 | 在 `tools/optional/icon_modeling/motifs.py` 注册母题：`@motif(tag, 中文名)` 装饰一个 `build()` 函数，用文件里的 helpers（`box` `cyl` `ring` `sph` `cap` `tor` `tube` `pyramid` `crystal` `drop_mesh` `heart_mesh` `_lathe` `frustum` `blade`…）摆部件 | — |
| 渲染 | `"F:/SteamLibrary/steamapps/common/Blender/blender.exe" -b --factory-startup -P tools/optional/icon_modeling/gen_motifs.py -- <英文名…>` | `temp/mot_<tag>_<64\|128\|256>_{id,shade,ink}.png` |
| 合成 | `python tools/optional/icon_modeling/compose_icon_small_ui.py -- <英文名或中文名…>` | `temp/icons/<中文名>_<64\|128\|256>.png`、`temp/icon_grid_p*.png` |
| 看小尺寸 | `python tools/optional/icon_modeling/minigame_sheet.py <中文名…>` | `temp/minigame_sheet/sheet_p*.png`（30/24/20/18/16 像素缩略，深色底与灰底各一行）、`rows.png`（仓库列表行仿真） |
| 64 原生验收页 | `python tools/optional/icon_modeling/accept_sheet.py` | `temp/accept_p*.png` |
| 入库 | 把 `temp/icons/` 的成品拷到 `stick-world/assets/icons/`（同名覆盖） | 正片图标库 |

- 渲染命令只认英文名（tag 去掉 `mot_` 前缀）或 tag；合成命令英文名、中文名都认。渲染两枚约十秒。
- 合成与对照表要 numpy 与 Pillow（本机 Python 已装）。Blender 只以后台模式 `-b` 跑。
- 正片图标库只存 **64 与 256 两档**；128 档是管线能出、库里不存，入库时只拷 64 与 256。
- `review_server.py` 是给创始人用的网页验收工具（会开浏览器）——**不要自己起它**。
- `gen_motifs.py` 的 `setup` / `fit_ortho` 与描边壳宽度是创始人定值，不要改；`compose_icon_small_ui.py` 也不改。单个母题的取景参数（装饰器里的 `az` `el` `key_e` `margin`）可以按造型调。

## 建模纪律

- `motifs.py` 文件头的建模纪律照旧（cel 渲染靠它）：锥体禁用（只许四棱刻意棱面）；圆柱禁整体细分，只倒角边缘；球体要细分；每个对象恰好一个材质槽；pid 挂在对象自定义属性上；部件重叠无妨。
- helpers 可以随意加、随意改；**旧的 `build()` 全部重写**，不照搬旧的部件布局。
- 走元老渲染档（`classic` / `fake`）的几枚也重做成常规 cel 路径，全套一套渲染语义。
- 色带 pid 的亮度顺序以 `compose_icon_small_ui.py` 的 RAMPS 为准（文件头的注释写反了：0 最亮、1 次之、2 最暗、7 近黑）。

## 自己看图

每批做完：渲染 → 合成 → 拷进库 → 跑对照表 → **用 Read 工具看图**。小游戏母题看 `minigame_sheet.py` 出的 `sheet_p*.png` 与 `rows.png`；其余看 `compose_icon_small_ui.py` 出的 `temp/icon_grid_p*.png` 与 `accept_sheet.py`。自己看不过的不要交：20 像素认不出、同屏分不开、深色底上沉底、没有漫画感（死板、细碎、比例平淡）的回去改。

## 交付物

1. `tools/optional/icon_modeling/motifs.py`：全部母题重写；函数头一行注释写画的是什么。
2. `stick-world/assets/icons/`：全部母题的 64 与 256 两档成品（同名覆盖）。
3. [图标清单与缺口（归档）](../../../tools/optional/icon_modeling/图标清单与缺口.md)：全部母题登记为重置版——旧的「定稿」标记指向的成品已不存在，一律作废，改成「重置版·待创始人看」；总量与缺口节跟着改。
4. 报告 `docs/项目/交接/图标整体重置建模报告.md`（把现在的 `放置小游戏图标建模报告.md` 改名重写，提交）：每枚画的是什么（一句话）、你自己看不过的、对照表的**完整 Windows 绝对路径**；有「某处用某枚母题不合适」这类映射建议也写在这里（映射代码归主会话改）。
5. 最终对照表另存一份在 `F:\VSCode\stickworld\.temp\icons-blender\temp\`（`minigame_sheet\` 与 `icon_grid_p*.png`，不提交），报告里写绝对路径。

## 边界

- 只在 `F:\VSCode\stickworld\.temp\icons-blender` 里干活。`F:\VSCode\stickworld` 是主工作区（别的会话在用），`.temp\idle-minigame` 是主会话的工位——都不碰、不写。
- 不动 `stick-minigame/`。
- 不跑 Godot、npm；不 push；不删分支、不删 worktree；不生成 `.import`（合并后由正片下次导入时生成）。
- 屏幕上不许出现任何窗口：Blender 只用 `-b`，不起网页服务，不开浏览器。

## 后续批次

- [ ] 军备、地图、元系统的新母题，届时按本文件的交棒书再发一批给 3D 建模子代理。
