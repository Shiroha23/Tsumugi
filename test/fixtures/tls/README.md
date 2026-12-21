# Mock TLS 证书

这些证书仅用于本项目的本地 mock 测试。服务端私钥 `server.key` 公开，禁止用于其他用途。测试客户端只在独立的 TLS 上下文中信任 `ca.pem`。

在仓库根目录运行 `bash tool/mock_server/gen_test_certs.sh` 可重新生成整套证书。
