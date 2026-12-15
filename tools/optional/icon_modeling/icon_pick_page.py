# -*- coding: utf-8 -*-
"""图标取舍页——把「旧版」与「重置版」的成品并排嵌进一张网页，让创始人勾选哪些保留旧版。

旧版从 git 的某个修订里取（默认 main：正片现在在用的），重置版取工作区里的图标库。每枚一张卡：
名字、用在哪、旧版与重置版的 256 原图、手机上的实际显示大小（28 与 20 逻辑像素，深色底），
三个选项——用新版 / 保留旧版 / 都不行再改。

两种开法：
  本地服务（推荐）：python tools/optional/icon_modeling/icon_pick_server.py → http://127.0.0.1:8766/
      选择自动存成 <仓库根>/temp/icon_pick.json，主会话直接读文件。
  离线网页：python tools/optional/icon_modeling/icon_pick_page.py → temp/icon_pick.html
      成品全嵌在网页里；选择只记在浏览器本地，靠「复制清单」带回来（file:// 下存储与剪贴板受浏览器限制）。

用法:
  python tools/optional/icon_modeling/icon_pick_page.py                      # 旧版取 main，出 temp/icon_pick.html
  python tools/optional/icon_modeling/icon_pick_page.py --old afae0ba2 --out temp/pick.html"""
import argparse
import base64
import io
import json
import os
import re
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
MG = os.path.join(ROOT, "stick-minigame")
SRC = os.path.join(MG, "src")
LIB_REL = "stick-world/assets/icons"
LIB = os.path.join(ROOT, *LIB_REL.split("/"))
MOTIFS_REL = "tools/optional/icon_modeling/motifs.py"
# 控制台默认是 GBK，中文会炸；reconfigure 就地换编码，
# 不用 TextIOWrapper 包 buffer——旧壳被回收时会顺带关掉底层流
sys.stdout.reconfigure(encoding="utf-8", errors="replace")


def git(*args):
    """跑一条 git 命令拿字节；失败返回 None"""
    r = subprocess.run(["git", *args], cwd=ROOT, capture_output=True)
    return r.stdout if r.returncode == 0 else None


def registry_tags(text):
    """母题注册表：中文名 → tag"""
    return {label: tag for tag, label in re.findall(r'@motif\(\s*"([^"]+)"\s*,\s*"([^"]+)"', text)}


def lib_names(blob_list):
    names = set()
    for line in (blob_list or b"").decode("utf-8", "replace").splitlines():
        m = re.search(r"/([^/]+)_64\.png$", line.strip().replace("\\", "/"))
        if m:
            names.add(m.group(1))
    return names


def uri(data):
    return "data:image/png;base64," + base64.b64encode(data).decode("ascii") if data else ""


