# 维护风险与验证清单

按影响和验证优先级排序。P1 先核查数据正确性或升级连续性，P2 在改动相关模块或发布前处理，P3 随相关需求逐步改善。证据基于应用 74c8f82 与[量表库 ee6eec4](https://github.com/World-Homeostasis/NeuroScale-Library/tree/ee6eec44cbdf7910b23ea1fe6b02649e67bf1a7b)。下表的静态推断均未按完整场景复现，不能当成既定业务规则。

| 编号与优先级 | 代码事实和触发条件 | 影响与复现状态 | 如何核实及建议 |
|---|---|---|---|
| 05 · P1 | lib/session.dart 的 Session.conflict 只处理 ns_midas 的 d1+d2、d3+d4。lib/registry.dart 的 Registry.preview 将 ID 换成 net_ 开头 | 同一表订阅后可能不拦截重复计日。静态推断。test/midas_completion_test.dart 只造原 ID 的五题 v1/v2 | 同一七题定义从两个入口安装，用 60+32、60+33 逐对切换，检查提示、canSubmit、补录、保存和导出。先确认约束，再单独修复 |
| 06 · P1 | 量表库 scales/ns_midas/3.json 的 d6、d7 是 number，maximum 为 92、10。lib/definition.dart 的 accepts 只对 count 检查上限，lib/survey.dart 的 Reading 复用它 | 代码确定存在分支差异，越界值进入报告及导出的风险未实测。零分区间也会产生数值项 | 分别输入 92/93、10/11，核对错误、提交、重开、measurement、总分。先明确整数、精度和仅记录语义，评估旧草稿 |
| 04 · P1 | lib/registry.dart 的 key/localId 绑定 URL、source_id 和原 ID，preview 改写 ID。lib/store.dart 的 manualBody、lib/catalog.dart、lib/references.dart 和 lib/parkinson.dart 依赖本地 ID | 订阅、复制、换址可改变补录边界、搜索和提示。test/registry_test.dart 验证来源隔离，未验证全部入口等价 | 比较同定义本地、两个源、复制版和移除源后的结果。保留本地主键，分别记录来源和内容身份，不能只凭声明 ID 开启特例 |
| 03 · P1 | lib/definition.dart 的 isGuided 要求四个指定 ID、v2 和 license 前缀。lib/survey.dart 的 entry 再取 meals、选项首字母、六个 UN 题号和 help | 编辑版本、改文案可能丢失分支。满足指纹但缺 help 的输入可能触发类型错误。静态推断，test/guided_test.dart 覆盖内置表和切换 | 用改文案、升版、无 help 的合成表回归，区分内容提示和引擎能力，保留旧快照 |
| 09 · P1 | android/app/build.gradle.kts 的 release 使用 debug 签名。tools/release.py 的 package 检验证书，MainActivity.kt 的 install 比较安装包和当前签名及构建号 | 配置已核实。换机重建可能无法覆盖。跨设备故障未复现，本机同证书不证明能跨机 | 发布前比对公开证书指纹、包名和构建号。在专用 ARM64 设备验证升级。单独规划签名连续性，禁止复制密钥到仓库或用卸载绕过 |
| 11 · P1 | lib/main.dart 的 reload 回退到 scales.first，build 在 scale 非空才显示库。lib/store.dart 的 restore 要求非空 catalog。lib/rounds.dart 的 rounds 直接 firstWhere 查成员 | 现有预置路径通常掩盖空库。缺表组合、合法空快照与损坏引用需分别验证，尚未复现 | 在隔离库分别验证无定义、全部停用、缺组合成员、评估悬空。保留外键、快照和事务保护，勿仅删掉检查 |
| 07 · P2 | tools/release.py 的 main 按精确文本替换 lib/registry.dart 的 appVersion。引号或空格改变即可失配 | 文本依赖已核实，脚本有写后检查。未试跑发布。test/fixes_070_test.dart 核对当前值 | 在临时字符串样例验证匹配次数和目标值，未来让版本来源单一。不要用真实发布来测试替换 |
| 08 · P2 | android/.gitignore 排除了 gradlew、gradlew.bat、gradle/wrapper/gradle-wrapper.jar，仅跟踪 wrapper 属性。可用 git check-ignore 和 git ls-files 核实 | 本地现成启动文件可用，全新克隆能否自动补齐未验证 | 在无缓存的隔离环境按锁文件构建，对照 Gradle 9.5.0 与校验值，确认 Flutter 工具生成行为后决定是否纳入版本管理 |
| 10 · P2 | test/registry_test.dart、followup_test.dart、v04_test.dart、app_lock_test.dart、content_ui_test.dart 分别覆盖来源隔离、恢复、组合和替身通道 | 现有测试通过也不能覆盖所有路径。跨来源同题、真实历史备份、多级修订后续评及 Android 系统交互覆盖不足 | 固定独立预期，逐版恢复合成样例，串联修订、作废、跳过、重开。在专用设备验证 Keystore、指纹、文件选择和安装 |
| 01 · P3 | lib/main.dart 的 db、prefs、deviceLock、surveyOpen 与五个 part 共享库作用域。_HomeState.reload 与 _Rounds、_Workflow 共享状态 | 结构事实。切换会话、恢复或刷新时可能读到旧状态，未复现 | 追踪写入点，运行 ui、whole_view、app_lock 测试。新职责优先显式传入依赖，沿用现有状态管理 |
| 02 · P3 | lib/workflow.dart 的 start、backup，lib/survey.dart 的 change、finish，lib/main.dart 的 manage、reload 混合页面状态、持久化和导航 | 结构事实。弹层取消、异步保存和重新加载相互影响，未复现特定故障 | 用临时评分取消关联、快速输入后提交、版本冲突回归。只在职责独立且测试到位时抽取操作，保留事务和回调顺序 |

已验证的既有修复有 test/fixes_070_test.dart 中的空白补录、修订草稿放弃和刷新失败不推进时间。它们与以上待验证场景不同。后续确认故障时再补复现版本和证据，修复后更新对应行。
