extends Node
## 政权 fill 重烘幂等性探针（tests/dev 工装）：LUT 不变时 rebake_colors 必须逐顶点不变色。
## 背景：分块网格按三角形流式构建，块内顶点顺序 ≠ 全局码顺序；若重烘按"偏移对照全局码"
## 取色，分块边界处会张冠李戴。本探针把错位顶点数与块边界的关系直接量出来。
## 用法：godot --headless --path . res://tests/dev/world_culture_rebake_probe.tscn

func _ready() -> void:
	var data := L3WorldData.load_from("res://config/strategic_map/l3_world.json", "res://config/strategic_map")
	var pm: Dictionary = data.political_mesh
	var lut := PoliticalLut.shared_from_states(data.states)
	var parts: Array = MapMeshBuilder.build_political_fill_parts(pm["fill_verts"], pm["fill_code"], pm["fill_idx"], lut)
	var before: Array = []
	for m in parts:
		before.append((m as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_COLOR].duplicate())
	MapMeshBuilder.rebake_colors(parts, lut)
	var total := 0
	var changed := 0
	var parts_hit := 0
	for i in parts.size():
		var after: PackedColorArray = (parts[i] as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		var hit := 0
		for j in after.size():
			total += 1
			if after[j] != before[i][j]:
				changed += 1
				hit += 1
		if hit > 0:
			parts_hit += 1
	print("REBAKE_PROBE parts=%d verts=%d changed_by_idempotent_rebake=%d parts_affected=%d"
			% [parts.size(), total, changed, parts_hit])
	get_tree().quit()
