class_name Hd2dAPI
extends RefCounted
## HD-2D 模块公共接口契约
##
## 本模块是 HD-2D 渲染栈（八方旅人式：3D 世界 + Blender 烘焙卡 + 2D 逻辑角色
## billboard 站进场景），定位 L1 基础设施——只管"怎么把世界画出来"，不含任何
## 玩法逻辑（物理/输入/AI/地图规则都在消费方的 2D 宿主里）。
##
## 架构与踩坑备查：docs/技术/架构/建筑管线/HD-2D街景系统.md
## 消费方：modules/world 的地图宿主（Hd2dMapBase 系，物理上在 world 侧）。
##
## 外部模块通过本文件记载的常量与 duck 方法交互；修改公共 API 需同步更新本文件。

## 3D 世界场景（宿主 instantiate 后 add_child；节点名由宿主自定，如 "HD2DWorld"）。
## 消费方经本契约取 PackedScene，不跨模块 preload 场景内部路径（audit_deps 口径）
const WORLD_SCENE: PackedScene = preload("res://modules/hd2d/scenes/hd2d_world.tscn")


## 烘卡资源（元数据 JSON 与贴图）的两个来源与检索序。
## 来源：随包镜像 modules/hd2d/assets/tex/（入库的，真相）与烘焙工作区 temp/（烘卡机上的最新产物，
## gitignored——各检出里那份常常是旧的）。**默认随包镜像优先**；设环境变量 STICK_BAKE_PREVIEW=1
## 才进入预览模式、烘焙工作区优先（烘完还没入库，先看效果）。
## 元数据（hd2d_world._load_meta_json、CityGen 布局生成的卡宽/道具表；建筑卡清单是功能卡 +
## 组合卡两份合并，见 load_card_meta）与贴图（hd2d_world._tex_abs、hd2d_cards._card_image）
## 同受这一个开关控制、同序——「谁优先」只在本文件判，两条链都从这里走。
## 新机器没有 temp/ 时自然只读镜像。
const BAKE_PREVIEW_ENV: String = "STICK_BAKE_PREVIEW"

## 已提示过「工作区与镜像不一致」的元数据路径（进程级去重：只存字符串键，进程存活期常驻，
## 不持有节点 / 资源引用）
static var _mismatch_warned: Dictionary = {}


## 是否预览模式（烘焙工作区优先）。读环境变量，每次调用现读，不做进程级缓存
static func bake_preview() -> bool:
	return OS.get_environment(BAKE_PREVIEW_ENV) == "1"


## 贴图 / 元数据两候选（工作区相对路径 + 镜像相对路径），首个命中即用：默认 随包镜像 → 烘焙工作区；
## 预览模式反过来。工作区那份拼在 `res://temp/` 下（烘焙产物，gitignored），镜像那份拼在
## `res://modules/hd2d/assets/tex/` 下。两条链（元数据 / 贴图）共用本函数定先后。
static func asset_paths(ws_rel: String, mirror_rel: String) -> PackedStringArray:
	var root := ProjectSettings.globalize_path("res://")
	var workspace := root.path_join("temp/" + ws_rel)
	var mirror := "res://modules/hd2d/assets/tex/" + mirror_rel
	if bake_preview():
		return PackedStringArray([workspace, mirror])
	return PackedStringArray([mirror, workspace])


## 卡名 → 随包镜像里的子目录：组合卡（卡名含 `_c_`）住 `proto25d/composed/`（独立 submodule），
## 功能卡住 `proto25d/cards/`。**烘焙工作区不分流**（`temp/proto25d/cards/` 混放全量）——所以贴图
## 检索的工作区候选恒是 `cards/`，只有镜像候选按本函数分流。判据只此一处，贴图与清单都走它。
static func card_rel_dir(card: String) -> String:
	return "proto25d/composed/" if "_c_" in card else "proto25d/cards/"


## 元数据 JSON 检索链（相对 tex 根的路径，如 "proto25d/cards.json"），首个命中即用：
## 默认 随包镜像 → 烘焙工作区；预览模式反过来
static func meta_json_paths(rel: String) -> PackedStringArray:
	return asset_paths(rel, rel)


