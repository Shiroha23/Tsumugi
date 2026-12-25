#!/usr/bin/env python3
"""CI：把带示例数据的应用当普通应用跑，从外部点按、截图并读无障碍树。

应用是 integration_test/native_controls/main.dart，须已安装。
用法：tool/ci/ios_native_controls_probe.py <模拟器 UDID> <输出目录> <端口（不使用）> <截图前缀> <包标识>
每一步的结果写入 <前缀>-probe.json：点按后屏幕上有没有出现预期的文字，以及
手指放在各标签上时系统返回哪个元素（与旁白触摸浏览同一种查询）。单步失败记下来，不影响后面的步骤；
有任何一步不符合预期时退出码为 1。
"""

import json
import pathlib
import sys
import time

import ios_sim_control as sim

PREFIX, BUNDLE = sys.argv[4], sys.argv[5]
IPAD = PREFIX.startswith("ipad")
report = {"steps": {}, "hits": {}}
failed = []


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
    return None if IPAD else FALLBACK.get(text)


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


def step(name, target, expected, seconds=0.15):
    """点按标签为 target 的元素，等到出现 expected，截图。"""
    found = attempt(tree)
    point = fallback(target) if isinstance(found, str) else center(found, target)
    if point is None:
        ok, sent = False, f"没有找到「{target}」"
    else:
        sent = attempt(lambda: sim.tap(
            {"x": str(point[0]), "y": str(point[1]), "seconds": str(seconds)}))
        ok = wait_for(expected)
    time.sleep(1.5)
    attempt(lambda: sim.shot({"name": f"{PREFIX}-{name}"}))
    attempt(lambda: tree(f"{name}-tree"))
    report["steps"][name] = {"point": point, "expected": expected, "ok": ok, "sent": sent}
    if not ok:
        failed.append(name)


def hits(when, texts):
    found = attempt(lambda: tree(f"{when}-tree"))
    for text in texts:
        point = fallback(text) if isinstance(found, str) else center(found, text)
        key = f"{text}@{when}"
        if point is None:
            report["hits"][key] = "not in tree"
            failed.append(key)
            continue
        result = attempt(lambda: [
            f"{n.get('role')} {label(n)}"
            for n in nodes(json.loads(sim.element({"x": point[0], "y": point[1]})))][:1])
        ok = isinstance(result, list) and any(text in entry for entry in result)
        report["hits"][key] = {"point": point, "element": result, "ok": ok}
        if not ok:
            failed.append(key)


def launch():
    attempt(lambda: sim.run("xcrun", "simctl", "terminate", sim.UDID, BUNDLE))
    sim.run("xcrun", "simctl", "launch", sim.UDID, BUNDLE)
    if not wait_for("示例作品", 60):
        failed.append("launch")
        report["launch"] = attempt(lambda: len(tree()))
    time.sleep(3)


def shot(name):
    attempt(lambda: sim.shot({"name": f"{PREFIX}-{name}"}))


launch()
shot("library")
if IPAD:
    # 模拟器只能竖屏：820 宽时侧边栏浮在内容上，13 英寸的 iPad 上与内容并排（ios.md §3.3）。
    hits("library", ["显示侧边栏", *TABS])
    step("tab-sources", "源", "管理")
    step("tab-source-app", "示例漫画", "源菜单")
    hits("tab-source-app", ["显示侧边栏", "返回", "源菜单"])
    step("source-menu", "源菜单", "清除 Cookie")
    step("alert", "清除 Cookie", "取消")
    step("alert-closed", "取消", "本周热门")
    step("tab-me", "我的", "WebDAV")
    step("tab-history", "历史", "清除全部历史")
    step("tab-history-back", "返回", "WebDAV")
    step("tab-search", "搜索", "搜索收藏和所有源")

    launch()
    step("sidebar", "显示侧边栏", "隐藏侧边栏")
    hits("sidebar", ["隐藏侧边栏", "搜索", "收藏", "示例漫画", "源管理", "历史", "设置"])
    step("sidebar-hidden", "隐藏侧边栏", "显示侧边栏")

    def pick(name, target, expected):
        # 浮在内容上的侧边栏选中一项后会收起，先展开。
        found = attempt(tree)
        if not isinstance(found, str) and center(found, "隐藏侧边栏") is None:
            step(f"{name}-open", "显示侧边栏", "隐藏侧边栏")
        step(name, target, expected)

    pick("sidebar-source", "示例漫画", "本周热门")
    report["swipe"] = attempt(lambda: sim.send(
        "axe", "swipe", "--start-x", "780", "--start-y", "560", "--end-x", "560",
        "--end-y", "560", "--udid", sim.UDID))
    time.sleep(2)
    shot("sidebar-swiped")
    pick("sidebar-history", "历史", "清除全部历史")
    pick("sidebar-settings", "设置", "WebDAV")

    launch()
    attempt(lambda: sim.ui({"key": "appearance", "value": "dark"}))
    time.sleep(2)
    shot("dark-library")
    step("dark-sidebar", "显示侧边栏", "隐藏侧边栏")
    pick("dark-source", "示例漫画", "本周热门")
    attempt(lambda: sim.ui({"key": "appearance", "value": "light"}))
else:
    hits("library", TABS)
    report["swipe"] = attempt(lambda: sim.send(
        "axe", "swipe", "--start-x", "195", "--start-y", "600", "--end-x", "195",
        "--end-y", "330", "--udid", sim.UDID))
    time.sleep(2)
    shot("scrolled")
    hits("scrolled", TABS)

    launch()
    step("sources", "源", "管理")
    step("source-app", "示例漫画", "源菜单")
    hits("source-app-bar", ["返回", "源菜单"])
    step("source-menu", "源菜单", "清除 Cookie")
    step("alert", "清除 Cookie", "取消")
    step("alert-closed", "取消", "本周热门")
    step("back", "返回", "管理")
    step("manage", "管理", "导入源")
    step("manage-back", "返回", "管理")
    step("me", "我的", "WebDAV")
    step("history", "历史", "清除全部历史")
    step("action-sheet", "清除全部历史", "取消")

    launch()
    step("cover-menu", "示例作品 10", "取消收藏", seconds=1.5)
    launch()
    step("search", "搜索", "返回")

    launch()
    attempt(lambda: sim.ui({"key": "appearance", "value": "dark"}))
    time.sleep(2)
    shot("dark-library")
    step("dark-sources", "源", "管理")
    step("dark-source-app", "示例漫画", "源菜单")
    step("dark-source-menu", "源菜单", "清除 Cookie")
    attempt(lambda: sim.ui({"key": "appearance", "value": "light"}))

report["failed"] = failed
out = json.dumps(report, ensure_ascii=False, indent=1)
pathlib.Path(sim.output({"name": f"{PREFIX}-probe"}, ".json")).write_text(out, encoding="utf-8")
print(out)
sys.exit(1 if failed else 0)
