#!/usr/bin/env bash
# 用正式密钥给 APK 重新签名，替换构建时的调试签名（docs/architecture.md §6「Android 签名」）。
#
# 用法：ANDROID_KEYSTORE_BASE64=… ANDROID_KEYSTORE_PASSWORD=… tool/release/sign_android.sh <apk>...
#   密钥库为 PKCS12（只有一个密钥，密钥密码与库密码相同），原地改写 APK，最后核对证书指纹。
#   缺少密钥时直接失败，不会留下可以发布的调试签名包。
set -euo pipefail

(($#)) || { echo "usage: sign_android.sh <apk>..." >&2; exit 2; }
for name in ANDROID_KEYSTORE_BASE64 ANDROID_KEYSTORE_PASSWORD; do
  if [[ -z "${!name:-}" ]]; then
    echo "::error::缺少 $name，不能用正式密钥签名" >&2
    exit 1
  fi
done
export ANDROID_KEYSTORE_PASSWORD
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export APKSIGNER="${APKSIGNER:-$(ls -d "${ANDROID_HOME:?}"/build-tools/*/apksigner | sort -V | tail -n 1)}"

umask 077
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
# 从 PowerShell 管道存进 Secrets 时可能带换行或 BOM，只保留 base64 字符。
printf '%s' "$ANDROID_KEYSTORE_BASE64" | LC_ALL=C tr -cd 'A-Za-z0-9+/=' | base64 -d > "$tmp/release.p12"
unset ANDROID_KEYSTORE_BASE64

for apk in "$@"; do
  "$APKSIGNER" sign --ks "$tmp/release.p12" --ks-type PKCS12 \
    --ks-pass env:ANDROID_KEYSTORE_PASSWORD --v4-signing-enabled false "$apk"
done
"$here/check_android_signature.sh" "$@"
