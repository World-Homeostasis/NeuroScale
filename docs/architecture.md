# NeuroScale 0.5.0+6

> 本页是 0.5.0+6 及以前的历史记录。原引用 `docs/操作与验收-050.txt` 已不在当前仓库，失效原因未知。现行入口见 [接力地图](../AGENT_CONTEXT.md) 和 [维护手册](维护手册.md)。0.9.0 起开屏认证与库密钥已分离。

当时约定如下。本机密码最低 4 位，备份仍为 12 位起。仅虚拟测试。下文保留历史版本说明。

# 0.4.0 架构

仍为 Flutter、Drift 与原七张表，schemaVersion 3。通过 sqlite3 3.9.3 的 SQLCipher hook 编译，启动强制检查 PRAGMA cipher_version。使用独立文件 neuroscale.secure，SQLCipher 原生口令派生及页加密。旧库逻辑快照写入临时密文库，比较七表数据、完整性检查、重开确认后迁移。已有标准名称的 v1 迁移副本按块写入单独加密档案并逐字节比较。不能承诺擦除用户之前导出的明文文件或设备存储残留。无找回功能。冷启动解锁，后台超过 60 秒返回需再次输入口令，后台锁不关闭 SQLCipher 连接。完整 .nsb 备份仍由 Android JCA 独立口令处理。引擎依赖与许可见 assets/THIRD_PARTY.txt，参考 https://www.zetetic.net/sqlcipher/sqlcipher-api/index.html 。

- lib/main.dart、workflow.dart 保留入口。lib/rounds.dart 负责组合与免建档关联。组合配置 pack.*、执行快照 run.*、固定版本 active.* 均在 prefs。启动时同一事务创建同次就诊及逐表空草稿。新一轮只复用系列和顺序；续评沿用原快照。跳过为可恢复的组合标记，不视为提交。修订通过 replacement 关联查找有效记录。免建档先用内存 Session，确认归属后在事务内创建并提交。
- lib/session.dart 与 definition.dart 兼容旧单选。新增 engine 3，schema_version 仍为 1，旧端无法导入带新字段的内容包。type 可用 single、multi、number、timer、text、date。多选求和，数值按 bands 中已达到的最高 min 取 score，侧别按独立条目记录。原始测量和单位保留。日期、文本不计入总分。when 仍只允许引用前面的单选题。无任意脚本。
- lib/survey.dart 紧凑与逐题共享一个 Session 和待写队列。秒表从开始到停止只在内存中，停止后才能持久化。editor.dart 支持表单配置及高级 JSON。
- lib/compare.dart 按患者与 version_id 隔离，有效记录依 assessed_at 正序，首条有效记录为基线，数值缺失时折线断开。图上按评估次序等距，条目按 id 对齐。方向只显示，不推断疾病变化。
- lib/exchange.dart 筛选有效评估，使用患者当前诊断、系列与实际日期，宽表按所选量表一次导出一份。followup_node 为评估快照字段，组合共享；无强制项目日程。字典按版本列出变量、单位、规则、缺失说明。外发研究文件为明文。

---

## 以下为历史版本记录，现状以上文为准

# 0.3.0 · SQLite v3 与可恢复评估

