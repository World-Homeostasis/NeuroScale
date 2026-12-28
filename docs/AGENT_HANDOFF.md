# NeuroScale 项目逻辑与 Agent 交接

> **历史交接，适用至 0.9.1+18。** 当前开工规则见 [AGENTS.md](../AGENTS.md)，模块、版本和验证入口以 [AGENT_CONTEXT.md](../AGENT_CONTEXT.md) 为准。下文保留历次交接时的设计与验收记录，不另行维护现行规则。

## 0.9.1 更新链路

lib/update.dart 校验来源与版本并控制用户触发的下载。lib/update_transfer.dart 管理 Range、重试、暂停、缓存和完整包回退。Android 的 Delta.java 流式应用 NSD1 补丁，MainActivity.kt 验证最终 APK 包名、版本和签名。tools/delta.py 生成补丁。修改协议时同步测试 test/update_transfer_test.dart、test/update_test.dart 和 test/DeltaCheck.java，保留旧版本完整包通道。

## 0.9.0 的交互与安全改动

- 首页直接点卡进入整表。设置中的 ui.advanced 控制高级入口。quick 通过返回值衔接 pickPatient 和 start，取消保存应回到同一份报告。旧的先建档流程在高级菜单和患者页保留。
- app_lock.dart 管理独立开屏验证和随机数据库密钥。DeviceKey.kt 使用 Android Keystore 加密本机密钥文件，local_auth 只做应用层身份验证。开屏锁设置不进入可移植备份。已迁移的数据库不要尝试用开屏密码直接打开。
- 迁移时先验证旧库，再写入带 migrating 标志的设备密钥文件并校验。重启先探测新密钥，必要时用旧密码完成 SQLCipher 换密，验证后清除标志。切勿因读取失败重建数据库或覆盖密钥文件。回归见 test/app_lock_test.dart，真机另测生物识别与冷启动。

## 当时的接手检查（历史记录）

1. 在含 pubspec.yaml 的应用仓库执行下方只读检查。若存在另一份无 Git 的原工程，先比较相关文件，保留双方未提交改动。避免在一份目录改代码、另一份目录构建。
2. 现请先读 [接力地图](../AGENT_CONTEXT.md) 和 [维护手册](维护手册.md)，再按任务定位源码。旧文档与实现冲突时，以当前代码、测试和用户最新要求为准。
3. 区分用户要求的是本地修改、生成 APK、发布应用，还是发布独立量表。只在明确要求发布时推送相应仓库。

~~~powershell
git status --short --branch
git remote -v
git log -3 --oneline
git tag --list 'v*' --sort=-creatordate | Select-Object -First 5
Select-String -Path pubspec.yaml,lib/registry.dart -Pattern '^version:|const appVersion'
~~~

## 产品范围

个人使用的 Android 离线量表工具。用户主要在住院期间做单次评估，优先保证找表快、可直接临时评分、每档含义清楚、左右侧明确、漏答可定位。保留本机档案、历史比较和已有随访能力。用户明确不接医院病历、HIS 或 EMR，不扩建随访系统。

默认离线。启动、解锁、录分、查看文献摘要都应支持断网。只在用户主动触发检查更新、刷新来源、下载内容等操作时联网。不要引入后台轮询、自动上报、更新推送或内置 GitHub 令牌。

公开内测使用虚构数据。中文录分提示未经过正式临床验证。新增医学内容须记录具体版本、出处、单位和边界值，区分内容可查阅与可公开再分发。公开仓库、测试、截图、日志均不得带入真实患者资料、备份、密码或签名私钥。

## 运行路径

