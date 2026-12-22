#!/usr/bin/env bash
# CI：在模拟器上逐个运行集成测试文件（.github/workflows/device-tests.yml）。
#
# 用法：tool/ci/run_device_tests.sh <设备 id> <测试文件…>
#   设备 id 以 emulator- 开头时按 Android 模拟器处理，否则按 iOS 模拟器（UDID）处理。
#
# 为什么逐个运行并设时限：偶尔 `flutter test` 装好应用后迟迟连不上设备上的测试进程，一个测试都没开始，
# 一直挂到任务的 60 分钟上限才被取消。这种挂起与测试内容无关，在 Android 和 iOS 上都出现过。
# 因此每个文件限时 FILE_TIMEOUT 秒（默认 900）；第一个文件限时 FIRST_FILE_TIMEOUT 秒（默认同 FILE_TIMEOUT），
# 因为它要承担首次构建（iOS 上 SPM 拉取、pod install、全量 Xcode 构建，合计可达 10 分钟）。
#
# 重试：超时（最多 1 次），或出现「连不上测试程序 / 设备」这类基础设施错误（最多 INFRA_RETRIES 次）时，恢复设备后重试；
# 断言失败等真正的测试失败不重试，直接报失败。
#
# Android 模拟器上的基础设施错误，根因见 logcat：设备上 adbd 与电脑的连接偶尔断开重连
# （`adbd: host-N: connection terminated: write failed` → `host-N+1`）。连接一重置，其上的 adb forward
# （flutter_tools 用来连 VM Service）和 adb reverse（测试用来连 mock 服务器）全部失效，表现为：
#   - `Connecting to the VM Service timed out.`（flutter_tools 只等 5 秒）、`VmServiceDisappearedException`
#     或 `Failed to start Dart Development Service`（多在 VM Service 启动后约 0.5 秒、建立 adb forward 时发生）；
#   - flutter_tools 一直等不到测试结果，挂到时限；
#   - `SocketException: Connection refused`（在 TestMock.start 里）：设备上 127.0.0.1:MOCK_PORT 没有监听。
# 都发生在 VM Service 地址打印后 0.2～1.8 秒，即 flutter_tools 经 adb forward 连接的时候。adb server 没有崩溃
# （重连后 transport_id 从 1 变为 2，计数没有归零），也没有主动断开（它的日志是 `emulator-5554: connection terminated: read failed`）：
# 两侧同时读写失败，断在中间的模拟器自带 adb 通道（emulator-5554，经 vsock 转发）。37.2.13 与 37.3.10 都会出现；
# 模拟器内部的触发条件没有查明。
# 对策之一：ADB_TCP_PORT 不为空时绕开这条通道，用模拟器控制台的 redir 把电脑的该端口转到设备 adbd 的 TCP 5555，
# 以 127.0.0.1:ADB_TCP_PORT 为设备 id 连接并运行测试。
# 对策：每个文件开始前确认设备在线、清掉残留的应用进程 / 端口转发 / logcat，重新建立 adb reverse；
# 运行中每 5 秒检查 adb reverse 规则还在不在，不在了说明连接已重置，立即结束这一次并重试，不必等到时限；
# 失败结束后 reverse 规则不在了，同样按连接重置处理（不论报的是哪种错误）。
# 失败或重试时的诊断信息（adb 状态、logcat）写入 DEVICE_LOG_DIR（默认 build/device_logs），由工作流上传。
#
# 注意：macOS 自带 bash 3.2 会把紧跟在 $name 后面的非 ASCII 字符当作变量名的一部分，
# 变量后面紧接中文标点时一律写成 ${name}。
set -uo pipefail

device="$1"
shift
timeout_s="${FILE_TIMEOUT:-900}"
first_timeout_s="${FIRST_FILE_TIMEOUT:-$timeout_s}"
port="${MOCK_PORT:-8081}"
tls_port="${MOCK_TLS_PORT:-8082}"
tls_h1_port="${MOCK_TLS_H1_PORT:-8083}"
log_dir="${DEVICE_LOG_DIR:-build/device_logs}"
app_id="io.github.tsumugi.tsumugi"
mkdir -p "$log_dir"

# 经 TCP 连接时 device 会换成 127.0.0.1:端口，控制台命令仍用 emulator_id。
emulator_id="$device"
adb_tcp_port="${ADB_TCP_PORT:-}"

is_android() { [[ "$emulator_id" == emulator-* ]]; }
use_adb_tcp() { is_android && [[ -n "$adb_tcp_port" ]]; }
use_adb_tcp && device="127.0.0.1:$adb_tcp_port"

adb_dev() { adb -s "$device" "$@"; }

