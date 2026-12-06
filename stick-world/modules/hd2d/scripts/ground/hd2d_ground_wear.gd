extends RefCounted
## hd2d_ground_wear.gd —— 街面脏旧叠加层子域（hd2d_ground 子域助手）。
##
## 职责：在城内石板地面（台面 + 背景地面带）与石板路面上各盖一层不受光的
## 黑色 alpha 混合面，alpha = 管线导出的脏旧遮罩（ground_tiles/wear_mask.png，
## 与斑驳乘图同源；生成见 ground_tiles.export_wear_mask）。
##
## 地面仍是"城内一个材质"——本层只做**同一材质内**的大尺度明暗与脏旧变化，打断
## 小贴图周期平铺的均匀感，不引入第二种铺装材质。遮罩各向同性、无方向性，不会叠
## 出横贯的条带（条带图暗带每 tile 复现的教训见门面地面段的注）。走世界锚定三平面
## UV，两块面共用同一张全球网格、跨带连续；小地图地表账不记这一层（地表材质归属
## 不变）。遮罩缺失（未入库）则整层不建，地面维持原样。
##
## 约定：w = 宿主门面（hd2d_world）回引；叠层落 w._ground_root。

## 街面脏旧遮罩的世界锚定平铺周期（格）：遮罩名义 8 格一张，拉大到 16 格——
## 脏旧斑的尺度须明显大于石板/卵石贴图的纹样（5~10 格），才读作"大片地面有明暗"
const WEAR_TILE := 16.0

var w: Node3D = null


## 台面层贴在 plat_y 之上，路面层贴在路面之上；两层同一张遮罩、同一全球网格。
func add_street_wear(width: float, far_z: float, plat_y: float) -> void:
	var mask: Texture2D = w._tex_abs_soft(w._temp + w.GROUND_DIR + "wear_mask.png")
	if mask == null:
		return
	_wear_plane(mask, width, far_z, w.BAND_SIDEWALK.y, plat_y + 0.006)
	_wear_plane(mask, width, w.BAND_ROAD.x, w.BAND_ROAD.y, 0.026)


func _wear_plane(mask: Texture2D, width: float, z0: float, z1: float, y: float) -> void:
	var depth := z1 - z0
	if depth <= 0.0:
		return
	var pm := PlaneMesh.new()
	pm.size = Vector2(width, depth)
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.position = Vector3(0.0, y, (z0 + z1) * 0.5)
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.albedo_color = Color(0.0, 0.0, 0.0, 1.0)
	gm.albedo_texture = mask
	gm.uv1_triplanar = true
	gm.uv1_world_triplanar = true
	gm.uv1_scale = Vector3.ONE / WEAR_TILE
	gm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mi.material_override = gm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = "StreetWear"
	w._ground_root.add_child(mi)
