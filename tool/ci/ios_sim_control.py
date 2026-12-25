#!/usr/bin/env python3
"""CI：让 iOS 模拟器里的集成测试请电脑（macOS runner）代做它自己做不到的事。

integration_test 的截图拿不到系统合成的结果（原生视图、液态玻璃），`WidgetTester` 的手势也到不了
原生视图，所以测试经本机 HTTP 请求本脚本，由 `xcrun simctl` 截屏、录屏、改系统外观，
由 AXe（命令行工具，工作流固定版本下载，不随应用分发）点按与读取无障碍树。

只监听 127.0.0.1，只在 CI 的 runner 上运行。用法：
  tool/ci/ios_sim_control.py <模拟器 UDID> <输出目录> [端口]

环境变量 SHOT_PREFIX 加在所有输出文件名前面（区分机型）。

接口（全部为 GET，成功返回 200 与文本，失败返回 500 与命令输出）：
  /shot?name=a             整屏截图 a.png
  /record?name=a           开始录屏 a.mp4；/record_stop 结束
  /ui?key=appearance&value=dark   simctl ui（appearance / increase_contrast / content_size）
  /rotate?to=left          转动模拟器（left / right）
  /access?key=reduce_transparency&value=1   辅助功能开关（另有 bold_text、reduce_motion）
  /tap?x=1&y=2             点按（逻辑坐标）；带 seconds 时为长按
  /tap_label?label=取消    点按无障碍标签为该文字的元素
  /tree?name=a             无障碍树写入 a.json
  /element?x=1&y=2         该点的无障碍元素（与旁白触摸浏览同一种查询），返回 JSON
"""

import os
import pathlib
import re
import select
import signal
import subprocess
import sys
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qsl, urlsplit

UDID = sys.argv[1]
OUT = pathlib.Path(sys.argv[2])
PORT = int(sys.argv[3]) if len(sys.argv) > 3 else 8095
OUT.mkdir(parents=True, exist_ok=True)

# 键与通知名来自 iOS 的 libAccessibility；是否生效由测试在应用内读回系统设置来确认。
ACCESS = {
    "reduce_transparency": (
        "EnhancedBackgroundContrastEnabled",
        "com.apple.accessibility.cache.enhance.background.contrast",
    ),
    "bold_text": (
        "EnhancedTextLegibilityEnabled",
        "com.apple.accessibility.cache.enhance.text.legibility",
    ),
    "reduce_motion": (
        "ReduceMotionEnabled",
        "com.apple.accessibility.cache.reduce.motion",
    ),
}

recording = None


def run(*command, timeout=60):
    result = subprocess.run(
        command, capture_output=True, text=True, timeout=timeout, check=False
    )
    if result.returncode != 0:
        raise RuntimeError(f"{' '.join(command)}\n{result.stdout}{result.stderr}")
    return result.stdout


def output(query, suffix):
    name = query["name"]
    if not re.fullmatch(r"[a-z0-9-]+", name):
        raise ValueError(f"文件名只能是小写字母、数字和连字符：{name}")
    return str(OUT / f"{os.environ.get('SHOT_PREFIX', '')}{name}{suffix}")


def shot(q):
    return run("xcrun", "simctl", "io", UDID, "screenshot", output(q, ".png"))


def record(q):
    global recording
    recording = subprocess.Popen(
        ["xcrun", "simctl", "io", UDID, "recordVideo", "--codec=h264", "--force",
         output(q, ".mp4")],
        stderr=subprocess.PIPE, text=True,
    )
    # 真正开始录制时 simctl 会输出 Recording started；太早操作会漏掉开头。
    ready, _, _ = select.select([recording.stderr], [], [], 40)
    line = recording.stderr.readline().strip() if ready else "no output"
    time.sleep(1)
    return f"recording: {line}"


def record_stop(_):
    global recording
    if recording is not None:
        recording.send_signal(signal.SIGINT)
        recording.wait(timeout=30)
        recording = None
    return "stopped"


def ui(q):
    return run("xcrun", "simctl", "ui", UDID, q["key"], q["value"])


def rotate(q):
    if q["to"] not in ("left", "right"):
        raise ValueError(q["to"])
    return run("axe", "rotate", q["to"], "--udid", UDID)


def access(q):
    key, notification = ACCESS[q["key"]]
    value = "true" if q["value"] == "1" else "false"
    run("xcrun", "simctl", "spawn", UDID, "defaults", "write",
        "com.apple.Accessibility", key, "-bool", value)
    return run("xcrun", "simctl", "spawn", UDID, "notifyutil", "-p", notification)


def send(*command):
    """AXe 在慢机器上可能来不及列出显示器而拒绝输入。它说明没有发出任何输入时才重试。"""
    for attempt in range(10):
        try:
            return run(*command)
        except RuntimeError as error:
            if "No input was sent" not in str(error) or attempt == 9:
                raise
            print(f"retry {attempt + 1}: {error}", flush=True)
            time.sleep(2)


def tap(q):
    if "seconds" in q:
        return send("axe", "touch", "-x", q["x"], "-y", q["y"], "--down", "--up",
                    "--delay", q["seconds"], "--udid", UDID)
    return send("axe", "tap", "-x", q["x"], "-y", q["y"], "--udid", UDID)


def tap_label(q):
    return send("axe", "tap", "--label", q["label"], "--wait-timeout", "5",
                "--udid", UDID)


def tree(q):
    text = run("axe", "describe-ui", "--udid", UDID)
    pathlib.Path(output(q, ".json")).write_text(text, encoding="utf-8")
    return f"{len(text)}"


def element(q):
    return run("axe", "describe-ui", "--point", f"{q['x']},{q['y']}", "--udid", UDID)


ROUTES = {
    "/shot": shot,
    "/record": record,
    "/record_stop": record_stop,
    "/ui": ui,
    "/rotate": rotate,
    "/access": access,
    "/tap": tap,
    "/tap_label": tap_label,
    "/tree": tree,
    "/element": element,
}


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlsplit(self.path)
        try:
            status, body = 200, ROUTES[url.path](dict(parse_qsl(url.query)))
        except Exception as error:  # 任何失败都回给测试，由测试决定是否继续。
            status, body = 500, f"{type(error).__name__}: {error}"
        print(f"{self.path} -> {status} {body[:300]}", flush=True)
        data = body.encode()
        self.send_response(status)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *_):
        pass


if __name__ == "__main__":
    print(f"ready on 127.0.0.1:{PORT} for {UDID}", flush=True)
    HTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
