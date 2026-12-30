#!/usr/bin/env bash
# CI：按改动的文件决定要跑哪些检查（.github/workflows/ci.yml 的 Detect changes）。
#
# 用法：git diff --name-only --no-renames <范围> | tool/ci/changed_targets.sh
#   标准输入每行一个文件；标准输出为 code / android / windows / ios 四行 key=true|false（写入 GITHUB_OUTPUT），
#   判断依据写到标准错误。
#
#   code    格式、静态分析与 flutter test：只改文档时不跑
#   其余    对应平台的安装包构建
#
# 只有确定影响不到其他平台的文件才缩小范围，认不出的文件一律三个平台都构建。
# Dart 文件按本仓库的命名约定归类：material_* 为安卓、cupertino_* 为 iOS、fluent_* 为 Windows 的界面。
# 这些文件在每个平台上都会编译，但类型错误由静态分析发现，不依赖三个平台各构建一次；
# 发版前改版本号（pubspec.yaml）属于「认不出的文件」，会重新构建全部平台。
set -uo pipefail

code=false android=false windows=false ios=false
count=0

mark() {
  local file="$1" target
  shift
  code=true
  for target in "$@"; do
    case "$target" in
      android) android=true ;;
      windows) windows=true ;;
      ios) ios=true ;;
    esac
  done
  echo "${file} → 检查${*:+，构建 $*}" >&2
}

while IFS= read -r file || [[ -n "$file" ]]; do
  [[ -z "$file" ]] && continue
  count=$((count + 1))
  case "$file" in
    docs/* | *.md | LICENSE) echo "${file} → 文档" >&2 ;;
    # 测试代码不进安装包。
    test/* | integration_test/* | test_driver/*) mark "$file" ;;
    android/*) mark "$file" android ;;
    windows/*) mark "$file" windows ;;
    ios/*) mark "$file" ios ;;
    lib/*/material_*.dart) mark "$file" android ;;
    lib/*/fluent_*.dart) mark "$file" windows ;;
    lib/*/cupertino_*.dart) mark "$file" ios ;;
    *) mark "$file" android windows ios ;;
  esac
done

# 没有文件列表时无法判断，按全部处理。
if (( count == 0 )); then
  mark "（没有文件列表）" android windows ios
fi

echo "code=${code}"
echo "android=${android}"
echo "windows=${windows}"
echo "ios=${ios}"
