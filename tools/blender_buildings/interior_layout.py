# -*- coding: utf-8 -*-
"""interior_layout.py —— 室内布局展开、校验与平面图（纯 Python，无 Blender 依赖）。

做什么
------
把 `stick-world/config/buildings/interiors/<template>.json`（房间/楼梯/门/窗/烟道/家具）
按 `furniture.json` 展开到细格（1 格 = 0.42 m = 32 px），跑设计文档
`docs/技术/架构/建筑管线/建筑室内布局与交互.md` §9.2 的十条校验，并出俯视平面图 PNG：

  连通 / 门净空 / 楼梯 / 重叠越房 / 支撑 / 烟道 / 窗带 / 交互可达 / 层高 / 锚点

坐标约定（模板与校验共用）
--------------------------
* x 从建筑左缘起算 0..width-1；y 从**后墙内侧**起算 0..depth-1（y=depth-1 贴前墙）。
* 房间 rect = [x, y, w, h]，每层房间矩形必须铺满整层（矩形之间的边即内墙）。
* 家具 cell = 旋转后 footprint 的左上角；rot 0 朝 +y（前墙），90 朝 +x，180 朝 -y，270 朝 -x。
* 门 cell 是门内侧那格；`to` 为 "street" 或相邻房间 id。宽门用 `span`（N 格，向右展开）。
* 楼梯 rect 在 from 层是梯段（不可走），在 to 层是楼板洞口（仅朝后的 landing 行可走）；
  梯口 = rect 前侧（y+h）那一行，必须留空可走。

尺寸来源
--------
模板不发明尺寸：`base_def` × `base_width` 从 `TIER_ROWS`（= `buildings.py` 各 `*_TIERS` 的
镜像快照）取进深/墙厚/层高，`depth_cells = floor((D - 2*wt) / 32)`。快照与
`buildings.py` 的一致性由 `tests/test_interior_layout.py` 用 AST 逐值比对（本文件不 import
buildings.py——它依赖 bpy，纯 Python 工具不能拉起 Blender）。

跑法::

    python tools/blender_buildings/interior_layout.py                 # 全部模板：校验 + 出图
    python tools/blender_buildings/interior_layout.py town_hall       # 单个
    python tools/blender_buildings/interior_layout.py --no-block      # 只跑室内规则（不查外立面块）
    python tools/blender_buildings/interior_layout.py --sheet         # 额外出 6 宫格联系表

退出码：0 = 全绿；1 = 有校验失败（逐条打印「模板 id + 规则名 + 格坐标 + 原因」）。
"""

from __future__ import annotations

import json
import math
import os
import sys
from dataclasses import dataclass, field
from typing import Dict, Iterable, List, Optional, Sequence, Tuple

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, "..", ".."))
CONFIG_DIR = os.path.join(REPO, "stick-world", "config", "buildings")
FURNITURE_PATH = os.path.join(CONFIG_DIR, "furniture.json")
TEMPLATE_DIR = os.path.join(CONFIG_DIR, "interiors")
OUT_DIR = os.path.join(REPO, "stick-world", "temp", "interior_plans")

CELL = 32.0          # 1 格 = 32 px = 0.42 m（PlacementGrid.CELL_SIZE / buildings.CELL）
BEAM_PX = 24.0       # 楼板/梁占高（层高校验：家具顶面 ≤ 层高 − 梁高）
DOOR_CLEAR = 2       # 门内外各 2 格净空（§9.2）
WINDOW_SILL = 69.0   # 默认窗台高（§0.3 窗台 69 / 窗顶 169）
DOOR_WALL_SIDES = ("front", "back", "left", "right")

#: `buildings.py` 各 `*_TIERS` 的镜像快照（只取室内口径要用的列）。
#: 一致性由 test_interior_layout.test_tier_snapshot_matches_buildings 用 AST 逐值比对。
TIER_ROWS = {
    "house": {12: {"depth_px": 200.0, "wall_thickness": 20.0, "floor_heights_px": [208.0]}},
    "tavern": {12: {"depth_px": 208.0, "wall_thickness": 20.0,
                    "floor_heights_px": [229.0, 229.0]}},
    "smithy1": {8: {"depth_px": 176.0, "wall_thickness": 16.0,
                    "floor_heights_px": [205.0]}},
    "bakery": {12: {"depth_px": 196.0, "wall_thickness": 20.0,
                    "floor_heights_px": [221.0]}},
    "warehouse": {12: {"depth_px": 204.0, "wall_thickness": 22.0,
                       "floor_heights_px": [230.0]}},
    "town_hall": {12: {"depth_px": 208.0, "wall_thickness": 22.0,
                       "floor_heights_px": [260.0, 260.0]}},
}

CATEGORIES = {"structure", "furniture", "station", "wall", "decor", "container"}
ANCHORS = {"floor_center", "wall", "ceiling"}
ROOM_TYPES = {"hall", "bedroom", "workshop", "storage", "kitchen", "corridor",
              "stair", "office", "archive", "shop"}
ROTATIONS = {0, 90, 180, 270}
HEIGHT_CLASSES = {"low", "mid", "tall", "ceiling"}

#: 各规则名（打印用；与设计文档 §9.2 表一一对应）
RULES = ("tier", "room", "overlap", "door", "stair", "connect", "support",
         "flue", "window", "interact", "height", "anchor", "exterior", "catalog")


# ================================================================ 数据结构

@dataclass
class Issue:
    """一条校验失败：模板 id + 规则名 + 格坐标 + 原因。"""
    template: str
    rule: str
    floor: Optional[int]
    cell: Optional[Tuple[int, int]]
    cause: str

    def __str__(self) -> str:
        loc = []
        if self.floor is not None:
            loc.append("floor=%s" % self.floor)
        if self.cell is not None:
            loc.append("cell=(%d,%d)" % (self.cell[0], self.cell[1]))
        head = "[%s] %s" % (self.template, self.rule)
        if loc:
            head += " " + " ".join(loc)
        return "%s: %s" % (head, self.cause)


@dataclass
class Placement:
    """一件已落位的家具/设施。w/h 是旋转后的占格。"""
    item_id: str
    role: str
    room: str
    floor: int
    x: int
    y: int
    w: int
    h: int
    rot: int
    source: str = "required"
    item: dict = field(default_factory=dict, repr=False)

    @property
    def cells(self) -> List[Tuple[int, int]]:
        return [(self.x + i, self.y + j) for i in range(self.w) for j in range(self.h)]

    @property
    def rect(self) -> Tuple[int, int, int, int]:
        return (self.x, self.y, self.w, self.h)

    @property
    def layer(self) -> str:
        anchor = self.item.get("anchor", "floor_center")
        return "wall" if anchor == "wall" else ("ceiling" if anchor == "ceiling" else "floor")

    @property
    def blocks_walk(self) -> bool:
        return bool(self.item.get("blocks_walk", True))

    @property
    def height_px(self) -> float:
        return float(self.item.get("height_px", 0.0))

    @property
    def tags(self) -> List[str]:
        return list(self.item.get("tags") or [])


@dataclass
class Layout:
    template: dict
    furniture: Dict[str, dict]
    width: int
    depth: int
    floors: int
    floor_heights_px: List[float]
    rooms: List[dict] = field(default_factory=list)
    placements: List[Placement] = field(default_factory=list)
    expansion: List[Issue] = field(default_factory=list)

    def room_at(self, floor: int, x: int, y: int) -> Optional[dict]:
        for r in self.rooms:
            if r["floor"] != floor:
                continue
            rx, ry, rw, rh = r["rect"]
            if rx <= x < rx + rw and ry <= y < ry + rh:
                return r
        return None

    def room_by_id(self, floor: int, rid: str) -> Optional[dict]:
        for r in self.rooms:
            if r["floor"] == floor and r["id"] == rid:
                return r
        return None


# ================================================================ 目录加载

def _require(cond: bool, msg: str) -> None:
    if not cond:
        raise ValueError(msg)


