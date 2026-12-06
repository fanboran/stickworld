# 存档 UX（含主菜单自动存档闸门）

  2026-12-06 运行时复现并修复。复现：headless 启动主菜单挂机 61 秒，0 号槽 `updated_at`
  15:42:47 → 16:07:09、`playtime` 302s → 61.2s、`world_state` 换成默认空状态
  （cities / battles / organizations 全空，game_time=0）。
  修法：闸门真相源 = 场景树里有没有 `game_root` 组（GameRoot._ready 入组）——
  `SaveManager._process` 到点无对局时只重置计时、不落盘；测试工装实例化 GameRoot 后自行关闸
  （batch_runner / 跨图旅行冒烟 / 新档冒烟）。回归锚 `tests/smoke/test_menu_autosave_guard.gd`
  （主菜单挂机不写 0 号槽）+ 新档冒烟断言 GameRoot 入组。修复提交 `0667cfe4`。
- [ ] **存档 UX**：保存 / 删除无二次确认（`save_panel.gd:87-106`）；无备份 / 回滚；「原型阶段每次启动都是新游戏，不自动读档」
  的语义（`game_root_map_flow.gd:81-83`）要不要留到正式版。
