# iOS Tools

[![Node.js build](https://github.com/tomie-1/ios-tools/actions/workflows/node.yml/badge.svg?branch=main)](https://github.com/tomie-1/ios-tools/actions/workflows/node.yml)

为使用 RootHide 的 iPhone 构建命令行工具。每个包固定上游提交，保留可审查的源码补丁，并提供真机测试。

| 软件包 | 版本 | 命令 | 目标平台 |
| --- | --- | --- | --- |
| [Node.js](packages/nodejs/) | 24.24.0 | `node` · `npm` · `npx` | iOS 15+ · RootHide |

Node.js 包含 npm 11.21.3、开发头文件、完整 ICU 和内置 SQLite。支持 JavaScript JIT、WebAssembly、Worker 及进程内 Inspector。真机验证范围见[兼容性记录](docs/porting.md)。

## 获取安装包

1. 打开 [GitHub Actions](https://github.com/tomie-1/ios-tools/actions/workflows/node.yml)，选择目标提交对应的成功构建。
2. 下载并解压 `nodejs_24.24.0_iphoneos-arm64e`，在解压目录执行 `shasum -a 256 -c SHA256SUMS`。
3. 在设备运行 `dpkg --print-architecture`，确认结果为 `iphoneos-arm64e`，用 Sileo 打开 deb 并检查依赖。

安装后用 `node -v`、`npm -v` 和 `npx -v` 检查命令。若已安装带打包修订号的旧版，请先读[版本迁移说明](docs/build.md#版本迁移)。

## 开发

- [构建与验证](docs/build.md) 介绍工具链、源代码校验、打包和真机测试。
- [移植说明](docs/porting.md) 记录 V8、libuv 和 RootHide 的兼容性处理。
- [贡献指南](CONTRIBUTING.md) 说明如何提交补丁和报告故障。

本仓库维护构建配方。Node.js 源码来自 [nodejs/node](https://github.com/nodejs/node)，包内保留上游许可。构建时使用 [libroothide](https://github.com/roothide/libroothide) 提供的路径适配工具。
