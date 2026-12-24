#!/usr/bin/env bash
# CI：在后台启动带测试控制接口的 mock 服务器（.github/workflows/device-tests.yml），等到可以访问。
# 端口取 MOCK_PORT、MOCK_TLS_PORT、MOCK_TLS_H1_PORT，日志写入 mock_server.log。
set -euo pipefail
port="${MOCK_PORT:-8081}"
tls_port="${MOCK_TLS_PORT:-8082}"
tls_h1_port="${MOCK_TLS_H1_PORT:-8083}"
# 先编译，避免首次 `dart run` 的构建时间被计入等待。
mkdir -p build
dart compile exe tool/mock_server/main.dart -o build/mock_server
nohup build/mock_server --port "$port" --tls-port "$tls_port" --tls-h1-port "$tls_h1_port" \
  --test-control > mock_server.log 2>&1 &
for _ in $(seq 1 60); do
  if curl -fsS -o /dev/null "http://127.0.0.1:$port/" &&
    curl -fsS --cacert test/fixtures/tls/ca.pem -o /dev/null "https://127.0.0.1:$tls_port/h2/info" &&
    curl -fsS --http1.1 --cacert test/fixtures/tls/ca.pem -o /dev/null "https://127.0.0.1:$tls_h1_port/h2/info"; then
    echo "mock server ready on 127.0.0.1 (HTTP $port, TLS $tls_port, TLS HTTP/1.1 $tls_h1_port)"
    exit 0
  fi
  sleep 1
done
echo "mock server did not start" >&2
cat mock_server.log >&2
exit 1
