#!/usr/bin/env python3
"""CI：把带示例数据的应用当普通应用跑，只做必须由系统控件接收真实触摸、或要读无障碍树的几步。

应用是 integration_test/native_controls/main.dart，须已安装；其余页面由
integration_test/ios_screens_test.dart 在应用内点按。
用法：tool/ci/ios_native_controls_probe.py <模拟器 UDID> <输出目录> <端口（不使用）> <截图前缀> <包标识>

每一步单独启动应用，直接打开所需的页面，互不影响。结果写入 <前缀>-probe.json：点按后屏幕上有没有出现
预期的文字，以及手指放在各标签上时系统返回哪个元素（与旁白触摸浏览同一种查询）。
有任何一步不符合预期时退出码为 1。

点按工具（AXe）在慢机器上会失手，之后拒绝再发送任何输入，因为手指可能还按着。这时重启模拟器
（手指随之抬起），删除它的停用标记，再重做这一步。点按没有报错而界面没有反应时不重试，算作失败，
以免掩盖界面的问题。
"""

import json
import os
import pathlib
import sys
import tempfile
import time

import ios_sim_control as sim

PREFIX, BUNDLE = sys.argv[4], sys.argv[5]
IPAD = PREFIX.startswith("ipad")
WIDE = PREFIX.endswith("wide")
NATIVE = "26" in PREFIX
report = {"steps": {}, "hits": {}, "recoveries": []}

# 超过后不再重做失手的步骤，工作流的时限见 device-tests.yml。
DEADLINE = time.time() + 25 * 60
TRIES = 3
MAX_RECOVERIES = 5


def nodes(tree):
    if isinstance(tree, list):
        for item in tree:
            yield from nodes(item)
    elif isinstance(tree, dict):
        yield tree
        yield from nodes(tree.get("children") or [])


def tree(name=None):
    text = sim.run("axe", "describe-ui", "--udid", sim.UDID)
    if name:
        pathlib.Path(sim.output({"name": f"{PREFIX}-{name}"}, ".json")).write_text(
            text, encoding="utf-8")
    return list(nodes(json.loads(text)))


def label(node):
    return node.get("AXLabel") or ""


TABS = ["收藏", "源", "我的", "搜索"]

# 取不到无障碍树时按位置点按（iPhone 17e，390×844，iOS 26 的布局，ios.md §3.1、§3.2）。
FALLBACK = {
    "收藏": (67, 792), "源": (160, 792), "我的": (253, 792), "搜索": (338, 792),
    "返回": (38, 75), "源菜单": (352, 75), "管理": (345, 75), "清除全部历史": (352, 75),
}


def fallback(text):
    # iOS 18 的标签栏位置不同，别的机型也不适用。
    return FALLBACK.get(text) if PREFIX == "iphone26" else None


def center(found, text):
    """标签以 text 开头的元素中，取第一个有大小的；完全相同的优先。

    标签栏的名称与页面标题相同：iPhone 取最靠下的一个，iPad 的导航在上方，取最靠上的。
    """
    matches = [n for n in found if label(n).startswith(text)]
    if text in TABS:
        matches.sort(key=lambda n: (1 if IPAD else -1) * ((n.get("frame") or {}).get("y") or 0))
        matches = matches[:1]
    for node in sorted(matches, key=lambda n: label(n) != text):
        frame = node.get("frame") or {}
        if frame.get("width") and frame.get("height"):
            return (round(frame["x"] + frame["width"] / 2),
                    round(frame["y"] + frame["height"] / 2))
    return None


def attempt(action):
    try:
        return action()
    except Exception as error:
        return f"error: {error}"


def wait_for(text, timeout=20):
    """等到界面上出现 text；菜单与弹窗的动画、慢机器都需要时间。"""
    end = time.time() + timeout
    while True:
        found = attempt(tree)
        if not isinstance(found, str) and center(found, text):
            return True
        if time.time() > end:
            return False
        time.sleep(1)


class ToolFailure(Exception):
    """点按工具没能完成操作，与界面无关。"""