- 继续沿用 Material 3、Riverpod、go_router、Drift。main.dart 管理三入口和筛选状态，workflow.dart 承载量表卡片、就诊选择、补录、修订、患者详情及备份交互。相同系列最高版用于新评估，评估本体仍存定义和结果快照。prefs 以系列标记收藏和停用。最近使用按评估时间去重。
- v1 先走原迁移再进 v3，v2 在事务中直接升级。patients.info 存选填资料和部分日期，只以文本保留精度。旧建档时间不明留空；旧 encounter_date 取就诊 started 日期，assessed_at 回填评估 started。本地时间无跨时区换算。started、submitted 在导出时另有 created_at、submitted_at 别名。updated_at 记录本行最后写入，changes.changed 单独记状态变化时点。
- 同一就诊可有多条评估，parent 唯一仅限制一条记录的直接修订。原始已提交行禁止更新，changes 记录作废或被替代的原因、关联及时间。修订草稿提交时同一事务变更有效集合。补录直接提交，保留来源，不依据总分生成答案。逐题导出以未记录保留空项位置。
- 备份以事务读取 prefs、patients、encounters、scales、versions、assessments、changes 全七表，非 SQLite 页文件。Vault.java 使用 Android JCA，NSB v1，16 字节随机盐、12 字节随机 nonce，PBKDF2-HMAC-SHA256 600000 次，AES-256-GCM，头部作为 AAD，128 位认证标签。仅限 32 MiB，当前在内存中编码。系统文件选择器只写密文。恢复需密码、认证、独立临时库结构/外键/快照检查，再确认、事务覆盖，失败回滚。仅兼容当前 v3 逻辑备份。系统 allowBackup=false。量表包及研究导出均不加密。
- P1 安全设计待实现。选用经维护的 SQLite 加密驱动，Android Keystore 包装每库随机密钥，解锁后才打开数据库。迁移应在受保护副本上完成行数、外键与快照核对后再原子切换，失败保留原库。需同时覆盖 WAL、历史明文迁移副本、后台重锁、密钥失效与跨设备恢复演练。不可把设备密钥当成备份口令。
- 工程参考 [Android 加密开发指南](https://developer.android.com/privacy-and-security/cryptography) 与 [OWASP 口令派生参数](https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html)。未进行独立安全审计。

---

## 历史归档（下方内容仅适用于早期版本）

# 0.2 通用量表架构

Flutter 双入口 → Store.start → Survey → Session → SQLite 逐题结果和评分快照 → Exchange。患者、就诊、评估三级关系不变。草稿绑定启动时版本，提交后只读。

- lib/store.dart 使用 Drift 自定义 SQL，数据库 v2。升级前生成内部明文副本并校验，在事务中迁移旧版本和评估。scales 按 scale_id 分系列，versions 用 scale_id@version 标识版本，最高版供新评估使用。历史记录绑定所属系列及版本。
- lib/editor.dart 和 Android 系统文件通道共用 lib/definition.dart 校验。内容包格式 v1 独立于数据库版本。限制大小、标识、前向依赖及枚举规则。仅导入数据。
- lib/session.dart 评分引擎 v2 先判断可见性和缺失，按选项映射与反向规则计分，再分别聚合维度与总分。新增规则须同步校验器、预览、编辑器、快照和历史回归测试。
- lib/exchange.dart 按筛选范围与用户选定字段输出长表、宽表或 JSON。Android MainActivity.kt 通过系统文档选择器读写，研究导出与定义导出分离。

## 以下为早期设计归档
# M0 架构与格式决策

端内 Flutter + Material 3。go_router 管理主页、评估及外观路由，Riverpod 刷新外观。Home 只维护当前选人、搜索和导航，Survey 管理每次评估的输入。两个入口统一进入 Store.start，由 Drift 事务创建就诊和草稿。Session 只处理纯 Dart 数据。SQLite 使用 Drift 的自定义 SQL，schemaVersion=1。数据库连接由启动层注入，测试可换内存或临时文件。

```mermaid
erDiagram
 patients ||--o{ encounters : patient
 encounters ||--o{ assessments : visit
 versions ||--o{ assessments : version
 patients { text id PK
 text pid UK
 text name }
 encounters { text id PK
 text patient FK
 text kind
 text started }
 versions { integer version PK
 text definition }
 assessments { text id PK
 text visit FK
 integer version FK
 text started
 text submitted
 text body }
 prefs { text k PK
 text v }
```

患者归属沿就诊外键推导，复用就诊时再次核对。PID 仅用于人读，UUID 是内部键。草稿逐次串行写入完整 JSON，包含量表定义、引擎号、答案、备注和题目位置。提交时同条写入逐题结果、缺失原因、维度、总分与提交时间，数据库触发器拦截已提交记录更新。报告读取已保存结果。仅内置一个量表，最高版本为活动版。发布 v2 调整题干，v1 停止新建并保留原有记录。未实现所有表的删除保护和审计。

## 量表包草案

见 [实际打包的示例](../assets/demo.scale.json)。schema_version=1，scale_id=tiles，量表 version 为正整数，引擎号在会话中单独保存。items 按显示顺序排列，id 和 variable 稳定。全部必填，单选共享 response_options，值为选项 id，整数 score。when.id 只引用前题，in 列出激活选项。本轮仅支持示例的单层条件。sum 按维度求和，require_visible 在任一可见题未答时同时隐藏总分和维度。不舍入。隐藏题保留旧输入以便恢复核对，结果置空，标记条件跳过。没有外部包解析入口，不能将受信任内置定义的执行器当作导入验证器。

| q0 | q1 | q2 | 排列 | 配对 | 合计 |
|---|---|---|---|---|---|
|0|跳过|0|0|0|0|
|0|旧值2被跳过|1|0|1|1|
|1|未答|2|—|—|—|
|1|2|2|3|2|5|
|2|2|2|4|2|6|

## 下一次数据库升级

先建立 v1 固定数据库样本、事务失败回滚和恢复副本测试，再增加 scales、以 scale_id 和 version 为联合唯一键的 scale_versions。回填 tiles 后按快照拆出逐题、维度和修订表，逐条比对旧报告。保留 JSON 快照。后续随访计划独立于就诊，项目成员关系与评估项目显式绑定。引入包导入前检查体积、字段类型、许可、ID 唯一性、引用、无环性、计分边界、操作白名单和版本冲突。加密与备份验证完成之前仅限虚拟数据。