def minigame_usage():
    """小游戏用到的母题 → 用在哪（与 minigame_sheet.py 同一套读法）"""
    read = lambda *rel: io.open(os.path.join(SRC, *rel), encoding="utf-8").read()
    names = {}
    for fn in ("buildings.ts", "orgs.ts", "terrain.ts"):
        for k, v in re.findall(r"id:\s*'(\w+)'\s*,\s*name:\s*'([^']+)'", read("core", "catalog", fn)):
            names[k] = v
    use = {}

    def add(ic, where, key=""):
        item = f"{where}·{key}" if key and where != "物品" else where
        use.setdefault(ic, [])
        if item not in use[ic]:
            use[ic].append(item)

    icons_ts = read("app", "ui", "icons.ts")
    where_of = {"BUILDING_ICON": "建筑", "ORG_ICON": "组织", "SITE_ICON": "产地", "TAB_ICON": "页签"}
    table = re.compile(r"(BUILDING_ICON|ORG_ICON|SITE_ICON|TAB_ICON)[^=]*=\s*\{(.*?)\n\};", re.S)
    entry = re.compile(r"(\w+):\s*(?:SEAL|'([^']+)')")
    for m in table.finditer(icons_ts):
        for k, v in entry.findall(m.group(2)):
            add("印章" if v == "" else v, where_of[m.group(1)], names.get(k, k))
    item_row = re.compile(r"id:\s*'(\w+)'\s*,\s*name:\s*'([^']+)'\s*,\s*cat:\s*'(\w+)'\s*,\s*icon:\s*'([^']+)'")
    for _iid, nm, _cat, ic in item_row.findall(read("core", "catalog", "items.ts")):
        add(ic, "物品", nm)
    face = re.compile(r"iconButton\(\s*[^,]+,\s*\{[^}]*\},\s*'([^']+)'")
    title = re.compile(r"shell\(\s*\w+,\s*\{[^}]*\},\s*'[^']*',\s*'([^']+)'")
    plain = re.compile(r"icon:\s*'([^']+)'")
    for dp, dn, fns in os.walk(SRC):
        for f in fns:
            if not f.endswith(".ts") or f in ("icons.ts", "items.ts", "itemIcons.ts"):
                continue
            rel = os.path.relpath(os.path.join(dp, f), SRC).replace("\\", "/")
            if rel.startswith("core/catalog"):
                continue
            text = io.open(os.path.join(dp, f), encoding="utf-8").read()
            for ic in plain.findall(text):
                add(ic, "界面")
            for ic in face.findall(text):
                add(ic, "图标钮")
            for ic in title.findall(text):
                add(ic, "面板标题")
    return use


