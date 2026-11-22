class_name UIPlaceholderPresets
extends RefCounted
## 空面板预设 —— 依赖系统尚未建立的大界面占位。
##
## 每个预设：id / 标题 / 说明 / 将来接入点（系统落地后替换本面板内容并移入对应模块）。

const PRESETS: Array[Dictionary] = [
	{
		"id": "tech_tree",
		"title": "技能台账",
		"desc": "技能本位：科技=长在具体角色身上的技能（制造/使用/组织三类，会/不会二元），知识随人走、无技能树。",
		"note": "接入点：技能台账界面落地后，本面板移入 modules/skill/ui/",
	},
	{
		"id": "logistics",
		"title": "物流网络",
		"desc": "运输层视图：商队/物流网络的可视化总览。",
		"note": "接入点：阶段 2 运输层系统建立后，本面板移入对应模块",
	},
	{
		"id": "collection",
		"title": "成就",
		"desc": "成就图章：一枚图标 + 进度数字的轻量展示（完整图章墙见 07-成就系统）。",
		"note": "已被成就模块接管：achievement 服务装配时经 UIAPI.register_empire_panel_opener 登记真面板（图章墙）；未装配环境（主菜单模板预览）回退本占位",
	},
	{
		"id": "empire_overview",
		"title": "总览报表",
		"desc": "最高层级总览：部门报表摘要、统计指标、战略信息。界面不预设「帝国」称呼——头衔随游戏内其他组织的承认而变。",
		"note": "接入点：资源/人口/组织数据完备后接入（现为演示骨架）",
	},
	{
		"id": "new_game_wizard",
		"title": "新游戏向导",
		"desc": "开局世界参数：种子 / 城邦数 / 世界尺寸 / 难度预设。",
		"note": "接入点：主菜单「新游戏」P1 接入；数据源见 03 篇 §三",
	},
]
