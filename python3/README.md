# Python 3.13 · RootHide

构建会生成三个 `iphoneos-arm64e` 包。安装顺序与下表一致。使用 APT 时把需要的本地 deb 一起传给安装命令。

| 包 | 内容 | 安装效果 |
| --- | --- | --- |
| `libpython3.13` | 标准库、pip 模块、头文件、静态库、版本化的 pkg-config 文件 | 为 Python 3.13 提供运行文件 |
| `python3.13` | 解释器、`pip3.13`、`pydoc3.13` 和其他版本化命令 | 可运行 `python3.13`，保留现有默认 Python |
| `python3` | 默认命令、手册和 pkg-config 软链 | 将 `python`、`python3`、`pip` 和 `pip3` 指向 3.13 |

## 共存与切换

只想使用 `python3.13` 和 `python3.13 -m pip` 时，安装前两包即可。已有脚本调用的 `python3` 不会改变。切换默认版本前，确认需要保留的 `python3.9` 在包管理器中标记为手动安装，并备份原来的 `python3` 入口包。回退时先恢复原入口包，再按需移除带版本号的两个包。

从已安装的 3.13 单包布局迁移时请同时安装三个包，交给 APT 排序处理文件归属。三个包使用完全一致的版本号。解释器保留静态链接的标准库扩展，未提供独立的 libpython 动态库。

## 检查

在仓库根目录执行 `python3 scripts/test-python-packages.py dist/python3` 核对文件归属、链接和依赖。真机解包后执行 `sh scripts/test-python3.sh <解包目录>/usr`。临时目录的 usr/bin 需要能通过 .jbroot 链接定位当前引导根。