## 读元数据 JSON 数组：走 meta_json_paths，首个命中即用；有文件但解析不出数组 → push_error、返回空数组；
## 一个文件都没有 → 返回空数组（缺不缺由调用侧判，CityGen 有自己的兜底表）。
## 默认模式下两份都在而内容不同 → push_warning（每个路径每进程一次）：工作区那份不再遮住镜像，
## 要看刚烘的卡得开预览模式。
static func load_meta(rel: String) -> Array:
	var paths := meta_json_paths(rel)
	for p: String in paths:
		if not FileAccess.file_exists(p):
			continue
		var f := FileAccess.open(p, FileAccess.READ)
		if f == null:
			continue
		var arr: Variant = JSON.parse_string(f.get_as_text())
		if not arr is Array:
			push_error("[hd2d] JSON 解析失败: " + p)
			return []
		var other: String = paths[1] if paths.size() > 1 else ""
		var differs: bool = other != "" and FileAccess.file_exists(other) \
				and _parse_json(other) != arr
		if differs and not bake_preview() and not _mismatch_warned.has(rel):
			_mismatch_warned[rel] = true   # 一轮测试要生成几百回，不去重会刷屏
			push_warning("[hd2d] 烘焙工作区的 %s 与随包镜像不同：以随包镜像为准；"
					+ "要看刚烘出来还没入库的卡，设 %s=1" % [rel, BAKE_PREVIEW_ENV])
		return arr
	return []


static func _parse_json(p: String) -> Variant:
	var f := FileAccess.open(p, FileAccess.READ)
	return null if f == null else JSON.parse_string(f.get_as_text())


## 建筑卡清单：功能卡清单 `proto25d/cards.json` 全量在前，再并入组合卡清单
## `proto25d/composed/cards.json` 里 `card` 不重复的条目（卡名去重、先出现的保留）。
## 两种命中情形：
##   ① 默认模式读随包镜像 → 功能卡条数固定，加上组合卡子模块里的条目；
##   ② 预览模式下烘焙工作区的全量清单 `temp/proto25d/cards.json` 先命中（工作区不分流，
##      它本就含组合卡）→ 合并结果与它相同。
## 组合卡子模块没检出时 `composed/cards.json` 读不到 → 只剩功能卡，不报错（不许出空楼）。
static func load_card_meta() -> Array:
	var out: Array = load_meta("proto25d/cards.json")
	var seen: Dictionary = {}
	for c: Variant in out:
		if c is Dictionary:
			seen[str(c.get("card", ""))] = true
	for c: Variant in load_meta("proto25d/composed/cards.json"):
		if not c is Dictionary:
			continue
		var name := str(c.get("card", ""))
		if name.is_empty() or seen.has(name):
			continue
		seen[name] = true
		out.append(c)
	return out


## 烘焙工作区的绝对路径 → 工程内副本的 res:// 路径（按 "temp/" 之后的部分映射）；不是 temp 路径返回空串。
## 优先用工程内副本是为了场景存成 .tscn 时是外链引用而非内嵌。
## 导出包内 res:// 不可 globalize 时工作区路径可能是相对 "temp/…"（无前导斜杠），故按 "temp/"
## 子串切片而不是只认 "/temp/"；必须取**最后一段**——worktree 路径本身可能含 ".temp/"
## （如 <repo>/.temp/<任务>/），find 会切到错误位置。
static func mirror_res_path(workspace_abs: String) -> String:
	var idx := workspace_abs.rfind("temp/")
	if idx < 0:
		return ""
	return "res://modules/hd2d/assets/tex/" + workspace_abs.substr(idx + 5)


## 从磁盘文件建贴图（带 mipmap）；读不出返回 null
static func tex_from_file(p: String) -> Texture2D:
	var img := Image.new()
	if img.load(p) != OK:
		return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

# ─────────────────────────────── 模式注入（add_child 前设属性）────────────────────────────────
## 布局驱动模式（算法村）：layout_name = tex 布局 JSON 名（hd2d_layouts/<名>.json）；
## 空 = 手摆主街。运行时生成的 plan 经宿主写 layout_data 优先于 JSON；主街按经济清单
## 生长时宿主调 relayout(plan) 换布局（不重建世界节点）。
## 战场模式：battlefield = true（无墙无街无楼群的开阔野地 + 战痕散布）。

