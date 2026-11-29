extends RefCounted
## hd2d_window_mask.gd —— 建筑卡窗玻璃掩码（从 glow 层派生，纯逻辑）。
##
## 为什么需要：卡 PNG 的窗玻璃材质（materials.py `glass_win`，深蓝灰）在烘焙时
## alpha=255——不透光，卡后的内景 _back 层被前墙整片挡住，"窗外看内景"只在
## 无前墙的开放棚类成立。重烘全库卡改成真透明玻璃会牵连近百张卡（且无内景的
## 卡会透出天空），故运行时生成掩码，由 card.gdshader 只对**有内景的前排卡**
## 做下段窗格 discard（透光），其余窗格保留玻璃 + 夜档暖光（window_lit）。
##
## 掩码来源 = **glow 卡**（烘焙端把自发光材质留白、其余压黑，`GLOW_MATS`
## 含窗玻璃/灯/火）——白 = 玻璃。比从 albedo 颜色键猜玻璃稳得多：石材阴影/
## 门板木条同样是冷灰蓝，颜色键一腐蚀膨胀就把整面墙判成窗（实测教堂/城门
## 下半部被打穿）。glow 层是语义级的，零误判；彩窗/水晶这类不在 glow 名单的
## 发光件不会被当成窗（保持玻璃 + 夜光即可）。
##
## 算法（四分之一分辨率 + 腐蚀/膨胀去噪）：
##   1. 缩到 1/4（窗格是大色块），取 glow 亮度 > 0.5 且不透明的像素；
##   2. 3×3 腐蚀（8 邻域全中才留）——去掉灯笼/火苗这类小亮点的零散像素；
##   3. 3×3 膨胀一次——把腐蚀缩掉的窗格边缘补回。
## 返回白=玻璃的 RGBA 图（R 通道承运，shader 采样 .r）；无候选返回 null
## （调用侧绑定 1×1 黑图，window_lit 乘 0 = 安全无效果）。
##
## 已知取舍：glow 卡是日档通用层（昼夜共用一张），夜窗/彩窗的暖光仍由
## card.gdshader 的 night_mix + window_lit 表达；本掩码只管"位置"。

## 掩码图分辨率除数（4 = 1/16 像素量；窗格远大于此尺度）
const DOWNSCALE := 4
## glow 层亮度阈值（非自发光压到近黑；窗/火为白）
const GLOW_LUM_MIN := 0.5


## 生成掩码纹理（ImageTexture）；无玻璃像素返回 null。
static func build(glow: Image) -> ImageTexture:
	if glow == null or glow.is_empty():
		return null
	# 卡贴图按导入模板走显存压缩（BPTC）：CPU 侧逐像素扫描前必须先解压——
	# Image.convert 对压缩格式是静默无效（格式不变、get_pixel 全线报错），只有
	# decompress 可靠（hd2d_grass._quilt 同款做法）。
	if glow.is_compressed():
		glow.decompress()
	var img := glow.duplicate() as Image
	if img == null:
		return null
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var w := maxi(1, img.get_width() / DOWNSCALE)
	var h := maxi(1, img.get_height() / DOWNSCALE)
	img.resize(w, h, Image.INTERPOLATE_BILINEAR)
	# 候选位图（1 = 玻璃）
	var cand := PackedByteArray()
	cand.resize(w * h)
	var any := false
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			if c.a > 0.5 and (0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b) > GLOW_LUM_MIN:
				cand[y * w + x] = 1
				any = true
	if not any:
		return null
	# 3×3 腐蚀（8 邻域全中）
	var er := PackedByteArray()
	er.resize(w * h)
	for y in h:
		for x in w:
			if cand[y * w + x] == 0:
				continue
			var keep := true
			for dy in range(-1, 2):
				var yy := y + dy
				if yy < 0 or yy >= h:
					keep = false
					break
				for dx in range(-1, 2):
					var xx := x + dx
					if xx < 0 or xx >= w or cand[yy * w + xx] == 0:
						keep = false
						break
				if not keep:
					break
			if keep:
				er[y * w + x] = 1
	# 3×3 膨胀一次（补回腐蚀掉的边缘）
	var out := PackedByteArray()
	out.resize(w * h)
	for y in h:
		for x in w:
			if er[y * w + x] == 0:
				continue
			for dy in range(-1, 2):
				var yy := y + dy
				if yy < 0 or yy >= h:
					continue
				for dx in range(-1, 2):
					var xx := x + dx
					if xx >= 0 and xx < w:
						out[yy * w + xx] = 1
	var mask := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	var white := Color(1, 1, 1, 1)
	var clear := Color(0, 0, 0, 1)
	for y in h:
		for x in w:
			mask.set_pixel(x, y, white if out[y * w + x] == 1 else clear)
	return ImageTexture.create_from_image(mask)
