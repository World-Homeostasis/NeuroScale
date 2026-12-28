# NeuroScale

NeuroScale 是一款可以离线使用的 Android 量表评分与随访记录工具。你可以直接打开量表完成一次评分，也可以把多次评估保存在同一份档案里，查看分数趋势，逐题比较两次作答的差异。

[下载安装包](https://github.com/World-Homeostasis/NeuroScale/releases) · [使用与维护手册](docs/维护手册.md) · [更新日志](CHANGELOG.md)

## 主要功能

- **量表评分**　整表录入和逐题作答可以随时切换。遇到需要说明的题目可以添加备注，提交前可一键定位未答项。
- **随访对比**　按档案整理初诊、随访和历史补录。查看总分或各维度的变化趋势，点按图中的分值即可打开当次报告。
- **记录管理**　未完成的评估可以保存为草稿。已提交的记录支持修订和作废，并可追溯变更历史。
- **量表管理**　收藏常用量表，将多份量表组合使用，或从 JSON 文件导入自定义量表。量表中心支持预览和安装不同版本。
- **备份与导出**　按筛选条件导出记录，或使用独立密码创建完整的加密备份。

## 第一次使用

在运行 Android 10 或更高版本的 ARM64 设备上，从 [GitHub Releases](https://github.com/World-Homeostasis/NeuroScale/releases) 下载并安装 APK。首次打开可直接进入，也可设置开屏密码并启用指纹或其他生物识别。旧版升级首次需输入原密码。关闭开屏锁后，能使用此设备的人也能直接查看档案。

**想先试一次评分？** 搜索量表或从分类中直接点开卡片。点星标即可置顶。填完后点「定位未答」检查遗漏，点「查看结果」。选择「完成」直接退出，或点「关联/保存到档案（可选）」保存本次评分。

**想看多次评估的变化？** 保存时选择已有档案或新建档案，再选择「新建初诊」。下次在同一档案下选择「新建随访」，使用同一量表完成评分，再到档案详情中查看趋势和逐题对比。

在「设置 → 高级功能」中打开量表中心、量表工具、更多筛选以及参考文献入口。

## 数据与联网

数据库使用 SQLCipher 加密，随机密钥由 Android Keystore 保护。开屏密码与备份密码分别管理。卸载或清除应用数据会丢失本机密钥，跨设备请用加密备份恢复。升级或换机前，建议在「设置 → 高级设置 → 创建加密备份」中导出备份文件，单独保管备份密码。

日常评分、查看报告和对比历史记录都可以离线完成。应用不会在启动时自动同步目录，也不会推送更新提醒。

- **更新软件**　点「设置 → 检查并下载更新」，应用才会连接 GitHub。发现新版后优先下载匹配的增量包，合成失败时改用完整包。下载时可暂停，网络中断最多自动重试 3 次。退出后再次点击检查更新可从缓存继续。校验通过后由你在 Android 系统中确认安装。
- **获取量表**　在「量表中心」手动同步目录、添加订阅源或获取在线量表时才会访问相应来源。已安装的量表可以离线使用。

## 开发与本地构建

应用主体使用 Dart 和 Flutter。Android 端用 Kotlin 接入设备密钥、系统文件选择和安装器，Java 负责加密备份和增量包还原。Python 用于桌面发布、量表校验和开发验证。普通 Flutter 构建不调用这些脚本，ARM64 安装包不含 Python 运行时。

1. 安装 Flutter 稳定版及 Android Studio，配置 Android SDK 和 JDK。已验证 Flutter 3.50.3、Dart 3.14.3。项目要求 Dart ^3.14.3，锁文件要求 Flutter ≥3.47.0。Android 的 Java 与 Kotlin 目标为 17。用 `flutter doctor -v` 检查工具链。
2. 从含 pubspec.yaml 的应用根目录执行以下命令。首次可能下载依赖、Gradle 和 SQLCipher 原生库。依赖或 Gradle 启动文件缺失时先查[构建风险](docs/TECH_DEBT.md)，保留原锁文件及签名环境。
3. 调试选择专用测试设备，使用合成数据。若只需要构建 APK，可跳过 flutter run。

~~~powershell
flutter pub get --enforce-lockfile
flutter devices
flutter run
flutter analyze --no-pub
dart analyze
flutter test --no-pub -r expanded
flutter build apk --release --target-platform android-arm64 --no-pub
~~~

本地输出为 `build/app/outputs/flutter-apk/app-release.apk`，仅 ARM64，最低 Android 10。当前 release 配置使用本机调试证书。覆盖安装前核对包名和原签名，避免因卸载丢失数据。以上命令不会提交或发布。自动发布应用与发布量表是两个独立操作，涉及联网和仓库写入，详见[工具与风险](tools/README.md)。

### 从哪里开始读

- `lib/` 包含页面、计分、持久化、导出、订阅和应用更新。平台实现及打包配置在 `android/`。
- `assets/` 存放随包量表和依赖声明，`examples/` 是导入样例，`test/` 是自动化测试与验证工具。
- [接力地图](AGENT_CONTEXT.md) 按用户动作索引源码、兼容约定与测试。[维护手册](docs/维护手册.md) 说明日常操作和维护流程。
