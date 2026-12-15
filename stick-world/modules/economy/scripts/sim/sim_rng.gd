extends RefCounted
## 聚落经济每域种子 RNG 派生（确定性契约：不读全局 RNG；同 seed/域/盐 → 同序列）。
##
## 契约见 docs/技术/架构/数据与契约/模拟表现分层契约.md §四。
## 既有域公式保持现行口径（改公式即改变既有轨迹）；新增域走 for_domain 的
## 稳定 FNV-1a 域盐 + 整数混合，各域互不共享游标。

## 开局布局域（仓库落左/右翼）
static func layout(seed_value: int) -> RandomNumberGenerator:
	return _seeded(int(seed_value))


## 人口出生/移民域（salt = 人口自增序号）
static func person(seed_value: int, person_seq: int) -> RandomNumberGenerator:
	return _seeded(int(seed_value) * 7919 + int(person_seq) * 104729)


## 追随者候选域（salt = 候选序号 + 游戏整点）
static func follower(seed_value: int, candidate_seq: int, hour: float) -> RandomNumberGenerator:
	return _seeded(int(seed_value) + int(candidate_seq) * 7919 + int(hour))


## 通用域派生：稳定 FNV-1a 域盐 + 整数混合（新增域用；不依赖 hash() 实现）
static func for_domain(seed_value: int, domain: String, salt: int = 0) -> RandomNumberGenerator:
	return _seeded((int(seed_value) * 7919 + _stable_salt(domain) * 104729
			+ int(salt) * 15485863) & 0x7FFFFFFFFFFFFFFF)


static func _seeded(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


static func _stable_salt(domain: String) -> int:
	var h: int = 2166136261
	for b in domain.to_utf8_buffer():
		h = ((h ^ int(b)) * 16777619) & 0xFFFFFFFF
	return h