def load_furniture(path: str = FURNITURE_PATH) -> Dict[str, dict]:
    """读家具目录并做目录级校验（字段齐全、取值合法、height_class 与 height_px 一致）。"""
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    items = data.get("items")
    _require(isinstance(items, list) and items, "%s 缺 items 数组" % path)
    out: Dict[str, dict] = {}
    required_keys = ("id", "name", "category", "footprint", "height_class", "height_px",
                     "anchor", "rotatable", "wall_required", "floor_required",
                     "blocks_walk", "heavy", "clearance", "interaction", "tags",
                     "capacity", "light", "fire_risk", "variants")
    for it in items:
        for key in required_keys:
            _require(key in it, "%s 条目 %r 缺字段 %s" % (path, it.get("id"), key))
        iid = it["id"]
        _require(iid not in out, "%s 家具 id 重复：%s" % (path, iid))
        _require(it["category"] in CATEGORIES, "%s %s category 非法：%r"
                 % (path, iid, it["category"]))
        _require(it["anchor"] in ANCHORS, "%s %s anchor 非法：%r"
                 % (path, iid, it["anchor"]))
        _require(it["height_class"] in HEIGHT_CLASSES, "%s %s height_class 非法：%r"
                 % (path, iid, it["height_class"]))
        fp = it["footprint"]
        _require(isinstance(fp, list) and len(fp) == 2 and int(fp[0]) >= 1 and int(fp[1]) >= 1,
                 "%s %s footprint 非法：%r" % (path, iid, fp))
        cl = it["clearance"] or {}
        for key in ("front", "sides", "back"):
            _require(int(cl.get(key, 0)) >= 0, "%s %s clearance.%s 为负" % (path, iid, key))
        hp = float(it["height_px"])
        cls = it["height_class"]
        if cls == "low":
            _require(hp < 77.0, "%s %s height_class=low 但 height_px=%.0f 越带" % (path, iid, hp))
        elif cls == "mid":
            _require(77.0 <= hp < 190.0, "%s %s height_class=mid 但 height_px=%.0f 越带"
                     % (path, iid, hp))
        elif cls == "tall":
            _require(hp >= 190.0, "%s %s height_class=tall 但 height_px=%.0f 越带"
                     % (path, iid, hp))
        else:  # ceiling
            _require(hp == 0.0, "%s %s ceiling 件 height_px 必须为 0（吊挂高度另计）"
                     % (path, iid))
        if it["anchor"] in ("wall", "ceiling"):
            _require(not it["blocks_walk"], "%s %s 墙挂/吊挂件不能 blocks_walk" % (path, iid))
        _require(int(it["fire_risk"]) >= 0, "%s %s fire_risk 为负" % (path, iid))
        out[iid] = it
    return out


def load_template(name_or_path: str) -> dict:
    """按 id 或路径读室内模板。"""
    path = name_or_path
    if not os.path.isfile(path):
        path = os.path.join(TEMPLATE_DIR, name_or_path + ".json")
    _require(os.path.isfile(path), "室内模板不存在：%s" % name_or_path)
    with open(path, "r", encoding="utf-8") as f:
        t = json.load(f)
    for key in ("id", "base_def", "base_width", "grid_cells", "floors",
                "floor_heights_px", "rooms", "stairs", "doors", "windows",
                "flues", "required", "optional"):
        _require(key in t, "%s 缺字段 %s" % (path, key))
    return t


def list_templates(directory: str = TEMPLATE_DIR) -> List[str]:
    if not os.path.isdir(directory):
        return []
    return sorted(f[:-5] for f in os.listdir(directory) if f.endswith(".json"))


def tier_dims(base_def: str, base_width: int) -> dict:
    """从 TIER_ROWS 取一栋基准档的室内尺寸（宽/进深/层高/开间）。"""
    rows = TIER_ROWS.get(base_def)
    _require(rows is not None, "TIER_ROWS 无 base_def=%r" % base_def)
    row = rows.get(int(base_width))
    _require(row is not None, "TIER_ROWS[%r] 无 %d 格档" % (base_def, base_width))
    width = int(base_width)
    net = float(row["depth_px"]) - 2.0 * float(row["wall_thickness"])
    depth = int(math.floor(net / CELL))
    _require(depth >= 1, "%s w%d 净进深 %.0f px 不足 1 格" % (base_def, width, net))
    return {
        "width": width,
        "depth": depth,
        "depth_px": float(row["depth_px"]),
        "net_depth_px": net,
        "floor_heights_px": [float(h) for h in row["floor_heights_px"]],
        "floors": len(row["floor_heights_px"]),
        "bays": max(2, int(round(width / 4.0))),
    }


def default_block(template_id: str) -> Optional[dict]:
    """从 archetypes.json 的 `interior_defaults` 取该模板的外立面契约块。

    `gridspec.py` 是纯 Python，可直接 import；读不到（如测试隔离环境）返回 None。
    """
    try:
        import gridspec as G
    except Exception:
        return None
    try:
        data = G.load()
    except Exception:
        return None
    return (data.get("interior_defaults") or {}).get(template_id)


# ================================================================ 展开

def _rot_size(fp: Sequence[int], rot: int) -> Tuple[int, int]:
    w, d = int(fp[0]), int(fp[1])
    return (d, w) if rot in (90, 270) else (w, d)


def _front_dir(rot: int) -> Tuple[int, int]:
    return {0: (0, 1), 90: (1, 0), 180: (0, -1), 270: (-1, 0)}[rot]


def _placements_from(layout: Layout, entries: List[dict], source: str) -> None:
    t = layout.template
    for ent in entries:
        eid = ent.get("id")
        room_id = ent.get("room")
        floor = ent.get("floor")
        if floor is None:
            # 没写 floor 时从房间 id 推断（同名房间跨层时要求显式写 floor）
            floors = sorted({int(r["floor"]) for r in layout.rooms
                             if r["id"] == room_id})
            floor = floors[0] if len(floors) == 1 else 0
        floor = int(floor)
        cell = ent.get("cell")
        item = layout.furniture.get(eid)
        if item is None:
            layout.expansion.append(Issue(t["id"], "catalog", floor, tuple(cell or (0, 0)),
                                          "家具目录里没有 id=%r" % eid))
            continue
        if not (isinstance(cell, list) and len(cell) == 2):
            layout.expansion.append(Issue(t["id"], "room", floor, None,
                                          "摆放 %s 缺 cell=[x,y]" % eid))
            continue
        rot = int(ent.get("rot", 0))
        if rot not in ROTATIONS:
            layout.expansion.append(Issue(t["id"], "room", floor, tuple(cell),
                                          "%s 的 rot=%d 非法（只允许 0/90/180/270）" % (eid, rot)))
            rot = 0
        w, h = _rot_size(item["footprint"], rot)
        layout.placements.append(Placement(
            item_id=eid, role=str(ent.get("role", "")), room=str(room_id or ""),
            floor=floor, x=int(cell[0]), y=int(cell[1]), w=w, h=h, rot=rot,
            source=source, item=item))


def expand(template: dict, furniture: Dict[str, dict]) -> Layout:
    """模板 → 可校验布局（不抛异常，越界/未知件都记进 `layout.expansion`）。"""
    tid = template["id"]
    dims = tier_dims(template["base_def"], int(template["base_width"]))
    layout = Layout(template=template, furniture=furniture, width=dims["width"],
                    depth=dims["depth"], floors=int(template["floors"]),
                    floor_heights_px=[float(h) for h in template["floor_heights_px"]])
    # ---- 模板头与 tier 快照对账
    if list(template["grid_cells"]) != [dims["width"], dims["depth"]]:
        layout.expansion.append(Issue(
            tid, "tier", None, None,
            "grid_cells=%r 与 tier 推导 [%d,%d] 不一致（%s w%d：D=%.0f wt=%.0f）"
            % (list(template["grid_cells"]), dims["width"], dims["depth"],
               template["base_def"], dims["width"], dims["depth_px"],
               TIER_ROWS[template["base_def"]][dims["width"]]["wall_thickness"])))
    if len(layout.floor_heights_px) != layout.floors:
        layout.expansion.append(Issue(
            tid, "tier", None, None,
            "floor_heights_px 有 %d 项，floors=%d" % (len(layout.floor_heights_px), layout.floors)))
    if layout.floors != dims["floors"]:
        layout.expansion.append(Issue(
            tid, "tier", None, None,
            "floors=%d 与 tier 层高表 %d 层不一致" % (layout.floors, dims["floors"])))
    if [float(h) for h in template["floor_heights_px"]] != dims["floor_heights_px"]:
        layout.expansion.append(Issue(
            tid, "tier", None, None,
            "floor_heights_px=%r 与 tier %r 不一致"
            % (list(template["floor_heights_px"]), dims["floor_heights_px"])))
    # ---- 房间
    for r in template["rooms"]:
        rect = r.get("rect")
        if not (isinstance(rect, list) and len(rect) == 4):
            layout.expansion.append(Issue(tid, "room", r.get("floor"), None,
                                          "房间 %r 缺 rect=[x,y,w,h]" % r.get("id")))
            continue
        x, y, w, h = (int(v) for v in rect)
        floor = int(r.get("floor", 0))
        if w <= 0 or h <= 0:
            layout.expansion.append(Issue(tid, "room", floor, (x, y),
                                          "房间 %s 尺寸非正 %r" % (r.get("id"), rect)))
            continue
        if x < 0 or y < 0 or x + w > layout.width or y + h > layout.depth:
            layout.expansion.append(Issue(tid, "room", floor, (x, y),
                                          "房间 %s 越出 %dx%d 网格" % (r.get("id"), layout.width,
                                                                     layout.depth)))
            continue
        if not 0 <= floor < layout.floors:
            layout.expansion.append(Issue(tid, "room", floor, (x, y),
                                          "房间 %s 楼层非法" % r.get("id")))
            continue
        rtype = r.get("type", "")
        if rtype not in ROOM_TYPES:
            layout.expansion.append(Issue(tid, "room", floor, (x, y),
                                          "房间 %s type 非法：%r" % (r.get("id"), rtype)))
        layout.rooms.append(dict(r, floor=floor, rect=[x, y, w, h]))
    # ---- 家具
    _placements_from(layout, template["required"], "required")
    _placements_from(layout, template["optional"], "optional")
    return layout


