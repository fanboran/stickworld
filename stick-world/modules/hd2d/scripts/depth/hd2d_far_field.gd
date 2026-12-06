extends RefCounted
## hd2d_far_field.gd —— 远场剖面域组件（hd2d_world 职责拆分）。
##
## 职责：远景**高度透视**的单一真相源——后田以远的地面在屏幕上抬得多陡，以及
## 按这条剖面铺地皮 / 落远景卡的几何出口。
##
## 为什么要有它（创始人 2026-12-05：远处的模糊物体的高度透视不用那么精准，可以走
## 国画式的透视——不然后墙的墙根比前排楼顶还高）：正交相机俯角 26°，平地上每远 1 格
## 地面线就在屏幕上抬 sin26° ≈ 0.44 格；后墙在 40 格外，墙根被抬高 17.5 格，读成
## "城坐在坑里、墙立在坡上"。国画画远景不按实距抬——越远的景物竖着叠、间距压扁。
##
## 这里把这条口径落成**真几何**而不是屏幕硬挪：后田以远的地面平缓下倾，屏幕抬升率
## 从 sin 俯角 压到 RISE；墙、塔、林、山脊都立在这片下倾的地面上——地皮
## （ground._add_ground_plane_at）、墙脚收边、落卡（cards/hd2d_far_cards.spawn）、行走
## 抬升（ground.get_ground_lift_world）、山脊基线全读本域。深度与遮挡关系照常成立，
## 不靠关深度测试把远景"画"到地面前面。
##
## 剖面（z 越负越远；屏幕高 = y·cos 俯角 − z·sin 俯角，即视平面竖轴）：
##   z ≥ START_Z            平地，drop = 0（城内楼群 / 后巷不受影响）；
##   START_Z−EASE ≤ z < START_Z   坡度在 EASE_CELLS 内平滑升到满坡（smoothstep）；
##   z < START_Z−EASE       线性段：每远 1 格屏幕抬 RISE 格。
## 满坡坡度 = (sin 俯角 − RISE) / cos 俯角——下倾正好抵掉真透视多出来的那段抬升。
## 起坡做平滑是为了地皮受光不出现折线：坡度突变会在草甸上留一道横贯的明暗线。
##
## 侧墙在远场段是一张按同一剖面剪切的坡道卡（tools/blender_buildings/city_wall.py
## assemble_wall_ramp；Blender 侧的 far_drop 与本文件 drop 同式，改一处须同改）。
##
## 约定：w = 宿主门面（hd2d_world）回引，_ready 时注入。纯剖面函数是 static
## （单测不起世界也能锁），带 w 的壳只做转发和几何件。

## 远场起点（z，格）：压缩从这一深度开始。取侧墙段节拍（SEG_SIDE）的整数倍、
## 且在沿线塔（hd2d_walls.SIDE_TOWER_Z）占地之后——塔仍站在平地上，坡道卡从塔背后起坡
const START_Z := -24.0
## 起坡过渡长（格）
const EASE_CELLS := 6.0
## 远场屏幕抬升率（格 / 格）：每远 1 格，地面线在屏幕上抬多少。真透视 = sin 俯角 ≈ 0.44
const RISE := 0.12

var w: Node3D = null   # 门面回引（_ready 注入；禁循环 preload 故不标门面类型）


## 满坡坡度（世界 y / 世界 z，正 = 越远越低）
static func slope(tilt_deg: float) -> float:
	var t := deg_to_rad(tilt_deg)
	return (sin(t) - RISE) / cos(t)


## 坡度系数（0..1）：过渡段内 smoothstep，过渡段外 0 / 1（不叫 ease：与内置函数 ease() 重名）
static func ease_k(z: float) -> float:
	var d := START_Z - z
	if d <= 0.0:
		return 0.0
	if d >= EASE_CELLS:
		return 1.0
	var k := d / EASE_CELLS
	return k * k * (3.0 - 2.0 * k)


