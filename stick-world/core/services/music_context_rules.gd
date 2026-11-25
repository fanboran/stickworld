class_name MusicContextRules
extends RefCounted
## 音乐情境解析的**纯规则库**（无状态、无副作用、可单测）。
##
## 从 MusicDirector 拆出的原因：曲目解析是"情境 → 该放哪首/哪层环境音"的
## 纯函数，而总监本体已承担播放器/淡化/标点/预览等有状态职责。规则集中在
## 这里，`_resolve_base_cue()` 与 `_ambience_for_context()` 只做一行转发，
## 加一个情境（菜单/雨/昼夜）不需要在总监里再长一段分支。
##
## 情境键的唯一真相源也在本类（DEFAULT_CONTEXT）：MusicDirector.set_context()
## 用它校验未知键，测试用它枚举全部情境。

## 游戏地图类型 → 曲目（WorldAPI.MapType 的整数值；-1 = 不在任何地图上）。
## 键是"情境"由 set_context 维护，值优先匹配"最具体的键在前"（见 base_cue）。
const CUE_FOR_MAP_TYPE := {
	0: "village",        # VILLAGE
	1: "battlefield",    # BATTLEFIELD：**地图本身**是荒原（交战由 battle 情境压过）
	2: "field_day",      # ROAD
	3: "interior",       # INDOOR（小房间：独奏钢琴）
	4: "interior_hall",  # MEGA_INTERIOR（大建筑内部：加弦乐与钢片琴、大混响）
}

## 全部情境键及默认值。新增情境必须同时在此登记，否则 set_context 会警告。
##   menu     主菜单/原声带页：标题曲，且先于战斗等一切局内情境（退出到菜单时
##            上一局的 battle/interior 残留不能把菜单音乐顶掉）
##   rain     雨天：只影响环境层（雨声由 AudioManager 天气通道循环，环境层让位）
const DEFAULT_CONTEXT := {
	"map_type": -1,
	"strategic": false,
	"interior": false,
	"battle": false,
	"night": false,
	"menu": false,
	"rain": false,
	"started": false,
}

## 情境 → 基础曲目（不含变奏族轮换；轮换在 MusicDirector._pick_variant）。
## 优先级：菜单 > 战斗 > 室内 > 战略图 > 地图类型 > 户外（昼夜）。
static func base_cue(context: Dictionary) -> String:
	if bool(context.get("menu", false)):
		return "menu_title"
	if bool(context.get("battle", false)):
		return "battle"
	if bool(context.get("interior", false)):
		return "interior"
	if bool(context.get("strategic", false)):
		return "strategic"
	var mt: int = int(context.get("map_type", -1))
	if mt >= 0 and CUE_FOR_MAP_TYPE.has(mt):
		var cue: String = CUE_FOR_MAP_TYPE[mt]
		# 聚落也有夜曲（与野外同一套昼夜手法：同主题级数、换调式）
		if bool(context.get("night", false)):
			if cue == "field_day":
				return "field_night"
			if cue == "village":
				return "village_night"
		return cue
	return "field_night" if bool(context.get("night", false)) else "field_day"


## 情境 → 环境音层名（""=不出环境层）。
##
## 让位规则：
## - 菜单：已有标题曲与菜单鸟群音效，不再叠环境底噪；
## - 战斗/室内：环境音抢戏；
## - 雨天：雨声由天气通道（AudioManager.play_weather 的雨循环）负责，
##   环境层若继续放鸟/虫会出现"雨里鸟叫"的穿帮；
## - 聚落用 village_ambience（村落远景声），野外用 birds_day；
## - 战场荒原用 wind_calm（"余烬"的荒凉底噪，不是鸟语花香）。
static func ambience(context: Dictionary) -> String:
	if bool(context.get("menu", false)) or bool(context.get("battle", false)) \
			or bool(context.get("interior", false)):
		return ""
	if bool(context.get("rain", false)):
		return ""
	if bool(context.get("strategic", false)):
		return "wind_calm"
	if bool(context.get("night", false)):
		return "night_insects"
	var mt: int = int(context.get("map_type", -1))
	match mt:
		0:                       # VILLAGE
			return "village_ambience"
		1:                       # BATTLEFIELD
			return "wind_calm"
		3, 4:                    # INDOOR / MEGA_INTERIOR
			return ""
	return "birds_day"
