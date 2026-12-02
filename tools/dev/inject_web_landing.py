#!/usr/bin/env python3
"""把 Godot Web 导出壳改造成带下载门的启动页。

Godot 默认 index.html 一打开就起引擎拉 pck/wasm；作品集页面的 hero 嵌的是这个壳，
30 MB 会在访客还没决定要不要看时就开始传。这个脚本在导出后注入：

- 全屏启动页：地图海报 + 标题 + 实际传输大小 + 巨大的「下载并开始」按钮；
- 引擎启动延后到点击：把默认的 engine.startGame(...) 包成 window.__stickStartGame，
  只有按钮点击才调用（wasm/pck 这时才开始下载）；
- 下载进度回填到按钮与进度条，完成后淡出启动页。

脚本对导出壳做显式标记替换，标记缺失直接报错退出——Godot 升级改壳时强制回来更新，
不允许静默产出没有门控的页面。

用法：
    python tools/dev/inject_web_landing.py <index.html> --total-bytes N
"""
import argparse
import os
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
POSTER = os.path.join(HERE, "web", "map_landing_poster.jpg")

CSS = """
<style>
/* 启动页：下载门。默认盖住 canvas，点按后才起引擎拉 pck/wasm。 */
#status { display: none !important; }
#landing {
	position: fixed; inset: 0; z-index: 20; display: flex;
	align-items: center; justify-content: center; background: #0b1524;
	color: #f2ede2; opacity: 1; transition: opacity .45s ease;
	font-family: 'Noto Sans SC', 'Microsoft YaHei', system-ui, sans-serif;
}
#landing.done { opacity: 0; pointer-events: none; }
#landing .poster { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; opacity: .5; filter: blur(1.5px) brightness(.92); transform: scale(1.02); }
#landing .veil {
	position: absolute; inset: 0;
	background: radial-gradient(ellipse at 50% 45%, rgba(10,18,30,.12) 0%, rgba(10,18,30,.72) 62%, #0b1524 100%);
}
#landing .panel { position: relative; max-width: 640px; padding: 0 24px; text-align: center; }
#landing .eyebrow { font-size: 12px; letter-spacing: .32em; color: #c9b98f; }
#landing h1 { margin: 14px 0 10px; font-size: 56px; font-weight: 800; letter-spacing: .06em; text-shadow: 0 4px 24px rgba(0,0,0,.55); }
#landing .meta { margin: 0 0 34px; font-size: 14px; letter-spacing: .08em; color: #c9d3df; }
#landing .go {
	width: min(520px, 86vw); height: 78px; border: 1px solid #e7b45a; border-radius: 8px;
	background: #e7b45a; color: #1b1408; font-size: 24px; font-weight: 800; letter-spacing: .18em;
	cursor: pointer; box-shadow: 0 10px 34px rgba(0,0,0,.45), 0 0 0 6px rgba(231,180,90,.12);
	transition: transform .15s ease, box-shadow .15s ease, background .15s ease;
}
#landing .go:hover { transform: translateY(-2px); background: #f0c36f; box-shadow: 0 14px 40px rgba(0,0,0,.5), 0 0 0 8px rgba(231,180,90,.18); }
#landing .go:disabled { cursor: default; transform: none; background: #c9a45d; color: #241a09; opacity: .92; }
#landing .bar { width: min(520px, 86vw); height: 4px; margin: 18px auto 0; border-radius: 2px; overflow: hidden; background: rgba(255,255,255,.16); opacity: 0; transition: opacity .2s; }
#landing.loading .bar { opacity: 1; }
#landing .bar i { display: block; width: 0; height: 100%; background: #e7b45a; transition: width .2s; }
#landing .err { min-height: 18px; margin: 14px 0 0; font-size: 13px; color: #e08f7a; white-space: pre-line; }
@media (max-width: 720px) {
	#landing h1 { font-size: 34px; }
	#landing .go { height: 64px; font-size: 19px; }
}
</style>
"""

LANDING = """
<div id="landing">
	<img class="poster" src="poster.jpg" alt="">
	<div class="veil"></div>
	<div class="panel">
		<div class="eyebrow">STICK WORLD</div>
		<h1>游戏内世界地图</h1>
		<p class="meta">丐版切片 · L3 全大陆 + 核心地区下钻 · WebGL · 约 <span id="size-mb">__GAME_SIZE_MB__</span> MB</p>
		<button id="start" class="go" type="button">下载并开始</button>
		<div class="bar"><i id="bar-fill"></i></div>
		<p class="err" id="err"></p>
	</div>
</div>
"""

