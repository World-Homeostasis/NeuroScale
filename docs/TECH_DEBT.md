# 维护风险与验证清单

按影响和验证优先级排序。P1 先核查数据正确性或升级连续性，P2 在改动相关模块或发布前处理，P3 随相关需求逐步改善。初审基于应用 74c8f82 与[量表库 ee6eec4](https://github.com/World-Homeostasis/NeuroScale-Library/tree/ee6eec44cbdf7910b23ea1fe6b02649e67bf1a7b)。表中 1.0.0 已验证的部分按回归场景标注。其余静态推断不作为既定业务规则。

| 编号与优先级 | 代码事实和触发条件 | 影响与复现状态 | 如何核实及建议 |
|---|---|---|---|
| 05 · 已修复 | 0.9.x 的 MIDAS 依赖原 ID，来源隔离后失效 | 用同一份 v3 复现订阅绕过，本地仍拦截 | 1.0.0 在 legacy_rules 识别旧定义，统一通过 constraintConflict 执行约束。source_contract 覆盖本地和来源安装、两对 92/93、提交及补录 |
| 06 · 已修复 | MIDAS v3 两个附加测量值曾允许 93 和 11 | 两条路径均复现。历史已提交结果不重算 | 1.0.0 的 accepts 和 Reading 检查上限。source_contract 覆盖 92/93、10/11、结果及导出。旧草稿越界要核对后再提交 |
| 04 · 持续回归 | net_ 本地键继续隔离来源，安装另存 net.origin 映射 | 旧目录及摘要齐全才能补齐。已删源又无映射时，不猜原 ID | registry 和 source_contract 验证多来源、旧库补齐、移除来源、活动版本、偏好和冲突。改地址仍视作新源 |
| 03 · 持续回归 | 旧定义依赖特定分组和 UN 提示，新格式 2 显式声明 | 旧内容通过规范化摘要匹配，复制编辑时将相应规则写入新定义。外部手改格式 1 不自动继承 | guided、platform_v2、midas_completion 验证分支清分、原因、编辑保留和伪造 ID。新定义请使用声明式规则 |
| 09 · P1 | android/app/build.gradle.kts 的 release 使用 debug 签名。tools/release.py 的 package 检验证书，MainActivity.kt 的 install 比较安装包和当前签名及构建号 | 配置已核实。换机重建可能无法覆盖。跨设备故障未复现，本机同证书不证明能跨机 | 发布前比对公开证书指纹、包名和构建号。在专用 ARM64 设备验证升级。单独规划签名连续性，禁止复制密钥到仓库或用卸载绕过 |
| 11 · 已修复 | 旧库依赖默认种子。移除后曾出现延迟开库导致临时文件句柄未释放 | 1.0.0 在临时库执行一次真实查询。空库、全部停用和缺失组合成员有独立入口或提示 | empty_library 覆盖 SQLCipher 空库重开、目录恢复、损坏引用回滚、批量导入冲突和全部停用。组合成员丢失时仍需恢复或编辑 |
| 07 · P2 | tools/release.py 的 main 按精确文本替换 lib/registry.dart 的 appVersion。引号或空格改变即可失配 | 文本依赖已核实，脚本有写后检查。未试跑发布。test/fixes_070_test.dart 核对当前值 | 在临时字符串样例验证匹配次数和目标值，未来让版本来源单一。不要用真实发布来测试替换 |
| 08 · P2 | android/.gitignore 排除了 gradlew、gradlew.bat、gradle/wrapper/gradle-wrapper.jar，仅跟踪 wrapper 属性。可用 git check-ignore 和 git ls-files 核实 | 本地现成启动文件可用，全新克隆能否自动补齐未验证 | 在无缓存的隔离环境按锁文件构建，对照 Gradle 9.5.0 与校验值，确认 Flutter 工具生成行为后决定是否纳入版本管理 |
| 10 · P2 | test/registry_test.dart、followup_test.dart、v04_test.dart、app_lock_test.dart、content_ui_test.dart 分别覆盖来源隔离、恢复、组合和替身通道 | 现有测试通过也不能覆盖所有路径。跨来源同题、真实历史备份、多级修订后续评及 Android 系统交互覆盖不足 | 固定独立预期，逐版恢复合成样例，串联修订、作废、跳过、重开。在专用设备验证 Keystore、指纹、文件选择和安装 |
| 01 · P3 | 首页与六个 part 共享库作用域，catalogView 已独立计算目录展示 | 恢复或刷新时可能读到旧状态，尚未复现 | 保留现有状态管理，继续回归 ui、whole_view、empty_library、app_lock |
| 02 · P3 | lib/workflow.dart 的 start、backup，lib/survey.dart 的 change、finish，lib/main.dart 的 manage、reload 混合页面状态、持久化和导航 | 结构事实。弹层取消、异步保存和重新加载相互影响，未复现特定故障 | 用临时评分取消关联、快速输入后提交、版本冲突回归。只在职责独立且测试到位时抽取操作，保留事务和回调顺序 |

已验证的既有修复有 test/fixes_070_test.dart 中的空白补录、修订草稿放弃和刷新失败不推进时间。它们与以上待验证场景不同。后续确认故障时再补复现版本和证据，修复后更新对应行。