def recover(reason):
    """点按工具停用后恢复：重启模拟器，手指不会再按着，才能删除停用标记。"""
    report["recoveries"].append(reason[-300:])
    print(f"恢复点按工具：{reason}", flush=True)
    attempt(lambda: sim.run("xcrun", "simctl", "shutdown", sim.UDID, timeout=120))
    sim.run("xcrun", "simctl", "boot", sim.UDID, timeout=120)
    sim.run("xcrun", "simctl", "bootstatus", sim.UDID, "-b", timeout=300)
    attempt(lambda: sim.run(
        "xcrun", "simctl", "status_bar", sim.UDID, "override", "--time", "9:41",
        "--batteryState", "charged", "--batteryLevel", "100"))
    for marker in pathlib.Path(tempfile.gettempdir()).glob("axe-hid-*/*.quarantine.json"):
        print(f"{marker}: {marker.read_text(errors='replace')[:500]}", flush=True)
        marker.unlink()


def launch(scene, covers, dark):
    markers = {"library": "示例作品", "source": "本周热门", "history": "清除全部历史"}
    attempt(lambda: sim.run("xcrun", "simctl", "terminate", sim.UDID, BUNDLE))
    sim.ui({"key": "appearance", "value": "dark" if dark else "light"})
    os.environ["SIMCTL_CHILD_TSUMUGI_SCENE"] = scene
    os.environ["SIMCTL_CHILD_TSUMUGI_COVERS"] = "1" if covers else "0"
    sim.run("xcrun", "simctl", "launch", sim.UDID, BUNDLE)
    ok = wait_for(markers[scene], 60)
    time.sleep(2)
    return ok


def landscape():
    found = attempt(tree)
    frame = {} if isinstance(found, str) or not found else found[0].get("frame") or {}
    return (frame.get("width") or 0) > (frame.get("height") or 0)


def turn(direction):
    try:
        sim.send("axe", "rotate", direction, "--udid", sim.UDID)
    except Exception as error:
        raise ToolFailure(str(error)) from error
    time.sleep(2)


def swipe():
    try:
        sim.send("axe", "swipe", "--start-x", "195", "--start-y", "600",
                 "--end-x", "195", "--end-y", "330", "--udid", sim.UDID)
    except Exception as error:
        raise ToolFailure(str(error)) from error
    time.sleep(2)


def press(target, expected, seconds=0.15):
    """点按标签为 target 的元素，等到出现 expected。返回失败的原因，成功时为 None。"""
    wait_for(target, 8)
    found = attempt(tree)
    point = fallback(target) if isinstance(found, str) else center(found, target)
    if point is None:
        return f"没有找到「{target}」"
    try:
        sim.tap({"x": str(point[0]), "y": str(point[1]), "seconds": str(seconds)})
    except Exception as error:
        # 报错时可能已经点到了。
        if not wait_for(expected, 8):
            raise ToolFailure(str(error)) from error
        return None
    return None if wait_for(expected) else f"点按「{target}」{point} 后没有出现「{expected}」"


def hits(when, texts):
    found = attempt(tree)
    for text in texts:
        point = fallback(text) if isinstance(found, str) else center(found, text)
        key = f"{text}@{when}"
        if point is None:
            report["hits"][key] = {"ok": False, "element": "not in tree"}
            continue
        result = attempt(lambda: [
            f"{n.get('role')} {label(n)}"
            for n in nodes(json.loads(sim.element({"x": point[0], "y": point[1]})))][:1])
        ok = isinstance(result, list) and any(text in entry for entry in result)
        report["hits"][key] = {"point": point, "element": result, "ok": ok}


