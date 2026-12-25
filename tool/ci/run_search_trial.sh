#!/usr/bin/env bash
# CI：在 iOS 26 模拟器里运行搜索试用页并录屏。demo 由应用自己开关搜索；touch 用 AXe 真实点按。
set -uo pipefail
out=build/search_trial; mkdir -p "$out"; id=io.github.tsumugi.tsumugi.trial2
udid="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
for key, devices in json.load(sys.stdin)["devices"].items():
    if key.endswith(".iOS-26-5"):
        print(next(d["udid"] for d in devices if d["name"] == "iPhone 17e"))
')"
xcrun simctl boot "$udid"; xcrun simctl bootstatus "$udid" -b
xcrun simctl spawn "$udid" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
xcrun simctl install "$udid" build/ios/iphonesimulator/Runner.app || exit 1
rec() { xcrun simctl io "$udid" recordVideo --codec=h264 --force "$out/$1.mp4" & recpid=$!; sleep 2; }
stop() { kill -INT "$recpid"; wait "$recpid"; }
tree() { axe describe-ui --udid "$udid" > "$out/$1.json"; }
point() { python3 - "$out/$1.json" "${@:2}" <<'PY'
import json, sys
labels = sys.argv[2:]
def walk(n):
    if isinstance(n, list):
        for c in n: yield from walk(c)
    elif isinstance(n, dict):
        yield n
        yield from walk(n.get("children") or [])
hits = [n for n in walk(json.load(open(sys.argv[1]))) if (n.get("AXLabel") or "") in labels and n.get("frame")]
if hits:
    f = hits[-1]["frame"]
    print(int(f["x"] + f["width"] / 2), int(f["y"] + f["height"] / 2))
PY
}
tap() { echo "点 $1 $2"; axe tap -x "$1" -y "$2" --udid "$udid"; }
launch() { xcrun simctl terminate "$udid" "$id" 2>/dev/null; xcrun simctl launch --stdout="$PWD/$out/$1.log" --stderr="$PWD/$out/$1.err" "$udid" "$id"; sleep "$2"; }

SIMCTL_CHILD_SEARCH_DEMO=0 launch warmup 25
rec demo; SIMCTL_CHILD_SEARCH_DEMO=1 launch demo 24; stop

SIMCTL_CHILD_SEARCH_DEMO=0 launch touch 12; tree touch-start
rec touch
read -r x y < <(point touch-start 搜索 Search); tap "${x:-338}" "${y:-792}"; sleep 4
xcrun simctl io "$udid" screenshot "$out/touch-open.png"; tree touch-open
axe type xk --udid "$udid"; sleep 2
xcrun simctl io "$udid" screenshot "$out/touch-typed.png"; tree touch-typed
read -r x y < <(point touch-typed 关闭 Close 取消 Cancel close); echo "关闭按钮：${x:-没找到} ${y:-}"
[[ -n "${x:-}" ]] && tap "$x" "$y"; sleep 4
xcrun simctl io "$udid" screenshot "$out/touch-closed.png"; tree touch-closed
stop
swiftc -O tool/ci/video_sheet.swift -o "$out/sheet"
"$out/sheet" "$out/demo.mp4" "$out/demo-1s.png" 0 0.8 40
"$out/sheet" "$out/touch.mp4" "$out/touch-open-frames.png" 1.5 0.1 40
"$out/sheet" "$out/touch.mp4" "$out/touch-1s.png" 0 0.5 40
rm "$out/sheet"; ls -la "$out"
