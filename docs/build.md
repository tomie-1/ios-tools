# 构建与验证

## GitHub Actions

在 Actions 的 Node.js for RootHide 工作流中选择分支并手动运行。勾选 preflight 时只运行到 configure，完整构建会生成 deb、SHA256SUMS、文件列表和链接检查报告。工作流不自动发布到软件源。

## 本地构建

使用 Apple Silicon Mac、完整 Xcode、iPhoneOS SDK 和 Python 3.12。从新的仓库工作树执行以下命令。

```sh
brew install ccache dpkg ldid
scripts/build-node.sh
scripts/package-node.sh
(cd dist && shasum -a 256 -c SHA256SUMS)
```

源码和临时文件位于 `build/`，产物位于 `dist/`。若只修改 Debian 元数据，可在已有编译结果上重跑打包脚本。再次从源码构建时，使用新的工作树以免覆盖本地修改。

构建脚本从 [版本清单](../packages/nodejs/versions) 读取提交和版本，在应用补丁前核对 Node 和 npm 版本。打包脚本检查可执行文件、头文件、架构、最低系统版本、链接库和签名。包架构为 `iphoneos-arm64e`，可执行文件为 iOS arm64。

## 版本迁移

`nodejs` 的包版本与 Node.js 上游版本一致。dpkg 将 `24.24.0` 排在 `24.24.0-5` 之前。已有修订版的设备需要保留原 deb，并手动安装一次新包。确认没有软件源继续提供旧修订版，否则包管理器可能再次推荐它。

## 真机验证

在设备仓库根目录运行以下测试。测试会在临时目录中安装本地 npm 示例包，使用独立的全局安装前缀。

```sh
sh tests/nodejs/run.sh
npm ping
```

测试未安装的候选时，将它的 `usr/bin` 放到 PATH 首位，设置 `NODE_TEST_BINDIR` 为同一目录，确保其中的 `.jbroot` 链接指向当前引导根。用 `node -p process.execPath` 核对实际路径。联网检查独立运行，方便在离线时验证其余功能。

普通用户全局安装 npm 包需要可写的 prefix。含原生扩展的第三方模块可能需要单独交叉编译和签名。
