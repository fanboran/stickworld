extends RefCounted
## 烘卡资源来源解析（纯 static 库，无状态）：随包镜像与烘焙工作区之间「谁优先」只在这里判一次。
## 元数据 JSON 与贴图共用同一口径——默认随包镜像（入库的才是真相），预览模式
## （Hd2dAPI.bake_preview）烘焙工作区优先。两条链曾各排各的：元数据 temp 优先、贴图镜像优先，
## 结果是「工位里陈旧的 temp 清单让合并进来的新卡不存在」与「按新宽度排、画的是旧图」同时存在。


## 读元数据 JSON 数组：检索链 = Hd2dAPI.meta_json_paths，首个命中即用。
## 返回 { arr: Array, warn: String }——warn 是要调用侧 push_warning 的说明（空串 = 没有）。
## 解析失败已在此 push_error，arr 为空。
static func load_meta(rel: String) -> Dictionary:
	var paths := Hd2dAPI.meta_json_paths(rel)
	for p: String in paths:
		if not FileAccess.file_exists(p):
			continue
		var f := FileAccess.open(p, FileAccess.READ)
		if f == null:
			continue
		var arr: Variant = JSON.parse_string(f.get_as_text())
		if not arr is Array:
			push_error("[hd2d] JSON 解析失败: " + p)
			return { arr = [], warn = "" }
		var warn := ""
		# 默认模式下两份都在而内容不同：工作区那份不再遮住镜像，要看刚烘的卡得开预览模式——说清楚
		if not Hd2dAPI.bake_preview() and paths.size() > 1 \
				and FileAccess.file_exists(paths[1]) and _parse(paths[1]) != arr:
			warn = "[hd2d] 烘焙工作区的 %s 与随包镜像不同：以随包镜像为准；要看刚烘出来还没入库的卡，设 %s=1" \
					% [rel, Hd2dAPI.BAKE_PREVIEW_ENV]
		return { arr = arr, warn = warn }
	return { arr = [], warn = "[hd2d] 缺卡元数据（先跑对应烘焙脚本）: " + rel }


static func _parse(p: String) -> Variant:
	var f := FileAccess.open(p, FileAccess.READ)
	return null if f == null else JSON.parse_string(f.get_as_text())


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
