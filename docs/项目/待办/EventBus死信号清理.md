# EventBus 死信号二次清理

> 2026-09-09 对账刷新：travel_completed（订户 map_transition_overlay）、strategic_map_opened（订户 l3_map_controller）已活，从死信号清单划掉。
> 2026-10 二次对账（全文核订户）：org 状态信号三枚与 map_unloaded EventBus 版实有生产订户，从死信号清单划掉并停手报备；chunk 两枚 EventBus 版与 building_started 确认零订户，已下线。

- [ ] map_unloaded（EventBus 版）**是活信号，不下线**：MusicDirector autoload 生产订户（`music_director.gd` `_wire_event_bus` → `_on_map_unloaded` 重置音乐情境 map_type）；另 smoke `test_cross_map_travel` 订阅并断言其转发。`scene_loader.gd` 自带版为另一条活链路（game_root_map_flow 消费）
- [ ] org_created/org_restructured/org_disbanded（organization/api.gd）**是活信号，不下线**：三个组织 UI 生产订户——`org_panel.gd` / `command_chain_view.gd` / `strategic_overview_panel.gd` 各自 `_connect_signals` 订 `_org_api` 三信号全量重建；另有 unit `test_organization_manager.gd` 信号契约测试
