#!/usr/bin/env bash
# CI：预先安装 Android SDK 包（模拟器、系统镜像），下载损坏时清理后重试（.github/workflows/device-tests.yml）。
#
# 用法：tool/ci/install_android_packages.sh <sdkmanager 包名…>
#
# android-emulator-runner 自己也会安装这些包，但只试一次：镜像下载不完整时（`Error reading Zip content from a
# SeekableByteChannel`）模拟器还没启动任务就失败。这里装好之后，它的安装步骤发现包已存在，不再下载。
# 重试只覆盖下载安装，不涉及测试；每次失败都留下警告，次数用完按失败处理。
set -uo pipefail

attempts="${INSTALL_ATTEMPTS:-3}"
delay_s="${INSTALL_RETRY_DELAY:-10}"
sdk="${ANDROID_HOME:?ANDROID_HOME 未设置}"
sdkmanager="${SDKMANAGER:-$sdk/cmdline-tools/latest/bin/sdkmanager}"

# yes 被 SIGPIPE 结束属于正常，不看它的退出码。
(yes || true) 2>/dev/null | "$sdkmanager" --licenses > /dev/null

for package in "$@"; do
  attempt=1
  # 进度条很长，标准输出丢弃；错误信息在标准错误里。
  until "$sdkmanager" --install "$package" > /dev/null; do
    if (( attempt >= attempts )); then
      echo "::error::${package} 安装失败，已尝试 ${attempt} 次"
      exit 1
    fi
    echo "::warning::${package} 第 ${attempt} 次安装失败，清理下载缓存后重试"
    # 不完整的压缩包留在这里会被续用。
    rm -rf "$sdk/.temp" "$sdk/.downloadIntermediates"
    sleep "$delay_s"
    attempt=$((attempt + 1))
  done
  echo "${package} 已安装（第 ${attempt} 次）"
done