| 用户动作 | 从哪里看 | 核心行为 |
|---|---|---|
| 启动和解锁 | lib/main.dart、lock.dart、protected.dart、starter.dart | 解锁本机 SQLCipher 库后调用 seedScales 补齐缺失版本。密码输入状态和数据库换密分开排查 |
| 找量表 | catalog.dart、workflow.dart、references.dart | 分类、检索、量表卡、临时评分、离线参考文献 |
| 评分 | survey.dart、session.dart、definition.dart | 界面采集答案，Session 处理可见性、缺失和计算，定义层校验结构 |
| 保存和修订 | store.dart、workflow.dart | Drift 与 SQL 维护版本、档案、评估及偏好。临时评分可先不建档 |
| 看报告和比较 | survey.dart、compare.dart、rounds.dart | 报告、趋势、逐题比较和已有轮次功能 |
| 编辑、导入、导出 | editor.dart、exchange.dart、parkinson.dart | 自定义量表、文件交换、分部导入。保留 CSV 防公式注入 |
| 管理订阅 | center.dart、registry.dart | 手动刷新来源、检查和安装量表包 |
| 检查应用更新 | update.dart、MainActivity.kt | 用户点击后获取发布信息、下载校验、交给 Android 安装 |
| 统一外观 | theme.dart、components.dart | 优先复用语义色、公共卡片和控件。检查浅深色和窄屏长文本 |

原生桥位于 android/app/src/main/kotlin/org/neuroscale/neuroscale/MainActivity.kt。加密备份实现位于 android/app/src/main/java/org/neuroscale/neuroscale/Vault.java。数据库解锁、备份密码、APK 签名是三个独立问题。

## 量表和版本

以下是 0.8.1+16 时的版本记录。量表 JSON 格式 1、各量表独立整数版本、订阅协议 1、数据库版本 3 分开维护。只改一份量表内容通常无需升级数据库。

- assets/starter.json 有 7 张表。MG-ADL、QMG、ALSFRS-R、NIHSS 使用 v2，另有 3 张 APS 表。assets/common.json 有 17 个工具。共 24 个，图块练习另计。
- 定义主键是 scale_id@version。Store.active 优先采用 prefs 中 active.<scale_id> 指定的版本，否则选择最高版本。seedScales 跳过已存在的主键。若升级后仍显示旧题，依次核对 APK 内资源、versions 行、活动版本偏好、当前记录绑定版本。
- 修正已发布题目、选项含义、计分阈值或帮助文字时沿用 scale_id 并递增版本。不要改写旧定义、批量重算历史或用卸载清库解决升级问题。遇到同 ID 同版本的自定义内容先比较定义。
- 当前 definition.dart 的 isGuided 依赖四个 ID、版本 2 和 license 文案前缀，isCommon 也包含这四张表。修改授权文案、升级 v3 或新增表时检查 isGuided、isCommon、isStarter、scoreSheet 和 references.dart 的版本匹配。否则可能出现新版题目有数据却丢失分支、提示或文献。后续可改为显式能力字段并兼容旧定义。
- 编辑一张表还应检查 catalog.dart 分类和别名、references.dart 来源、pubspec.yaml 资源声明、预置数量断言、预览、补录、报告和导出。新的单表 JSON 先用 parseDefinition 校验。单包上限 512 KiB。

## 一次评分如何变成历史记录

1. 新评估取得活动定义，Session 保存 scale、answers、notes、omissions。选项保存稳定 ID，显示用 label，计算用 score。choices 优先使用题目 options，否则回退到全表 response_options。
2. Session.visible 按条件筛选。隐藏题不计分，重新显示可能恢复旧答案。改变条件后检查可见题、答案恢复提示和漏答定位。
3. require_visible 要求全部可见题有效。allow_incomplete 要求至少答一项且所有缺项均有合法原因。conflict 会阻止提交。不要把未答、无法评估、条件跳过当作 0 分。
4. calculate 生成 items、complete、dimensions、total。缺失影响对应维度和完整总分。sum、mean、max 有不同计算方式，grade 保留原等级文字，dimensions_only 只报维度。不要将空总分强制转换成数字。
5. Store.save 在事务中核对草稿、版本 ID 和定义内容。提交时写入结果快照。历史补录另走 manualBody，必须单独验证空白提交、分数范围和分项标签。
6. 已提交记录和已发布定义受数据库触发器保护。correct 发起修订草稿，提交后 replaceParent 处理原记录关系，放弃走 discardRevisionDraft。遇到原记录被锁先查未完成修订，禁止直接删除历史或关闭触发器。

### 必须保留的具体行为

