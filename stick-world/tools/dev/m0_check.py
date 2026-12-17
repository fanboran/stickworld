"""M0 灰盒街道回归。每个场景独立运行，核对退出码、脚本错误和末段断言。"""
import os
from pathlib import Path
import shutil
import subprocess
import sys


PROJECT = Path(__file__).resolve().parents[2]
GODOT = (os.getenv("GODOT_BIN") or shutil.which("godot4") or shutil.which("godot")
         or r"F:\SteamLibrary\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe")
CASES = {
    "space": ("room_blockout", "--check", "PASS 同一扇门返回主路"),
    "traffic": ("room_blockout", "--check-traffic", "PASS 玩家侧移后巡行住户继续走"),
    "crowd": ("room_blockout", "--check-crowd", "[m0-flow] progressed="),
    "stairs": ("stairs", "--check-stairs", "PASS street restored"),
    "commute": ("commute", "--check-commute", "ok=true"),
    "sawmill": ("sawmill", "--check-sawmill", "ok=true"),
    "crew": ("crew", "--check-crew", "ok=true"),
    "block": ("block", "--check-block", "ok=true"),
    "delivery": ("block", "--check-delivery", "ok=true"),
    "freight": ("freight", "--check-freight", "ok=true"),
    "bootstrap": ("freight", "--bootstrap", "ok=true"),
    "manual": ("freight", "--check-manual", "ok=true"),
    "diversion": ("freight", "--check-diversion", "ok=true"),
}


# 住宅组需要先导出带家具和门扇的 GLB，默认灰盒回归仍可独立运行。
HOUSING = {
    "visitors": ("visitors", "--check-living", "ok=true"),
    "visitors-cancel": ("visitors", "--cancel", "ok=true"),
    "living": ("living", "--check-living", "ok=true"),
    **{f"passage-{mode}": ("passage", f"--{mode}", "ok=true")
       for mode in ("moving", "passing", "moving-blocked")},
    "passage": ("passage", "--check-living", "ok=true"),
    **{f"passage-{side}": ("passage", f"--block-{side}", "ok=true")
       for side in ("left", "right", "both", "approach")},
}


def check(name):
    scene, flag, marker = (HOUSING if name in HOUSING else CASES)[name]
    cmd = [GODOT, "--headless", "--audio-driver", "Dummy", "--fixed-fps", "30",
           "--path", str(PROJECT), f"res://tests/dev/m0_{scene}.tscn", "--", flag]
    try:
        run = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                             encoding="utf-8", errors="replace", timeout=180,
                             creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    except (OSError, subprocess.TimeoutExpired) as error:
        print(name, error, flush=True)
        return False
    log = run.stdout
    passed = run.returncode == 0 and marker in log and "ERROR:" not in log and "instances were leaked" not in log
    print(name, log.strip().splitlines()[-1] if passed else f"FAIL {run.returncode}\n{log}", flush=True)
    return passed


if __name__ == "__main__":
    selected = sys.argv[1:] or list(CASES)
    if selected == ["housing"]:
        selected = list(HOUSING)
    if set(selected) - CASES.keys() - HOUSING.keys():
        sys.exit("可选场景 " + ", ".join([*CASES, "housing", *HOUSING]))
    failed = [case for case in selected if not check(case)]
    if failed:
        sys.exit("FAIL " + ", ".join(failed))
