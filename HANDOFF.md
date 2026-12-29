# NeuroScale Mobile 接手指南

这份文档记录 2026-12-29 的交接状态。先按 [AGENTS.md](AGENTS.md) 检查工作树，再从[模块地图](AGENT_CONTEXT.md)定位源码与测试。[旧交接稿](docs/AGENT_HANDOFF.md)只适用于 0.9.1 及以前。

## 在哪里工作

本地应用目录名为 **NeuroScale-Mobile**，对应 [World-Homeostasis/NeuroScale](https://github.com/World-Homeostasis/NeuroScale)，分支为 `main`。本地改名不改变 GitHub 地址、更新地址或 Android 包名。相邻目录必须叫 `NeuroScale-Library`，发布台与跨仓测试通过该名称查找[量表仓库](https://github.com/World-Homeostasis/NeuroScale-Library/blob/main/HANDOFF.md)。两个目录分别有自己的 Git 历史，在各自根目录提交。

```sh
git status --short --branch -uall
git remote -v
git log -1 --oneline
git diff
git diff --cached
```

如果从空工作目录重建，在共同父目录执行以下命令。已有工作区时直接核对远端和本地差异。

```sh
git clone https://github.com/World-Homeostasis/NeuroScale.git NeuroScale-Mobile
git clone https://github.com/World-Homeostasis/NeuroScale-Library.git NeuroScale-Library
```

## 当前状态与改动范围

- 已发布 [v1.0.2+21](https://github.com/World-Homeostasis/NeuroScale/releases/tag/v1.0.2%2B21)，Android 10+ ARM64 公开内测，包名 `org.neuroscale.neuroscale`。标签提交 `708980b`，发布后更新清单提交 `79aafe4`。后续版本以 `pubspec.yaml`、`lib/registry.dart`、`update.json` 和 Releases 交叉核对。
- 用户希望首次打开为空库，手动导入或刷新订阅，离线评分，可选建档。保留档案、记录与比较。没有启动同步、后台轮询或更新推送。仅使用合成测试数据。
- 用户已明确去掉旧量表特例。不要按名称、ID、摘要、选项编号增加分支。既有能力内的内容变更只进量表仓库。应用中的 `assets/starter.json`、`assets/common.json` 和演示定义仅供测试，不能作为当前在线目录或默认种子。APK 只打包该目录的 THIRD_PARTY.txt。
- 旧文件不会自动补齐隐式规则。曾经内置的 24 份已在独立目录提供，完整 MIDAS 用 v4。新版定义不能改变已提交记录的历史快照。不要因用户此前没有历史数据就删除数据库、重置密钥或重算旧结果。

| 任务 | 先看 | 核对 |
|---|---|---|
| 题型、条件、计分 | lib/definition.dart、capabilities.dart、session.dart、survey.dart | 新建、补录、分支切换、缺失与越界、报告和导出 |
| 导入、订阅、版本 | lib/library_entry.dart、exchange.dart、registry.dart、center.dart、store.dart | 本地与订阅 ID 隔离、版本冲突、活动版本、离线重开 |
| 数据与备份 | lib/store.dart、protected.dart、app_lock.dart、Android 端 DeviceKey.kt、Vault.java | 草稿、修订、整库恢复和密钥丢失风险 |
| 安装与增量 | lib/update.dart、update_transfer.dart、MainActivity.kt、Delta.java | 原包摘要、补丁还原、包名、签名、构建号和完整包回退 |

扩展协议时同步改 Dart、量表仓库 schemas 与 scripts/build.py、这里的 tools/validator.py 和发布台最低版本提示。两个 Python 校验器保持一致。先更新可识别该字段的客户端，再发布声明了正确 min_app 的定义。格式 2 从 1.0.0 支持，rating_form 从 1.0.2 支持。

## 本地验证

在应用根目录运行。Windows 基准环境是 Flutter 3.50.3、Dart 3.14.3、Android Studio JBR、SDK build-tools 36.0.0。Python 发布台测试需要 tkinter、jsonschema、qrcode 和 Pillow。Gradle 启动脚本、wrapper JAR 和 android/local.properties 不在 Git 中，现有本机工作区已配置。其他机器按 [README](README.md#开发与本地构建) 和[构建风险](docs/TECH_DEBT.md)检查工具链，重新生成本地环境，勿复制旧路径缓存。

```sh
flutter pub get --enforce-lockfile
dart analyze
flutter analyze --no-pub
flutter test --no-pub -r expanded
dart tools/check_vectors.dart ../NeuroScale-Library/examples/paper.json ../NeuroScale-Library/examples/paper.vectors.json
python tools/test_publisher.py
```

常规测试不会代替真机覆盖安装、指纹、备份恢复、在线下载验证。RESTORED 需要合成快照，LIVE 和 FEED 的条件见[验证入口](AGENT_CONTEXT.md#验证入口)。试跑后检查两个仓库的 git status。仅本机可见的材料清单在已配置工作区的 `.local/LOCAL.md`。

## 签名与发布

1. 自 1.0.1+20 起使用同一 Release 证书。1.0.0+19 及更早 Debug 包不能直接覆盖。不要自动换签或卸载。签名配置见 android/app/build.gradle.kts，公开 SHA-256 指纹以 tools/release.py 的 expected 为准。私钥和密码保存在用户环境，禁止提交、打印或写进交接材料。
2. 只构建时用 `flutter build apk --release --target-platform android-arm64 --no-pub`，输出在 build/app/outputs/flutter-apk/app-release.apk。提交源码、推送 GitHub、发布 APK 是不同操作。只有明确要求发布时才运行 tools/Release.cmd，它会递增版本、构建、打标签、推送、创建 GitHub 预发布并更新清单。
3. 发布前确认 main 干净、GitHub CLI 可用且上个标签无冲突。release.py 按精确字符串替换 appVersion。delta.py 默认考虑最近三个旧构建，未按证书过滤。上次只对 +20 生成补丁。若候选仍含 +19 或更早版本，排除异签名基包。不要把仅有字节还原成功当作可覆盖安装。
4. 发布后检查 Releases 的 APK 与补丁大小、摘要，核对远端 update.json。失败先查远端 main、标签、资产与清单，避免重复递增版本。量表发布入口是 tools/Publisher.cmd，详见[工具说明](tools/README.md)。