# adb reverse 规则是否还在（adb 卡住时 10 秒后算作不在）。
reverse_alive() {
  local rules
  rules="$(timeout 10 adb -s "$device" reverse --list 2>/dev/null)" &&
    grep -q "tcp:${port} " <<< "$rules" &&
    grep -q "tcp:${tls_port} " <<< "$rules" &&
    grep -q "tcp:${tls_h1_port} " <<< "$rules"
}

# 建立到设备 adbd 的 TCP 连接，最多 60 秒（网卡拿到地址之前会连不上）。已连上时不做任何事。
connect_adb_tcp() {
  local i
  use_adb_tcp || return 0
  for i in $(seq 1 30); do
    [[ "$(adb_dev get-state 2>/dev/null)" == "device" ]] && return 0
    # 转发规则在模拟器里，重启 adb 服务后仍在；重复添加会报错，忽略。
    timeout 10 adb -s "$emulator_id" emu redir add "tcp:${adb_tcp_port}:5555" > /dev/null 2>&1 || true
    # 残留的 offline 连接要先断开，否则 connect 只会报告已连接。
    timeout 10 adb disconnect "$device" > /dev/null 2>&1 || true
    timeout 10 adb connect "$device" > /dev/null 2>&1 || true
    sleep 2
  done
  echo "::warning::${device} 60 秒内没有连上"
  return 1
}