# ================================================================ 布局查询辅助

def _room_cells(layout: Layout, room: dict) -> List[Tuple[int, int]]:
    x, y, w, h = room["rect"]
    return [(x + i, y + j) for i in range(w) for j in range(h)]


def _blocked_map(layout: Layout) -> Dict[Tuple[int, int, int], Placement]:
    """(floor,x,y) → 占格且挡路的摆放。"""
    out: Dict[Tuple[int, int, int], Placement] = {}
    for p in layout.placements:
        if not p.blocks_walk:
            continue
        for (x, y) in p.cells:
            out[(p.floor, x, y)] = p
    return out


def _door_cells(layout: Layout, floor: int) -> Dict[Tuple[int, int], dict]:
    out = {}
    for d in layout.template["doors"]:
        if int(d.get("floor", 0)) != floor:
            continue
        cell = d.get("cell") or []
        if len(cell) != 2:
            continue
        for k in range(int(d.get("span", 1))):
            out[(int(cell[0]) + k, int(cell[1]))] = d
    return out


def _stair_rects(layout: Layout, floor: int, side: str) -> List[dict]:
    out = []
    for s in layout.template["stairs"]:
        f = int(s.get("from", s.get("from_floor", 0)))
        t = int(s.get("to", s.get("to_floor", f + 1)))
        if (side == "from" and f == floor) or (side == "to" and t == floor):
            out.append(dict(s, _from=f, _to=t))
    return out


def _stair_blocked(layout: Layout) -> set:
    """楼梯在 from 层整段不可走、在 to 层除 landing 行外不可走。"""
    blocked = set()
    for s in layout.template["stairs"]:
        f = int(s.get("from", s.get("from_floor", 0)))
        t = int(s.get("to", s.get("to_floor", f + 1)))
        x, y, w, h = (int(v) for v in s["rect"])
        for i in range(w):
            for j in range(h):
                blocked.add((f, x + i, y + j))
                if j != 0:   # to 层只有朝后的 landing 行可走
                    blocked.add((t, x + i, y + j))
    return blocked


def _walkable(layout: Layout, floor: int, x: int, y: int,
              blocked: Dict, stairs: set) -> bool:
    if not (0 <= x < layout.width and 0 <= y < layout.depth):
        return False
    if layout.room_at(floor, x, y) is None:
        return False
    if (floor, x, y) in stairs:
        return False
    return (floor, x, y) not in blocked


def _neighbors(x: int, y: int) -> Iterable[Tuple[int, int]]:
    return ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1))


def _door_edge(layout: Layout, floor: int, a: Tuple[int, int], b: Tuple[int, int]) -> bool:
    """a/b 是否被一扇内门连通（跨房间）。"""
    ra = layout.room_at(floor, *a)
    rb = layout.room_at(floor, *b)
    if ra is None or rb is None:
        return False
    doors = _door_cells(layout, floor)
    for cell, d in doors.items():
        target = str(d.get("to", ""))
        if target in ("street", "", None):
            continue
        if cell == a and rb["id"] == target:
            return True
        if cell == b and ra["id"] == target:
            return True
    return False


def _reachable_sets(layout: Layout, blocked: Dict, stairs: set) -> Dict[int, set]:
    """逐层可达集（从外门/楼梯 landing 出发；跨房间只经内门）。"""
    reach: Dict[int, set] = {f: set() for f in range(layout.floors)}
    stairs_by_to: Dict[int, List[dict]] = {}
    for s in layout.template["stairs"]:
        f = int(s.get("from", s.get("from_floor", 0)))
        t = int(s.get("to", s.get("to_floor", f + 1)))
        stairs_by_to.setdefault(t, []).append(dict(s, _from=f, _to=t))

    def flood(floor: int, seeds: Iterable[Tuple[int, int]]) -> set:
        seen = set()
        stack = [c for c in seeds if _walkable(layout, floor, c[0], c[1], blocked, stairs)]
        while stack:
            cell = stack.pop()
            if cell in seen:
                continue
            seen.add(cell)
            for n in _neighbors(*cell):
                if n in seen:
                    continue
                if not _walkable(layout, floor, n[0], n[1], blocked, stairs):
                    continue
                if layout.room_at(floor, *n)["id"] != layout.room_at(floor, *cell)["id"]:
                    if not _door_edge(layout, floor, cell, n):
                        continue
                stack.append(n)
        return seen

    for floor in range(layout.floors):
        seeds = []
        for cell in _door_cells(layout, floor):
            d = _door_cells(layout, floor)[cell]
            if str(d.get("to", "")) == "street":
                seeds.append(cell)
        for s in stairs_by_to.get(floor, []):
            if s["_from"] in reach and reach[s["_from"]]:
                x, y, w, h = (int(v) for v in s["rect"])
                for i in range(w):
                    seeds.append((x + i, y))          # landing 行
        reach[floor] = flood(floor, seeds)
    return reach


# ================================================================ 校验

def _issue(layout: Layout, rule: str, floor: Optional[int],
           cell: Optional[Tuple[int, int]], cause: str) -> Issue:
    return Issue(layout.template["id"], rule, floor, cell, cause)


def _check_rooms(layout: Layout, issues: List[Issue]) -> None:
    """房间矩形铺满整层、互不重叠。"""
    for floor in range(layout.floors):
        cover: Dict[Tuple[int, int], str] = {}
        for r in [r for r in layout.rooms if r["floor"] == floor]:
            for cell in _room_cells(layout, r):
                if cell in cover:
                    issues.append(_issue(layout, "room", floor, cell,
                                         "房间 %s 与 %s 重叠" % (r["id"], cover[cell])))
                cover[cell] = r["id"]
        missing = [(x, y) for y in range(layout.depth) for x in range(layout.width)
                   if (x, y) not in cover]
        if missing:
            issues.append(_issue(layout, "room", floor, missing[0],
                                 "第 %d 层有 %d 格不属于任何房间（房间未铺满）"
                                 % (floor, len(missing))))


def _check_overlap(layout: Layout, issues: List[Issue]) -> None:
    for p in layout.placements:
        for (x, y) in p.cells:
            if not (0 <= x < layout.width and 0 <= y < layout.depth):
                issues.append(_issue(layout, "overlap", p.floor, (x, y),
                                     "%s 越出网格" % p.item_id))
                continue
            room = layout.room_at(p.floor, x, y)
            if room is None:
                issues.append(_issue(layout, "overlap", p.floor, (x, y),
                                     "%s 不落在任何房间" % p.item_id))
            elif room["id"] != p.room:
                issues.append(_issue(layout, "overlap", p.floor, (x, y),
                                     "%s 声明在房间 %s，实际落在 %s"
                                     % (p.item_id, p.room, room["id"])))
        if p.item.get("wall_required"):
            if not _touches_wall(layout, p):
                issues.append(_issue(layout, "overlap", p.floor, (p.x, p.y),
                                     "%s 要求贴墙，但四侧都不靠墙" % p.item_id))
    # 同层同层面重叠（floor/wall/ceiling 各自成层；不同层允许叠，如壁灯挂在柜子上方）
    for i, a in enumerate(layout.placements):
        for b in layout.placements[i + 1:]:
            if a.floor != b.floor or a.layer != b.layer:
                continue
            hit = set(a.cells) & set(b.cells)
            if hit:
                cell = sorted(hit)[0]
                issues.append(_issue(layout, "overlap", a.floor, cell,
                                     "%s 与 %s 占同一格" % (a.item_id, b.item_id)))


def _touches_wall(layout: Layout, p: Placement) -> bool:
    for (x, y) in p.cells:
        if x == 0 or y == 0 or x == layout.width - 1 or y == layout.depth - 1:
            return True
    # 内墙（房间边界）也算墙：四邻里有不属于本房间的格子
    for (x, y) in p.cells:
        for nx, ny in _neighbors(x, y):
            r = layout.room_at(p.floor, nx, ny)
            if r is None or r["id"] != p.room:
                return True
    return False


