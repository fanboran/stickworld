extends RefCounted
## 聚落面板·生产页（占位，下一批落产线卡）。

static func build(panel, parent: VBoxContainer) -> void:
	StickKit.label(parent, "生产页施工中", StickKit.LabelKind.HINT)
