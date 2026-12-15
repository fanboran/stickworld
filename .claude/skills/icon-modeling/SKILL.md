---
name: icon-modeling
description: 可选/低频：从零设计/重做 Q 版三渲二图标（Blender → cel 合成）的设计语言与工位流程——可识别性、材质色、不穿模、64px 自检、批量交付。需要精确 3D 物件、AI 出图不可用、补旧母题，或创始人明确要求用 Blender 重做图标时使用；图标主线为 AI 生图。
---

# 图标建模（从零 Q 版三渲二）

> **定位**：可选/低频的 Blender 三渲二建模工作流；图标主线是 AI 生图（[概念设计工作流](../../../docs/技术/教程/概念设计工作流.md)）。模块入口、目录与完整命令见 [tools/optional/icon_modeling/README.md](../../../tools/optional/icon_modeling/README.md)。

## 开工前（按顺序）

1. 完整 Read `docs/技术/教程/图标建模设计语言.md`——形体、色带、管线、批量流程与自检的唯一真相源；不要只凭本页摘要开工。
2. 在独立 worktree 开 `agent/icons-*` 分支（工位示例：`.temp/icons-fresh`），准备 `refs/` 白名单与 `BRIEF.md`；不要在主工作区改。
3. 如果创始人说“不要锚在旧版上”：不打开旧版 PNG，不读旧 build 函数，不打开取舍页/`temp/icon_pick.json`；只看 `refs/` 白名单与上一批已通过的新成品。

## 铁律（摘要）

- **64px 先读得出**：经典轮廓、材质色、关键部件是语义；新意只放细节/姿态/第二色。
- **不穿模、不悬空**：相接贴合；256 看接缝，64 看读法；20px 看不见的碎件不摆。
- **Q 版**：主体 40~60%，3~5 个饱满体块，大倒角，一枚一个主色+一个点缀色；窄缝 ≥0.11 或不留。
- **材质色**：木=暖木（pid 3/8）、铁=1/2/7、布=3/6、玻璃=6/9、金=8、红=4、叶绿=5、蓝=9。
- **从零不是从旧版改**：旧版只保留语义，不保留构图、配色、摆法。

## 管线

- 从零批次：`tools/optional/icon_modeling/fresh/`——`motifs_fresh.py`（只放 helper 与新母题，不继承旧 build 函数）→ `gen_fresh.py`（Blender 渲染）→ `compose_fresh.py`（cel 合成三档 + 网格图）。
- 补库/改单枚：`tools/optional/icon_modeling/motifs.py` → `gen_motifs.py` → `compose_icon_small_ui.py`。
- 渲染命令、相机约定、helper 与产物路径见设计语言文档 §三。

## 交付

- 64/128/256 三档覆盖到 `stick-world/assets/icons/`（不动 `.import`）。
- 拼 256 与 64 实际大小的预览图；给创始人看样片/全量图，附完整绝对路径。
- 在 `agent/icons-*` 分支中文提交；不 push；不动 `docs/` 与其他分支。
- 报告：每枚“画的是什么”、预览路径、成品目录、仍不满意的枚与具体原因。

## 自检

- [ ] 64px 不看标签能认出
- [ ] 材质色对
- [ ] 关键部件在
- [ ] 没有悬空/穿模；256 接缝干净
- [ ] 主体 40~60%；没有 20px 碎件
- [ ] 不是旧版构图/配色复刻