def _clear_line(layout: Layout, issues: List[Issue], floor: int, start: Tuple[int, int],
                direction: Tuple[int, int], room_id: str, steps: int,
                blocked: Dict, stairs: set, door_cell: Tuple[int, int]) -> None:
    """从 start 沿 direction 走 steps 格（越出 room_id 即停），被挡路家具占住就报。"""
    cx, cy = start
    for k in range(1, steps + 1):
        cx += direction[0]
        cy += direction[1]
        r = layout.room_at(floor, cx, cy)
        if r is None or r["id"] != room_id:
            return
        if (floor, cx, cy) in stairs:
            return
        if (floor, cx, cy) in blocked:
            issues.append(_issue(
                layout, "door", floor, (cx, cy),
                "门净空第 %d 格被 %s 占住（门格 (%d,%d)）"
                % (k, blocked[(floor, cx, cy)].item_id, door_cell[0], door_cell[1])))
            return


def _check_doors(layout: Layout, issues: List[Issue], blocked: Dict, stairs: set) -> None:
    for floor in range(layout.floors):
        for (x, y), d in _door_cells(layout, floor).items():
            cell = (x, y)
            room = layout.room_at(floor, x, y)
            if room is None:
                issues.append(_issue(layout, "door", floor, cell, "门不在任何房间内"))
                continue
            if (floor, x, y) in stairs:
                issues.append(_issue(layout, "door", floor, cell, "门压在楼梯洞口/梯段上"))
            if (floor, x, y) in blocked:
                issues.append(_issue(layout, "door", floor, cell,
                                     "门格被 %s 挡住" % blocked[(floor, x, y)].item_id))
            target = str(d.get("to", ""))
            if target == "street":
                # 外门必须在边界上，净空朝室内
                if y == layout.depth - 1:
                    inward = (0, -1)
                elif y == 0:
                    inward = (0, 1)
                elif x == 0:
                    inward = (1, 0)
                elif x == layout.width - 1:
                    inward = (-1, 0)
                else:
                    issues.append(_issue(layout, "door", floor, cell,
                                         "外门不在外墙边界上"))
                    continue
                _clear_line(layout, issues, floor, cell, inward, room["id"],
                            DOOR_CLEAR, blocked, stairs, cell)
                continue
            # 内门：找到 to 房间的相邻格，两侧各查 2 格
            if layout.room_by_id(floor, target) is None:
                issues.append(_issue(layout, "door", floor, cell,
                                     "门指向的房间 %r 不存在" % target))
                continue
            target_cells = [c for c in _neighbors(x, y)
                            if layout.room_at(floor, *c) is not None
                            and layout.room_at(floor, *c)["id"] == target]
            if not target_cells:
                issues.append(_issue(layout, "door", floor, cell,
                                     "门与目标房间 %r 不相邻" % target))
                continue
            tx, ty = target_cells[0]
            outward = (tx - x, ty - y)
            _clear_line(layout, issues, floor, cell, outward, target,
                        DOOR_CLEAR, blocked, stairs, cell)
            _clear_line(layout, issues, floor, cell, (-outward[0], -outward[1]),
                        room["id"], DOOR_CLEAR, blocked, stairs, cell)


def _check_stairs(layout: Layout, issues: List[Issue], blocked: Dict,
                  reach: Dict[int, set]) -> None:
    if layout.floors > 1:
        for f in range(1, layout.floors):
            if not any(int(s.get("to", s.get("to_floor", -1))) == f
                       for s in layout.template["stairs"]):
                issues.append(_issue(layout, "stair", f, None,
                                     "第 %d 层没有到达的楼梯（多层必须每层可达）" % f))
    for s in layout.template["stairs"]:
        f = int(s.get("from", s.get("from_floor", 0)))
        t = int(s.get("to", s.get("to_floor", f + 1)))
        sid = str(s.get("id", "?"))
        rect = s.get("rect")
        if not (isinstance(rect, list) and len(rect) == 4):
            issues.append(_issue(layout, "stair", f, None, "楼梯 %s 缺 rect" % sid))
            continue
        x, y, w, h = (int(v) for v in rect)
        kind = str(s.get("kind", "straight"))
        if kind not in ("straight", "l_turn", "spiral"):
            issues.append(_issue(layout, "stair", f, (x, y),
                                 "楼梯 %s kind=%r 非法" % (sid, kind)))
        if y + h > layout.depth or x + w > layout.width or x < 0 or y < 0:
            issues.append(_issue(layout, "stair", f, (x, y), "楼梯 %s 越出网格" % sid))
            continue
        if h < 3 and kind == "straight":
            issues.append(_issue(layout, "stair", f, (x, y),
                                 "直跑楼梯 %s 进深 %d 格 < 3" % (sid, h)))
        if kind == "l_turn" and (w < 2 or h < 3):
            issues.append(_issue(layout, "stair", f, (x, y),
                                 "L 形楼梯 %s 需 ≥2×3 格" % sid))
        if kind == "spiral" and (w < 2 or h < 2):
            issues.append(_issue(layout, "stair", f, (x, y),
                                 "螺旋楼梯 %s 需 ≥2×2 格" % sid))
        # 梯间必须是 type=stair 的房间，且不摆挡路家具
        for floor in (f, t):
            bad_rooms = set()
            for i in range(w):
                for j in range(h):
                    room = layout.room_at(floor, x + i, y + j)
                    if room is None:
                        issues.append(_issue(layout, "stair", floor, (x + i, y + j),
                                             "楼梯 %s 不落在任何房间" % sid))
                    elif room.get("type") != "stair" and room["id"] not in bad_rooms:
                        bad_rooms.add(room["id"])
                        issues.append(_issue(layout, "stair", floor, (x + i, y + j),
                                             "楼梯 %s 落在房间 %s（type=%s），梯间须为 stair"
                                             % (sid, room["id"], room.get("type"))))
            for p in layout.placements:
                if p.floor != floor or not p.blocks_walk:
                    continue
                room = layout.room_at(floor, p.x, p.y)
                if room is not None and room.get("type") == "stair":
                    issues.append(_issue(layout, "stair", floor, (p.x, p.y),
                                         "梯间内摆了 %s（楼梯间不摆家具）" % p.item_id))
        # 梯口（前侧一行）必须存在、同房间、可走、无家具
        foot_row = y + h
        for i in range(w):
            cell = (x + i, foot_row)
            if foot_row >= layout.depth:
                issues.append(_issue(layout, "stair", f, cell,
                                     "楼梯 %s 前方没有梯口（贴前墙）" % sid))
                continue
            room = layout.room_at(f, *cell)
            if room is None or room.get("type") != "stair":
                issues.append(_issue(layout, "stair", f, cell,
                                     "楼梯 %s 的梯口不在梯间" % sid))
            if not _walkable(layout, f, cell[0], cell[1], blocked, _stair_blocked(layout)):
                issues.append(_issue(layout, "stair", f, cell, "楼梯 %s 的梯口不可走" % sid))
            if f in reach and cell not in reach[f]:
                issues.append(_issue(layout, "stair", f, cell,
                                     "楼梯 %s 的梯口从入口不可达" % sid))
        # landing（to 层朝后一行）可走、连通、1 格净空
        stair_cells = _stair_blocked(layout)
        landing_cells = [(x + i, y) for i in range(w)]
        exits = []
        for cell in landing_cells:
            if not _walkable(layout, t, cell[0], cell[1], blocked, stair_cells):
                issues.append(_issue(layout, "stair", t, cell,
                                     "楼梯 %s 的 landing 不可走" % sid))
            # 必须能从 landing 走到洞口外的楼层（同房间、不在楼梯 rect 内）
            outside = [n for n in _neighbors(*cell)
                       if layout.room_at(t, *n) is not None
                       and layout.room_at(t, *n)["id"] ==
                       (layout.room_at(t, *cell) or {}).get("id")
                       and not (x <= n[0] < x + w and y <= n[1] < y + h)
                       and (t, n[0], n[1]) not in blocked]
            exits.extend(outside)
        if not exits:
            issues.append(_issue(layout, "stair", t, landing_cells[0],
                                 "楼梯 %s 的 landing 与楼层不连通" % sid))
        # 梯口/landing 周围 1 格净空（阻挡家具，只看梯间内）
        for floor, row in ((f, foot_row), (t, y)):
            for i in range(w):
                cx, cy = x + i, row
                if row >= layout.depth:
                    continue
                for nx, ny in [(cx, cy)] + list(_neighbors(cx, cy)):
                    r = layout.room_at(floor, nx, ny)
                    if r is None or r.get("type") != "stair":
                        continue
                    if (floor, nx, ny) in blocked:
                        issues.append(_issue(layout, "stair", floor, (nx, ny),
                                             "楼梯 %s 的梯口/平台 1 格净空被 %s 占住"
                                             % (sid, blocked[(floor, nx, ny)].item_id)))


