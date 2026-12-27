#!/usr/bin/env bash
# 检查 iOS 构建产物里没有测试代码（docs/architecture.md §5.4）。
#
# 用法：tool/release/check_ios_no_test_code.sh <Runner.app>
set -euo pipefail

app="${1:?usage: check_ios_no_test_code.sh <Runner.app>}"
[[ -f "$app/Runner" && -f "$app/Frameworks/App.framework/App" ]] || {
  echo "::error::$app 不是完整的应用" >&2
  exit 1
}
if found="$(LC_ALL=C grep -rlaE 'integration_test|IntegrationTestPlugin|FLTIntegrationTestRunner' "$app")"; then
  echo "::error::应用里有测试代码：$found" >&2
  exit 1
fi
echo "没有测试代码：$app"