def step(name, *taps, scene="library", covers=False, dark=False, wide=False,
         scroll=False, touch=()):
    """重新启动应用，依次点按 taps（目标、预期文字、按住秒数），截图。touch 为截图后要查询的标签。"""
    problem, turned = None, False
    for number in range(1, TRIES + 1):
        try:
            if turned:
                turned = False
                attempt(lambda: turn("right"))
            problem = None if launch(scene, covers, dark) else "应用没有显示目标页面"
            if problem is None and wide:
                turn("left")
                turned = True
                if not landscape():
                    problem = "没有转成横屏"
            if problem is None and scroll:
                swipe()
            for tap in taps if problem is None else ():
                problem = press(*tap)
                if problem:
                    break
            break
        except ToolFailure as error:
            problem = f"点按工具失手：{error}"
            if time.time() > DEADLINE or len(report["recoveries"]) >= MAX_RECOVERIES:
                break
            attempt(lambda: recover(str(error)))
        except Exception as error:
            problem = f"{type(error).__name__}: {error}"
            break
    time.sleep(1.5)
    attempt(lambda: sim.shot({"name": f"{PREFIX}-{name}"}))
    attempt(lambda: tree(f"{name}-tree"))
    if problem is None and touch:
        hits(name, touch)
    if turned:
        attempt(lambda: turn("right"))
    report["steps"][name] = {"ok": problem is None, "problem": problem, "tries": number}
    print(f"{name}: {problem or 'ok'}（第 {number} 次）", flush=True)


MENU = ("源菜单", "清除 Cookie")
OPEN = ("显示侧边栏", "隐藏侧边栏")


def menus():
    for dark in (False, True):
        suffix = "-dark" if dark else ""
        step(f"source-menu{suffix}", MENU, scene="source", dark=dark)
        if IPAD:
            step(f"source-menu-landscape{suffix}", MENU, scene="source", dark=dark, wide=True)
    step("alert", MENU, ("清除 Cookie", "取消"), scene="source")
    step("alert-closed", MENU, ("清除 Cookie", "取消"), ("取消", "源菜单"), scene="source")


def covers():
    # 旧系统的菜单由 Flutter 绘制，在应用内测。
    for picture in (True, False):
        for dark in (False, True):
            step(f"cover-menu-{'image' if picture else 'plain'}{'-dark' if dark else ''}",
                 ("示例作品 10", "取消收藏", 1.5), covers=picture, dark=dark)


# 缺的截图放在最前面，时间不够时先保住它们。
if NATIVE and not WIDE:
    covers()
menus()
if IPAD:
    step("library", touch=["显示侧边栏", *TABS])
    step("source-app", scene="source", touch=["显示侧边栏", "返回", "源菜单"])
    step("sidebar", OPEN,
         touch=["隐藏侧边栏", "搜索", "收藏", "示例漫画", "源管理", "历史", "设置"])
    step("sidebar-hidden", OPEN, ("隐藏侧边栏", "显示侧边栏"))
    step("sidebar-source", OPEN, ("示例漫画", "本周热门"))
    step("sidebar-history", OPEN, ("历史", "清除全部历史"))
    step("sidebar-settings", OPEN, ("设置", "WebDAV"))
    if not WIDE:
        step("tab-sources", ("源", "管理"))
        step("tab-me", ("我的", "WebDAV"))
        step("tab-search", ("搜索", "搜索收藏和所有源"))
else:
    step("library", touch=TABS)
    step("scrolled", scroll=True, touch=TABS)
    step("source-app", scene="source", touch=["返回", "源菜单"])
    step("back", ("返回", "管理"), scene="source")
    step("tab-sources", ("源", "管理"))
    step("manage", ("源", "管理"), ("管理", "导入源"))
    step("tab-me", ("我的", "WebDAV"))
    step("tab-search", ("搜索", "返回"))
    step("action-sheet", ("清除全部历史", "取消"), scene="history")
attempt(lambda: sim.ui({"key": "appearance", "value": "light"}))

failed = [name for group in ("steps", "hits") for name, result in report[group].items()
          if not result["ok"]]
report["failed"] = failed
out = json.dumps(report, ensure_ascii=False, indent=1)
pathlib.Path(sim.output({"name": f"{PREFIX}-probe"}, ".json")).write_text(out, encoding="utf-8")
print(out)
sys.exit(1 if failed else 0)
