extends RefCounted
## BattleSim 确定性助手：每域种子 RNG 派生 + 规范快照 + 快照哈希。
##
## 契约见 docs/技术/架构/数据与契约/模拟表现分层契约.md §四~§五。
## 纪律：不读全局 RNG/时钟；快照只收模拟权威状态（SoA + 边界 + 种子 +
## 待结算槽元数据 + 实体注册/死亡位），不含 WeaponMount/实体节点引用与表现派生字段。

const SNAPSHOT_SCHEMA: int = 1


# ─────────────────────────── 每域种子 RNG ────────────────────────────

## 每域种子 RNG：同一 (seed, domain, salt) 得同一序列；不同域/盐互不相关。
## 域盐用稳定 FNV-1a（不依赖 GDScript hash() 实现），种子为整数确定性运算。
static func rng_for(seed_value: int, domain: String, salt: int = 0) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = derive_seed(seed_value, domain, salt)
	return rng


static func derive_seed(seed_value: int, domain: String, salt: int = 0) -> int:
	return (int(seed_value) * 7919 + _stable_salt(domain) * 104729
			+ int(salt) * 15485863) & 0x7FFFFFFFFFFFFFFF


static func _stable_salt(domain: String) -> int:
	var h: int = 2166136261
	for b in domain.to_utf8_buffer():
		h = ((h ^ int(b)) * 16777619) & 0xFFFFFFFF
	return h


# ─────────────────────────── 快照与哈希 ────────────────────────────

## 当前模拟状态的规范快照（只读字典；可直接 JSON 化/对比）。
static func snapshot(sim) -> Dictionary:
	var n: int = sim.entities.size()
	var present := PackedByteArray()
	var alive := PackedByteArray()
	present.resize(n)
	alive.resize(n)
	for sid in n:
		var e: Node = sim.entities[sid]
		var ok: bool = e != null and is_instance_valid(e)
		present[sid] = 1 if ok else 0
		var dead := false
		if ok and e.has_method("is_dead"):
			dead = bool(e.is_dead())
		alive[sid] = 1 if (ok and not dead) else 0
	var strikes: Array = []
	for info in sim._strikes:
		if info == null:
			strikes.append(null)
			continue
		var target_sid := -1
		var target: Node = info.get("target")
		if target != null and is_instance_valid(target) and target.has_meta("battle_sim_sid"):
			target_sid = int(target.get_meta("battle_sim_sid"))
		var weapon: Node = info.get("weapon")
		strikes.append({
			"owner_sid": int(info.get("owner_sid", -1)),
			"kind": String(info.get("kind", "")),
			"hit_time": float(info.get("hit_time", 0.0)),
			"weapon_present": weapon != null and is_instance_valid(weapon),
			"target_sid": target_sid,
		})
	return {
		"schema": SNAPSHOT_SCHEMA,
		"seed": int(sim.seed),
		"enabled": bool(sim.enabled),
		"bounds": [float(sim.map_left), float(sim.map_right),
				float(sim.ground_y), float(sim.ground_bottom)],
		"present": present,
		"alive": alive,
		"pos_x": sim.pos_x.duplicate(),
		"pos_y": sim.pos_y.duplicate(),
		"intent_x": sim.intent_x.duplicate(),
		"intent_y": sim.intent_y.duplicate(),
		"kb_x": sim.kb_x.duplicate(),
		"kb_y": sim.kb_y.duplicate(),
		"faction": sim.faction.duplicate(),
		"cooldown": sim.cooldown.duplicate(),
		"foot_off": sim.foot_off.duplicate(),
		"strike_slot": sim.strike_slot.duplicate(),
		"strike_elapsed": sim.strike_elapsed.duplicate(),
		"ranged_timer": sim.ranged_timer.duplicate(),
		"strikes": strikes,
	}


## 当前模拟状态的 SHA-256 十六进制摘要（规范字节编码：键排序、数值归一）。
static func snapshot_hash(sim) -> String:
	return hash_value(snapshot(sim))


## 任意快照值的规范 SHA-256 摘要（与 SettlementSim 快照哈希同规则）。
static func hash_value(value: Variant) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	_feed(ctx, value)
	return ctx.finish().hex_encode()


static func _feed(ctx: HashingContext, v: Variant) -> void:
	if v == null:
		ctx.update("N".to_utf8_buffer())
	elif v is bool:
		ctx.update(("B1" if v else "B0").to_utf8_buffer())
	elif v is int:
		_feed_int(ctx, int(v))
	elif v is float:
		var f: float = v
		if is_nan(f) or is_inf(f):
			_feed_text(ctx, "X", str(f))
		elif f == floor(f) and absf(f) <= 9007199254740992.0:
			_feed_int(ctx, int(f))
		else:
			ctx.update("F".to_utf8_buffer())
			ctx.update(var_to_bytes(f))
	elif v is String or v is StringName:
		_feed_text(ctx, "S", String(v))
	elif v is Array:
		var arr: Array = v
		ctx.update("A".to_utf8_buffer())
		ctx.update(var_to_bytes(arr.size()))
		for item in arr:
			_feed(ctx, item)
	elif v is PackedByteArray or v is PackedInt32Array or v is PackedFloat32Array \
			or v is PackedStringArray or v is PackedFloat64Array or v is PackedInt64Array:
		var arr2: Array = []
		for item in v:
			arr2.append(item)
		_feed(ctx, arr2)
	elif v is Dictionary:
		var d: Dictionary = v
		var keys: Array = []
		for k in d.keys():
			keys.append(str(k))
		keys.sort()
		ctx.update("D".to_utf8_buffer())
		ctx.update(var_to_bytes(keys.size()))
		for k in keys:
			_feed_text(ctx, "K", k)
			_feed(ctx, d[k])
	else:
		_feed_text(ctx, "U", str(v))


static func _feed_int(ctx: HashingContext, i: int) -> void:
	ctx.update("I".to_utf8_buffer())
	ctx.update(var_to_bytes(i))


static func _feed_text(ctx: HashingContext, tag: String, text: String) -> void:
	var bytes := text.to_utf8_buffer()
	ctx.update(tag.to_utf8_buffer())
	ctx.update(var_to_bytes(bytes.size()))
	if bytes.size() > 0:
		ctx.update(bytes)
