#!/usr/bin/env bash
# 检查 APK 用的是正式签名（docs/architecture.md §6「Android 签名」）。
#
# 用法：tool/release/check_android_signature.sh <apk>...
#   证书的 SHA-256 指纹必须与 android_cert.sha256 一致，且只有一个签名者。
#   apksigner 取自 APKSIGNER，缺省用 ANDROID_HOME 下最新的 build-tools。
set -euo pipefail

(($#)) || { echo "usage: check_android_signature.sh <apk>..." >&2; exit 2; }
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
apksigner="${APKSIGNER:-$(ls -d "${ANDROID_HOME:?}"/build-tools/*/apksigner | sort -V | tail -n 1)}"
# 文件不存在时也继续，先把实际指纹打印出来再报错：首次配置密钥时从这里取值。
expected="$(cat "$here/android_cert.sha256" 2> /dev/null | tr -d '\r\n' || true)"

failed=0
for apk in "$@"; do
  certs="$("$apksigner" verify --print-certs "$apk" | tr -d '\r')"
  actual="$(sed -nE 's/^.*certificate SHA-256 digest: ([0-9a-f]{64})$/\1/p' <<< "$certs")"
  echo "$(basename "$apk")：证书 SHA-256 ${actual//$'\n'/ }"
  if [[ ! "$expected" =~ ^[0-9a-f]{64}$ ]]; then
    echo "::error::tool/release/android_cert.sha256 不存在或格式不对" >&2
    failed=1
  elif [[ "$actual" != "$expected" ]]; then
    echo "::error::$(basename "$apk") 的签名不是正式证书（应为 $expected）" >&2
    failed=1
  fi
done
exit "$failed"
