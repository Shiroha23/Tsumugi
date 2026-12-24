# Mock TLS 证书

这些证书仅用于本项目的本地 mock 测试。`ca.key` 和 `server.key` 都是公开的测试私钥，禁止用于其他用途。测试客户端只在独立的 TLS 上下文中信任 `ca.pem`。

iOS 13 起，TLS 服务端叶证书的有效期上限为 825 天。mock 叶证书有效期为 800 天，单元测试会在到期前不足 90 天时提示重签。[Apple 的证书要求](https://support.apple.com/en-us/103769)

在仓库根目录运行 `bash tool/mock_server/gen_test_certs.sh` 可重签叶证书。脚本复用现有的 `ca.pem` 和 `ca.key`，其中任一文件缺失时生成一套长期测试 CA。
