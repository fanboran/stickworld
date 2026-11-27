extends RefCounted
## 背包·角色屏的动作子域（宿主 inventory_screen.gd）：列表行左键 = 穿上 / 使用、
## 装备格点一下 = 卸下、右键 /「指派快捷栏」钮 = 指派或取消，以及主行动钮的分流。
##
## 只编排「调 PlayerInventory 的哪个入口 + 回执怎么写」：换装与快捷栏入口都在
## PlayerInventory（这里不改背包数据结构），前后对比全取自 ItemPresenter 的纯函数。
## 对比一律在动作之前算好——穿完再算只剩「不变」。
## 持宿主回引（构造时传入，与 economy 的 settlement_panel_<域>.gd 同款）：读它的背包 /
## 装备格 / 详情卡；回执经宿主的 show_result / set_note 落回右栏。

var _host = null


func _init(host) -> void:
	_host = host


## 列表行左键：穿上（装备类，精确到该品质档）/ 使用（消耗品）
func row_left(def_id: StringName, qual: int) -> void:
	var def: ItemDef = ItemDB.get_def(def_id)
	if def == null:
		return
	if def.category == ItemDef.Category.CONSUMABLE:
		if _host._inv.use_item(def_id) != &"":
			_host.show_result(def_id, qual, "用了 %s" % def.display_name)
			_host._sfx("ui_click")
		return
	if not def.is_equipment():
		return
	var preview: Array = ItemPresenter.compare(_host._inv, def_id, qual)["rows"]
	if _host._inv.equip_from_backpack(def_id, qual):
		(_host._slots[ItemPresenter.slot_of(def)] as EquipSlot).flash()
		_host.show_result(def_id, qual, "已穿上", preview, "换上后")
		_host._sfx("ui_confirm")
	else:
		_host.show_result(def_id, qual, "没穿上", [], "", true)
		_host._sfx("ui_denied")


## 装备格：卸下回背包（列表制恒成功）。对比在卸之前算好；卸下的那一件回到列表时
## 由宿主把那一行从暗浮到亮。
func slot_activated(slot: int) -> void:
	var s: ItemStack = _host._inv.get_equipped(slot)
	if s == null or s.is_empty() or s.def() == null:
		return
	var preview: Array = ItemPresenter.compare_unequip(_host._inv, slot)
	if not _host._inv.unequip(slot):
		return
	(_host._slots[slot] as EquipSlot).flash()
	_host._flash_pending = [s.def_id, s.qual]
	_host.show_result(s.def_id, s.qual, "已卸下", preview, "卸下后")
	_host._sfx("ui_click")


## 指派到快捷栏下一空格；已指派则取消（只收武器 / 消耗品）
func toggle_assign(def_id: StringName) -> void:
	if not _host._inv.hotbar_assignable(def_id):
		return
	var name: String = ItemDB.get_def(def_id).display_name
	for i in PlayerInventory.HOTBAR_SIZE:
		if _host._inv.hotbar[i] == def_id:
			_host._inv.hotbar_clear(i)
			_host.set_note("取消指派 %s" % name)
			_host._sfx("ui_click")
			return
	for i in PlayerInventory.HOTBAR_SIZE:
		if _host._inv.hotbar[i] == &"":
			_host._inv.hotbar_assign(i, def_id)
			_host.set_note("指派到快捷栏 %d：%s" % [(i + 1) % PlayerInventory.HOTBAR_SIZE, name])
			_host._sfx("ui_click")
			return


## 主行动钮：对右栏此刻显示的这件发令（穿在身上的 = 卸下，背包里的 = 穿上 / 使用）
func primary() -> void:
	var cur: Dictionary = _host._detail.current()
	if cur.is_empty():
		return
	if bool(cur["worn"]):
		slot_activated(int(cur["slot"]))
	else:
		row_left(cur["def_id"], int(cur["qual"]))


## 「指派快捷栏」钮：对右栏此刻显示的这件指派 / 取消
func assign() -> void:
	var cur: Dictionary = _host._detail.current()
	if not cur.is_empty():
		toggle_assign(cur["def_id"])
