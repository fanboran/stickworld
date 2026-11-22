class_name NarrativeStore
extends RefCounted
## 叙事档案库 —— 通用叙事容器的数据核：队列（未读）/已读/历史（环形缓冲）。
##
## 生产端经 UIAPI.narrative_push 写入（任意模块可调，零跨模块 get_node）；
## 消费端两处：NarrativePanel（列表 + 信纸版式，可回看历史）、
## SubtitleOverlay（字幕条逐条淡入淡出，消费字幕队列）。
## 运行时环形缓冲不落档（world_chronicle 同口径），新开局经 UIAPI.narrative_reset 清空。

signal entry_pushed(entry: NarrativeEntry)
signal read_state_changed

## 历史上限（环形，最旧被挤掉时连带出未读队列）
const MAX_ENTRIES := 200

var _entries: Array = []        ## NarrativeEntry 时序（旧→新）
var _unread: Array = []         ## 未读 id 队列（先进先出）
var _seq := 0                   ## 自增序（id 分配）


## 压入一条叙事（opts: sender/day/meta）。返回条目本体供推送方联动。
func push(kind: String, title: String, body: String, opts: Dictionary = {}) -> NarrativeEntry:
	_seq += 1
	var e := NarrativeEntry.new()
	e.id = "n%d" % _seq
	e.kind = kind
	e.title = title
	e.body = body
	e.sender = String(opts.get("sender", ""))
	e.day = int(opts.get("day", 0))
	e.meta = (opts.get("meta", {}) as Dictionary).duplicate()
	_entries.append(e)
	_unread.append(e.id)
	while _entries.size() > MAX_ENTRIES:
		var oldest: NarrativeEntry = _entries.pop_front()
		_unread.erase(oldest.id)
	entry_pushed.emit(e)
	return e


## 标记已读（幂等；返回是否有状态变化）。
func mark_read(entry_id: String) -> bool:
	var e := get_entry(entry_id)
	if e == null or e.read:
		return false
	e.read = true
	_unread.erase(entry_id)
	read_state_changed.emit()
	return true


func mark_all_read() -> void:
	var changed := false
	for e: NarrativeEntry in _entries:
		if not e.read:
			e.read = true
			changed = true
	_unread.clear()
	if changed:
		read_state_changed.emit()


func unread_count() -> int:
	return _unread.size()


## 历史查询（新→旧序；kind_filter/unread_only 可组合）。
func entries(kind_filter: String = "", unread_only: bool = false) -> Array:
	var out: Array = []
	for i in range(_entries.size() - 1, -1, -1):
		var e: NarrativeEntry = _entries[i]
		if not kind_filter.is_empty() and e.kind != kind_filter:
			continue
		if unread_only and e.read:
			continue
		out.append(e)
	return out


func get_entry(entry_id: String) -> NarrativeEntry:
	for e: NarrativeEntry in _entries:
		if e.id == entry_id:
			return e
	return null


## 清空（新开局；UIAPI.narrative_reset 转发）。
func clear() -> void:
	_entries.clear()
	_unread.clear()
	read_state_changed.emit()
