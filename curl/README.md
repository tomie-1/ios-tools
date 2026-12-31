# curl 8.24.0

适用于 iOS 15+ RootHide 的 `curl_8.24.0_iphoneos-arm64e.deb`。包只安装 `/usr/bin/curl` 和许可、源码摘要等文档。libcurl、OpenSSL、nghttp2、libssh2、Brotli、Zstandard 和 libidn2 静态链接。系统提供 zlib、libiconv 和 libSystem。证书路径为 `/etc/ssl/cert.pem`。

安装不会替换 `libcurl.4.dylib`，也不会移除 `libcurl4`。其他程序若需要共享库，应继续保留它。

## 与 8.0.1 的差异

- 支持 HTTP/2、HTTPS 代理、IPv6、IDN、SFTP 和 SCP。使用线程异步解析 DNS，依赖 c-ares 的选项（例如 `--dns-servers`）不适用。
- 新增 WS、WSS、IPFS、IPNS 和 MQTTS。RTMP、SMB、SMBS、NTLM、NTLM_WB 和 TLS-SRP 已由[上游移除](https://github.com/curl/curl/blob/curl-8_24_0/docs/DEPRECATE.md)。

## 构建与真机检查

在 feat 分支提交消息中指定 `[intel] [build:curl]` 可单独交叉编译 curl。版本和源码摘要分别见 [versions](versions) 和 [SHA256SUMS](SHA256SUMS)。Actions 产物包含 deb、校验值、文件列表、最低系统版本和链接记录。

在手机解包后，确认候选文件同目录的 `.jbroot` 链接指向当前引导根，然后执行下列命令。传入候选文件的绝对路径，省略路径会测试已安装的 curl。

```sh
python3 scripts/test-curl.py /path/to/usr/bin/curl
python3 scripts/test-curl.py /path/to/usr/bin/curl --online
```

离线测试使用本机回环服务，检查国际化域名、代理、压缩和文件读写。联网模式额外检查 curl.se 的 HTTPS、HTTP/2 和无效 CA 拒绝。SFTP 和 SCP 的协议声明由版本输出核对，远端认证另测。
