extends RefCounted
## hd2d_shots_scenes.gd —— 出图工装的验收机位编排（hd2d_shots_harness 子域）。
##
## 职责：--shots= 的机位序列（a/c/r/e/s/i/k）整体搬入，harness 只留解析/截图
## 原语（_settle/_shot/_ensure_window_px/_make_label/_entry_x_px）。
## h = harness 回引（RefCounted，随 harness 释放），w = hd2d_world 门面。
##
## 为什么拆：机位编排随验收项增长（内景七档 + 装备四档），harness 已过 400 行
## 棘轮；机位序列是开发工装，不与生产路径共用生命周期。

var w: Node3D = null
var h = null


func run(which: String) -> void:
	var t0 := Time.get_ticks_usec()
	var do: Array = []
	if which == "all" or which == "":
		do = ["a", "c", "e"]
	else:
		do = [which]

	for st in do:
		match st:
			"a":
				w.light._apply_light("day")
				w.light._apply_stage("a")
				await h._settle(1.4)
				await h._shot("hd2d_a_base")
			"c":
				w.light._apply_light("day")
				w.light._apply_stage("c")
				await h._settle(1.4)
				await h._shot("hd2d_c_final")
			"r":
				# 雨天验收图（主街/战场皆可，随 battlefield 模式）：白昼全效档
				# + 重雨——"一眼看出在下雨"的验收基线；--weather= 仍可覆盖强度
				w.light._apply_light("day")
				w.light._apply_stage("c")
				w.rain.set_weather("rain", "heavy")
				await h._settle(1.6)
				await h._shot("hd2d_r_rain")
				w.rain.set_weather("clear")
			"e":
				w.light._apply_light("night")
				w.light._apply_stage("e")
				await h._settle(1.6)
				await h._shot("hd2d_e_night")
			"s":
				# 主街巡览（2026-09-14 手工摆+街长扩到村A全域的验收档）：
				# 沿街机位横移（set_cam_x），含两端城墙/门洞与墙外野外带，
				# 各出一张白天最终观感图
				w.light._apply_light("day")
				w.light._apply_stage("c")
				for cam_x: float in [-115.0, -55.0, 0.0, 55.0, 100.0, 122.0]:
					w.set_cam_x(cam_x)
					await h._settle(1.2)
					await h._shot("hd2d_s_street_x%d" % int(cam_x))
				w.set_cam_x(0.0)
			"i":
				# 内景接线验收档（P2b 建筑差集）：五张 1920×1080 → user://shots/
				#   i1 室外正常（内景层已在卡后常驻，开放棚卡正面可见内景）
				#   i2 站 smithy 交互区：前墙化开 alpha 0.3、内景清晰
				#   i3 主街带窗建筑同状态（不同 def 内景）
				#   i4 夜档同机位（内景夜版光照/暖光层次）
				#   i5 夜档室外（窗光/内景透窗）
				# 产物落 user://shots/（绝对路径随跑打印），状态直驱走
				# interiors.set_inside_at（不依赖 Area2D 物理触发）
				w.light._apply_light("day")
				w.light._apply_stage("c")
				w.set_cam_zoom(1.2)
				await h._ensure_window_px(Vector2i(1920, 1080))
				var out_dir := ProjectSettings.globalize_path("user://shots/")
				var smithy_x: float = h._entry_x_px("smithy1")
				# 主街前排已有的带内景建筑（当前布局：市政厅居中、窄 house_w8 在 888px）
				var main_x: float = h._entry_x_px("guildhall")
				if is_zero_approx(main_x):
					main_x = h._entry_x_px("house")
				var narrow_x: float = h._entry_x_px("house")
				w.set_cam_x(smithy_x / 24.0)
				await h._settle(1.2)
				await h._shot("hd2d_i1_street_outside", out_dir)
				w.interiors.set_inside_at(smithy_x, true)
				await h._settle(0.6)
				await h._shot("hd2d_i2_smithy_inside", out_dir)
				w.interiors.set_inside_at(smithy_x, false)
				# 带真窗的多层楼（guildhall）：室外 → 化开 → 夜档（窗格透光/夜版内景）
				w.set_cam_x(main_x / 24.0)
				await h._settle(0.5)
				await h._shot("hd2d_i3a_main_outside", out_dir)
				w.interiors.set_inside_at(main_x, true)
				await h._settle(0.8)
				await h._shot("hd2d_i3_main_inside", out_dir)
				w.light._apply_light("night")
				w.light._apply_stage("e")
				await h._settle(1.2)
				await h._shot("hd2d_i4_main_inside_night", out_dir)
				w.interiors.set_inside_at(main_x, false)
				await h._settle(0.8)
				await h._shot("hd2d_i5_main_outside_night", out_dir)
				# 雨夜氛围（夜档 + 重雨；验收"夜里下雨"的整体观感）
				w.rain.set_weather("rain", "heavy")
				await h._settle(1.4)
				await h._shot("hd2d_i7_main_night_rain", out_dir)
				w.rain.set_weather("clear")
				await h._settle(1.2)   # 等雨粒子生命周期走完再拍下一档
				# 宽檐窄墙对照（house_w8）：补缝衬底 + 内景缩入
				w.light._apply_light("day")
				w.light._apply_stage("c")
				w.set_cam_x(narrow_x / 24.0)
				w.interiors.set_inside_at(narrow_x, true)
				await h._settle(1.2)
				await h._shot("hd2d_i6_narrow_inside", out_dir)
				w.interiors.set_inside_at(narrow_x, false)
				w.set_cam_x(0.0)
			"w":
				# 野外多层背景/视差验收档（战场或资源图）：同一机位横移对照 +
				# 昼/夜两张全景。相机 x 跨 40 格：近层应明显位移、远层几乎不动。
				w.light._apply_light("day")
				w.light._apply_stage("c")
				w.set_cam_zoom(0.75)
				var out_w := ProjectSettings.globalize_path("user://shots/")
				for cam_x: float in [-80.0, -40.0, 0.0]:
					w.set_cam_x(cam_x)
					await h._settle(0.9)
					await h._shot("hd2d_w_day_x%d" % int(cam_x), out_w)
				# 拉远档：验证高冠/远林/山脊在最小缩放附近仍分层，且上方不露蓝条
				w.set_cam_zoom(0.5)
				w.set_cam_x(0.0)
				await h._settle(1.0)
				await h._shot("hd2d_w_day_zoomout", out_w)
				w.set_cam_zoom(0.75)
				# 雨天档：一眼看出在下雨（雨层 + 雾幕压光）
				w.rain.set_weather("rain", "heavy")
				await h._settle(1.6)
				await h._shot("hd2d_w_day_rain", out_w)
				w.rain.set_weather("clear")
				await h._settle(1.0)
				w.light._apply_light("night")
				w.light._apply_stage("e")
				w.set_cam_x(-40.0)
				await h._settle(1.1)
				await h._shot("hd2d_w_night_x-40", out_w)
				w.light._apply_light("day")
				w.light._apply_stage("c")
				w.set_cam_x(0.0)
			"wall":
				# 城墙/城门验收：贴墙近景看墙端角楼、墙身收边与门楼卡的关系，
				# 以及城外远景；内外两侧 × 昼/夜 + 两张 gameplay 视距宽图。
				w.light._apply_light("day")
				w.light._apply_stage("c")
				w.set_cam_zoom(1.35)
				await h._ensure_window_px(Vector2i(1920, 1080))
				var out_wall := ProjectSettings.globalize_path("user://shots/")
				var wall_x: float = w.get_wall_x()
				w.set_cam_x(wall_x - 9.0)
				await h._settle(1.1)
				await h._shot("hd2d_wall_inside_day", out_wall)
				w.light._apply_light("night")
				w.light._apply_stage("e")
				await h._settle(1.2)
				await h._shot("hd2d_wall_inside_night", out_wall)
				w.light._apply_light("day")
				w.light._apply_stage("c")
				w.set_cam_x(wall_x + 9.0)
				await h._settle(1.1)
				await h._shot("hd2d_wall_outside_day", out_wall)
				w.light._apply_light("night")
				w.light._apply_stage("e")
				await h._settle(1.2)
				await h._shot("hd2d_wall_outside_night", out_wall)
				# gameplay 视距：正常行走时看到的城门/墙端与城外大地
				w.light._apply_light("day")
				w.light._apply_stage("c")
				w.set_cam_zoom(1.0)
				w.set_cam_x(wall_x - 22.0)
				await h._settle(1.1)
				await h._shot("hd2d_wall_inside_wide", out_wall)
				w.set_cam_x(wall_x + 22.0)
				await h._settle(1.1)
				await h._shot("hd2d_wall_outside_wide", out_wall)
				w.light._apply_light("night")
				w.light._apply_stage("e")
				await h._settle(1.2)
				await h._shot("hd2d_wall_outside_wide_night", out_wall)
				# 后墙 + 远塔：主街正中被 bg1 的大教堂挡住，从侧机位看后墙的
				# 扶壁/压顶/齿线与中央远塔（gameplay 常用档 zoom=1，昼夜各一张）
				w.light._apply_light("day")
				w.light._apply_stage("c")
				w.set_cam_zoom(1.0)
				w.set_cam_x(-27.0)
				await h._settle(1.1)
				await h._shot("hd2d_wall_keep_day", out_wall)
				w.light._apply_light("night")
				w.light._apply_stage("e")
				await h._settle(1.2)
				await h._shot("hd2d_wall_keep_night", out_wall)
				w.light._apply_light("day")
				w.light._apply_stage("c")
				w.set_cam_x(0.0)
				w.set_cam_zoom(0.75)
			"wallline":
				# 侧墙全线 closeup：门塔 → 平地墙段 → 沿线塔 → 远场坡道卡 → 角塔，判断
				# 坡道卡与平地段 / 角塔的接缝。gameplay 档 zoom 1.0、机位在墙线内侧，
				# 1920×1080 一张；配 --flat=1 关远焦 DOF 看清几何
				w.light._apply_light("day")
				w.light._apply_stage("c")
				w.set_cam_zoom(1.0)
				await h._ensure_window_px(Vector2i(1920, 1080))
				var out_line := ProjectSettings.globalize_path("user://shots/")
				w.set_cam_x(w.get_wall_x() - 9.0)
				await h._settle(1.1)
				await h._shot("hd2d_wallline_day", out_line)
				w.set_cam_x(0.0)
				w.set_cam_zoom(0.75)
			"wallbase":
				# 墙脚接缝 closeup：勒脚—路缘/夯土沿—接触影—地面同框，
				# 判断"墙脚是否悬空/硬切"；日/夜两张 1920×1080。
				w.light._apply_light("day")
				w.light._apply_stage("c")
				w.set_cam_zoom(2.2)
				await h._ensure_window_px(Vector2i(1920, 1080))
				var out_base := ProjectSettings.globalize_path("user://shots/")
				var bx: float = w.get_wall_x() - 5.0
				w.set_cam_x(bx)
				await h._settle(1.0)
				await h._shot("hd2d_wallbase_day", out_base)
				w.light._apply_light("night")
				w.light._apply_stage("e")
				await h._settle(1.2)
				await h._shot("hd2d_wallbase_night", out_base)
				w.light._apply_light("day")
				w.light._apply_stage("c")
				w.set_cam_x(0.0)
				w.set_cam_zoom(0.75)
			"g":
				# 城市室外地面 closeup（路缘/路肩/路面转折）：zoom 1.6 贴近地面带
				w.light._apply_light("day")
				w.light._apply_stage("c")
				w.set_cam_zoom(1.6)
				w.set_cam_x(0.0)
				await h._settle(1.0)
				await h._shot("hd2d_g_kerb_closeup")
				w.light._apply_light("night")
				w.light._apply_stage("e")
				await h._settle(1.1)
				await h._shot("hd2d_g_kerb_closeup_night")
				w.light._apply_light("day")
				w.light._apply_stage("c")
				w.set_cam_zoom(0.75)

			"k":
				# 装备皮肤验收档：裸/布/皮/锁子四档并排（HD-2D 程序化 3D 宿主），
				# 白天与夜晚各一张 1920×1080 → user://shots/。
				# 角色经生产入口 spawn_character 装配（程序化 3D 宿主 + 全局 MultiMesh），
				# 皮肤入口 set_equip_skin 与实体 feed 同一 API（当前 3D 程序化宿主为空实现）。
				w.light._apply_light("day")
				w.light._apply_stage("c")
				await h._ensure_window_px(Vector2i(1920, 1080))
				w.set_cam_zoom(1.7)
				var out_dir2 := ProjectSettings.globalize_path("user://shots/")
				var xs := [-5.5, -1.8, 1.8, 5.5]
				# 皮肤 spec 直接喂镜像宿主（loadout→armor_tier 的数据接线由
				# tests/integration/test_equip_skin.tscn 锁死；此处只管出图像素）。
				var skins := [
					{"head": 0, "chest": 0, "legs": 0},
					{"head": 1, "chest": 1, "legs": 1},
					{"head": 2, "chest": 2, "legs": 2},
					{"head": 3, "chest": 3, "legs": 3},
				]
				var names := ["裸 / 民兵", "布甲", "皮甲", "锁子甲"]
				for i in xs.size():
					var ch = w.spawn_character()
					if ch == null:
						continue
					ch.set_world_pos(xs[i], 7.0, false, 1.0, 0.0)
					ch.set_anim("idle", 0)
					if ch.has_method("set_weapon_type"):
						ch.set_weapon_type(0)
					if ch.has_method("set_equip_skin"):
						ch.set_equip_skin(skins[i])
					# 盾牌会挡住胸甲/肩甲（同款木盾无档位差异），对照图先收盾
					if ch.has_method("set_shield_visible"):
						ch.set_shield_visible(false)
					var l: Label = h._make_label(Vector2(960.0 + float(xs[i]) * 24.0 * 1.7 - 52.0, 640.0), 26)
					l.text = names[i]
				await h._settle(1.6)
				await h._shot("hd2d_k1_armor_day", out_dir2)
				w.light._apply_light("night")
				w.light._apply_stage("e")
				await h._settle(1.6)
				await h._shot("hd2d_k2_armor_night", out_dir2)
				w.light._apply_light("day")
				w.light._apply_stage("c")
	print("[hd2d] 出图用时 %.1f s" % (float(Time.get_ticks_usec() - t0) / 1000000.0))
