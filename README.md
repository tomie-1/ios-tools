# iOS Tools

[![Node.js build](https://github.com/tomie-1/ios-tools/actions/workflows/node.yml/badge.svg?branch=main)](https://github.com/tomie-1/ios-tools/actions/workflows/node.yml)

适用于 iOS 15 及以上 RootHide 环境的命令行工具。

| 软件 | 版本 | 包架构 | 包含命令 |
| --- | --- | --- | --- |
| [Node.js](https://nodejs.org/) | 24.24.0 | `iphoneos-arm64e` | `node` · `npm` · `npx` |

Node.js 自带 npm 11.21.3 和开发头文件，支持 JIT、WebAssembly、Worker、中文国际化、SQLite 和 Inspector。

## 安装

1. 在设备终端执行 `dpkg --print-architecture`，确认输出为 `iphoneos-arm64e`。
2. 登录 GitHub，在 [Actions](https://github.com/tomie-1/ios-tools/actions/workflows/node.yml) 打开主分支最近一次成功的完整构建。
3. 从 **Artifacts** 下载 `nodejs_24.24.0_iphoneos-arm64e`，解压后用 Sileo 打开同名 deb，确认依赖并安装。

## 快速验证

```sh
node -v
npm -v
npx -v
node -e "console.log('Hello, iOS!')"
```

含原生扩展的 npm 包可能需要为 iOS 单独编译。详情见[兼容性说明](docs/porting.md)。

## 开发

[构建与验证](docs/build.md) · [移植实现](packages/nodejs/patches/) · [贡献指南](CONTRIBUTING.md)
