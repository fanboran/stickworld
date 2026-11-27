# inventory：玩家背包与装备（L2，消费 items 域）

> 背包跟着玩家走，不跟火柴人：**列表制背包（无总数量限制，唯一上限=每类
> max_stack）** + 9 装备槽（主手/副手 + 头肩胸手腿脚背七部位）+ Hotbar 指派
> （10 格，仅武器/消耗品）。
> 装备变化实时落地到当前接管实体（weapon_type/盾/护甲聚合/武器 stats 乘子），
> 脱离接管恢复原状；NPC 不感知背包。
> 物品定义/容器/转移原语在 [modules/items/](../items/README.md)（L1 物品域）；
> 系统级设计见 [docs/设计/系统/14-背包与装备系统.md](docs/设计/系统/14-背包与装备系统.md)。

---

## 目录结构

```
modules/inventory/
├── api.gd                       # 对外契约（InventoryAPI）：static get_service() 取全局背包服务 + 信号清单
├── scripts/
│   ├── player_inventory.gd      # 纯数据模型：列表制背包（items 域 ItemContainer 组合）/ 9 装备槽
│   │                            #   （SlotType + SLOT_KEYS 槽位词汇；物品按 ItemDef.equip_slot 入槽）
│   │                            #   / 逐槽聚合减伤与移速 / Hotbar 指派与滚轮循环切武器 / to_dict
│   ├── inventory_service.gd     # 运行时中枢（GameRoot 子节点）：接管桥接（weapon_type/盾/护甲/stats 乘子）
│   │                            #   / 消耗品治疗 / 开局发放 / world_state 表存档（module_name="inventory"）
│   └── ui/
│       ├── inventory_screen.tscn/.gd # E 键背包·角色屏：三栏骨架在场景里（左 立绘 + 九装备格 + 属性摘要 /
│       │                            #   中 分类列表 / 右 详情卡）；宿主只管开关、刷新、悬停选中与回执出口
│       ├── inventory_screen_actions.gd # 背包屏动作子域（持宿主回引）：穿上 / 使用 / 卸下 / 指派快捷栏
│       ├── item_row.tscn/.gd        # 列表行（背包屏与容器窗口共用；手绘按钮，选中 = 琥珀档）
│       ├── item_group.tscn/.gd      # 分类块（小标题 + 行）
│       ├── equip_slot.tscn/.gd      # 立绘旁的装备格（64×64；格下 部位名 + 物品名；点有货的格 = 卸下）
│       ├── equip_portrait.gd        # 立绘：stick_rig 游戏内骨架摆成正面站姿，穿什么长什么样
│       ├── item_detail_card.tscn/.gd # 详情卡：名字 + 品质纸签 + 数值 +「换上后」对比 + 穿上/卸下/指派钮
│       ├── character_card.tscn/.gd  # 角色状态块（生命 / 五属性 / 伤痕；右栏总览态）
│       ├── item_presenter.gd        # 纯函数：行与卡的文案、排序分组、前后对比、品质签取色
│       ├── inv_ui_type.gd           # 字号 / 颜色 / 纸签 / 按钮手感：一律从 StickTokens 贴到场景里的控件
│       ├── item_icon.gd             # 物品图标（委托 item_slot_widget 绘制）
│       ├── hotbar.gd            # 底部三段式物品栏（主副手镜像 | 指派格×10 可视 8 格滑动窗口 | 动作格 F/E）
│       ├── container_screen.tscn/.gd # 容器窗口（翻包「翻检遗物」/ 村仓共用）：两栏骨架在场景里（遮罩 + 占屏 80%×85% 的
│       │                            #   居中大面板；左 容器 / 右 背包，栏头 = 栏名 + 件数，行与分类块复用背包屏的）；
│       │                            #   行左键转 1 件、右键整类转完（ItemTransfer 原子转移），没有主行动钮
│       ├── building_menu_screen.gd # 建筑交互菜单预制（actions 数据驱动；仓库实装/占位灰显）
│       └── item_slot_widget.gd  # 通用格子控件（背包/装备/Hotbar/动作四模式共用，缺图程序绘简笔）
└── （物品定义 item_def/item_stack/item_db 与村仓桥 region_storage 已升格
    items 域 modules/items/core/——本模块只做玩家侧容器消费与桥接）
```

---

## 对外契约

- 取服务：`GameRoot.inventory_service` 直引或 `InventoryAPI.get_service()`。
- Hotbar 使用：`use_hotbar_slot(index)`（数字键 1-9/0 与点击同路；武器=换装、
  消耗品=使用）；滚轮切武器 `cycle_weapon(dir)`（接管态滚轮语义，Shift+滚轮=缩放）。
- UI 只订阅 PlayerInventory 三信号 `inventory_changed / equipment_changed / item_used`，数据驱动不轮询。
- 容器窗口：`InventoryAPI.open_container_screen(container, title)`（经 `InventoryService` 调 `ContainerScreen.open_with`，
  外部容器是 items 域 `ItemContainer`——尸体遗物是内存容器，村仓是 `RegionStorage` 视图）。窗口入 `UIModalStack.Layer.CONTAINER`
  （同类单例，开新容器替换旧绑定）；ESC 与关窗钮都经栈退层，`close()` 解绑容器。
- 接管边界：InventoryService 订阅 EventBus.user_control_started/ended，装备槽聚合写入接管实体（含
  `equip_attack_mult/equip_speed_mult` 乘子——经 `weapon_mount.effective_damage()` 出口生效），
  记录 User Control 前武器状态、脱离恢复。
- 存档：`world_state` 表 module_name="inventory"（背包/装备/hotbar 指派/选中格），
  game_saving/game_loaded 信号直写；实体侧个体 loadout 走 extra_data（save_handler）。

---

## 依赖

- `modules/items/`（L1 物品域：ItemContainer/ItemTransfer/ItemDB——本模块零物品定义职责）。
- `modules/ui_global/`（手绘控件族 SketchPanel / SketchButton / SketchSeparator、StickTokens 字号与色板、
  UIModalStack）；`modules/stick_rig/`（立绘骨架，经 `StickRigAPI`）。
- `core/autoload/event_bus.gd`（接管/存档信号）；图标 `assets/icons/`。
- 被依赖：`modules/world/`（SystemSetup 装配服务与四块 UI；GameRoot 滚轮/数字键转发）、
  `modules/units/`（尸体遗物容器经 ItemsAPI 映射生成、翻包交互）。

---

## 扩展指引

- 加新物品：在 `modules/items/core/item_db.gd` 注册一条 def（excel 管线支持类型化导出后迁 .tres，查表入口不变）。
- 加装备/消耗品效果：聚合写入在 inventory_service.gd `_apply_equipment_to_entity`，消耗品分派在 `_on_item_used`。
- 新库存场景（工坊仓库/商店货柜等）：直接实例化 items 域 `ItemContainer` +
  `ContainerScreen.open_with(external, title)`，零新概念。
- 建筑交互菜单：给 `_open_building_menu` 的 actions 数组注册新动作（数据驱动，框架零改动）。