LANDING_JS = """
<script>
(function () {
	const landing = document.getElementById('landing');
	const btn = document.getElementById('start');
	const bar = document.getElementById('bar-fill');
	const err = document.getElementById('err');
	function fail(msg) {
		btn.disabled = false;
		btn.textContent = '重试下载';
		landing.classList.remove('loading');
		err.textContent = msg;
	}
	btn.addEventListener('click', function () {
		if (landing.classList.contains('loading')) {
			return;
		}
		if (window.__stickMissing) {
			err.textContent = window.__stickMissing;
			return;
		}
		if (!window.__stickStartGame) {
			err.textContent = '启动器尚未就绪';
			return;
		}
		err.textContent = '';
		landing.classList.add('loading');
		btn.disabled = true;
		btn.textContent = '正在启动…';
		window.__stickStartGame(function (current, total) {
			if (current > 0 && total > 0) {
				const p = Math.min(100, Math.round(current / total * 100));
				bar.style.width = p + '%';
				btn.textContent = '下载中 ' + p + '%';
			}
		}).then(function () {
			landing.classList.add('done');
			setTimeout(function () { landing.remove(); }, 600);
		}, function (e) {
			fail(e && e.message ? e.message : '下载失败，请重试');
		});
	});
}());
</script>
"""

OLD_START = """	} else {
		setStatusMode('progress');
		engine.startGame({
			'onProgress': function (current, total) {
				if (current > 0 && total > 0) {
					statusProgress.value = current;
					statusProgress.max = total;
				} else {
					statusProgress.removeAttribute('value');
					statusProgress.removeAttribute('max');
				}
			},
		}).then(() => {
			setStatusMode('hidden');
		}, displayFailureNotice);
	}
}());"""

NEW_START = """	} else {
		// 启动页门控：点「下载并开始」后才拉 pck/wasm（见页面底部 landing 脚本）
		window.__stickStartGame = function (onProgress) {
			setStatusMode('progress');
			return engine.startGame({
				'onProgress': function (current, total) {
					if (current > 0 && total > 0) {
						statusProgress.value = current;
						statusProgress.max = total;
					} else {
						statusProgress.removeAttribute('value');
						statusProgress.removeAttribute('max');
					}
					if (onProgress) {
						onProgress(current, total);
					}
				},
			}).then(() => {
				setStatusMode('hidden');
			});
		};
	}
}());"""


def main() -> int:
	ap = argparse.ArgumentParser()
	ap.add_argument("html")
	ap.add_argument("--total-bytes", type=int, required=True)
	args = ap.parse_args()

	path = os.path.abspath(args.html)
	with open(path, encoding="utf-8") as f:
		doc = f.read()

	# 海报先落盘：即便 HTML 已注入，也要保证启动页背景存在（重跑导出时补齐）
	dst = os.path.join(os.path.dirname(path), "poster.jpg")
	shutil.copyfile(POSTER, dst)

	if "id=\"landing\"" in doc:
		print("already injected:", path)
		return 0
	for marker in ("</head>", "<body>", "const engine = new Engine(GODOT_CONFIG);", OLD_START):
		if marker not in doc:
			print("导出壳缺少预期标记，注入中止: %r" % marker[:60], file=sys.stderr)
			return 1

	size_mb = max(1, round(args.total_bytes / (1024 * 1024)))
	doc = doc.replace("</head>", CSS + "\t</head>", 1)
	doc = doc.replace("<body>", "<body>" + LANDING, 1)
	doc = doc.replace("__GAME_SIZE_MB__", str(size_mb), 1)
	doc = doc.replace(OLD_START, NEW_START, 1)
	doc = doc.replace("</body>", LANDING_JS + "\t</body>", 1)

	missing_marker = "			const missingMsg = 'Error\\nThe following features required to run Godot projects on the Web are missing:\\n';"
	if missing_marker in doc:
		doc = doc.replace(
			missing_marker,
			missing_marker + "\n\t\t\twindow.__stickMissing = missingMsg + missing.join('\\n');",
			1,
		)

	with open(path, "w", encoding="utf-8", newline="\n") as f:
		f.write(doc)

	print("landing injected: size=%dMB poster=%d bytes" % (size_mb, os.path.getsize(dst)))
	return 0


if __name__ == "__main__":
	raise SystemExit(main())