# 等 Android 模拟器在线并启动完成，最多 120 秒。
wait_android_ready() {
  local i
  for i in $(seq 1 60); do
    if [[ "$(adb_dev get-state 2>/dev/null)" == "device" ]] &&
      [[ "$(adb_dev shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == "1" ]]; then
      return 0
    fi
    sleep 2
  done
  echo "::warning::${device} 120 秒内没有就绪"
  adb devices -l
  return 1
}

# 每个文件开始前：清掉上一个文件留下的状态，重新建立到 mock 服务器的 adb reverse。
prepare_device() {
  # 用控制接口检查：测试可能让 mock 服务器处于「断网」状态，普通路径会被直接断开。
  if ! curl -fsS -o /dev/null "http://127.0.0.1:${port}/__test/requests"; then
    echo "::warning::电脑上的 mock 服务器（127.0.0.1:${port}）没有响应"
  fi
  if ! is_android; then
    xcrun simctl bootstatus "$device" -b > /dev/null || true
    return 0
  fi
  connect_adb_tcp || return 0
  wait_android_ready || return 0
  adb_dev shell am force-stop "$app_id" > /dev/null 2>&1 || true
  adb_dev forward --remove-all > /dev/null 2>&1 || true
  # 旧的 VM Service 地址留在 logcat 里可能被 flutter_tools 误读，先清空。
  adb_dev logcat -c > /dev/null 2>&1 || true
  adb_dev reverse "tcp:${port}" "tcp:${port}" > /dev/null
  adb_dev reverse "tcp:${tls_port}" "tcp:${tls_port}" > /dev/null
  adb_dev reverse "tcp:${tls_h1_port}" "tcp:${tls_h1_port}" > /dev/null
  if ! reverse_alive; then
    echo "::warning::adb reverse tcp:${port}、tcp:${tls_port} 或 tcp:${tls_h1_port} 没有生效"
    adb_dev reverse --list
  fi
}

# 基础设施错误后的恢复：重启 adb 服务（端口转发与 reverse 随之清空，由 prepare_device 重建）。
recover_device() {
  if is_android; then
    echo "重启 adb 服务"
    adb kill-server || true
    adb start-server || true
    adb -s "$emulator_id" wait-for-device || true
    connect_adb_tcp || true
  else
    xcrun simctl bootstatus "$device" -b > /dev/null || true
  fi
}

# 把设备状态写进 DEVICE_LOG_DIR，供事后定位。
collect_diagnostics() {
  local name="$1"
  local out="$log_dir/$name"
  {
    echo "== date"; date -u
    echo "== mock server"; curl -sS -o /dev/null -w '%{http_code}\n' "http://127.0.0.1:${port}/__test/requests" || true
    if is_android; then
      echo "== adb version"; adb version
      echo "== adb devices"; adb devices -l
      echo "== get-state"; adb_dev get-state || true
      echo "== reverse"; adb_dev reverse --list || true
      echo "== forward"; adb_dev forward --list || true
      echo "== app pid"; adb_dev shell pidof "$app_id" || true
    else
      echo "== booted simulators"; xcrun simctl list devices booted || true
    fi
  } > "$out.state.txt" 2>&1
  if is_android; then
    # 经 TCP 的连接可能已断开，用控制台 id 取，避免干等。
    timeout 60 adb -s "$emulator_id" logcat -d -v time > "$out.logcat.txt" 2>&1 || true
    # adb server 的日志：记录电脑一侧断开连接的原因。
    cp "${TMPDIR:-/tmp}/adb.$(id -u).log" "$out.adb_server.txt" 2>/dev/null || true
  fi
}

# 结束整个进程组。
kill_group() {
  local pid="$1"
  kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null
  sleep 10
  kill -KILL -- "-$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null
}

# 运行一次，输出同时写入 $3。返回 flutter 的退出码；超过 $2 秒返回 124；
# Android 上运行中 adb reverse 规则丢失（adb 连接已重置）返回 125。
run_once() {
  local file="$1" limit="$2" log="$3"
  # 后台进程放进单独的进程组（子 shell 为组长），超时时连同 flutter 启动的子进程一起结束。
  set -m
  (
    flutter test "$file" -d "$device" \
      --dart-define=TSUMUGI_MOCK_SERVER=127.0.0.1:"$port" \
      --dart-define=TSUMUGI_MOCK_TLS_PORT="$tls_port" \
      --dart-define=TSUMUGI_MOCK_TLS_H1_PORT="$tls_h1_port" -r expanded 2>&1 | tee "$log"
    exit "${PIPESTATUS[0]}"
  ) &
  local pid=$!
  set +m
  local start=$SECONDS
  while kill -0 "$pid" 2>/dev/null; do
    if (( SECONDS - start >= limit )); then
      echo "::warning::${file} 超过 ${limit}s 没有结束，结束进程"
      kill_group "$pid"
      return 124
    fi
    if is_android && ! reverse_alive && kill -0 "$pid" 2>/dev/null; then
      echo "::warning::${file} 运行中 adb reverse 规则丢失（adb 与模拟器的连接已重置），结束进程"
      kill_group "$pid"
      return 125
    fi
    sleep 5
  done
  wait "$pid"
}

# 输出里是否有「连不上测试程序 / 设备」的基础设施错误（而不是断言失败）。
infra_failure() {
  local log="$1"
  grep -qE 'Connecting to the VM Service timed out|VmServiceDisappearedException|Failed to start Dart Development Service|The VM Service is not available on the test device|Unable to start the app on the device|Error: ADB exited|adb: device offline|device .* not found' "$log" && return 0
  # mock 服务器连接被拒，且发生在 TestMock.start（测试开始前）：adb reverse 丢失，见文件头。
  grep -q 'SocketException: Connection refused' "$log" && grep -q 'TestMock.start' "$log"
}

# 这一次失败是否值得重试：输出重试原因（空表示不重试）。$1 退出码，$2 日志。
retry_reason() {
  local code="$1" log="$2"
  if (( code == 124 )); then
    echo "超时"
  elif (( code == 125 )); then
    echo "adb 连接已重置"
  elif (( code != 0 )) && is_android && ! reverse_alive; then
    # 运行结束得太快，看门狗没来得及发现，但 adb reverse 已丢失：同样是连接重置。
    echo "adb 连接已重置"
  elif (( code != 0 )) && infra_failure "$log"; then
    echo "连不上设备上的测试程序（基础设施错误）"
  fi
}

# 基础设施错误最多重试 INFRA_RETRIES 次（默认 2，每次约 1 分钟）：adb 连接重置在同一文件上接连出现过两次。
# 超时最多重试 1 次（每次要等满时限）。
infra_retries="${INFRA_RETRIES:-2}"

status=0
limit="$first_timeout_s"
for file in "$@"; do
  name="$(basename "$file" .dart)"
  echo "::group::$file"
  prepare_device
  started=$SECONDS
  attempt=1
  timeouts=0
  infra=0
  while true; do
    run_once "$file" "$limit" "$log_dir/$name.$attempt.log"
    code=$?
    reason="$(retry_reason "$code" "$log_dir/$name.$attempt.log")"
    [[ -z "$reason" ]] && break
    if (( code == 124 )); then
      (( timeouts >= 1 )) && break
      timeouts=$((timeouts + 1))
    else
      (( infra >= infra_retries )) && break
      infra=$((infra + 1))
    fi
    echo "::warning::${file} 第 ${attempt} 次：${reason}，恢复设备后重试"
    collect_diagnostics "$name.$attempt"
    recover_device
    prepare_device
    attempt=$((attempt + 1))
  done
  limit="$timeout_s"
  echo "${file} 用时 $((SECONDS - started))s，共 ${attempt} 次"
  echo "::endgroup::"
  if (( code != 0 )); then
    echo "::error::${file} 失败（退出码 ${code}${reason:+，${reason}}）"
    collect_diagnostics "$name.failed"
    status=1
  fi
done
exit "$status"
