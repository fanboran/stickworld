extends RefCounted
## 聚落面板·建造页（占位，下一批落城市街带）。

static func build(panel, parent: VBoxContainer) -> void:
	StickKit.label(parent, "建造页施工中", StickKit.LabelKind.HINT)
