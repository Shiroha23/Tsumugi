#!/usr/bin/env bash
# 打 iOS 发布包之前去掉只供测试用的依赖（docs/architecture.md §5.4）。
#
# Flutter 在 Android 与 Windows 的 release 构建里会排除 dev_dependencies 中的插件，iOS 还不会：
# integration_test 的原生代码会被链接进 Runner。这里改的是 CI 工作区里的 pubspec.yaml，不提交。
# 要在 build_runner 之后、`flutter build ios` 之前运行。
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../.."
flutter pub remove integration_test flutter_driver
if grep -q integration_test ios/Runner/GeneratedPluginRegistrant.m; then
  echo "::error::GeneratedPluginRegistrant.m 里仍有 integration_test" >&2
  exit 1
fi