# ─────────────────────────────── 宿主消费的 duck API ────────────────────────────────
## 相机镜像（2D CameraRig 是唯一相机入口，3D 侧只镜像）
## - set_cam_x(cx: float)          横移（1 单位 = 1 格 = 32px）
## - set_cam_zoom(user_zoom: float) 滚轮缩放（与 2D 逐像素 1:1）
## 昼夜（2D CanvasModulate 够不到 3D，宿主读 game_time 后切档）
## - set_light_mode(mode: String)  "day" / "night"（幂等可反复调）
## 天气（雨层 weather/hd2d_rain.gd：EnvironmentSystem 在树时自动轮询其组态，
## 宿主无需手动推；无环境系统的独立渲染/工装经 **rain 成员**直驱（baker 同款
## 成员 duck 口径））
## - rain.set_weather(name: String, intensity: Variant = "normal")
##   name ∈ "clear"/"rain"；intensity 为 "light"/"normal"/"heavy" 档名或 0~1 数值
## - rain.get_weather() -> String
## 碰撞/引导（宿主映射成 2D 静态体与 Area2D）
## - get_solid_rects() -> Array    实心区间 [x0,x1,y0,y1]（建筑地基带/道具点障碍/城墙整带）
## - get_gates() -> Array          城门洞表 [{x, y0, y1}]；空 = 无墙无门（战场）
## - get_wall_x() -> float         墙线（格）
## 摆放与查询
## - spawn_nature_card_at(card: String, x_px: float, y_px: float)  资源点 → PBR 卡随点落
## - spawn_card_at(card: String, x_px: float, y_px: float, opts: Dictionary = {}) -> Node3D
##   通用落卡（攻城/工装）：卡名在建筑/道具/自然物三库联合检索（cards.json /
##   props.json / nature.json），建筑卡带接地影；坐标换算同 spawn_nature_card_at
##   （x/24 格、y−516 纵深格、地面标高 0）。opts：{ skyline: bool }。返回卡
##   MeshInstance3D（null = 无此卡/贴图缺失）——调用方持有引用自行管理损毁表现。
## - spawn_wall_run(x_px: float, z0_px: float, z1_px: float, tier: int) -> Node3D
##   攻城城墙段：生产城墙同款石盒+垛口，沿纵深（z）走向；tier 1/2/3 选档
##   （夯土矮墙/标准石墙/大型石墙）。返回段根 Node3D（调用方管理损毁 visible）。
## - get_open_work_sites() -> Array  露天工位（台面铁砧等，TownLife duck 消费）
## - get_layout_width() -> float     布局街宽（格；布局驱动模式）
## - relayout(plan: Dictionary)      运行期重建：清掉上一次按布局搭出来的一切（楼卡 / 背景排 /
##   街具 / 城墙 / 地面件 / 内景层），按新 plan 重搭；环境 / 灯光 / 相机 / 角色不动。
##   清场范围只含本布局立的节点与材质，宿主落的自然物卡、spawn_card_at 落的卡不碰
##   （划法见 placer/hd2d_layout_scene.gd 文件头）。重建后发 minimap_base_dirty。
## - free_nature_cards_inside(wall_px: float) -> int
##   清掉墙线以内（画布 px）宿主落的自然物卡，返回张数——主街生长、墙外移后原野
##   并进城内时用（布局自带的卡归 relayout 管）
## 内景（interiors 域组件，前墙化开/剖视内景接线，规格《建筑室内结构》）
## - interiors.has_interior_for_card(card: String) -> bool   卡是否有可接内景（34 def 目录 + 资产在盘）
## - interiors.get_states() -> Array                         条目快照 [{card,def,x_px,inside,alpha}]（工装/调试消费）
## - interiors.entry_count() -> int                          已接内景的前排卡数
## - interiors.set_inside_at(x_px: float, on: bool)          按世界 x 直驱进出（dev 工装；生产触发走 Area2D 交互区）
## 小地图（宿主 Hd2dMapBase duck 取 baker 域组件 `_hd.get("baker")`，去抖机器在 baker 侧）
## - baker.bake_for_map(帧参数…, sink)  首烘底图（含 headless 守卫），完成后回调 sink 派发纹理
## - baker.request_rebake()            脏重烘请求（防抖轮询由 baker 驱动）
## - bake_minimap_strip(...)/get_minimap_layout(cell_px)  hd2d_world 门面薄壳转发，供宿主直调
## 构图换算
## - get_ground_squash() -> float    地面纵深屏幕压缩率 sin(俯角)，宿主特效坐标重映射用