def _check_connect(layout: Layout, issues: List[Issue], reach: Dict[int, set],
                   blocked: Dict, stairs: set) -> None:
    for floor in range(layout.floors):
        for r in [r for r in layout.rooms if r["floor"] == floor]:
            cells = _room_cells(layout, r)
            if not any(c in reach[floor] for c in cells):
                issues.append(_issue(layout, "connect", floor, r["rect"][:2],
                                     "房间 %s 从入口不可达" % r["id"]))
    for d in layout.template["doors"]:
        if str(d.get("to", "")) != "street":
            continue
        floor = int(d.get("floor", 0))
        cell = (int(d["cell"][0]), int(d["cell"][1]))
        if cell not in reach.get(floor, set()):
            issues.append(_issue(layout, "connect", floor, cell, "外门格不可达（自身不可走）"))


def _check_support(layout: Layout, issues: List[Issue]) -> None:
    for p in layout.placements:
        if not p.item.get("heavy"):
            continue
        if p.floor <= 0:
            continue
        room = layout.room_at(p.floor, p.x, p.y)
        tags = (room or {}).get("tags") or []
        if "reinforced" not in tags:
            issues.append(_issue(layout, "support", p.floor, (p.x, p.y),
                                 "重设施 %s 放在上层，房间 %s 未标 reinforced"
                                 % (p.item_id, (room or {}).get("id"))))


def _check_flue(layout: Layout, issues: List[Issue], block: Optional[dict]) -> None:
    flues = layout.template.get("flues") or []
    appliances = [p for p in layout.placements if "combustion" in p.tags]
    for p in appliances:
        served = [fl for fl in flues
                  if int(fl.get("floor", 0)) == p.floor
                  and (int(fl["cell"][0]), int(fl["cell"][1])) in p.cells]
        if not served:
            issues.append(_issue(layout, "flue", p.floor, (p.x, p.y),
                                 "燃烧设施 %s 没有落在 footprint 内的烟道格" % p.item_id))
        for fl in served:
            if str(fl.get("serves", "")) != p.item_id:
                issues.append(_issue(layout, "flue", p.floor,
                                     (int(fl["cell"][0]), int(fl["cell"][1])),
                                     "烟道 serves=%r 与炉具 %s 不符"
                                     % (fl.get("serves"), p.item_id)))
    for fl in flues:
        cell = (int(fl["cell"][0]), int(fl["cell"][1]))
        hits = [p for p in layout.placements
                if p.floor == int(fl.get("floor", 0)) and cell in p.cells
                and "combustion" in p.tags]
        if not hits:
            issues.append(_issue(layout, "flue", int(fl.get("floor", 0)), cell,
                                 "烟道格没有对应的燃烧设施（serves=%r）" % fl.get("serves")))
        if block is not None:
            bays = int(block.get("bays", 0)) or 1
            bay = int(cell[0] * bays / max(1, layout.width))
            match = [f for f in (block.get("flues") or []) if int(f.get("bay", -1)) == bay]
            if not match:
                issues.append(_issue(layout, "flue", int(fl.get("floor", 0)), cell,
                                     "烟道在外立面开间 %d 无对应 flues 条目" % bay))
            elif all("x_cells" in f for f in match):
                if not any(float(f["x_cells"]) >= cell[0]
                           and float(f["x_cells"]) < cell[0] + 1 for f in match):
                    issues.append(_issue(
                        layout, "flue", int(fl.get("floor", 0)), cell,
                        "烟道 x 与外立面 flues（%s）不对位"
                        % ", ".join("%.2f" % float(f["x_cells"]) for f in match)))


def _check_windows(layout: Layout, issues: List[Issue]) -> None:
    for win in layout.template["windows"]:
        floor = int(win.get("floor", 0))
        wall = str(win.get("wall", "front"))
        cells = win.get("cells") or []
        if wall not in DOOR_WALL_SIDES or len(cells) != 2:
            issues.append(_issue(layout, "window", floor, None,
                                 "窗声明非法：wall=%r cells=%r" % (wall, cells)))
            continue
        a, b = int(cells[0]), int(cells[1])
        if a > b:
            a, b = b, a
        lo, hi = max(0, a), min((layout.depth if wall in ("left", "right")
                                 else layout.width) - 1, b)
        if hi < lo:
            issues.append(_issue(layout, "window", floor, (a, 0), "窗超出网格"))
            continue
        sill = float(win.get("sill", WINDOW_SILL))
        for p in layout.placements:
            if p.floor != floor or not p.blocks_walk or p.height_px <= 0:
                continue
            if wall == "front":
                hit = any(y == layout.depth - 1 and lo <= x <= hi for (x, y) in p.cells)
            elif wall == "back":
                hit = any(y == 0 and lo <= x <= hi for (x, y) in p.cells)
            elif wall == "left":
                hit = any(x == 0 and lo <= y <= hi for (x, y) in p.cells)
            else:
                hit = any(x == layout.width - 1 and lo <= y <= hi for (x, y) in p.cells)
            if hit and p.height_px < sill:
                issues.append(_issue(layout, "window", floor, (p.x, p.y),
                                     "%s 在窗下但顶面 %.0f < 窗台 %.0f（窗外看不到）"
                                     % (p.item_id, p.height_px, sill)))


def _check_interact(layout: Layout, issues: List[Issue], blocked: Dict,
                    reach: Dict[int, set], stairs: set) -> None:
    for p in layout.placements:
        if not p.item.get("interaction"):
            continue
        cands = []
        if not p.blocks_walk:
            cands.extend(p.cells)
        cands.extend(_neighbors(p.x + p.w - 1, p.y + p.h - 1))
        for (x, y) in p.cells:
            cands.extend(_neighbors(x, y))
        ok = False
        for c in cands:
            if not _walkable(layout, p.floor, c[0], c[1], blocked, stairs):
                continue
            r = layout.room_at(p.floor, *c)
            if r is None:
                continue
            if c in reach.get(p.floor, set()) and (c in p.cells or r["id"] == p.room
                                                   or p.layer != "floor"):
                ok = True
                break
        if not ok:
            issues.append(_issue(layout, "interact", p.floor, (p.x, p.y),
                                 "%s 的交互点没有可达的相邻可走格" % p.item_id))


def _check_height(layout: Layout, issues: List[Issue]) -> None:
    for p in layout.placements:
        if p.height_px <= 0:
            continue
        fh = layout.floor_heights_px[p.floor] if p.floor < len(layout.floor_heights_px) else 0
        if fh <= 0:
            continue
        limit = fh - BEAM_PX
        if p.height_px > limit:
            issues.append(_issue(layout, "height", p.floor, (p.x, p.y),
                                 "%s 高 %.0f > 净高 %.0f（层高 %.0f − 梁 %.0f）"
                                 % (p.item_id, p.height_px, limit, fh, BEAM_PX)))


def _check_anchors(layout: Layout, issues: List[Issue], block: dict) -> None:
    anchors = block.get("anchors") or {}
    bays = int(block.get("bays", 0)) or 1
    for key, a in anchors.items():
        afloor = int(a.get("floor", 0))
        abay = int(a.get("bay", 0))
        acells = a.get("cells") or [0, 0, 1, 1]
        ax, ay, aw, ah = (int(v) for v in acells)
        if not (0 <= abay < bays):
            issues.append(_issue(layout, "anchor", afloor, (ax, ay),
                                 "锚点 %s 的开间 %d 越界（bays=%d）" % (key, abay, bays)))
            continue
        band0 = int(abay * layout.width / bays)
        band1 = int((abay + 1) * layout.width / bays)
        if ax < band0 or ax + aw > band1:
            issues.append(_issue(layout, "anchor", afloor, (ax, ay),
                                 "锚点 %s 的格 [%d,%d] 不在开间 %d 的列带 [%d,%d) 内"
                                 % (key, ax, ax + aw, abay, band0, band1)))
        matches = [p for p in layout.placements if p.role == key]
        if not matches:
            issues.append(_issue(layout, "anchor", afloor, (ax, ay),
                                 "模板里没有 role=%r 的设施" % key))
            continue
        for p in matches:
            if p.floor != afloor:
                issues.append(_issue(layout, "anchor", p.floor, (p.x, p.y),
                                     "锚点 %s 要求第 %d 层，%s 在第 %d 层"
                                     % (key, afloor, p.item_id, p.floor)))
            if not (p.x >= ax and p.y >= ay and p.x + p.w <= ax + aw
                    and p.y + p.h <= ay + ah):
                issues.append(_issue(layout, "anchor", p.floor, (p.x, p.y),
                                     "锚点 %s 要求落在 [%d,%d,%d,%d]，实际 [%d,%d,%d,%d]"
                                     % (key, ax, ay, aw, ah, p.x, p.y, p.w, p.h)))


