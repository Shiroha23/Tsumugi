#!/usr/bin/env python3
"""CI：把原生控件小样当普通应用跑，从外部点按并读无障碍树。

不经过 Flutter 的测试绑定：它既不把语义树交给系统，也会转发触摸，结果不能代表真实应用。
用法：tool/ci/ios_native_controls_probe.py <模拟器 UDID> <输出目录> <端口（不使用）> <截图前缀> <包标识>
应用须已安装。结果写入 <前缀>-probe.json，每次点按后各截一张图。
"""

import json
import pathlib
import sys
import time

import ios_sim_control as sim

PREFIX, BUNDLE = sys.argv[4], sys.argv[5]
report = {"touch": {}, "hits": {}}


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


def center(found, text):
    """标签为 text 的元素中，取第一个有大小的；同名时控件先于它旁边的文字。"""
    for node in sorted(found, key=lambda n: n.get("role") == "AXStaticText"):
        frame = node.get("frame") or {}
        if label(node) == text and frame.get("width") and frame.get("height"):
            return (round(frame["x"] + frame["width"] / 2),
                    round(frame["y"] + frame["height"] / 2))
    return None


def events(found):
    return next((label(n) for n in found if label(n).startswith("事件：")), None)


def attempt(action):
    try:
        return action()
    except Exception as error:  # 单步失败记下来，继续后面的步骤。
        return f"error: {error}"


def shot(name):
    return attempt(lambda: sim.shot({"name": f"{PREFIX}-probe-{name}"}))


def hits(found, when):
    for text in ["返回", "更多", "漫画", "自动同步", "继续阅读 · 第 12 话", "收藏", "源", "我的",
                 "Search", "Flutter 按钮"]:
        point = center(found, text)
        if point is None:
            report["hits"][f"{text}@{when}"] = "not in tree"
            continue
        result = attempt(lambda: [
            f"{n.get('role')} {label(n)}"
            for n in nodes(json.loads(sim.element({"x": point[0], "y": point[1]})))][:1])
        report["hits"][f"{text}@{when}"] = [point, result]


attempt(lambda: sim.run("xcrun", "simctl", "launch", sim.UDID, BUNDLE))
time.sleep(12)
start = tree("probe-tree")
report["flutter_semantics"] = any("示例作品" in label(n) for n in start)
report["start"] = events(start)
shot("start")
hits(start, "top")

points = {name: center(start, text) for name, text in {
    "flutter": "Flutter 按钮", "switch": "自动同步", "segment": "小说",
    "primary": "继续阅读 · 第 12 话", "back": "返回", "tab": "源"}.items()}
for name, point in points.items():
    if point is None:
        report["touch"][name] = "not in tree"
        continue
    sent = attempt(lambda: sim.tap({"x": str(point[0]), "y": str(point[1]), "seconds": "0.15"}))
    time.sleep(2)
    shot(f"touch-{name}")
    report["touch"][name] = {"point": point, "sent": sent, "events": attempt(lambda: events(tree()))}

# 标签栏浮在滚动内容上：滚动后再查一次触摸浏览能否读到。
before = center(start, "Flutter 按钮")
for _ in range(4):
    report["swipe"] = attempt(lambda: sim.send(
        "axe", "swipe", "--start-x", "195", "--start-y", "600", "--end-x", "195",
        "--end-y", "330", "--udid", sim.UDID))
    time.sleep(3)
    moved = attempt(tree)
    if not isinstance(moved, str) and center(moved, "Flutter 按钮") != before:
        shot("scrolled")
        hits(moved, "scrolled")
        break
else:
    report["scrolled"] = "没有滚动，未核对"

menu = center(start, "更多")
if menu:
    report["menu"] = attempt(lambda: sim.tap({"x": str(menu[0]), "y": str(menu[1]), "seconds": "0.15"}))
    time.sleep(2)
    shot("menu")
    opened = attempt(lambda: tree("probe-menu"))
    if not isinstance(opened, str):
        report["menu_items"] = [label(n) for n in opened if label(n) in ("全部暂停", "清空")]
        item = center(opened, "全部暂停")
        if item:
            attempt(lambda: sim.tap({"x": str(item[0]), "y": str(item[1]), "seconds": "0.15"}))
            time.sleep(2)
            shot("after-menu")

out = json.dumps(report, ensure_ascii=False, indent=1)
pathlib.Path(sim.output({"name": f"{PREFIX}-probe"}, ".json")).write_text(out, encoding="utf-8")
print("SPIKE_PROBE " + json.dumps(report, ensure_ascii=False))
