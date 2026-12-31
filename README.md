# iOS Tools

[![Checks](https://github.com/tomie-1/ios-tools/actions/workflows/checks.yml/badge.svg)](https://github.com/tomie-1/ios-tools/actions/workflows/checks.yml)

为 iOS 15 及以上的 RootHide 环境构建命令行工具。Debian 包架构为 `iphoneos-arm64e`，可执行文件为 iOS arm64。

| 工具 | 版本 | 包与命令 |
| --- | --- | --- |
| [Node.js](docs/porting.md) | 24.24.0 | `nodejs` 包含 node、npm 11.21.3、npx 和头文件 |
| [Python](packages/python3/) | 3.13.9 | `libpython3.13`、`python3.13` 和可选的默认入口 `python3` |
| [Git](packages/git/) | 2.56.1 | `git` 支持本地仓库和 HTTPS 传输 |
| [SQLite](packages/sqlite3/) | 3.55.0 | `sqlite3` 包含 sqlite3 和 sqldiff |
| [curl](packages/curl/) | 8.24.0 | `curl` 支持 HTTP/2、SFTP 和压缩传输 |

## 获取与安装

1. 在 [Build packages](https://github.com/tomie-1/ios-tools/actions/workflows/build.yml) 中打开对应的成功构建，下载工具名以 `-iphoneos-arm64e` 结尾的产物。若产物已过期，可按[构建指南](docs/build.md)重新生成。
2. 解压后在产物目录执行 `sha256sum -c SHA256SUMS`，确认全部通过。
3. 在设备上用 Sileo 打开 deb，核对依赖和待替换的包再安装。Python 请按[分包说明](packages/python3/)选择需要的包。

Git 和 curl 各自静态链接 libcurl。需要共享库的其他软件仍需单独安装相应的库包。

[构建与真机验证](docs/build.md) · [Node.js 移植说明](docs/porting.md) · [参与贡献](CONTRIBUTING.md)