def _check_block(layout: Layout, issues: List[Issue], block: Optional[dict]) -> None:
    if block is None:
        return
    tid = layout.template["id"]
    if block.get("template") and block["template"] != tid:
        issues.append(_issue(layout, "exterior", None, None,
                             "外立面块 template=%r 与模板 id 不符" % block["template"]))
    mode = str(block.get("mode", "none"))
    if mode not in ("cutaway", "enterable"):
        issues.append(_issue(layout, "exterior", None, None,
                             "interior.mode=%r：有室内模板的建筑不能是 none" % mode))
    dims = tier_dims(layout.template["base_def"], int(layout.template["base_width"]))
    if int(block.get("bays", dims["bays"])) != dims["bays"]:
        issues.append(_issue(layout, "exterior", None, None,
                             "外立面 bays=%d 与模板开间 %d 不符"
                             % (int(block["bays"]), dims["bays"])))
    if int(block.get("floors", layout.floors)) != layout.floors:
        issues.append(_issue(layout, "exterior", None, None,
                             "外立面 floors=%d 与模板 %d 不符"
                             % (int(block["floors"]), layout.floors)))
    heights = [float(h) for h in (block.get("floor_heights_px") or [])]
    if heights and heights != layout.floor_heights_px:
        issues.append(_issue(layout, "exterior", None, None,
                             "外立面 floor_heights_px=%r 与模板 %r 不符"
                             % (heights, layout.floor_heights_px)))
    if "depth_px" in block and float(block["depth_px"]) != dims["depth_px"]:
        issues.append(_issue(layout, "exterior", None, None,
                             "外立面 depth_px=%.0f 与 tier 进深 %.0f 不符"
                             % (float(block["depth_px"]), dims["depth_px"])))
    # 门格 → 开间
    door_bays = set(int(b) for b in (block.get("door_bays") or []))
    for d in layout.template["doors"]:
        if str(d.get("to", "")) != "street":
            continue
        cell = (int(d["cell"][0]), int(d["cell"][1]))
        bay = int(cell[0] * dims["bays"] / layout.width)
        if door_bays and bay not in door_bays:
            issues.append(_issue(layout, "exterior", int(d.get("floor", 0)), cell,
                                 "外门在开间 %d，外立面 door_bays=%r 未含"
                                 % (bay, sorted(door_bays))))
    # 窗格 → 开间
    wb = block.get("window_bays") or []
    for win in layout.template["windows"]:
        floor = int(win.get("floor", 0))
        if floor >= len(wb):
            continue
        bays = set(int(v) for v in wb[floor])
        a, b = sorted((int(win["cells"][0]), int(win["cells"][1])))
        for x in range(a, b + 1):
            bay = int(x * dims["bays"] / layout.width)
            if bay not in bays:
                issues.append(_issue(layout, "exterior", floor, (x, 0),
                                     "窗格在开间 %d，外立面第 %d 层 window_bays=%r 未含"
                                     % (bay, floor, sorted(bays))))
    # 楼梯核
    core = block.get("stair_core")
    stairs = layout.template["stairs"]
    if layout.floors >= 2 and not core:
        issues.append(_issue(layout, "exterior", None, None,
                             "floors=%d 且 mode=%s，外立面必须声明 stair_core" % (
                                 layout.floors, mode)))
    if core and stairs:
        cb = int(core.get("bay", -1))
        band0 = int(cb * layout.width / dims["bays"])
        band1 = int((cb + 1) * layout.width / dims["bays"])
        for s in stairs:
            x, _, w, _ = (int(v) for v in s["rect"])
            if x < band0 or x + w > band1:
                issues.append(_issue(layout, "exterior", int(s.get("from", 0)), (x, 0),
                                     "楼梯 [%d,%d] 不在 stair_core 开间 %d 的列带 [%d,%d) 内"
                                     % (x, x + w, cb, band0, band1)))
            if str(core.get("kind", "straight")) != str(s.get("kind", "straight")):
                issues.append(_issue(layout, "exterior", int(s.get("from", 0)), (x, 0),
                                     "stair_core.kind=%r 与楼梯 kind=%r 不符"
                                     % (core.get("kind"), s.get("kind"))))
    _check_anchors(layout, issues, block)


def validate(template: dict, furniture: Dict[str, dict],
             block: Optional[dict] = None) -> List[Issue]:
    """跑全部规则；返回按规则/楼层/坐标排序的失败清单（空 = 全绿）。"""
    layout = expand(template, furniture)
    issues: List[Issue] = list(layout.expansion)
    _check_rooms(layout, issues)
    _check_overlap(layout, issues)
    blocked = _blocked_map(layout)
    stairs = _stair_blocked(layout)
    reach = _reachable_sets(layout, blocked, stairs)
    _check_doors(layout, issues, blocked, stairs)
    _check_stairs(layout, issues, blocked, reach)
    _check_connect(layout, issues, reach, blocked, stairs)
    _check_support(layout, issues)
    _check_flue(layout, issues, block)
    _check_windows(layout, issues)
    _check_interact(layout, issues, blocked, reach, stairs)
    _check_height(layout, issues)
    _check_block(layout, issues, block)
    order = {r: i for i, r in enumerate(RULES)}
    issues.sort(key=lambda i: (order.get(i.rule, 99), i.floor if i.floor is not None else -1,
                               tuple(i.cell) if i.cell else (-1, -1), i.cause))
    return issues


# ================================================================ 平面图

#: 房间类型 → 底色
ROOM_FILL = {
    "hall": (246, 232, 200), "shop": (246, 226, 190), "bedroom": (222, 233, 246),
    "workshop": (247, 219, 193), "storage": (231, 221, 201), "kitchen": (244, 226, 204),
    "corridor": (238, 238, 238), "stair": (216, 216, 216), "office": (232, 225, 244),
    "archive": (226, 219, 205),
}
#: 家具类别 → 填充色
CAT_FILL = {
    "station": (224, 122, 74), "container": (165, 120, 63), "furniture": (201, 164, 106),
    "structure": (141, 110, 99), "wall": (156, 123, 181), "decor": (217, 192, 107),
}


def _font(size: int):
    from PIL import ImageFont
    for path in ("C:/Windows/Fonts/msyh.ttc", "C:/Windows/Fonts/simhei.ttf",
                 "C:/Windows/Fonts/simsun.ttc", "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"):
        if os.path.isfile(path):
            try:
                return ImageFont.truetype(path, size)
            except Exception:
                pass
    return ImageFont.load_default()


def _dashed_rect(draw, box, color, width=1, dash=4):
    x0, y0, x1, y1 = box
    for x in range(int(x0), int(x1), dash * 2):
        draw.line((x, y0, min(x + dash, x1), y0), fill=color, width=width)
        draw.line((x, y1, min(x + dash, x1), y1), fill=color, width=width)
    for y in range(int(y0), int(y1), dash * 2):
        draw.line((x0, y, x0, min(y + dash, y1)), fill=color, width=width)
        draw.line((x1, y, x1, min(y + dash, y1)), fill=color, width=width)


def _front_cells(p: Placement) -> List[Tuple[int, int]]:
    n = int((p.item.get("clearance") or {}).get("front", 0))
    if n <= 0:
        return []
    dx, dy = _front_dir(p.rot)
    cells = []
    if dy:
        row = p.y + p.h if dy > 0 else p.y - 1
        for k in range(n):
            yy = row + (k if dy > 0 else -k)
            for i in range(p.w):
                cells.append((p.x + i, yy))
    else:
        col = p.x + p.w if dx > 0 else p.x - 1
        for k in range(n):
            xx = col + (k if dx > 0 else -k)
            for j in range(p.h):
                cells.append((xx, p.y + j))
    return cells


def _door_side(layout: Layout, floor: int, cell: Tuple[int, int], d: dict) -> str:
    """门缺口所在的墙边：front/back/left/right（相对门格的边）。"""
    x, y = cell
    target = str(d.get("to", ""))
    if target == "street":
        if y == layout.depth - 1:
            return "front"
        if y == 0:
            return "back"
        if x == 0:
            return "left"
        return "right"
    for nx, ny in _neighbors(x, y):
        r = layout.room_at(floor, nx, ny)
        if r is not None and r["id"] == target:
            if nx > x:
                return "right"
            if nx < x:
                return "left"
            return "front" if ny > y else "back"
    return "front"


