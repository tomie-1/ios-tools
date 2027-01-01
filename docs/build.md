# 构建与验证

## GitHub Actions

在 [Build packages](https://github.com/tomie-1/ios-tools/actions/workflows/build.yml) 选择 **Run workflow**，选择分支和目标。单独更新工具时只选对应目标。`all` 会同时启动五个独立任务。勾选 `preflight` 可在配置阶段结束，不生成 deb。

Node.js 使用 Apple Silicon，其他目标使用 Intel macOS。macOS 负责交叉编译、RootHide 路径适配、签名和 Mach-O 检查。Ubuntu 将签名后的文件打成 deb，核对版本和架构，并为 Python 检查文件归属、依赖和软链。每个工具完成编译后即可独立打包。

下载 `<目标>-iphoneos-arm64e` 产物，包含 deb、SHA256SUMS、文件清单和二进制检查报告。`staged-*` 仅用于任务之间传递文件。

## 本地构建

在干净的 macOS 工作区安装 Xcode 和 iPhoneOS SDK，准备 Bash、Python 3、CMake、pkg-config、ccache、ldid 和 dpkg。Node.js 需要 arm64 主机和 Python 3.12，其他目标在 CI 中使用 Python 3.13。

在仓库根目录执行下列命令。可将 `tool` 换成 `packages/` 下的其他目录名。

```sh
tool=sqlite3
bash "packages/$tool/build.sh"
bash "packages/$tool/package.sh"
(cd "dist/$tool" && shasum -a 256 -c SHA256SUMS)
```

设置 `STAGE_ONLY=1` 运行第二步可跳过本机 dpkg。把 `dist/<目标>/` 复制到相同提交的 Linux 工作区，再执行 `bash scripts/package.sh "dist/$tool"`。每次切换配方或 SDK 请使用独立的干净工作区。

## 真机验证

在已安装目标包的 RootHide 设备上，从仓库根目录运行对应测试。Git 和 Python 的 HTTPS 检查需要联网，curl 默认仅访问本地回环服务。

```sh
sh tests/nodejs/run.sh
sh tests/python3/test-python3.sh
sh tests/git/test-git.sh
sh tests/sqlite3/test-sqlite3.sh
python3 tests/curl/test-curl.py
```

可用 `sh tests/nodejs/test-stability.sh` 重复验证 npm、npx 和并发 Worker（未设置 `NODE_TEST_BINDIR` 时会自动使用当前 `PATH` 中 `node` 所在目录；单独运行 `tests/nodejs/test-device.sh` 测试非 `/usr/bin` 路径时可手动指定 `NODE_TEST_BINDIR`）。用 `python3 tests/curl/test-curl.py --online` 检查外部 HTTPS 和证书验证。
