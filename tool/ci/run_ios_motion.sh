#!/usr/bin/env bash
# CI：编译 tool/ci/ios_motion/main.swift，在模拟器里读出 UIKit 系统动画的参数与每帧位置。
# RUNTIME 形如 iOS-26-5，DEVICE 为模拟器名。结果写入 build/ios_motion/。
set -uo pipefail
out="build/ios_motion"; app="$out/Motion.app"; id="com.example.motion"
mkdir -p "$app"
xcrun -sdk iphonesimulator swiftc -parse-as-library -O -target "arm64-apple-ios17.0-simulator" \
  tool/ci/ios_motion/main.swift -o "$app/Motion" || exit 1
cat > "$app/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleExecutable</key><string>Motion</string>
<key>CFBundleName</key><string>Motion</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>17.0</string>
<key>LSRequiresIPhoneOS</key><true/>
<key>UILaunchScreen</key><dict/>
<key>UIDeviceFamily</key><array><integer>1</integer></array>
</dict></plist>
PLIST
codesign --force --sign - "$app"

udid="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
runtime, name = sys.argv[1:]
for key, devices in json.load(sys.stdin)["devices"].items():
    if key.endswith("." + runtime):
        match = [d for d in devices if d["name"] == name]
        print(match[0]["udid"] if match else "")
' "$RUNTIME" "$DEVICE")"
[[ -n "$udid" ]] || { echo "::error::没有找到模拟器 ${DEVICE}（${RUNTIME}）"; exit 1; }
xcrun simctl boot "$udid" || true
python3 -c 'import subprocess, sys; subprocess.run(["xcrun", "simctl", "bootstatus", sys.argv[1], "-b"], timeout=300, check=True)' "$udid"
sleep 20
xcrun simctl install "$udid" "$app" || exit 1

launch() {
  SIMCTL_CHILD_MODE="$1" python3 - "$udid" "$id" "${@:2}" <<'PY'
import subprocess, sys, threading, time
udid, bundle, *gesture = sys.argv[1:]
p = subprocess.Popen(["xcrun", "simctl", "launch", "--console-pty", "--terminate-running-process", udid, bundle],
                     stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
threading.Timer(180, p.kill).start()
done = False
for line in p.stdout:
    print(line, end="", flush=True)
    if "MOTION-READY" in line and gesture:
        time.sleep(1)
        # AXe 说明没有发出输入时才重试。
        for _ in range(5):
            r = subprocess.run(["axe", *gesture, "--udid", udid], capture_output=True, text=True)
            print(r.stdout, r.stderr, flush=True)
            if "No input was sent" not in r.stderr + r.stdout:
                break
            time.sleep(1)
    if "MOTION-DONE" in line:
        done = True
        break
p.kill()
sys.exit(0 if done else 1)
PY
}

status=0
launch auto || status=1
launch back-finish swipe --start-x 1 --start-y 500 --end-x 260 --end-y 500 --duration 0.6 || status=1
launch back-cancel swipe --start-x 1 --start-y 500 --end-x 90 --end-y 500 --duration 1.2 || status=1
launch swipe-delete swipe --start-x 380 --start-y 330 --end-x 20 --end-y 330 --duration 0.5 || status=1
xcrun simctl spawn "$udid" defaults write com.apple.Accessibility ReduceMotionEnabled -bool true
xcrun simctl spawn "$udid" notifyutil -p com.apple.accessibility.cache.reduce.motion
launch auto || status=1
data="$(xcrun simctl get_app_container "$udid" "$id" data)"
cp "$data"/Documents/*.json "$out/" || status=1
rm -rf "$app"
ls -la "$out"
exit "$status"
