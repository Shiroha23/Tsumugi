#!/bin/bash
# 由 media_kit_libs_ios_video.podspec 在 pod install 时运行（docs/architecture.md §6.4.6 第 2 项）。
#
# 按应用的 ios/libmpv.lock 下载本项目自建的 libmpv（Shiroha23/Tsumugi-libmpv 的不可变 Release），校验 sha256，
# 只取出 <TAG>/Mpv.xcframework/，放到本目录的 Frameworks/，并建立 media_kit_video 查找框架用的
# Frameworks/.symlinks/mpv/{ios,ios-simulator}。已是清单中的版本时什么也不做。
#
# - 下载只用 https（含每次重定向），限制大小（200 MB，下载后再按实际字节数检查）与时长（单次 10 分钟，含重试不超过约 20 分钟）；
#   每次下载用独立的临时文件，校验通过后才放入缓存，失败不留下文件。
# - 解压前按 zip 目录检查条目数与解压后总大小；先解压到临时目录并检查内容，全部成功后才换入 Frameworks/。
# - 已安装时按安装时记录的清单（每个文件的 sha256 与两个符号链接的目标）核对，不一致就从缓存的 zip 重新安装。
# - 同一目录的并发运行（多个 pod install）用目录锁串行化。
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
MANIFEST=.libmpv-manifest
XC=Mpv.xcframework
SLICES=(ios-arm64 ios-arm64_x86_64-simulator)
MAX_ZIP_BYTES=209715200        # 200 MB
MAX_UNZIPPED_BYTES=536870912   # 512 MB
MAX_ENTRIES=200

sha256_of() { shasum -a 256 "$1" | cut -d' ' -f1; }

# 清单：第一行为 zip 的 sha256，其后是两个符号链接的目标与每个文件的 sha256（相对 Frameworks/ 的路径）。
write_manifest() { # write_manifest <Frameworks 目录>
  local d=$1
  {
    echo "zip $SHA"
    echo "link .symlinks/mpv/ios $(readlink "$d/.symlinks/mpv/ios")"
    echo "link .symlinks/mpv/ios-simulator $(readlink "$d/.symlinks/mpv/ios-simulator")"
    (cd "$d" && find "$XC" -type f | LC_ALL=C sort | while IFS= read -r f; do echo "file $(sha256_of "$f") $f"; done)
  } > "$d/$MANIFEST"
}
installed_ok() { # installed_ok <Frameworks 目录>：与清单完全一致，且清单对应本次的 zip
  local d=$1 kind a b n=0
  [[ -f "$d/$MANIFEST" ]] || return 1
  [[ "$(head -1 "$d/$MANIFEST")" == "zip $SHA" ]] || return 1
  [[ "$(readlink "$d/.symlinks/mpv/ios" 2>/dev/null)" == "../../$XC/ios-arm64" ]] || return 1
  [[ "$(readlink "$d/.symlinks/mpv/ios-simulator" 2>/dev/null)" == "../../$XC/ios-arm64_x86_64-simulator" ]] || return 1
  while read -r kind a b; do
    if [[ "$kind" == file ]]; then
      [[ -f "$d/$b" && ! -L "$d/$b" && "$(sha256_of "$d/$b")" == "$a" ]] || return 1
      n=$((n + 1))
    fi
  done < "$d/$MANIFEST"
  # 没有清单外的文件（例如上一个版本残留）。
  [[ "$(cd "$d" && find "$XC" -type f | wc -l | tr -d ' ')" == "$n" ]] || return 1
  local s
  for s in "${SLICES[@]}"; do
    [[ -f "$d/$XC/$s/Mpv.framework/Mpv" && -f "$d/$XC/$s/Mpv.framework/Info.plist" ]] || return 1
  done
  [[ -f "$d/$XC/Info.plist" ]]
}

# 目录锁：mkdir 是原子操作；持有者异常退出留下的锁超过 30 分钟视为失效。
LOCK_DIR=$HERE/.fetch_libmpv.lock
for _ in $(seq 1 900); do
  mkdir "$LOCK_DIR" 2>/dev/null && break
  if [[ -n "$(find "$LOCK_DIR" -maxdepth 0 -mmin +30 2>/dev/null)" ]]; then rm -rf "$LOCK_DIR"; continue; fi
  sleep 1