PAGE = """<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>图标取舍：旧版 / 重置版</title>
<style>
  :root { color-scheme: dark; }
  body { margin: 0; background: #15171c; color: #edf0f5; font: 15px/1.5 "Microsoft YaHei", system-ui, sans-serif; padding-bottom: 110px; }
  header { position: sticky; top: 0; z-index: 5; background: #15171cec; backdrop-filter: blur(6px); padding: 12px 20px 8px; border-bottom: 1px solid #2a2d35; }
  h1 { font-size: 18px; margin: 0 0 4px; }
  .lead { color: #9aa1ae; font-size: 13px; margin: 0 0 8px; }
  .bar { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }
  .bar button, .bar input { font: inherit; }
  .bar button { background: #22252c; color: #edf0f5; border: 1px solid #343842; border-radius: 8px; padding: 5px 12px; cursor: pointer; }
  .bar button.on { background: #f2ad40; color: #1a140a; border-color: #f2ad40; font-weight: 700; }
  .bar input { background: #0e0f12; color: #edf0f5; border: 1px solid #343842; border-radius: 8px; padding: 5px 10px; width: 180px; }
  main { padding: 12px 20px; display: grid; grid-template-columns: repeat(auto-fill, minmax(330px, 1fr)); gap: 12px; }
  .card { background: #1c1f25; border: 1px solid #2a2d35; border-radius: 12px; padding: 10px 12px 12px; display: flex; flex-direction: column; gap: 8px; }
  .card.keep { border-color: #f2ad40; box-shadow: 0 0 0 1px #f2ad40 inset; }
  .card.redo { border-color: #e6564d; box-shadow: 0 0 0 1px #e6564d inset; }
  .head { display: flex; align-items: baseline; gap: 8px; flex-wrap: wrap; }
  .head b { font-size: 16px; }
  .tag { color: #7d8493; font-size: 12px; font-family: Consolas, monospace; }
  .chip { font-size: 12px; color: #1a140a; background: #f2ad40; border-radius: 6px; padding: 0 6px; }
  .chip.dim { color: #c9ced8; background: #2a2d35; }
  .chip.note { color: #eaf2fb; background: #3b6ea5; }
  textarea.note { width: 100%; box-sizing: border-box; resize: vertical; min-height: 38px; background: #0e0f12; color: #edf0f5;
    border: 1px solid #343842; border-radius: 8px; padding: 6px 8px; font: inherit; font-size: 13px; }
  textarea.note::placeholder { color: #6d7482; }
  .pair { display: grid; grid-template-columns: 1fr 1fr; gap: 8px; }
  figure { margin: 0; background: #0d0e11; border-radius: 10px; padding: 8px 8px 4px; text-align: center; border: 1px solid #262932; }
  figure img { width: 128px; height: 128px; image-rendering: auto; display: block; margin: 0 auto; }
  figure.same img { opacity: .55; }
  figcaption { font-size: 12px; color: #9aa1ae; margin-top: 2px; }
  figure.same figcaption .note { color: #7d8493; }
  .none { color: #7d8493; font-size: 13px; line-height: 128px; text-align: center; }
  .mini { display: flex; gap: 14px; align-items: center; background: #0d0e11; border-radius: 8px; padding: 6px 10px; border: 1px solid #262932; }
  .mini span { font-size: 12px; color: #7d8493; margin-right: -6px; }
  .mini img { display: block; }
  .pick { display: grid; grid-template-columns: 1fr 1fr 1fr; gap: 6px; }
  .pick button { font: inherit; font-size: 13px; padding: 7px 4px; border-radius: 8px; cursor: pointer; background: #22252c; color: #c9ced8; border: 1px solid #343842; }
  .pick button.on[data-v="new"] { background: #2f4d3a; color: #eaf6ee; border-color: #73cc7a; }
  .pick button.on[data-v="keep"] { background: #f2ad40; color: #1a140a; border-color: #f2ad40; font-weight: 700; }
  .pick button.on[data-v="redo"] { background: #e6564d; color: #fff; border-color: #e6564d; font-weight: 700; }
  .pick button:disabled { opacity: .35; cursor: not-allowed; }
  footer { position: fixed; left: 0; right: 0; bottom: 0; background: #1c1f2bee; backdrop-filter: blur(6px); border-top: 1px solid #2a2d35; padding: 10px 20px; display: flex; gap: 10px; align-items: center; flex-wrap: wrap; }
  footer .sum { margin-right: auto; }
  footer .saved { flex-basis: 100%; font-size: 12px; color: #7d8493; margin-top: -4px; }
  footer button { font: inherit; padding: 8px 16px; border-radius: 8px; cursor: pointer; border: 1px solid #343842; background: #22252c; color: #edf0f5; }
  footer button.primary { background: #f2ad40; color: #1a140a; border-color: #f2ad40; font-weight: 700; }
  footer button[hidden] { display: none; }
  .toast { position: fixed; left: 50%; bottom: 110px; transform: translateX(-50%); background: #73cc7a; color: #10241a; padding: 6px 14px; border-radius: 8px; font-weight: 700; opacity: 0; transition: opacity .2s; pointer-events: none; z-index: 9; }
  .toast.show { opacity: 1; }
</style>
</head>
<body>
<header>
  <h1>图标取舍：旧版 / 重置版</h1>
  <p class="lead">每枚左边是正片现在在用的旧版，右边是 Q 版重置版（下面一行是手机上的实际大小）。喜欢的旧版点「保留旧版」，两个都不满意的点「都不行，再改」；哪枚想改，直接在卡片底下的框里批注一句。<span id="how"></span></p>
  <div class="bar">
    <button data-f="all" class="on">全部</button>
    <button data-f="both">有新旧对比</button>
    <button data-f="pending">重置版还没做出</button>
    <button data-f="mg">小游戏在用</button>
    <button data-f="picked">已选</button>
    <button data-f="noted">有批注</button>
    <input id="q" type="search" placeholder="搜名字或 tag">
    <span id="count" class="tag"></span>
    <button id="fresh" hidden>出了新成品，刷新页面</button>
  </div>
</header>
<main id="grid"></main>
<footer>
  <div class="sum" id="sum"></div>
  <button id="save" class="primary" hidden>保存到文件</button>
  <button id="copy">复制清单</button>
  <button id="dl">下载清单（json）</button>
  <button id="clear">清空选择</button>
  <div class="saved" id="saved"></div>
</footer>
<div class="toast" id="toast">已保存</div>
<script>
const DATA = __DATA__;
const SERVED = __SERVED__;
const KEY = 'icon_pick_v1';
const KEY_N = 'icon_pick_notes_v1';
const pick = JSON.parse(localStorage.getItem(KEY) || '{}');
const notes = JSON.parse(localStorage.getItem(KEY_N) || '{}');
let filter = 'all', query = '', saveTimer = 0;
const grid = document.getElementById('grid');

if (SERVED) {
  document.getElementById('save').hidden = false;
  document.getElementById('fresh').hidden = false;
  document.getElementById('how').textContent = '选了就自动存成文件，跟主会话说一声「选好了」就行。';
  // 服务端存过的选择优先：换浏览器、清过缓存都还在
  fetch('picks').then(r => r.json()).then(s => {
    for (const n of s.keep || []) pick[n] = 'keep';
    for (const n of s.redo || []) pick[n] = 'redo';
    Object.assign(notes, s.notes || {});
    localStorage.setItem(KEY, JSON.stringify(pick));
    localStorage.setItem(KEY_N, JSON.stringify(notes));
    render();
  }).catch(() => undefined);
}

function card(d) {
  const v = pick[d.name] || 'new';
  const el = document.createElement('div');
  el.className = 'card ' + (v === 'new' ? '' : v);
  el.dataset.name = d.name;
  const uses = d.mg.length ? d.mg.slice(0, 3).join('、') : '';
  const chips = (d.mg.length ? '<span class="chip">小游戏在用</span>' : '') + '<span class="chip dim">' + (uses || '正片图标库') + '</span>' + (notes[d.name] ? '<span class="chip note">有批注</span>' : '');
  const oldFig = d.old256
    ? '<figure><img src="' + d.old256 + '" alt=""><figcaption>旧版</figcaption></figure>'
    : '<figure><div class="none">旧版没有这枚</div><figcaption>以前是矢量顶位</figcaption></figure>';
  const same = d.changed === 'same';
  const sameNote = same ? '<span class="note">（' + (v === 'keep' ? '保留旧版' : '重置版还没做出来') + '）</span>' : '';
  const newFig = d.new256
    ? '<figure class="' + (same ? 'same' : '') + '"><img src="' + d.new256 + '" alt=""><figcaption>重置版' + sameNote + '</figcaption></figure>'
    : '<figure><div class="none">重置版没做</div><figcaption>重置版</figcaption></figure>';
  const mini = (src, px) => src ? '<img src="' + src + '" width="' + px + '" height="' + px + '" alt="">' : '';
  const row = '<span>旧 新</span>' + mini(d.old64, 28) + mini(d.new64, 28) + '<span>·</span>' + mini(d.old64, 20) + mini(d.new64, 20);
  el.innerHTML =
    '<div class="head"><b>' + d.name + '</b><span class="tag">' + d.tag + '</span>' + chips + '</div>' +
    '<div class="pair">' + oldFig + newFig + '</div>' +
    '<div class="mini">' + row + '</div>' +
    '<div class="pick">' +
      '<button data-v="new">用新版</button>' +
      '<button data-v="keep"' + (d.old256 ? '' : ' disabled') + '>保留旧版</button>' +
      '<button data-v="redo">都不行，再改</button>' +
    '</div>' +
    '<textarea class="note" rows="2" placeholder="批注：哪里读不出、想要什么感觉（可留空）"></textarea>';
  const ta = el.querySelector('textarea.note');
  ta.value = notes[d.name] || '';
  ta.oninput = () => {
    const v2 = ta.value.trim();
    if (v2) notes[d.name] = ta.value; else delete notes[d.name];
    localStorage.setItem(KEY_N, JSON.stringify(notes));
    const chipN = el.querySelector('.chip.note');
    if (v2 && !chipN) { const c = document.createElement('span'); c.className = 'chip note'; c.textContent = '有批注'; el.querySelector('.head').appendChild(c); }
    else if (!v2 && chipN) chipN.remove();
    clearTimeout(saveTimer);
    if (SERVED) saveTimer = setTimeout(() => saveToServer(false), 500);
  };
  el.querySelectorAll('.pick button').forEach(b => {
    b.classList.toggle('on', b.dataset.v === v);
    b.onclick = () => {
      if (b.dataset.v === 'new') delete pick[d.name]; else pick[d.name] = b.dataset.v;
      changed();
    };
  });
  return el;
}

function visible(d) {
  if (query && !(d.name.includes(query) || d.tag.includes(query))) return false;
  if (filter === 'both') return d.old256 && d.new256 && d.changed !== 'same';
  if (filter === 'pending') return (!d.new256 || d.changed === 'same') && pick[d.name] !== 'keep';
  if (filter === 'mg') return d.mg.length > 0;
  if (filter === 'picked') return !!pick[d.name];
  if (filter === 'noted') return !!notes[d.name];
  return true;
}

function summary() {
  return {
    keep: DATA.filter(d => pick[d.name] === 'keep').map(d => d.name),
    redo: DATA.filter(d => pick[d.name] === 'redo').map(d => d.name),
    notes: Object.fromEntries(DATA.filter(d => notes[d.name]).map(d => [d.name, notes[d.name]])),
  };
}

function changed() {
  localStorage.setItem(KEY, JSON.stringify(pick));
  render();
  if (SERVED) {
    clearTimeout(saveTimer);
    saveTimer = setTimeout(() => saveToServer(false), 400);
  }
}

function render() {
  grid.innerHTML = '';
  const rows = DATA.filter(visible);
  rows.forEach(d => grid.appendChild(card(d)));
  const s = summary();
  document.getElementById('sum').textContent = '保留旧版 ' + s.keep.length + ' 枚 · 再改 ' + s.redo.length + ' 枚 · 其余 ' + (DATA.length - s.keep.length - s.redo.length) + ' 枚用新版 · 批注 ' + Object.keys(s.notes).length + ' 条';
  document.getElementById('count').textContent = '显示 ' + rows.length + ' / ' + DATA.length;
}

document.querySelectorAll('.bar button[data-f]').forEach(b => b.onclick = () => {
  document.querySelectorAll('.bar button[data-f]').forEach(x => x.classList.toggle('on', x === b));
  filter = b.dataset.f;
  render();
});
document.getElementById('q').oninput = e => { query = e.target.value.trim(); render(); };

function toast(msg) {
  const t = document.getElementById('toast');
  t.textContent = msg;
  t.classList.add('show');
  setTimeout(() => t.classList.remove('show'), 1800);
}

async function saveToServer(manual) {
  try {
    const r = await fetch('save', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(summary()) });
    const j = await r.json();
    if (j.ok) {
      document.getElementById('saved').textContent = '清单存在：' + j.path + '（刚才已存' + (j.notes ? '，批注 ' + j.notes + ' 条' : '') + '）';
      if (manual) toast('已保存到文件');
    } else toast('保存失败：' + (j.err || r.status));
  } catch (e) {
    toast('保存失败：' + e);
  }
}

document.getElementById('save').onclick = () => saveToServer(true);
document.getElementById('fresh').onclick = () => { location.href = '?fresh=1'; };
document.getElementById('copy').onclick = async () => {
  const s = summary();
  let text = '保留旧版：' + (s.keep.join('、') || '（无）') + '\\n都不行，再改：' + (s.redo.join('、') || '（无）') + '\\n其余用新版。';
  const ns = Object.entries(s.notes);
  if (ns.length) text += '\\n批注：\\n' + ns.map(([n, t]) => '- ' + n + '：' + t).join('\\n');
  try { await navigator.clipboard.writeText(text); toast('已复制，贴回对话'); }
  catch { window.prompt('复制下面这段：', text); }
};
document.getElementById('dl').onclick = () => {
  const blob = new Blob([JSON.stringify(summary(), null, 2)], { type: 'application/json' });
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = 'icon_pick.json';
  a.click();
  URL.revokeObjectURL(a.href);
};
document.getElementById('clear').onclick = () => {
  if (!confirm('清空全部选择？')) return;
  for (const k of Object.keys(pick)) delete pick[k];
  for (const k of Object.keys(notes)) delete notes[k];
  localStorage.removeItem(KEY_N);
  changed();
};
render();
</script>
</body>
</html>
"""


