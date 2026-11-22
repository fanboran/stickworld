extends Node
## 出图工装桩：economy api 的鸭型集成面最小复刻（组名 + feed_posted 信号）。
## 仅供 narrative_achievement_shot 驱动真实叙事/成就管线（见 economy api.gd
## 信号面：消费方只依赖 group economy_api + 该信号，桩即够真）。

signal feed_posted(text: String, level: String)


func post_feed(text: String, level: String = "good") -> void:
	feed_posted.emit(text, level)
