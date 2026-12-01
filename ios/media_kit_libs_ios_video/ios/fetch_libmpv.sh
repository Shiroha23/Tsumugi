#!/bin/bash
# 由 media_kit_libs_ios_video.podspec 在 pod install 时运行（docs/architecture.md §6.4.6 第 2 项）。
#
# 按应用的 ios/libmpv.lock 下载本项目自建的 libmpv（Shiroha23/Tsumugi-libmpv 的不可变 Release），校验 sha256，
# 只取出 <TAG>/Mpv.xcframework/，放到本目录的 Frameworks/，并建立 media_kit_video 查找框架用的
# Frameworks/.symlinks/mpv/{ios,ios-simulator}。已是清单中的版本时什么也不做。
#
# - 下载只用 https（含每次重定向），限制大小（200 MB）与时长（单次 10 分钟，含重试不超过约 20 分钟）；
#   校验通过后才放入缓存，失败不留下文件。
# - 先解压到临时目录并检查内容，全部成功后才替换 Frameworks/（失败时保留原来的 Frameworks/ 或没有）。
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
LOCK=$(cd "$HERE/../.." && pwd)/libmpv.lock
RELEASES=https://github.com/Shiroha23/Tsumugi-libmpv/releases/download/

fail() { echo "fetch_libmpv.sh: $*" >&2; exit 1; }
[[ -f "$LOCK" ]] || fail "$LOCK not found"
lock() { awk -F'\t' -v k="$1" '$1 == k { print $2; n++ } END { exit n == 1 ? 0 : 1 }' "$LOCK" ||
  fail "$LOCK: missing or duplicate key $1"; }
TAG=$(lock tag)
URL=$(lock zip_url)
SHA=$(lock zip_sha256)
[[ "$TAG" =~ ^libmpv-ios-[0-9.]+-ff[0-9.]+-r[0-9]+$ ]] || fail "unexpected tag: $TAG"
[[ "$URL" == "$RELEASES$TAG/$TAG.zip" ]] || fail "unexpected zip_url: $URL"
[[ "$SHA" =~ ^[0-9a-f]{64}$ ]] || fail "unexpected zip_sha256: $SHA"

FW=$HERE/Frameworks
STAMP=$FW/.libmpv-zip-sha256
XC=Mpv.xcframework
SLICES=(ios-arm64 ios-arm64_x86_64-simulator)

complete() { # complete <Frameworks 目录>：解压结果是否齐全
  local d=$1 s
  for s in "${SLICES[@]}"; do
    [[ -f "$d/$XC/$s/Mpv.framework/Mpv" && -f "$d/$XC/$s/Mpv.framework/Info.plist" ]] || return 1
  done
  [[ -f "$d/$XC/Info.plist" && -L "$d/.symlinks/mpv/ios" && -L "$d/.symlinks/mpv/ios-simulator" ]]
}
if [[ -f "$STAMP" && "$(cat "$STAMP")" == "$SHA" ]] && complete "$FW"; then
  exit 0
fi

sha256_ok() { [[ "$(shasum -a 256 "$2" | cut -d' ' -f1)" == "$1" ]]; }

CACHE=$HERE/.cache
ZIP=$CACHE/$TAG.zip
mkdir -p "$CACHE"
if ! { [[ -f "$ZIP" ]] && sha256_ok "$SHA" "$ZIP"; }; then
  rm -f "$ZIP"
  PART=$ZIP.part
  rm -f "$PART"
  echo "fetch_libmpv.sh: downloading $URL"
  if ! curl -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 30 --max-time 600 \
      --retry 2 --retry-max-time 600 --max-filesize 209715200 -o "$PART" "$URL"; then
    rm -f "$PART"
    fail "download failed: $URL"
  fi
  if ! sha256_ok "$SHA" "$PART"; then
    actual=$(shasum -a 256 "$PART" | cut -d' ' -f1)
    rm -f "$PART"
    fail "sha256 mismatch for $URL: expected $SHA, got $actual"
  fi
  mv "$PART" "$ZIP"
fi

STAGING=$(mktemp -d "$HERE/.Frameworks.XXXXXX")
trap 'rm -rf "$STAGING"' EXIT
# 只解压 <TAG>/Mpv.xcframework/ 下的文件；输出目录由这里决定（unzip 不会写到目标目录之外）。
unzip -q "$ZIP" "$TAG/$XC/*" -d "$STAGING/unzipped"
if [[ -n "$(find "$STAGING/unzipped" -type l -print -quit)" ]]; then
  fail "$TAG.zip: unexpected symbolic links"
fi
mkdir -p "$STAGING/Frameworks/.symlinks/mpv"
mv "$STAGING/unzipped/$TAG/$XC" "$STAGING/Frameworks/$XC"
# media_kit_video 的 podspec 按 .symlinks/mpv/ios 与 .symlinks/mpv/ios-simulator 查找框架（与原包相同的布局）。
ln -s "../../$XC/ios-arm64" "$STAGING/Frameworks/.symlinks/mpv/ios"
ln -s "../../$XC/ios-arm64_x86_64-simulator" "$STAGING/Frameworks/.symlinks/mpv/ios-simulator"
echo "$SHA" > "$STAGING/Frameworks/.libmpv-zip-sha256"
complete "$STAGING/Frameworks" || fail "$TAG.zip: Mpv.xcframework is incomplete"

rm -rf "$FW"
mv "$STAGING/Frameworks" "$FW"
echo "fetch_libmpv.sh: $TAG ready in $FW"
