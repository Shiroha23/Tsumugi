#!/usr/bin/env bash
# CI：在 iOS 模拟器上核对系统控件与旧系统的回退，并取回截图（.github/workflows/device-tests.yml 的 ios-native-controls）。
# DEVICES 为「截图前缀=模拟器名」，多台用分号分隔；RUNTIME 形如 iOS-26-5。
# 截图、无障碍树与日志写入 build/ios_native_controls/。
#
# macOS 自带 bash 3.2：变量后面紧接中文标点时写成 ${name}。
set -uo pipefail

out="build/ios_native_controls"
port=8095
mkdir -p "$out"
status=0

find_udid() {
  xcrun simctl list devices available -j | python3 -c '
import json, sys
runtime, name = sys.argv[1:]
for key, devices in json.load(sys.stdin)["devices"].items():
    if key.endswith("." + runtime):
        # 没有同名的就取名称以此开头的，芯片代号随 Xcode 变化。
        match = [d for d in devices if d["name"] == name] or [
            d for d in devices if d["name"].startswith(name)]
        print(match[0]["udid"] if match else "")
' "$RUNTIME" "$1"
}

boot() {
  xcrun simctl boot "$1" 2>/dev/null || true
  # 模拟器偶尔启动后一直卡住，限时 5 分钟。
  python3 -c 'import subprocess, sys; subprocess.run(["xcrun", "simctl", "bootstatus", sys.argv[1], "-b"], timeout=300, check=True)' "$1"
  # 固定状态栏，便于比较截图。
  xcrun simctl status_bar "$1" override --time 9:41 --batteryState charged --batteryLevel 100 || true
}

# 把带示例数据的应用当普通应用运行，核对触摸与读屏（见 ios_native_controls_probe.py）。
probe() {
  local prefix="$1" udid="$2" app="build/ios/iphonesimulator/Runner.app"
  if [[ ! -d "build/ios_native_controls_probe.app" ]]; then
    flutter build ios --simulator --debug -t integration_test/native_controls/main.dart \
      && cp -R "$app" "build/ios_native_controls_probe.app" || { status=1; return; }
  fi
  local bundle
  bundle="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "build/ios_native_controls_probe.app/Info.plist")"
  xcrun simctl install "$udid" "build/ios_native_controls_probe.app"
  python3 tool/ci/ios_native_controls_probe.py "$udid" "$out" "$port" "$prefix" "$bundle" \
    2>&1 | tee "$out/$prefix-probe.log"
  (( PIPESTATUS[0] == 0 )) || { echo "::error::${prefix} 探测失败"; status=1; }
  xcrun simctl terminate "$udid" "$bundle" || true
}

IFS=';' read -ra entries <<< "$DEVICES"
for entry in "${entries[@]}"; do
  prefix="${entry%%=*}"
  name="${entry#*=}"
  udid="$(find_udid "$name")"
  if [[ -z "$udid" ]]; then
    echo "::error::没有找到模拟器 ${name}（${RUNTIME}）"
    xcrun simctl list devices available
    status=1
    continue
  fi
  echo "::group::$prefix ($name, $udid)"
  boot "$udid"
  probe "$prefix" "$udid"
  xcrun simctl shutdown "$udid" || true
  echo "::endgroup::"
done
rm -rf "build/ios_native_controls_probe.app"
# 登记随包组件的许可证时要用实际解析到的版本。
find ios -name Package.resolved -exec cp {} "$out/Package.resolved" \;
cp ios/Podfile.lock "$out/" 2>/dev/null || true
exit "$status"
