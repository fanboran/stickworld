class_name NarrativeEntry
extends RefCounted
## 叙事条目 —— 数据驱动文本载体的数据形状（战报/信件/字幕）。
##
## 本类只持数据与序列化；队列/已读/历史归 NarrativeStore，版式归
## NarrativePanel（列表 + 信纸两版式）与 SubtitleOverlay（字幕条）。
## 条目为运行时环形缓冲（world_chronicle 同口径：不新增存档域，读档重开）。

## 三类版式（对话版式待剧情人物机制位落地后补，见 docs/设计/完整版蓝图.md §3.6）
const KIND_REPORT := "report"      ## 战报：易手/战斗结算的一行式流水
const KIND_LETTER := "letter"      ## 信件：发件方 + 正文段落的信纸版式
const KIND_SUBTITLE := "subtitle"  ## 字幕：屏幕下方逐条淡入淡出的一句话

## 类目中文名（面板页签与条目前缀用）
const KIND_LABELS: Dictionary = {
	KIND_REPORT: "战报",
	KIND_LETTER: "信件",
	KIND_SUBTITLE: "字幕",
}

var id := ""              ## 条目 id（store 分配，"n" + 自增序）
var kind := KIND_REPORT   ## 版式（KIND_*）
var title := ""           ## 标题/摘要（列表行与字幕条共用）
var body := ""            ## 正文（战报=整句；信件=信纸段落）
var sender := ""          ## 发件方署名（信件版式信头；战报/字幕可为空）
var day := 0              ## 游戏天数（第 N 天，服务端从 WorldState 推）
var read := false         ## 已读标记（队列消费语义，见 NarrativeStore）
var meta := {}            ## 结构化上下文（settlement_id / battle_id 等，供后续跳转）


func kind_label() -> String:
	return String(KIND_LABELS.get(kind, kind))


func to_dict() -> Dictionary:
	return {
		"id": id, "kind": kind, "title": title, "body": body,
		"sender": sender, "day": day, "read": read, "meta": meta.duplicate(),
	}


static func from_dict(d: Dictionary) -> NarrativeEntry:
	var e := NarrativeEntry.new()
	e.id = String(d.get("id", ""))
	e.kind = String(d.get("kind", KIND_REPORT))
	e.title = String(d.get("title", ""))
	e.body = String(d.get("body", ""))
	e.sender = String(d.get("sender", ""))
	e.day = int(d.get("day", 0))
	e.read = bool(d.get("read", false))
	var m: Dictionary = d.get("meta", {})
	e.meta = m.duplicate()
	return e
