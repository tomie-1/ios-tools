# Node.js 移植说明

当前配方基于 Node.js 24.24.0 和 V8 13.6。下列改动只针对 iOS 和 RootHide，升级上游时需重新检查对应实现。

| 补丁 | 解决的问题 |
| --- | --- |
| [iOS SDK](../packages/nodejs/patches/01-ios-sdk.patch) | 适配 Apple 链接器、系统框架、证书接口和 iOS 15 的 libc++。 |
| [V8](../packages/nodejs/patches/02-v8-ios.patch) | 按内存页管理 JIT 写入，避免后台代码生成与执行争用同一页。 |
| [libuv](../packages/nodejs/patches/03-libuv-cwd.patch) | 创建子进程时将工作目录转换一次，兼容引导路径、真实路径和相对路径。 |
| [文件系统](../packages/nodejs/patches/04-node-filesystem.patch) | 处理 libc++ 文件复制与递归删除时的 RootHide 路径。 |

## 已验证环境

iPhone 13 Pro Max，A15，iOS 15.5，Dopamine RootHide 0.1.0。最低编译目标为 iOS 15.0，其他机型和系统版本需要单独验证。

验证项目包括 JIT、WebAssembly、并发 Worker、中文 ICU、Inspector、SQLite、子进程、文件复制与删除，以及 npm 安装和脚本执行。参见[真机验证](build.md#真机验证)。

## 实现边界

- 保留并发 TurboFan、GC 和 Worker。限制 Maglev 后台写入和代码空间清扫，以降低执行中修改代码页导致的崩溃风险。
- libuv 使用 RootHide 路径转换后调用系统接口。npm 沿用 Node.js 源码附带版本。
- 使用 Node.js 内置根证书。包内不含 Corepack。签名项见 [entitlements.plist](../packages/nodejs/entitlements.plist)。

## 上游与参考

构建使用 [Node.js](https://github.com/nodejs/node) 源码和 [libroothide](https://github.com/roothide/libroothide) 的路径适配工具。Node.js 许可保留在包内的 `/usr/share/doc/nodejs/copyright`。

移植参考 [openclaw-ios](https://github.com/j0shua-SYSON/openclaw-ios)、[nodejs-ios-roothide](https://github.com/MasLCH957/nodejs-ios-roothide) 和 [OwnGoal Stripe](https://github.com/owngoal-dev/owngoal-stripe)。
