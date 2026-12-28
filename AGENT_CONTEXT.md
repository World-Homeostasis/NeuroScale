# NeuroScale 接力地图

个人使用的 Android 离线量表工具。打开后优先找表、整表录分、查看结果，用户自选是否建档。保留原有就诊、随访和比较。产品边界由负责人指定，不接 HIS 或 EMR，不扩建随访，不做启动同步、后台轮询或更新推送。

1. 读 [AGENTS.md](AGENTS.md)，执行 `git status --short --branch -uall`、`git diff`、`git diff --cached`、`git log -1 --oneline`。确认远端是 World-Homeostasis/NeuroScale，核对工作树与实际构建目录。不要覆盖另一份工程。
2. 先查下方动作索引、相关实现与测试，再查 [维护手册](docs/维护手册.md) 和 [已知风险](docs/TECH_DEBT.md)。旧版资料见 [历史交接](docs/AGENT_HANDOFF.md)。代码描述现状，新的业务要求需单独确认。
3. 保护设备密钥、迁移中间态、版本定义、提交时快照、冻结触发器、修订关系和导出字段。禁止清库绕过错误、用新表重算旧报告或在仓库留下真实数据与签名材料。
4. 已装依赖时跑 `flutter analyze --no-pub`、`dart analyze`、`flutter test --no-pub -r expanded`。详见[验证入口](#验证入口)。打包、推送、发布分开确认。
5. 当前重点未决项有订阅身份与特判、MIDAS 上限、空库假设、全新克隆构建和跨机签名。未批准前不要改变这些行为。本文以 0.9.1+18 的 74c8f82 为代码基准，工作树差异另查 Git。

## 目录与数据流

~~~text
main → PasswordGate → AppLock.open → unlockDatabase → Store → seedScales → launch
Home → library → quick → Survey ↔ Session → 内存报告 → 可选 start + save
     → 档案 / 组合 → encounter + assessments 草稿 → save → body.result
     → 历史 body.scale + result → 报告 / compare / research
本地文件 / Editor → validate ─┐
订阅目录 → preview → 本地 ID ─┴→ publish → versions → active → 新评估
七表 snapshot ↔ neuroscale/files ↔ Vault ↔ .nsb
手动更新 → update.json / Releases → downloadPayload → 可选 Delta → 安装器
~~~

- lib 是 Dart 业务与界面。main.dart 与 lock、starter、workflow、rounds、compare 五个 part 共享库私有成员和全局 db、prefs、deviceLock、surveyOpen。Riverpod 提供外观状态，GoRouter 管理首页、记录与设置，部分流程走 Navigator。
- android/app/src/main 下 Kotlin 与 Java 均在 org/neuroscale/neuroscale。下表省略这段目录。AndroidManifest.xml 和 res/xml/scale_paths.xml 约束权限和文件共享，res 还包含启动与图标资源。android 下 Gradle 配置控制构建。
- assets 的 demo.scale.json、starter.json、common.json 和 THIRD_PARTY.txt 由 pubspec.yaml 声明。examples 是本地格式样例，test/fixtures 是订阅样例。test 的 Dart 测试、Java、R、Python 验证工具不属于正式运行路径。
- docs 面向用户、维护者及历史查证。tools 是桌面发布工具，见 [脚本清单](tools/README.md)。update.json 供应用更新使用。独立 [NeuroScale-Library](https://github.com/World-Homeostasis/NeuroScale-Library) 用 Pages 分发量表目录 index.json。
- build、.dart_tool、Gradle 缓存与 GeneratedPluginRegistrant.java 是本地产物，勿手改。pubspec.lock 是受控依赖快照。当前应用仓库未见 iOS、FVM 或 CI 工作流。

## 按用户动作定位

下表中的 Dart 文件在 lib/，测试名省略 test/ 和 _test.dart。涉及原生行为时补设备验证。

| 要改什么 | 入口和符号 | 下游及容易遗漏的边界 | 先跑哪些测试 |
|---|---|---|---|
| 冷启动、开屏密码、指纹 | main.dart main/launch、lock.dart initialize/enter、starter.dart editPassword | app_lock.dart open/verify/configure → DeviceKey.kt transform、protected.dart keyed/changePassword。后台满 60 秒返回仅重新验证 | lock、app_lock、starter、v04 |
| 加表、升级或固定版本 | starter.dart seedScales、store.dart publish/active/activate、rounds.dart selectVersion | 资源声明、旧版本、active.*、pack.ns_mg、停用偏好和目录顺序 | starter、guided、core、v04 |
| 搜索、置顶、分类、参考文献 | workflow.dart library/scaleCard、catalog.dart matchesScale/shelves、references.dart relatedReading | main.dart reload 和 ui.advanced，theme.dart categoryAccent 管颜色，components.dart 提供公共卡、标签和空态 | catalog、whole_view、references、ui |
| 直接评估、取消关联 | rounds.dart quick、survey.dart finish/report → workflow.dart pickPatient/start | 取消后可带回原会话，确认后在同一事务创建和提交。view.single 仅影响新会话 | whole_view、v04、ui |
| 题型、条件、缺失和得分 | definition.dart validate/choices/accepts → session.dart visible/conflict/canSubmit/calculate | survey.dart entry、Reading、manualForm、manualBody、报告、对比、字典和导出 | core、platform、common、guided、midas_completion |
| 导入、自建、复制、分部 | main.dart manage、exchange.dart readPackage/packageText、editor.dart advanced/types/submit、center.dart importPart | parkinson.dart verify 仅分部入口调用。检查 ID、活动版、维度顺序和题目字段往返 | content_ui、parkinson、platform |
| 档案、就诊、草稿 | main.dart add/open、workflow.dart start、store.dart start/save、survey.dart change | PID 与患者主键不同，就诊归属、评估时间和日期分别存储。草稿按原版续填 | core、ui、followup |
| 补录、修订、作废 | workflow.dart manualForm/correction → store.dart manualBody/correct/replaceParent/discardRevisionDraft | changes、有效记录筛选、审计、组合进度和导出。放弃仅限未提交子草稿 | followup、fixes_070、common |
| 组合和趋势 | rounds.dart members/progress/linked、store.dart beginRound、workflow.dart detail/groupView、compare.dart compare | pack.*、run.*、跳过标记与替代链。按患者和 version_id 分组，空分不能补零 | v04、followup、ui |
| 文件、研究导出、恢复 | main.dart history.json、exchange.dart research/dictionary/cell、workflow.dart backup | store.dart snapshot/restore、MainActivity.kt 文件通道、Vault.java convert。恢复先在内存校验，确认后替换并补表 | platform、followup、v04、VaultCheck |
| 手动在线量表 | main.dart startRegistry、center.dart state/batch、registry.dart load/refreshAll/preview/install | 来源缓存、版本冲突、net.hash.*、off.*、回退与单包事务 | registry、center、fixes_070 |
| 手动更新应用 | update.dart newestRelease/update、update_transfer.dart downloadPayload/prepareUpdate | MainActivity.kt 的 build/patch/install、Delta.java apply、tools/delta.py、update.json | update、update_transfer、DeltaCheck |

## 存储、版本与兼容依据

| 版本轴 | 现状与约束 |
|---|---|
| 应用与 Android | pubspec.yaml 的 0.9.1 为 versionName，+18 为 versionCode。registry.dart 的 appVersion 用于 min_app 比较，tools/release.py 依赖精确声明。更新按构建号比较 |
| 量表与目录 | schema_version=1 表示格式。内容 version 是每个 scale_id 的独立正整数。registry_version=1 是订阅目录协议。来源 ID 与地址参与本地映射，版本不参与本地 ID 派生 |
| 引擎与交换 | Session.start 写 engine=3，修订也设置为 3。结构化研究导出 format=1。二者与数据库版本无联动 |
| 本机和可移植数据 | Store.schemaVersion 与 snapshot.schema 均为 3。AppLock 的设备记录 v=1，Vault 的 NSB 头版本 1，应用补丁 NSD1 各有独立协议 |

**七表与事务**　patients → encounters → assessments，scales → versions → assessments，changes 保存作废和替代，prefs 保存外观、活动版本、收藏、组合和订阅等。Store.publish 按规范化 JSON 比较同键内容，冲突拒绝。active 优先固定版本，否则取最高版本。save 限未提交行且版本和序列化定义文本必须匹配。restore 用规范化比较核对快照，不能把三种检查混用。

- 旧库 v1 迁移按 tiles 复原版本关联并比对历史定义，v2 直接进入 upgrade3。freeze 阻止更新已提交记录，frozen_definition 阻止更新定义，keep_definition 防删除定义。restore 在事务内临时移除后重建删除保护，核查外键、完整性、定义和结果存在性。见 store.dart、platform、core、followup。
- correct 为修订保留原评估时间和版本，one_revision 限制同一父记录的子记录。普通修订提交才建立替代关系，补录修订即时提交。作废记 changes。历史按 body.scale、body.result 读取。manualBody 要求来源与至少一个实际值，结果标记不完整，手填总分与维度独立保存。见 05ca4bb、3c5305c。
- 可见条件只能依赖前置单选。隐藏时保留旧答案但不计分，重新显示时核对恢复提示。缺失维度可为空，0 是有效值。grade 使用等级文字，dimensions_only 不产生总分。失效条件及旧草稿见 platform、core。内置表例外和历史范围见[历史交接](docs/AGENT_HANDOFF.md#必须保留的具体行为)，疑点见[技术债](docs/TECH_DEBT.md)。
- 388b601 引入加密与组合。d88228a 将开屏认证与随机库密钥分离。迁移时先校验旧口令，写入并回读设备记录，再以 migrating 支持中断重试。旧明文库、内部副本与可移植备份走不同路径。设备记录不在七表内。不可用密码失败作为重建依据。
- d61bd12 引入订阅，3a11dd5 的定期同步已由 fdfa096 改为手动。load 只读本地。refreshAll 有启用源且全部成功才更新 net.last。改 URL 影响来源隔离。cb428dc 保留原 ID 的 MIDAS 检查，订阅路径意图未知。
- aa5011b 引入断点和增量。网络中断与补丁不适用分别处理。补丁合成后还要检查完整包，再由原生端校验包名、版本和签名。发布标签与更新清单可处在不同提交，见 74c8f82。

## 验证入口

环境约束、恢复依赖与构建命令见 [README](README.md#开发与本地构建)。基准机 Flutter 3.50.3、Dart 3.14.3、Android Studio JBR 25.0.4.1。Gradle 属性指定 9.5.0，settings 声明 AGP 9.3.1、Kotlin 插件 2.4.20，Java/JVM 目标 17。发布脚本查找 build-tools 36.0.0。锁定 drift 2.36.0、sqlite3 3.9.3（SQLCipher hook）、flutter_riverpod 3.5.0、go_router 18.2.1、local_auth 3.0.4、mobile_scanner 7.5.1、material_ui 1.14.0、crypto 3.0.8、cryptography 2.9.0。声明范围见 pubspec.yaml。发布工具固定项和其余未锁版本见 [tools](tools/README.md)。

1. 在应用根核对 git diff --check、未跟踪文档、依赖和构建配置。运行开头三条命令。常规测试的 RESTORED 跳过项需单测，LIVE、FEED 也不会默认执行。
2. 在隔离副本执行 `flutter test --no-pub --dart-define=EVIDENCE=true test/followup_test.dart`，样例目录为 ../../work/accept03。依次跑 VaultCheck、test/verify_export.py，再用 RESTORED=true 替换 EVIDENCE=true 运行同一测试。跨版时用旧版样例供新版读取，核对草稿、修订链、历史版本及逐题数据。
3. platform_test 的 SAMPLES 写 ../验证样例，v04_test 的 SAMPLES04 写 ../0.4.0-验证样例。ui_test 和 whole_view_test 的 PREVIEW 需要本机字体及可写父目录。update_test 的 FEED 读取 ../public.json，可用版本库中的 update.json 副本。registry_live_test 的 LIVE 访问实际 Pages，仅按明确的联网验证需求启用。
4. 构建后查 build/app/outputs/flutter-apk/app-release.apk。用 aapt dump badging、apksigner verify --print-certs 和 ZIP 目录核对包名、构建号、证书、权限、ABI、内置定义及摘要。专用 ARM64 设备另测离线启动、覆盖迁移、密码和指纹、文件选择、恢复、断点及安装确认。勿在真实数据设备上演练。

接力时遵守 [AGENTS.md](AGENTS.md)。保留历史索引，当前差异和验证结果在当次交付中说明。