| 项目 | 回归重点 |
|---|---|
| MG-ADL | 8 项，0–24 分，每档有实际表现说明 |
| QMG | 13 项，0–39 分。区分左右侧、握力性别范围、秒数和 FVC 百分比。当前阈值取自 2025 年马来西亚共识附录 4，其他版本边界需单独核实 |
| ALSFRS-R | 12 项，0–48 分。第 5 题 meals 只有一个计分位置，a0–a4 与 b0–b4 互斥。切换清除旧答案和缺失原因。检查草稿恢复、补录和导出 |
| NIHSS | 15 个评分位置，0–42 分。左右肢体独立。UN 在对应项目显示，底层按缺失原因保存。不要把无法完成检查一律记成正常 |
| MIDAS 与分级 | 核对成对天数冲突，保留半级和 1+ 等文字 |
| MDS-UPDRS、UPDRS | 当前只提供分部导入，未内置完整授权中文题库。第三部分可独立导入。见维护手册中的 ID、侧别与选项规范。拿到文件后先确认电子化与公开分发权限 |

## 两个仓库，两个发布流程

### 应用和随包量表

[NeuroScale](https://github.com/World-Homeostasis/NeuroScale) 存放 Flutter 源码、内置资源和应用更新清单。改 assets 后需要新 APK 才能把随包内容送到旧设备。仅推送 main 不会自动更新手机。

开发检查在仓库根目录执行。已有依赖时可直接使用 --no-pub，首次准备环境先运行 flutter pub get。

~~~powershell
dart analyze lib test
flutter test --no-pub test/guided_test.dart test/starter_test.dart test/common_test.dart
flutter test --no-pub
flutter build apk --release --target-platform android-arm64 --no-pub
~~~

0.8.1+16 发布前的历史记录为静态检查通过、55 项测试通过、1 项跳过。该记录不能替代新改动后的测试。重点测试还有 lock_test、fixes_070_test、references_test、registry_test、update_test、parkinson_test。需要时用虚构数据在 Android 真机验证覆盖升级、断网冷启动、密码输错后清空重输、备份恢复和旧报告。

获得发布授权后，先审查并提交开发改动。在 Windows 使用 tools/Release.cmd 和 tools/release.py。常规入口会递增构建号、更新 pubspec.yaml、lib/registry.dart 和 CHANGELOG.md，再检查、构建、验签、打标签、上传预发布 APK、更新 main 的 update.json。不要手工升版后又让入口重复升版。README 保持软件介绍，版本历史写在 CHANGELOG。

当前为 Android 10+ ARM64 调试证书内测，包名 org.neuroscale.neuroscale。使用原签名环境，切勿为解决安装失败随意换签或让用户卸载。签名不能保证系统免确认安装。应用手动更新读取 [公开清单](https://raw.githubusercontent.com/World-Homeostasis/NeuroScale/main/update.json)，必要时回退到 Releases。核对发布非草稿、APK 已上传、标签、大小和 SHA-256 一致，再验证手机端。发布中断时先查远端标签、Release 资产和清单，补缺失步骤，避免重复打标签或强推。

### 独立订阅量表

[NeuroScale-Library](https://github.com/World-Homeostasis/NeuroScale-Library) 是独立仓库。使用 tools/Publisher.cmd 时两个仓库应在同一父目录。订阅入口为 [index.json](https://world-homeostasis.github.io/NeuroScale-Library/index.json)。不要把应用更新清单写到这里。

Registry 按来源 URL、来源 ID 和量表 ID 派生本地标识。更换 URL 会产生新来源。目录上限 4 MiB。安装前检查 HTTPS、大小、摘要、版本和定义。单包事务失败不应撤销其他成功包，刷新失败保留缓存。refreshAll 全部成功后才更新时间。哈希不能替代来源审核和授权核对。

## 历史交付清单

- 说明改了哪些文件、用户能看到什么变化、是否影响旧记录，有哪些未验证事项。
- 区分本地源码已保存、APK 已构建、GitHub 已推送、应用更新清单已上线四种状态。提供对应证据，未完成的步骤明确写出。
- 交接当时没有用户要求继续开发的具体新功能。收到新任务再改动，不要自行扩展病历、随访、联网或公开发布范围。
