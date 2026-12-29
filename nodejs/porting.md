# Node.js 24 iOS RootHide 移植记录与真机验收

测试设备：iPhone 13 Pro Max（`iPhone14,3`，A15 / T8110），iOS 15.5（19F77），Dopamine RootHide 0.1.0。

## 根因分析与设计决策

### 1. V8 JIT / WebAssembly（A15 + iOS 15.5）

- **真机原语实测**：
  - `libSystem.B.dylib` 不存在 `pthread_jit_write_protect_np` 及 `os_thread_self_restrict_rwx_*`。
  - `MAP_JIT` 在所有测试权限组合（含 `dynamic-codesigning`、`allow-jit`、`get-task-allow`、`run-unsigned-code`）下均返回 `EINVAL`。
  - 普通 `mmap(RWX)` 静默降级为 `RW`，执行触发 `SIGBUS`。
  - Dopamine arm64e 默认开启 `pmap->wx_allowed`，**仅需 `com.apple.private.security.no-container` 最小权限**，在 `root`（uid 0）与 `mobile`（uid 501）下 `mmap(RW) <-> mprotect(RX)` 均正常（16KB 约 `0.85 µs`），多线程在互不重叠页上并发执行与翻转零崩溃。
- **历史问题根因**：
  - `24.24.0-2` 传 `--no-jitless` 触发 `SIGBUS`（崩溃页 `---/rwx`）：上游 V8 13.6 的 `code-range.cc` 在 iOS 上跳过预提交却仍使用 `kRecommitOnly`（Darwin 上 `RecommitPages` 仅做 `madvise`）。
  - `node22` Worker 偶发 `SIGBUS`：其 `ThreadIsolation::SetPermissionsOnAllJitPages` 全局翻转全进程所有 Isolate 的代码页。
  - `24.24.0-3` 默认 `npm` 偶发 `SIGBUS`：崩溃报告定位到 `V8Worker` 线程运行 `--maglev-build-code-on-background` 时直接向主线程正在执行的同一 16KB `CODE_SPACE` 页写入 `InstructionStream`。
- **最终方案（`24.24.0-5`）**：
  - 新增 `V8_HAS_IOS_WX_JIT_WRITE_PROTECT` 与 16KB 页级引用计数 `IosJitPageWriteScope`，覆盖全部 `WritableJitAllocation`、`WritableJitPage`、`WritableJumpTablePair` 及 7 处堆直接写点。
  - 禁用 iOS `MAP_JIT` 与 `V8_TRAP_HANDLER_SUPPORTED`（避免 8GB WASM guard 分配失败并自动启用显式边界检查）。
  - `CODE_SPACE` 在 STW GC 内同步清扫，`concurrent_sparkplug` 自动关闭，`maglev_build_code_on_background = false`（仅将最终安装移回主线程，保留后台构图与并发 TurboFan / GC）；WASM 默认关闭跨 Isolate 缓存、懒编译与后台 tier-up，且 import wrapper 按 16KB 页隔离。

### 2. RootHide 路径适配（`cwd` + `std::filesystem`）

- **`libuv` 子进程 `cwd`**：RootHide `vroot.h` 的 `posix_spawn_file_actions_addchdir_np` 宏误传 `path` 而非 `newpath`，且 `jbroot_alloc()` 非幂等。`deps/uv/src/unix/process.c` 在 iOS 上先用 `jbroot_alloc()` 映射一次，再直接调用 `libSystem.B.dylib` 原生 `posix_spawn_file_actions_addchdir_np`，移除 `nodejs/finalize.py` 中对 `@npmcli/promise-spawn` 的补丁。
- **`std::filesystem`（`fs.rmSync` / `fs.cpSync`）**：系统 `libc++.1.dylib` 绕开 `symredirect`，导致虚拟路径下 `fs.rmSync` 静默不删除。`src/node_file.cc` 在 `std::filesystem` 边界统一经 `jbroot_alloc()` 映射，在 `CopyUtimes` 经 `rootfs_alloc()` 还原虚拟路径给 `uv_fs_*`。

### 3. 功能完整性与 CI 评估

- 启用 `--with-intl=full-icu`（复用树内 `icudt78l.dat.bz2`）、开启进程内 Inspector、保留默认内置 `node:sqlite`，未启用 Corepack。
- 评估 Ubuntu ARM64 公开 runner：虽具 4 核 16GB 资源优势，但缺少官方 Apple iPhoneOS SDK 与 `ld64`/`otool`/`vtool` 校验链；保留 `macos-26` 并改用 `cache/restore` + `if: always()` 的 `cache/save` 后，增量构建已缩至约 8 分钟。

## `24.24.0-5` 真机验收记录（2026-12-29）

- 提交：`947937e`，Actions：[52553971424](https://github.com/tomie-1/ios-tools/actions/runs/52553971424)（耗时 `8m15s`）
- 包：`nodejs_24.24.0-5_iphoneos-arm64e.deb`（`25,558,788` bytes）
- SHA256：`51e915f8c6f45c548653837c157d60f1d0db0f117a6a606d8223700c63ce7a88`
- 权限：`ldid -e` 仅含 `com.apple.private.security.no-container = true`
- 动态库：`CoreFoundation`、`Security`、`CoreServices`、`libSystem.B.dylib`、`libc++.1.dylib`、`@loader_path/.jbroot/usr/lib/libvrootapi.dylib`
- 独立目录隔离测试与正式安装复测均全部通过，测试全程 `CrashReporter` 新增 `node*.ips` 为 `0`：
  - `test-runtime.cjs`（`root` 与 `mobile` 均 12/12 PASS）：JIT、WebAssembly、5× Worker、5× Worker+WASM、Inspector、zh-CN full ICU、SQLite、shell、env node、显式 cwd、临时 cwd 身份、`fs.cpSync` & `fs.rmSync`
  - 稳定性：`npm -v` 30/30、`npx -v` 15/15、`test-parallel.cjs`（主线程 + 3 Worker 并发 WASM + GC）15/15、`test-device.sh` 3/3
  - 联网：`npm ping` 返回 `PONG 667ms`；空格/软链/相对路径 `cwd` 全通过；`@npmcli/promise-spawn` 零改动
  - 性能：500 万次整数热循环 `5.20 ms`（`-2` jitless 为 `325 ms`，`node22` 为 `~7 ms`）

## 回滚方案

- 保留回滚基线 `/var/mobile/.agents/artifacts/nodejs_24.24.0-2_iphoneos-arm64e.deb`（SHA256 `46e118aa6dd03ce4fb246c58b62ebc1a1e8d507854bef5c8a191e0ca25d08f4b`），如需回退直接执行 `dpkg -i <deb>`。
- `/usr/local/bin/node22`、`npm22`、`npx22` 与 `/usr/bin/node` 无文件冲突，始终独立共存。