def build_rows(old_rev):
    """逐枚取旧版与重置版的成品。旧版从 git 的 old_rev 里取，重置版取工作区的图标库"""
    old_tags = registry_tags((git("show", f"{old_rev}:{MOTIFS_REL}") or b"").decode("utf-8", "replace"))
    new_tags = registry_tags(io.open(os.path.join(ROOT, *MOTIFS_REL.split("/")), encoding="utf-8").read())
    # 中文路径默认会被 git 转义成八进制加引号，关掉转义才认得出文件名
    old_names = lib_names(git("-c", "core.quotepath=false", "ls-tree", "-r", "--name-only", old_rev, "--", LIB_REL))
    new_names = {f[:-7] for f in os.listdir(LIB) if f.endswith("_64.png")}
    usage = minigame_usage()

    rows = []
    for name in sorted(old_names | new_names | set(usage)):
        old256, old64 = git("show", f"{old_rev}:{LIB_REL}/{name}_256.png"), git("show", f"{old_rev}:{LIB_REL}/{name}_64.png")
        new_path = lambda tier: os.path.join(LIB, f"{name}_{tier}.png")
        new256 = open(new_path(256), "rb").read() if os.path.exists(new_path(256)) else None
        new64 = open(new_path(64), "rb").read() if os.path.exists(new_path(64)) else None
        rows.append({
            "name": name,
            "tag": new_tags.get(name) or old_tags.get(name) or "",
            "mg": usage.get(name, []),
            "changed": "same" if old256 and new256 and old256 == new256 else "changed",
            "old256": uri(old256), "old64": uri(old64),
            "new256": uri(new256), "new64": uri(new64),
        })
    # 小游戏在用的排最前，其余按名字
    rows.sort(key=lambda r: (0 if r["mg"] else 1, r["name"]))
    return rows


def build_html(old_rev="main", served=False):
    rows = build_rows(old_rev)
    return PAGE.replace("__DATA__", json.dumps(rows, ensure_ascii=False)).replace("__SERVED__", "true" if served else "false"), rows


def main():
    ap = argparse.ArgumentParser(description="图标取舍页（离线网页）")
    ap.add_argument("--old", default="main", help="旧版取哪个修订（默认 main）")
    ap.add_argument("--out", default="temp/icon_pick.html", help="输出的网页（相对仓库根）")
    a = ap.parse_args()
    html, rows = build_html(a.old, served=False)
    out = os.path.join(ROOT, *a.out.split("/"))
    os.makedirs(os.path.dirname(out), exist_ok=True)
    io.open(out, "w", encoding="utf-8").write(html)
    both = sum(1 for r in rows if r["old256"] and r["new256"] and r["changed"] != "same")
    pending = sum(1 for r in rows if not r["new256"] or r["changed"] == "same")
    print("saved", out)
    print("母题 %d 枚：有新旧对比 %d，重置版还没做出 %d，小游戏在用 %d；文件 %.1f MB" % (
        len(rows), both, pending, sum(1 for r in rows if r["mg"]), os.path.getsize(out) / 1e6))


if __name__ == "__main__":
    main()
