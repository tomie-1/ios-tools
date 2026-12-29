# iOS Tools · RootHide

面向 iOS 15+ 的实验性命令行工具构建仓库。当前只包含 Node.js。
仅手动触发 Actions，产物保存在该次构建中。不会自动发布软件源或安装到设备。

## 24.24.0-4 候选验证

本分支在 -3 的基础上将 V8 默认参数设为 --single-threaded，保留 JIT、WASM、full ICU、Inspector 和原生 cwd 处理。这个参数约束 V8 后台任务，Node Worker 仍需单独测试。-3 在手机上通过命令行传入此参数后，npm 启动 20 次、npx 启动 10 次、并行 Worker 测试 10 轮均通过。尚需验证实际编译产物。SIGBUS 的根因还未确认。

真机上将候选的 bin 目录置于 PATH 首位，设置 NODE_TEST_BINDIR 指向同一目录，运行 sh scripts/test-stability.sh。联网另测 npm ping。下方首版及 -2 记录仅作历史参考。

## Node.js

版本和上游提交固定在 [nodejs/versions](nodejs/versions)。目标为 iOS arm64，deb 架构为 iphoneos-arm64e。
Node 和随源码提供的 npm、npx、头文件放进同一个 deb，使用 /usr 前缀。
保留旧版 /usr/local/bin/node22，不改 PATH、系统 Python 或共享库。

| 层次 | 依赖与用途 |
| --- | --- |
| macOS 构建机 | Apple Silicon、Xcode、Python 3.12、ccache、ldid、dpkg |
| 随 Node 编译 | V8、OpenSSL、libuv、SQLite、small ICU 等，使用上游内置版本 |
| 设备 | iOS 15+、RootHide 0.1.0+、libiosexec1、coreutils 和 dash。最低包版本按测试设备保守设置 |
| npm 扩展 | 原生插件可能需要单独交叉编译和签名。附带头文件不代表本机有编译工具链 |

首版默认 jitless，WebAssembly 可能不可用，未启用 Inspector 和 Corepack。使用 Node 内置 CA，不读取 macOS 钥匙串。
普通用户安装全局 npm 包需指定可写 prefix，并把对应 bin 加入自己的 PATH。

## 构建与验收

1. 在全新工作树手动运行 Node.js for RootHide。勾选 preflight 只检查工具链、源码适配和 configure。
2. 完整构建依次运行 scripts/build-node.sh 和 scripts/package-node.sh。核对 dist 下的 SHA256SUMS、links.txt、platform.txt 和 files.txt。
3. 安装前检查 deb 文件冲突和 APT 模拟结果。安装后在设备的仓库目录运行 sh scripts/test-device.sh，离线验证路径、子进程、SQLite、项目与全局 npm 安装。临时 prefix 和缓存仅用于测试。
4. 联网时另测 npm ping 和 HTTPS。通过真机测试前不作为稳定包分发。

## 来源

- [Node.js](https://github.com/nodejs/node) 提供运行时、安装脚本及 npm，包内保留上游 LICENSE。
- [libroothide](https://github.com/roothide/libroothide) 提供构建机使用的 symredirect，运行库由设备已有的 roothide 包提供。
- iOS SDK 兼容性参考 [MasLCH957 的移植记录](https://github.com/MasLCH957/nodejs-ios-roothide) 和 [OwnGoal Stripe](https://github.com/owngoal-dev/owngoal-stripe)。

## 真机回归

24.24.0-2 在打包阶段加入 no-container 签名项，避免 iOS 15.5 启动时终止进程。
随包 npm 在创建子进程时转换 RootHide 的 /rootfs/ 工作目录。
这个修复只覆盖随包 npm 的 promise-spawn。自行调用 child_process 并指定虚拟 cwd 的程序仍可能遇到 ENOENT。

已安装时运行 `sh scripts/test-device.sh`。临时解包测试时，把解包后的 usr/bin 放在 PATH 首位，
设置 NODE_TEST_BINDIR 指向同一目录，并确保该目录的 .jbroot 链接能定位当前引导根。

[下一版移植依据和真机验收步骤](nodejs/porting.md)
