# NeuroScale 0.7.5+11

仅限虚构数据测试。默认离线，不推送更新。首次从 [Releases](https://github.com/World-Homeostasis/NeuroScale/releases) 覆盖安装。以后点「设置 → 检查并下载更新」获取 ARM64 内测版，无需令牌。Android 首次可能要求允许安装，授权返回后点安装。量表目录改为手动同步，旧自动同步设置不再生效。

# NeuroScale 0.7.0+10

重构全套 UI/UX（统一主题、解锁页、量表卡片、整表与逐题录分、评估报告、趋势图、量表中心与设置页），沿用数据库 v3、SQLCipher 加密与全部离线评分逻辑。

# NeuroScale 0.6.2+9

[内测维护手册](docs/维护手册.md) · Android 10+ ARM64 · 仅供虚构数据测试。以下旧版说明中的截图、导出文档及交接文件仅保留在原机。

# NeuroScale 0.5.0+6

当前操作、架构增量与验收见 [docs/操作与验收-050.txt](docs/操作与验收-050.txt)。本机密码最低 4 位，备份仍为 12 位起。仅虚拟测试。下文保留历史版本说明。

# NeuroScale 0.4.0+5

仅虚拟数据，禁止临床使用。Android 10+，ARM64，内部签名。Flutter 3.50.3，Dart 3.14.3。flutter pub get，flutter analyze，flutter test，flutter build apk --release --target-platform android-arm64。必须保留 pubspec.yaml 的 SQLCipher hooks。第一次构建需要下载并核验 sqlite3 包对应的 SQLCipher 二进制文件。离线运行不需要网络。详见 HANDOFF.md 和 docs/architecture.md。

---

## 以下为历史版本记录，现状以上文为准

# NeuroScale 0.3.0+4

Android 10+，仅交付 ARM64。禁止临床使用及真实资料。应用内数据库仍明文，仅完整备份已加密。源代码、测试和 docs/requirements-030.md 一起保留。见 [接续开发](HANDOFF.md)、[架构](docs/architecture.md) 与 [截图](docs/device/)。

使用 Flutter 3.50.3，JDK 17 兼容工具链。flutter pub get、flutter analyze、flutter test。flutter build apk --release --target-platform android-arm64。当前为本地调试签名的 Release，换签不能直接覆盖安装。

---

## 历史归档（下方内容仅适用于早期版本）

# NeuroScale 0.2.0+3

**仅限虚拟病例，禁止临床使用。** Android 10+，ARM64，Release 内部调试密钥签名。运行 flutter pub get、flutter analyze、flutter test，构建 flutter build apk --release --target-platform android-arm64。参见 [交接](HANDOFF.md)、[示例](examples/)、[当前架构](docs/architecture.md)。

## 以下归档为 0.1.1 说明
# NeuroScale · Android 虚拟病例原型

**演示用，禁止临床使用。禁止录入真实资料。** 仅包含原创图块整理练习，数据库未加密，尚未验证安全、备份、正式量表或临床有效性。版本 0.1.1+2，最低 API 29，仅交付 ARM64。采用 Release 优化，沿用本机调试密钥签名，仅供内部测试。

[本次交接及阻塞](HANDOFF.md) · [测试输出](docs/test-results.txt) · [复用矩阵](docs/reuse.md) · [关系图与包格式](docs/architecture.md) · [原计划](docs/plan-v2.md) · [六页预览](../preview.html)

## 运行与复测

在工程目录打开 PowerShell，加载本机 Flutter 与 Android SDK。首次下载依赖和编译需要联网。演示流程仅使用本地数据库。

```powershell
$env:Path += ';' + [Environment]::GetEnvironmentVariable('Path','User')
flutter doctor -v
flutter pub get
dart analyze
flutter test --no-pub -r expanded
flutter build apk --release --target-platform android-arm64 --no-pub
adb devices
```

可用本地脚本 `./verify.ps1` 顺序执行依赖、分析与测试，附加 `-BuildApk` 构建。APK 预期路径为 build/app/outputs/flutter-apk/app-release.apk。只在 ABI 列表包含 arm64-v8a 的隔离测试设备上安装。预览是组件测试输出。Windows 安装微软雅黑且 Flutter 缓存含 MaterialIcons 时可用 `flutter test --no-pub --dart-define=PREVIEW=true test/ui_test.dart` 重新生成上级目录的六张 PNG。

## 人工走查

1. 仅用隔离的测试设备，关闭网络。患者页建立 001 和 002，姓名都填虚拟甲。重复 001 应被拒绝。
2. 打开 001，点评估并新建初诊。第一题选未完成任何一块，填备注，点下一题。第二排条件题跳过，配对题未答。总分暂不可用。等到显示已保存。
3. 用 adb 对测试包 org.neuroscale.neuroscale 执行 am force-stop。重新启动，从评估记录打开草稿，核对 PID、当前题、首题零分和备注。配对题选完成一块，提交得 1 分。
4. 从量表页选 001，新建随访，依次填 2、2、1，提交得 5 分。检查 002 无记录。选沿用就诊可以在同一就诊新增评估。
5. 从量表页发布测试新版，旧报告须保持 v1 的题干和分值，新评估应为 v2。切换主题、旋转设备、调整字体、重启，核对草稿和偏好。按计划分别在 API 29 和较新 Android 留存证据。

## 继续开发

先读 HANDOFF.md。main.dart 管理启动、路由、主题和列表，survey.dart 管理逐题与报告，session.dart 为计分器，store.dart 管理 Drift SQL、事务和快照。pubspec.lock 固定依赖。此工程是独立的本地 Git 仓库，不含远程发布配置。


