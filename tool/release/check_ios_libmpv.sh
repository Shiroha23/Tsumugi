#!/usr/bin/env bash
# 检查 iOS 构建产物中的 libmpv 就是 ios/libmpv.lock 固定的自建版本（docs/architecture.md §6.4.6 第 2 项）。
#
# 用法：tool/release/check_ios_libmpv.sh <Runner.app>
#   在 `flutter build ios` 之后运行（macOS）。按清单的 zip_sha256 重新校验 pod install 时下载的 zip，
#   确认 Runner.app/Frameworks/Mpv.framework/Mpv 与 zip 中设备切片（ios-arm64）的文件逐字节相同，
#   且应用中没有 media_kit 旧版 iOS 构建的其他框架（Avcodec.framework 等）。
set -euo pipefail

app="${1:?usage: check_ios_libmpv.sh <Runner.app>}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
lock="$root/ios/libmpv.lock"
get() { awk -F'\t' -v k="$1" '$1 == k { print $2 }' "$lock"; }
tag="$(get tag)"
sha="$(get zip_sha256)"
zip="$root/ios/media_kit_libs_ios_video/ios/.cache/$tag.zip"

[[ -f "$zip" ]] || { echo "✗ $zip not found (pod install did not fetch libmpv?)" >&2; exit 1; }
actual="$(shasum -a 256 "$zip" | cut -d' ' -f1)"
[[ "$actual" == "$sha" ]] || { echo "✗ $zip: sha256 $actual, expected $sha" >&2; exit 1; }

embedded="$app/Frameworks/Mpv.framework/Mpv"
[[ -f "$embedded" ]] || { echo "✗ $embedded not found" >&2; exit 1; }
want="$(unzip -p "$zip" "$tag/Mpv.xcframework/ios-arm64/Mpv.framework/Mpv" | shasum -a 256 | cut -d' ' -f1)"
got="$(shasum -a 256 "$embedded" | cut -d' ' -f1)"
echo "Release $tag ios-arm64 Mpv: $want"
echo "Runner.app Mpv.framework/Mpv: $got"
[[ "$want" == "$got" ]] || { echo "✗ embedded Mpv differs from the release" >&2; exit 1; }

# 自建构建把 FFmpeg 等全部静态链接进 Mpv.framework：应用中不应再有旧版构建的其他框架。
ls "$app/Frameworks"
old="$(ls "$app/Frameworks" | grep -E '^(Av[a-z]+|Sw[a-z]+|Ass|Dav1d|Freetype|Fribidi|Harfbuzz|Mbed[a-z]*|Png16|Uchardet|Xml2)\.framework$' || true)"
[[ -z "$old" ]] || { echo "✗ frameworks from the old media_kit build are still bundled: $old" >&2; exit 1; }
echo "✓ iOS libmpv matches $tag"
