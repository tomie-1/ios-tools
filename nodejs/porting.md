# Node 下一版的构建前验证

测试环境为 A15、iOS 15.5、RootHide 0.1.0。当前已安装的 24.24.0-2 仍是 jitless 版本。
以下是研究记录和下一版验收条件，不代表功能已交付。

## 实现对照

- [openclaw-ios](https://github.com/j0shua-SYSON/openclaw-ios/tree/31a6780cdc86917cf43e9edd40544104e189e70d) 记录了 A9 上的 JIT 和 WASM。[独立 node-ios](https://github.com/j0shua-SYSON/node-ios/tree/deb413641ba05d1661d5dab39b1dc21504650997) 的 README 仍把公开二进制列为 jitless。A9 针对旧硬件的内存管理改动不能直接证明 A15 多线程稳定性。
- [MasLCH957](https://github.com/MasLCH957/nodejs-ios-roothide/tree/3ced5408e3057c331443a573ba50ef86e4b2f611) 以 A15、iOS 16.5 为目标，作者标注尚未验证。未找到 DaFei 22.12.0-27 对应的完整公开构建配方。
- [V8 配置](https://github.com/nodejs/node/blob/5ce7963b998f5e944b6f18def1dbe23e7e2e164d/deps/v8/src/base/build_config.h#L30-L44) 区分 macOS 和 iOS 17.4+。本机直接给 24.24.0-2 传 --no-jitless 收到 SIGBUS。22.12.0 能运行主线程 JIT 和 WASM，Worker 执行 WASM 时出现过间歇性 SIGBUS，原因尚未确认。
- 22.12.0 支持 Inspector、中文 ICU，SQLite 需要 --experimental-sqlite。下一版目标为 full-icu、保留 Inspector、默认 SQLite。调试测试只建立进程内会话，不开放网络端口。

## 工作目录

[libuv](https://github.com/nodejs/node/blob/5ce7963b998f5e944b6f18def1dbe23e7e2e164d/deps/uv/src/unix/process.c#L559-L569) 把 cwd 传给 addchdir_np。
[RootHide 的包装宏](https://github.com/roothide/libroothide/blob/cb236f9cf1c5e2ac932611328998a62b4b133e33/vroot.c#L49-L58) 生成 newpath，
但[该函数的参数表](https://github.com/roothide/libroothide/blob/cb236f9cf1c5e2ac932611328998a62b4b133e33/vroot.h#L54-L55) 仍传 path。
本机运行 python3 scripts/probe-cwd.py，原始虚拟路径与真实侧路径都返回 ENOENT，先经 jbroot() 转换均能读到目标文件，缺失目录仍返回 ENOENT。

下一版应在 libuv 提交工作目录时只映射一次，保留相对路径语义。先验证系统包装器是否已经修正，避免二次转换。移除 nodejs/finalize.py 对 npm 的路径替换，保留签名校验。用未改动的 npm 和独立 child_process 同时验收。

## 验收顺序

1. 在同一设备运行 python3 scripts/probe-cwd.py，确认当前 RootHide 行为。遇到差异先重新核对运行库版本。
2. 候选运行时放在独立目录，PATH 首位指向其中的 bin。运行 node scripts/test-runtime.cjs。此综合检查故意严格，现有两个版本都未全部通过。Worker 探针在独立进程重复运行，单次成功不足以排除偶发崩溃。
3. 运行 sh scripts/test-device.sh 复测 npm、npx、脚本和临时全局安装，另用 npm ping 验证 HTTPS。比较原始 npm 文件，确认不再依赖路径替换。
4. 检查 deb 的架构、最低系统版本、链接库、签名和文件冲突。保留上个可用 deb，候选通过前不替换已安装版本。
