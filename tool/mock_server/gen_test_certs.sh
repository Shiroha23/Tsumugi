#!/usr/bin/env bash
# 用本地 OpenSSL 生成专用于 mock 服务器的证书。
set -euo pipefail
# Git Bash 调用 Windows OpenSSL 时保留证书主题的 /CN 参数。
export MSYS2_ARG_CONV_EXCL='/CN='
cd "$(dirname "$0")/../.."
out=test/fixtures/tls
mkdir -p "$out"
tmp="$(mktemp -d)"
trap 'rm -f "$tmp/ca.key" "$tmp/server.csr" "$tmp/server.ext"; rmdir "$tmp"' EXIT

openssl req -new -x509 -newkey rsa:2048 -nodes -days 36525 -sha256 \
  -subj "/CN=Tsumugi Mock Test CA" -keyout "$tmp/ca.key" -out "$out/ca.pem" \
  -addext 'basicConstraints=critical,CA:TRUE,pathlen:0' \
  -addext 'keyUsage=critical,keyCertSign,cRLSign'
openssl req -new -newkey rsa:2048 -nodes \
  -subj "/CN=example.com" -keyout "$out/server.key" -out "$tmp/server.csr"
cat > "$tmp/server.ext" <<'EOF'
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:*.example.com,DNS:example.com,DNS:localhost,IP:127.0.0.1
EOF
openssl x509 -req -in "$tmp/server.csr" -CA "$out/ca.pem" -CAkey "$tmp/ca.key" \
  -set_serial 1 -days 36525 -sha256 -out "$out/server.pem" -extfile "$tmp/server.ext"
