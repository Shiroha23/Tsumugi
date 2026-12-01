#!/bin/bash
# 由 media_kit_libs_ios_video.podspec 在 pod install 时运行（docs/architecture.md §6.4.6 第 2 项）。
#
# 按应用的 ios/libmpv.lock 下载本项目自建的 libmpv（Shiroha23/Tsumugi-libmpv 的不可变 Release），校验 sha256，
# 只取出 <TAG>/Mpv.xcframework/，放到本目录的 Frameworks/，并建立 media_kit_video 查找框架用的
# Frameworks/.symlinks/mpv/{ios,ios-simulator}。已是清单中的版本时什么也不做。
#
# - 下载只用 https（含每次重定向），按实际写入的字节数限制大小（200 MB，与 curl 版本无关）与时长（单次 10 分钟，
#   含重试不超过约 20 分钟）；每次下载用独立的临时文件，校验通过后才放入缓存，失败不留下文件。
# - 用 Python 的 zipfile 按 zip 目录逐条检查（只允许 <TAG>/Mpv.xcframework/ 下的普通文件与目录，不允许符号链接、
#   ..、绝对路径与重名；条目数与声明的解压总大小有上限），再逐个解压并累计实际写入的字节数，超限立即停止。
#   先解到临时目录，检查齐全后才换入 Frameworks/。
# - 已安装时按安装时记录的清单（每个文件的 sha256 与两个符号链接的目标）核对，并要求缓存的 zip 仍在且校验通过
#   （tool/release/check_ios_libmpv.sh 要用它）；不一致就重新安装。缓存中其他修订的 zip 与中断遗留的临时文件会被清理。
# - 同一目录的并发运行（多个 pod install）用 flock 串行化：内核锁随持有进程退出自动释放（没有需要“接管”的残留锁），
#   只有持锁者修改缓存与 Frameworks/，等锁超时则失败。
#
# 环境变量 TSUMUGI_LIBMPV_LOCK_WAIT（秒，默认 1800）：等锁的最长时间，只供测试缩短。
# TSUMUGI_LIBMPV_LOCK_FD 由脚本自己在取得锁后设置（持锁的文件描述符），不要手动设置。
set -euo pipefail

# 物理路径：CocoaPods 经 ios/.symlinks/plugins/media_kit_libs_ios_video（符号链接）运行本脚本，按逻辑路径取 ../.. 会落在 .symlinks 中。
HERE=$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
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
command -v python3 >/dev/null || fail "python3 is required"

FW=$HERE/Frameworks
CACHE=$HERE/.cache
ZIP=$CACHE/$TAG.zip
MANIFEST=.libmpv-manifest
XC=Mpv.xcframework
SLICES=(ios-arm64 ios-arm64_x86_64-simulator)
MAX_ZIP_BYTES=209715200        # 200 MB
MAX_UNZIPPED_BYTES=536870912   # 512 MB
MAX_ENTRIES=200

sha256_of() { shasum -a 256 "$1" | cut -d' ' -f1; }

# ---- 锁：用 Python 对锁文件加 flock，再以继承该文件描述符的方式重新执行本脚本；脚本（及其子进程）退出时内核自动释放。 ----
LOCK_FILE=$HERE/.fetch_libmpv.lock
if [[ -z "${TSUMUGI_LIBMPV_LOCK_FD:-}" ]]; then
  exec python3 -I - "$LOCK_FILE" "${TSUMUGI_LIBMPV_LOCK_WAIT:-1800}" "$HERE/$(basename "${BASH_SOURCE[0]}")" <<'PY'
import fcntl, os, sys, time
path, wait_s, script = sys.argv[1], int(sys.argv[2]), sys.argv[3]
fd = os.open(path, os.O_RDWR | os.O_CREAT, 0o644)
deadline = time.monotonic() + wait_s
while True:
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        break
    except BlockingIOError:
        if time.monotonic() >= deadline:
            sys.exit(f"fetch_libmpv.sh: timed out after {wait_s}s waiting for {path}")
        time.sleep(0.5)
os.set_inheritable(fd, True)
os.environ["TSUMUGI_LIBMPV_LOCK_FD"] = str(fd)
os.execv("/bin/bash", ["/bin/bash", script])
PY
fi
STAGING=
PART=
cleanup() {
  [[ -n "$STAGING" ]] && rm -rf "$STAGING"
  [[ -n "$PART" ]] && rm -f "$PART"
  return 0
}
trap cleanup EXIT

# ---- 已安装？ ----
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
  local d=$1 kind a b n=0 s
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
  # 没有清单外的文件（例如上一个版本的残留）。
  [[ "$(cd "$d" && find "$XC" -type f | wc -l | tr -d ' ')" == "$n" ]] || return 1
  for s in "${SLICES[@]}"; do
    [[ -f "$d/$XC/$s/Mpv.framework/Mpv" && -f "$d/$XC/$s/Mpv.framework/Info.plist" ]] || return 1
  done
  [[ -f "$d/$XC/Info.plist" ]]
}
zip_ok() { [[ -f "$ZIP" && "$(sha256_of "$ZIP")" == "$SHA" ]]; }

