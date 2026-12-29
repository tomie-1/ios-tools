# iOS Tools · RootHide

面向 iOS 15+ 的命令行工具构建仓库。当前包含 Node.js 24 LTS。
仅手动触发 Actions，产物保存在该次构建中。不会自动发布软件源或安装到设备。

## Node.js

版本和上游提交固定在 [nodejs/versions](nodejs/versions)。目标为 iOS arm64，deb 架构为 `iphoneos-arm64e`。
Node 和随源码提供的 npm、npx、头文件放进同一个 deb，使用 `/usr` 前缀。
保留旧版 `/usr/local/bin/node22`、`npm22`、`npx22` 作为独立回退，不改 PATH、系统 Python 或共享库。

| 层次 | 依赖与用途 |
| --- | --- |
| macOS 构建机 | Apple Silicon（`macos-26`）、Xcode、Python 3.12、ccache、ldid、dpkg |
| 随 Node 编译 | V8（全功能 JIT/WASM）、OpenSSL、libuv、SQLite、full ICU、Inspector，使用上游内置版本 |
| 设备 | iOS 15+、RootHide 0.1.0+、libiosexec1、coreutils 和 dash。最低包版本按测试设备保守设置 |
| npm 扩展 | 原生插件可能需要单独交叉编译和签名。附带头文件不代表本机有编译工具链 |

当前版本（`24.24.0-5`）启用完整 V8 JIT/WebAssembly（页粒度 W^X）、full ICU（含 `zh-CN`）、进程内 Inspector 与默认内置 `node:sqlite`，未启用 Corepack。使用 Node 内置 CA，不读取 macOS 钥匙串。仅保留最小签名权限 `com.apple.private.security.no-container`。
普通用户安装全局 npm 包需指定可写 prefix，并把对应 bin 加入自己的 PATH。

## 构建与验收

1. 在全新工作树手动运行 `Node.js for RootHide`。勾选 `preflight` 只检查工具链、源码适配和 `configure`。
2. 完整构建依次运行 `scripts/build-node.sh` 和 `scripts/package-node.sh`。核对 `dist` 下的 `SHA256SUMS`、`links.txt`、`platform.txt` 和 `files.txt`。
3. 安装前检查 deb 文件冲突与 `dpkg --dry-run -i`；先在独立临时目录（`PATH` 首位与 `NODE_TEST_BINDIR` 指向临时 `usr/bin`，并设置 `.jbroot` 链接）运行 `scripts/test-runtime.cjs`、`scripts/test-parallel.cjs`、`scripts/test-device.sh` 与 `npm ping`。
4. 全部通过后再执行 `dpkg -i` 升级，保留上个可用 deb 作为回滚基线。

## 原生 RootHide 适配要点

- **V8 页粒度 W^X（`V8_HAS_IOS_WX_JIT_WRITE_PROTECT`）**：iOS 15.5 A15（Dopamine RootHide）下 `MAP_JIT` 返回 `EINVAL` 且无 `pthread_jit_write_protect_np`，而 16KB 页级 `mprotect`（`RW <-> RX`）在最小权限下可用。`nodejs/prepare.py` 在 V8 13.6 各写入作用域接入页级引用计数与合并 `mprotect`，禁用后台 `CODE_SPACE` 清扫与 `maglev_build_code_on_background`（避免 `V8Worker` 与主线程竞争同一代码页），保留并发 TurboFan、Maglev 后台构图、并发 GC 与多 Worker 并行执行。
- **libuv `cwd` 映射**：RootHide `vroot.h` 对 `posix_spawn_file_actions_addchdir_np` 误传未映射的 `path`。`libuv` 在 iOS 上先经 `jbroot_alloc()` 映射一次，再直接调用 `libSystem.B.dylib` 原生符号，兼容虚拟路径、`/rootfs/` 真实路径、相对路径、软链与空格目录，且免疫未来 RootHide 修复后的二次转换。已移除之前针对 npm `@npmcli/promise-spawn` 的临时补丁。
- **`std::filesystem` 路径映射**：系统 `/usr/lib/libc++.1.dylib` 不经过 `symredirect`。`src/node_file.cc` 在 `RmSync` / `CpSync*` 边界经 `jbroot_alloc()` 转换路径（`CopyUtimes` 反向映射回虚拟路径给 `uv_fs_*`），确保 `fs.rmSync` 与 `fs.cpSync` 在 RootHide 虚拟目录正常工作。

## 来源

- [Node.js](https://github.com/nodejs/node) 提供运行时、安装脚本及 npm，包内保留上游 LICENSE。
- [libroothide](https://github.com/roothide/libroothide) 提供构建机使用的 `symredirect`，运行库由设备已有的 `roothide` 包提供。
- iOS SDK 兼容性参考 [MasLCH957 的移植记录](https://github.com/MasLCH957/nodejs-ios-roothide)、[openclaw-ios](https://github.com/j0shua-SYSON/openclaw-ios) 和 [OwnGoal Stripe](https://github.com/owngoal-dev/owngoal-stripe)。

[移植原理与真机验收记录](nodejs/porting.md)