def render_plan(template: dict, furniture: Dict[str, dict], out_path: str,
                block: Optional[dict] = None, scale: int = 46) -> str:
    """出一张俯视平面图（房间色块 + 家具 + 门/楼梯/交互点 + 净空）。返回输出路径。"""
    from PIL import Image, ImageDraw
    layout = expand(template, furniture)
    issues = validate(template, furniture, block)
    tid = template["id"]
    w_cells, d_cells, floors = layout.width, layout.depth, layout.floors
    margin, header, gap, legend_w = 26, 30, 18, 300
    plan_w, plan_h = w_cells * scale, d_cells * scale
    total_w = margin * 2 + plan_w + legend_w
    plan_total_h = margin + 26 + floors * (header + plan_h) + max(0, floors - 1) * gap + margin
    legend_h = 26 + 6 * 22 + 7 * 22 + 26 + (18 * min(max(1, len(issues)), 12) if issues else 58) + 90
    total_h = max(plan_total_h, margin + 26 + legend_h + margin)
    img = Image.new("RGB", (total_w, total_h), (252, 251, 248))
    draw = ImageDraw.Draw(img)
    f_small, f_mid, f_title = _font(13), _font(15), _font(19)
    draw.text((margin, 6), "%s（%s w%d / %d 层 / %dx%d 格：1 格 = 0.42 m）"
              % (tid, template["base_def"], template["base_width"], floors, w_cells, d_cells),
              fill=(40, 40, 40), font=f_title)

    # ---- 逐层平面
    for floor in range(floors):
        ox = margin
        oy = margin + 26 + floor * (header + plan_h + gap)
        draw.rectangle((ox - 2, oy - 2, ox + plan_w + 2, oy + plan_h + 2),
                       outline=(120, 120, 120), width=2)
        draw.text((ox, oy - 18), "第 %d 层（层高 %.0f px）"
                  % (floor, layout.floor_heights_px[floor]), fill=(60, 60, 60), font=f_mid)
        # 房间底色
        for r in [r for r in layout.rooms if r["floor"] == floor]:
            x, y, w, h = r["rect"]
            box = (ox + x * scale, oy + y * scale, ox + (x + w) * scale, oy + (y + h) * scale)
            draw.rectangle(box, fill=ROOM_FILL.get(r.get("type"), (240, 240, 240)),
                           outline=(150, 150, 150), width=1)
        # 网格
        for x in range(w_cells + 1):
            draw.line((ox + x * scale, oy, ox + x * scale, oy + plan_h),
                      fill=(225, 225, 220), width=1)
        for y in range(d_cells + 1):
            draw.line((ox, oy + y * scale, ox + plan_w, oy + y * scale),
                      fill=(225, 225, 220), width=1)
        # 楼梯
        for s in _stair_rects(layout, floor, "from") + _stair_rects(layout, floor, "to"):
            f = int(s.get("from", 0)); t = int(s.get("to", f + 1))
            x, y, w, h = (int(v) for v in s["rect"])
            box = (ox + x * scale, oy + y * scale, ox + (x + w) * scale, oy + (y + h) * scale)
            if floor == f:
                draw.rectangle(box, fill=(206, 206, 206), outline=(110, 110, 110), width=2)
                for k in range(0, int(box[2] - box[0]) + 1, 8):
                    draw.line((box[0] + k, box[3], box[0] + k + 10, box[1]),
                              fill=(150, 150, 150), width=1)
                draw.line((box[0] + (box[2] - box[0]) / 2, box[3] - 4,
                           box[0] + (box[2] - box[0]) / 2, box[1] + 4),
                          fill=(60, 60, 60), width=2)
                draw.polygon([(box[0] + (box[2] - box[0]) / 2, box[1] + 2),
                              (box[0] + (box[2] - box[0]) / 2 - 5, box[1] + 10),
                              (box[0] + (box[2] - box[0]) / 2 + 5, box[1] + 10)],
                             fill=(60, 60, 60))
                draw.text((box[0] + 3, box[1] + 2), "上", fill=(40, 40, 40), font=f_small)
            else:
                # 上层：洞口（除 landing 行）
                draw.rectangle(box, fill=(238, 238, 238), outline=(150, 150, 150), width=1)
                for k in range(0, int(box[2] - box[0]) + 1, 6):
                    draw.line((box[0] + k, box[3], box[0] + k + 6, box[1] - 0),
                              fill=(200, 200, 200), width=1)
                land = (box[0], box[1], box[2], box[1] + scale)
                draw.rectangle(land, fill=(206, 206, 206), outline=(110, 110, 110), width=2)
                draw.text((land[0] + 3, land[1] + 2), "平台", fill=(40, 40, 40), font=f_small)
        # 净空（虚线）
        for p in layout.placements:
            if p.floor != floor:
                continue
            for (cx, cy) in _front_cells(p):
                if 0 <= cx < w_cells and 0 <= cy < d_cells:
                    box = (ox + cx * scale + 2, oy + cy * scale + 2,
                           ox + (cx + 1) * scale - 2, oy + (cy + 1) * scale - 2)
                    _dashed_rect(draw, box, (200, 120, 90), width=1, dash=3)
        # 家具
        for p in layout.placements:
            if p.floor != floor:
                continue
            x0, y0 = ox + p.x * scale, oy + p.y * scale
            x1, y1 = x0 + p.w * scale, y0 + p.h * scale
            color = CAT_FILL.get(p.item.get("category"), (180, 180, 180))
            tint = tuple(int(c * 0.25 + 255 * 0.75) for c in color)
            if p.layer == "wall":
                # 墙挂件画成浅色框：不遮住同格的落地家具（工作台/货架上方挂工具）
                draw.rectangle((x0 + 5, y0 + 5, x1 - 5, y1 - 5), fill=tint,
                               outline=color, width=3)
            elif p.layer == "ceiling":
                draw.ellipse((x0 + 10, y0 + 10, x1 - 10, y1 - 10), fill=tint,
                             outline=color, width=3)
            else:
                draw.rectangle((x0 + 2, y0 + 2, x1 - 2, y1 - 2), fill=color,
                               outline=(70, 70, 70), width=2)
            name = str(p.item.get("name", p.item_id))
            if p.w >= 1 and p.h >= 1:
                draw.text((x0 + 4, y0 + 3), name, fill=(30, 30, 30), font=f_small)
            if p.role:
                draw.text((x0 + 4, y1 - 15), "◆" + p.role, fill=(90, 40, 30), font=f_small)
        # 房间标签（白底小签，压在家具标签之上也保持可读）
        for r in [r for r in layout.rooms if r["floor"] == floor]:
            x, y, _, _ = r["rect"]
            label = "%s · %s" % (r["id"], r.get("type"))
            tx, ty = ox + x * scale + 3, oy + y * scale + 2
            tw = int(draw.textlength(label, font=f_small)) + 4
            draw.rectangle((tx - 1, ty - 1, tx + tw, ty + 15), fill=(250, 249, 245),
                           outline=(170, 170, 165), width=1)
            draw.text((tx + 1, ty), label, fill=(70, 70, 70), font=f_small)
        # 交互点（挡路家具的正面净空第一格）
        for p in layout.placements:
            if p.floor != floor or not p.item.get("interaction"):
                continue
            cells = _front_cells(p) or _neighbors(p.x, p.y)
            cell = next(((cx, cy) for (cx, cy) in cells
                         if 0 <= cx < w_cells and 0 <= cy < d_cells), None)
            if cell:
                cx = ox + (cell[0] + 0.5) * scale
                cy = oy + (cell[1] + 0.5) * scale
                draw.ellipse((cx - 4, cy - 4, cx + 4, cy + 4), fill=(30, 120, 60))
        # 门 / 窗（墙线）：按门实际朝向画缺口 + 弧线；宽门（span>1）画一条通长缺口
        seen_doors = set()
        for (dx, dy), d in _door_cells(layout, floor).items():
            if id(d) in seen_doors:
                continue
            seen_doors.add(id(d))
            span = max(1, int(d.get("span", 1)))
            side = _door_side(layout, floor, (dx, dy), d)
            x0, y0 = ox + dx * scale, oy + dy * scale
            x1, y1 = ox + (dx + span) * scale, y0 + scale
            door_col = (120, 60, 20)
            if side in ("front", "back"):
                gy = y1 - 3 if side == "front" else y0 + 1
                draw.line((x0 + 1, gy, x1 - 1, gy), fill=(255, 255, 255), width=5)
            else:
                gx = x1 - 3 if side == "right" else x0 + 1
                draw.line((gx, y0 + 1, gx, y1 - 1), fill=(255, 255, 255), width=5)
            if span == 1:
                box = (x0 + 2, y0 + 2, x0 + scale - 2, y0 + scale - 2)
                arc = {"front": (180, 270), "back": (0, 90),
                       "left": (270, 360), "right": (90, 180)}[side]
                draw.arc(box, arc[0], arc[1], fill=door_col, width=2)
            txt = "货门" if span > 1 else ("门" if str(d.get("to")) == "street" else "内门")
            draw.text((x0 + 3, y0 + 2), txt, fill=door_col, font=f_small)
        for win in layout.template["windows"]:
            if int(win.get("floor", 0)) != floor:
                continue
            a, b = sorted((int(win["cells"][0]), int(win["cells"][1])))
            wall = str(win.get("wall", "front"))
            if wall == "front":
                draw.line((ox + a * scale, oy + plan_h - 1, ox + (b + 1) * scale, oy + plan_h - 1),
                          fill=(40, 110, 190), width=4)
            elif wall == "back":
                draw.line((ox + a * scale, oy + 1, ox + (b + 1) * scale, oy + 1),
                          fill=(40, 110, 190), width=4)
            elif wall == "left":
                draw.line((ox + 1, oy + a * scale, ox + 1, oy + (b + 1) * scale),
                          fill=(40, 110, 190), width=4)
            else:
                draw.line((ox + plan_w - 1, oy + a * scale, ox + plan_w - 1, oy + (b + 1) * scale),
                          fill=(40, 110, 190), width=4)
        # 烟道
        for fl in layout.template.get("flues") or []:
            if int(fl.get("floor", 0)) != floor:
                continue
            cx, cy = int(fl["cell"][0]), int(fl["cell"][1])
            px, py = ox + (cx + 0.5) * scale, oy + (cy + 0.5) * scale
            draw.line((px - 7, py - 7, px + 7, py + 7), fill=(190, 60, 30), width=3)
            draw.line((px - 7, py + 7, px + 7, py - 7), fill=(190, 60, 30), width=3)
            draw.text((px + 8, py - 6), "烟道", fill=(190, 60, 30), font=f_small)

    # ---- 图例
    lx = margin + plan_w + 22
    ly = margin + 26
    draw.text((lx, ly), "图例", fill=(40, 40, 40), font=f_mid)
    ly += 26
    for name, color, light in (("设施 station", CAT_FILL["station"], False),
                               ("容器 container", CAT_FILL["container"], False),
                               ("家具 furniture", CAT_FILL["furniture"], False),
                               ("墙挂 wall（浅框）", CAT_FILL["wall"], True),
                               ("吊挂 decor（浅框）", CAT_FILL["decor"], True),
                               ("结构 structure", CAT_FILL["structure"], False)):
        fill = tuple(int(c * 0.25 + 255 * 0.75) for c in color) if light else color
        draw.rectangle((lx, ly + 2, lx + 14, ly + 16), fill=fill,
                       outline=color if light else (70, 70, 70),
                       width=2 if light else 1)
        draw.text((lx + 20, ly), name, fill=(50, 50, 50), font=f_small)
        ly += 22
    ly += 4
    draw.line((lx, ly + 6, lx + 16, ly + 6), fill=(40, 110, 190), width=4)
    draw.text((lx + 20, ly), "窗（前墙）", fill=(50, 50, 50), font=f_small); ly += 22
    draw.rectangle((lx, ly + 4, lx + 14, ly + 12), fill=(255, 255, 255), outline=(120, 60, 20))
    draw.text((lx + 20, ly), "门（缺口 + 弧线）", fill=(50, 50, 50), font=f_small); ly += 22
    draw.ellipse((lx + 4, ly + 4, lx + 12, ly + 12), fill=(30, 120, 60))
    draw.text((lx + 20, ly), "交互点（操作面）", fill=(50, 50, 50), font=f_small); ly += 22
    _dashed_rect(draw, (lx + 2, ly + 3, lx + 14, ly + 13), (200, 120, 90))
    draw.text((lx + 20, ly), "净空（虚线）", fill=(50, 50, 50), font=f_small); ly += 22
    draw.line((lx - 2, ly + 7, lx + 16, ly + 7), fill=(190, 60, 30), width=2)
    draw.line((lx + 7, ly, lx + 7, ly + 14), fill=(190, 60, 30), width=2)
    draw.text((lx + 20, ly), "烟道", fill=(50, 50, 50), font=f_small); ly += 26
    if issues:
        draw.text((lx, ly), "校验失败 %d 条：" % len(issues), fill=(170, 30, 30), font=f_mid)
        ly += 20
        for it in issues[:12]:
            for line in _wrap(str(it), 34):
                draw.text((lx, ly), line, fill=(150, 30, 30), font=f_small)
                ly += 16
    else:
        draw.text((lx, ly), "校验：全绿", fill=(30, 120, 60), font=f_mid)
        ly += 22
        draws = {}
        for p in layout.placements:
            draws[str(p.item.get("category"))] = draws.get(str(p.item.get("category")), 0) + 1
        draw.text((lx, ly), "家具 %d 件 / 房间 %d / 楼层 %d"
                  % (len(layout.placements), len(layout.rooms), floors),
                  fill=(60, 60, 60), font=f_small)
        ly += 18
        for line in _wrap(" · ".join("%s %d" % (k, v) for k, v in sorted(draws.items())), 32):
            draw.text((lx, ly), line, fill=(90, 90, 90), font=f_small)
            ly += 16
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    img.save(out_path)
    return out_path