## 剖面坡度（世界 y / 世界 z）
static func rate(z: float, tilt_deg: float) -> float:
	return slope(tilt_deg) * ease_k(z)


## 地面在深度 z 处比平地基准低多少（格，≥ 0）= 坡度沿 z 的积分
static func drop(z: float, tilt_deg: float) -> float:
	var d := START_Z - z
	if d <= 0.0:
		return 0.0
	var e := EASE_CELLS
	# smoothstep 的原函数：d³/E² − d⁴/(2E³)；d ≥ E 时为线性 d − E/2（在 E 处连续）
	var s: float
	if d >= e:
		s = d - e * 0.5
	else:
		s = d * d * d / (e * e) - d * d * d * d / (2.0 * e * e * e)
	return slope(tilt_deg) * s


## 深度 z 处的地面标高：base = 该处的平地基准（街面 0 / 台面 PLAT_H）
static func ground(z: float, base: float, tilt_deg: float) -> float:
	return base - drop(z, tilt_deg)


## 世界点的屏幕高（格，视平面竖轴；相对 y=0、z=0 的原点）
static func screen_y(z: float, y: float, tilt_deg: float) -> float:
	var t := deg_to_rad(tilt_deg)
	return y * cos(t) - z * sin(t)


## 屏幕高 → 该深度处对应的 世界 y（screen_y 的反函数）
static func world_y(z: float, screen: float, tilt_deg: float) -> float:
	var t := deg_to_rad(tilt_deg)
	return (screen + z * sin(t)) / cos(t)


## 条带地皮的折点（由远及近，z0 < z1）：两端 + 起坡过渡段内的整格。
## 过渡段外剖面是直线，两端就够；过渡段逐格折，受光才平滑
static func breaks(z0: float, z1: float) -> PackedFloat32Array:
	var lo := minf(z0, z1)
	var hi := maxf(z0, z1)
	var out := PackedFloat32Array([lo])
	# 取严格大于 lo 的最小整数起扫（不是 ceil：lo 本身是整数且落在过渡段内时会把远端
	# 重复记一笔，出一段零长地皮）
	var k := floorf(lo) + 1.0
	while k < hi:
		if k > START_Z - EASE_CELLS and k <= START_Z:
			out.append(k)
		k += 1.0
	out.append(hi)
	return out


# ─────────────────────────────── 带 w 的壳 ────────────────────────────────

func drop_at(z: float) -> float:
	return drop(z, float(w.TILT_DEG))


## 深度 z 处的地面标高（格）：base = 平地基准。远景卡 / 山脊 / 行走抬升的落高地
## 一律从这里取
func ground_at(z: float, base: float) -> float:
	return ground(z, base, float(w.TILT_DEG))


## 铺一条地皮的几何件（只建网格与摆位，材质 / 挂载 / 阴影开关归调用方）：
## 横跨 z0（远）.. z1（近）、宽 width、中心 x = cx、平地基准 base_y。平地段一块面；
## 起坡过渡段逐格一块斜面（PlaneMesh 绕 x 轴倾，相邻两块边与边共点，无缝）。
## 返回的件按由远及近排。
func planes(cx: float, width: float, z0: float, z1: float, base_y: float) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	var zs := breaks(z0, z1)
	for i in range(zs.size() - 1):
		var za := zs[i]
		var zb := zs[i + 1]
		if zb - za < 0.0001:
			continue   # 两端重合的退化条带：不出零长的面
		var ya := ground_at(za, base_y)
		var yb := ground_at(zb, base_y)
		var pm := PlaneMesh.new()
		pm.size = Vector2(width, Vector2(zb - za, yb - ya).length())
		var mi := MeshInstance3D.new()
		mi.mesh = pm
		mi.position = Vector3(cx, (ya + yb) * 0.5, (za + zb) * 0.5)
		if not is_equal_approx(ya, yb):
			# 绕 +x 轴负转：远端（−z）下沉
			mi.rotation.x = -atan2(yb - ya, zb - za)
		out.append(mi)
	return out
