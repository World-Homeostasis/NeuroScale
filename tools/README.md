# 开发工具与发布边界

以下路径相对于应用仓库。默认在应用根目录工作。**普通分析、Flutter 测试和本地 APK 构建无需调用本目录脚本**。App 在设备上运行 Dart 和 Android 原生实现。0.9.1+18 ARM64 构建的 ZIP 条目、原生库、Flutter 资源和依赖中未发现 Python 脚本、解释器或嵌入插件。Python 仅用于下面的桌面流程。

## 两个有外部副作用的入口

| 文件与状态 | 目录、依赖和输入 | 输出、网络与风险 |
|---|---|---|
| tools/Release.cmd · 应用发布入口 | Windows 从任意目录启动，切到 tools。Python 3、pip | 缺少 bsdiff4 时尝试联网安装 1.4.4 二进制包，随后运行 release.py。会触发下面的发布操作 |
| tools/release.py · 应用发布主程序 | 自定位到应用根，Tkinter、Git、已登录的 gh、Flutter/Dart、Android SDK build-tools 36.0.0、JBR 和原签名环境。输入递增版本与说明 | 联网核对公开远端和干净 main，写 pubspec.yaml、lib/registry.dart、CHANGELOG.md，检查、测试、构建和验签。APK 放应用上级。提交、打标签、推送、创建预发布、上传资产，再提交推送 update.json。失败时先查本地与远端进度，不能假定已全部回滚 |
| tools/delta.py · 应用发布助手 | release.py 在应用根调用。bsdiff4、JAVA_HOME 下的 javac/java、gh、旧 APK、新 APK | build_patches 查询 Releases，最多选三个旧构建，缺少匹配文件时联网下载。make_patch 本地写 gzip NSD1，输出在 APK 同目录。调用 DeltaCheck，比完整包小才返回给发布流程。自身不改源码、不提交 |
| tools/Publisher.cmd · 量表发布入口 | Windows 切到 tools，用 pythonw.exe 启动 publisher.py | 本身无安装步骤，后续可联网并发布独立量表仓库 |
| tools/publisher.py · 量表发布台 | 依赖同级 ../NeuroScale-Library、Python 3、Tkinter、jsonschema、qrcode、Pillow、Git 与 gh。输入单表 JSON、元数据及变更说明 | sync 联网快进量表 main。stage 在临时副本写 scales、registry.json、index.json、CHANGELOG.md 和 _site。确认后复制选定文件、提交推送量表库并等待 pages.yml。另可保存二维码。不会打应用 APK 或改应用源码 |
| tools/validator.py · 发布台导入的校验与构建模块 | publisher 在 read/stage 中指定 v.R 为量表根或其副本。依赖 jsonschema、schemas、scales、registry.json 和站点文件。直接运行时默认根是应用仓库，缺少这些输入 | validate 只检查，build 写 index.json 和 _site，--verify 还会请求站点。无 Git 操作。与量表仓库 scripts/build.py 同步核对，勿在应用目录当通用检查命令 |

发布台要求两个仓库同级，普通开发不需要量表仓库。不要用发布入口试打包。发布脚本按固定文本替换版本，改动前检查 [技术债](../docs/TECH_DEBT.md)。公开提交须核对内容与分发权。

## 验证工具

下列独立检查不提交、不发布、不改业务源码。除 verify.ps1 的依赖解析及构建外，所列检查使用本地输入。用独立合成目录，避免覆盖同名样例。

| 文件与状态 | 目录、依赖和输入 | 输出与副作用 |
|---|---|---|
| verify.ps1 · 日常检查 | 应用根，PowerShell、Flutter/Dart。可选 -BuildApk 或 -EmulatorId | pub get 可能联网、更新锁文件或缓存。分析、测试，选配构建 APK。指定模拟器还会用 adb 安装、启动，限专用 ARM64 环境 |
| tools/check_vectors.dart · 计分样例 | 在应用根目录运行 dart tools/check_vectors.dart 定义路径 样例路径。样例见相邻量表库 examples/paper.vectors.json | 只读，使用真实 Session 比较独立预期，失败时返回非零退出码 |
| tools/test_publisher.py · 发布台回归 | tools 下用 Python，依赖发布台模块及同级量表库 examples/demo.json 等 | 复制量表库到临时目录模拟新增、更新、冲突、下架和恢复，写临时目录并输出断言结果，无推送 |
| test/VaultCheck.java · 备份往返 | 应用根用 JDK 与 Vault.java 一起编译到临时目录，运行 VaultCheck，参数为含 snapshot.json 的合成目录 | 写 test.nsb、restored.json，核对原文一致、错密和篡改拒绝。固定测试口令仅供合成样例 |
| test/verify_export.py · 手动回归 | 应用根，Python 标准库，参数为上述目录，另需 results.json、long.csv、wide.csv | 只读，核对 2 个合成档案、5 份有效评估、51 行条目、字段关联和还原结果。依赖固定样例，不能当任意导出的通用校验 |
| test/DeltaCheck.java · 发布前及离线检查 | 应用根用 JDK 与 Delta.java 一起编译。按顺序传旧 APK、对应 .nsd、新 APK | 在系统临时目录合成并逐字节比较，结束移除临时 APK。自动发布也会调用 |
| test/verify04.R · 手动回归 | 应用根运行 Rscript test/verify04.R 加样例目录，读取 sorting-wide.csv、bench-wide.csv、items.csv、data_dictionary.csv | 控制台核对两次就诊、测量、单位及字典，无写入 |
| test/device04.R · 模拟器导出回归 | 在含 device-sorting.csv 和 device-bench.csv 的合成导出目录用 Rscript 指向本脚本 | 控制台核对两份宽表的关联、分数和测量，不连接设备 |

样例生成开关与恢复顺序见 [验证入口](../AGENT_CONTEXT.md#验证入口)。脚本保留在原目录，避免破坏相对路径、模块导入和双仓定位。