def _wrap(text: str, n: int) -> List[str]:
    return [text[i:i + n] for i in range(0, len(text), n)] or [""]


def render_sheet(paths: List[str], out_path: str, cols: int = 2) -> str:
    """把多张平面图拼成联系表（裁掉每张底部空白 + 缩放 + 标签）。"""
    from PIL import Image, ImageChops, ImageDraw
    imgs = [Image.open(p) for p in paths]
    if not imgs:
        raise ValueError("没有可拼的平面图")
    cell_w = 760
    scaled = []
    for im in imgs:
        rgb = im.convert("RGB")
        bg = Image.new("RGB", rgb.size, (252, 251, 248))
        bbox = ImageChops.difference(rgb, bg).getbbox()
        if bbox:
            rgb = rgb.crop((0, 0, rgb.width, min(rgb.height, bbox[3] + 8)))
        ratio = cell_w / float(rgb.width)
        scaled.append(rgb.resize((cell_w, max(1, int(rgb.height * ratio))), Image.LANCZOS))
    cell_h = max(im.height for im in scaled)
    rows = int(math.ceil(len(scaled) / float(cols)))
    pad = 16
    sheet = Image.new("RGB", (cols * cell_w + (cols + 1) * pad,
                              rows * (cell_h + 22) + (rows + 1) * pad), (255, 255, 255))
    draw = ImageDraw.Draw(sheet)
    f = _font(16)
    for i, im in enumerate(scaled):
        r, c = divmod(i, cols)
        x = pad + c * (cell_w + pad)
        y = pad + r * (cell_h + 22 + pad)
        sheet.paste(im, (x, y + 22))
        draw.text((x, y), os.path.basename(paths[i]), fill=(40, 40, 40), font=f)
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    sheet.save(out_path)
    return out_path


# ================================================================ CLI

def main(argv: List[str]) -> int:
    args = [a for a in argv[1:] if not a.startswith("--")]
    no_block = "--no-block" in argv
    make_sheet = "--sheet" in argv
    out_dir = OUT_DIR
    if "--out" in argv:
        out_dir = argv[argv.index("--out") + 1]
    ids = args or list_templates()
    if not ids:
        print("没有室内模板（%s）" % TEMPLATE_DIR)
        return 2
    furniture = load_furniture()
    bad = 0
    paths = []
    for tid in ids:
        t = load_template(tid)
        block = None if no_block else default_block(t["id"])
        issues = validate(t, furniture, block)
        if issues:
            bad += len(issues)
            print("[%s] %d 条失败：" % (t["id"], len(issues)))
            for it in issues:
                print("  " + str(it))
        else:
            print("[%s] 全绿（%d 件家具 / %d 房间 / %d 层）"
                  % (t["id"], len(expand(t, furniture).placements),
                     len(t["rooms"]), t["floors"]))
        p = render_plan(t, furniture, os.path.join(out_dir, "%s.png" % t["id"]), block)
        paths.append(p)
        print("  平面图：%s" % p)
    if make_sheet and paths:
        sheet = render_sheet(paths, os.path.join(out_dir, "sheet_6.png"))
        print("联系表：%s" % sheet)
    return 1 if bad else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
