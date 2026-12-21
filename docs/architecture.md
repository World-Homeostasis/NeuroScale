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