# 缓存：只保留本修订的 zip；删除其他修订与中断遗留的下载 / 解压临时文件（持锁时进行）。
mkdir -p "$CACHE"
find "$CACHE" -mindepth 1 -maxdepth 1 ! -name "$TAG.zip" -exec rm -rf {} +
find "$HERE" -mindepth 1 -maxdepth 1 -name '.Frameworks.*' -exec rm -rf {} +

if zip_ok && installed_ok "$FW"; then
  exit 0
fi

# ---- 下载 ----
if ! zip_ok; then
  rm -f "$ZIP"
  PART=$(mktemp "$CACHE/$TAG.zip.part.XXXXXX")
  echo "fetch_libmpv.sh: downloading $URL"
  # head -c 在写入端截断：超过上限时多写 1 个字节，下面按实际大小判定失败（curl 因管道关闭失败也按失败处理）。
  if ! curl -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 30 --max-time 600 \
      --retry 2 --retry-max-time 600 --max-filesize "$MAX_ZIP_BYTES" "$URL" |
      head -c $((MAX_ZIP_BYTES + 1)) > "$PART"; then
    size=$(wc -c < "$PART" | tr -d ' ')
    (( size <= MAX_ZIP_BYTES )) || fail "$URL is larger than $MAX_ZIP_BYTES bytes"
    fail "download failed: $URL"
  fi
  size=$(wc -c < "$PART" | tr -d ' ')
  (( size <= MAX_ZIP_BYTES )) || fail "$URL is larger than $MAX_ZIP_BYTES bytes"
  actual=$(sha256_of "$PART")
  [[ "$actual" == "$SHA" ]] || fail "sha256 mismatch for $URL: expected $SHA, got $actual"
  mv "$PART" "$ZIP"
  PART=
fi

# ---- 检查并解压 ----
STAGING=$(mktemp -d "$HERE/.Frameworks.XXXXXX")
python3 -I - "$ZIP" "$TAG/$XC/" "$STAGING/Frameworks" "$MAX_ENTRIES" "$MAX_UNZIPPED_BYTES" <<'PY' ||
import os, posixpath, stat, sys, zipfile

zip_path, prefix, dest, max_entries, max_bytes = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), int(sys.argv[5])

def die(msg):
    sys.exit(f"fetch_libmpv.sh: {os.path.basename(zip_path)}: {msg}")

with zipfile.ZipFile(zip_path) as z:
    entries, seen, declared = [], set(), 0
    for info in z.infolist():
        name = info.filename
        if not name.startswith(prefix):
            continue
        rel = name[len(prefix):]
        parts = rel.rstrip("/").split("/")
        if name.startswith("/") or "\\" in name or any(p in ("", ".", "..") for p in parts if rel):
            die(f"unexpected path {name!r}")
        if name in seen:
            die(f"duplicate entry {name!r}")
        seen.add(name)
        mode = info.external_attr >> 16
        if stat.S_ISLNK(mode):
            die(f"symbolic link {name!r}")
        if info.is_dir():
            continue
        if mode and not stat.S_ISREG(mode):
            die(f"not a regular file {name!r}")
        declared += info.file_size
        entries.append((info, rel))
    if not entries:
        die(f"no {prefix}")
    if len(seen) > max_entries:
        die(f"{len(seen)} entries under {prefix} (limit {max_entries})")
    if declared > max_bytes:
        die(f"{declared} bytes uncompressed (limit {max_bytes})")
    written = 0
    xc = posixpath.basename(prefix.rstrip("/"))
    for info, rel in entries:
        out = os.path.join(dest, xc, *rel.split("/"))
        os.makedirs(os.path.dirname(out), exist_ok=True)
        with z.open(info) as src, open(out, "xb") as dst:
            while True:
                chunk = src.read(1 << 16)
                if not chunk:
                    break
                written += len(chunk)
                if written > max_bytes:
                    die(f"more than {max_bytes} bytes uncompressed")
                dst.write(chunk)
PY
  fail "$TAG.zip: Mpv.xcframework failed the checks"
mkdir -p "$STAGING/Frameworks/.symlinks/mpv"
# media_kit_video 的 podspec 按 .symlinks/mpv/ios 与 .symlinks/mpv/ios-simulator 查找框架（与原包相同的布局）。
ln -s "../../$XC/ios-arm64" "$STAGING/Frameworks/.symlinks/mpv/ios"
ln -s "../../$XC/ios-arm64_x86_64-simulator" "$STAGING/Frameworks/.symlinks/mpv/ios-simulator"
write_manifest "$STAGING/Frameworks"
installed_ok "$STAGING/Frameworks" || fail "$TAG.zip: Mpv.xcframework is incomplete"

# 换入：先把旧目录改名，再把新目录改名到位（两次 rename）；中途中断时没有清单匹配的 Frameworks/，下次运行重新安装。
if [[ -e "$FW" || -L "$FW" ]]; then
  mv "$FW" "$STAGING/old"
fi
mv "$STAGING/Frameworks" "$FW"
echo "fetch_libmpv.sh: $TAG ready in $FW"