done
[[ -d "$LOCK_DIR" ]] || fail "could not acquire $LOCK_DIR"
STAGING=
PART=
cleanup() { rm -rf "$LOCK_DIR" ${STAGING:+"$STAGING"} ${PART:+"$PART"}; }
trap cleanup EXIT

if installed_ok "$FW"; then
  exit 0
fi

CACHE=$HERE/.cache
ZIP=$CACHE/$TAG.zip
mkdir -p "$CACHE"
if ! { [[ -f "$ZIP" ]] && [[ "$(sha256_of "$ZIP")" == "$SHA" ]]; }; then
  rm -f "$ZIP"
  PART=$(mktemp "$ZIP.part.XXXXXX")
  echo "fetch_libmpv.sh: downloading $URL"
  if ! curl -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 30 --max-time 600 \
      --retry 2 --retry-max-time 600 --max-filesize "$MAX_ZIP_BYTES" -o "$PART" "$URL"; then
    fail "download failed: $URL"
  fi
  size=$(wc -c < "$PART" | tr -d ' ')
  (( size <= MAX_ZIP_BYTES )) || fail "$URL is larger than $MAX_ZIP_BYTES bytes"
  actual=$(sha256_of "$PART")
  [[ "$actual" == "$SHA" ]] || fail "sha256 mismatch for $URL: expected $SHA, got $actual"
  mv "$PART" "$ZIP"
  PART=
fi

# 解压前按 zip 目录检查条目数与解压后的总大小（只算要解压的 <TAG>/Mpv.xcframework/ 部分）。
read -r entries total < <(unzip -Z -l "$ZIP" | awk -v p="$TAG/$XC/" '
  $NF ~ "^" p { n++; t += $4 } END { printf "%d %d\n", n, t }')
(( entries > 0 && entries <= MAX_ENTRIES )) || fail "$TAG.zip: unexpected number of entries ($entries)"
(( total <= MAX_UNZIPPED_BYTES )) || fail "$TAG.zip: $total bytes uncompressed exceeds $MAX_UNZIPPED_BYTES"

STAGING=$(mktemp -d "$HERE/.Frameworks.XXXXXX")
# 只解压 <TAG>/Mpv.xcframework/ 下的文件（按 zip 目录列出确切的文件名，不依赖 unzip 的通配符规则），
# 不接受含 .. 的路径；输出目录由这里决定。
names=()
while IFS= read -r name; do
  case "$name" in */) continue ;; *..*) fail "$TAG.zip: unexpected path $name" ;; esac
  names+=("$name")
done < <(unzip -Z1 "$ZIP" | grep -F "$TAG/$XC/")
(( ${#names[@]} > 0 )) || fail "$TAG.zip: no $XC"
unzip -q "$ZIP" "${names[@]}" -d "$STAGING/unzipped"
if [[ -n "$(find "$STAGING/unzipped" -type l -print -quit)" ]]; then
  fail "$TAG.zip: unexpected symbolic links"
fi
(( $(du -sk "$STAGING/unzipped" | cut -f1) * 1024 <= MAX_UNZIPPED_BYTES + 16777216 )) || fail "$TAG.zip: extracted tree too large"
mkdir -p "$STAGING/Frameworks/.symlinks/mpv"
mv "$STAGING/unzipped/$TAG/$XC" "$STAGING/Frameworks/$XC"
# media_kit_video 的 podspec 按 .symlinks/mpv/ios 与 .symlinks/mpv/ios-simulator 查找框架（与原包相同的布局）。
ln -s "../../$XC/ios-arm64" "$STAGING/Frameworks/.symlinks/mpv/ios"
ln -s "../../$XC/ios-arm64_x86_64-simulator" "$STAGING/Frameworks/.symlinks/mpv/ios-simulator"
write_manifest "$STAGING/Frameworks"
installed_ok "$STAGING/Frameworks" || fail "$TAG.zip: Mpv.xcframework is incomplete"

# 换入：先把旧目录改名，再把新目录改名到位（两次 rename）；中途中断时没有清单匹配的 Frameworks/，下次运行从缓存重装。
OLD=
if [[ -e "$FW" ]]; then
  OLD="$STAGING/old"
  mv "$FW" "$OLD"
fi
mv "$STAGING/Frameworks" "$FW"
echo "fetch_libmpv.sh: $TAG ready in $FW"
