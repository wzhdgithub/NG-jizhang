# 架构

- `app/bootstrap` 启动 Riverpod、国际化与应用根节点；`app/router` 管理 go_router；`app/theme` 统一注入 Prism 主题。
- `design_system` 集中维护 tokens、Prism 适配、玻璃、导航、动效、公共组件与独立 Playground。阶段 01 通过独立入口和应用内路由复用 Playground，主导航持有一套共享玻璃捕获。
- `features/<feature>` 按功能组织，复杂功能按需增加 `presentation`、`application`、`domain`、`data`。Widget 订阅 ViewModel，ViewModel 调应用用例，Repository 在数据层实现。跨模块由应用层协调。
- `core/money` 与领域规则为纯 Dart；`core/database` 管理 Drift 实体、连接与迁移；`core/security` 管理安全基础设施。数据库事务边界位于 Repository 和应用用例之间。
- `services` 提供文件、通知、后台任务、OCR、小组件及 Kotlin 平台桥接。平台输入统一转换成用例接受的请求。计划任务无网络时可恢复。
- `l10n` 管理 ARB 与生成器配置。应用内业务文字通过本地化访问。目前验证中文与英文。

阶段 01 的 `features/prototype` 仅承载屏幕和明确标记的合成示例。阶段 02 起逐步建立正式业务模块。领域对象与分录构建不导入 Flutter 或 Drift。UI 通过用例访问数据，SQLite 为单机数据权威，远端增量在校验后由同一事务入口应用。附件、OCR 和通知权限按需接入。

## 阶段 02 边界

- `core/money` 与 `features/ledger/domain` 为纯 Dart，负责币种、精度、分录、拆分和退款规则。`features/ledger/data` 负责 Drift 映射、Repository 事务及 Outbox。
- `core/database` 管理后台原生连接、SQLite DDL 与顺序迁移。Android 启动时通过 Riverpod 初始化本地库和设备标识；Playground 独立运行。阶段 01 的页面继续展示明确标记的示例，阶段 03 从已验收界面接入 Repository。

## 阶段 03 边界

- 正式入口由 `features/ledger/presentation` 呈现。账单页、本月收支与账户余额从应用层读取 SQLite。路由复用阶段 01 的 Prism 导航、转场与控件，合成账单通过独立 Playground 原型入口展示。
- `features/ledger/application` 的 Riverpod ViewModel 负责编排目录加载、游标分页、草稿与账单提交用例；成功变更通过账务版本信号刷新流水、详情、汇总与账户余额。
- 事务内写入及来源去重保持在 Repository。快记输入的金额解析为纯 Dart，同一草稿范围内的写入按顺序提交。路线图中的完整检索、账户和账本管理继续由阶段 04 交付。

## 阶段 04 边界

- 管理界面通过独立的 Riverpod 查询与管理用例访问目录。账本或目录改动更新目录版本信号，记账与账务变更更新账务版本信号。快记保存只刷新账务，以维持连续录入状态。
- 数据层分别维护流水查询、目录管理和批量事务。流水分页按 SQL 游标读取，首页在同一读取事务内查询页内各日期的全日小计，与日历共享本地日聚合口径。余额按有效账户分录回算。金额规则复用已有纯 Dart 财务领域。
- 管理入口继续复用 Prism 控件及 go_router。账号与网络服务无运行依赖，Android 还款通知调度在系统集成阶段接入。

## 阶段 05 边界

- `ledger_reports.dart` 在一次 SQLite 事务中生成同口径的趋势、比较基期、分类、期末账户和消费排行。统计 ViewModel 监听账务与目录版本；fl_chart 仅接收展示坐标，界面金额与下钻使用精确模型。
- `ledger_budgets.dart` 保存预算配置并联查有效支出及退款。预算 ViewModel 独立监听配置版本与账务变更，首页、预算页及报告共用计算结果。预算当前为账本本地配置，后续同步阶段验收跨设备传输。

## 阶段 06 边界

- `extension_actions.dart` 提供扩展用例和可观察状态。快记与账单详情复用账务编辑器及现有 Repository。模板与周期任务复用纯 Dart 的 `EntryBlueprint`，应收报销状态由实际到账与原支出计算。
- 应用启动和恢复从前台调用补记用例。Android JobService 启动独立无界面引擎，打开同一应用私有数据库。两个入口都走统一入账事务，前台通过桥接刷新列表和统计。
- Android 图片选择和编码在 Kotlin 完成，桥接只回传压缩图片与缩略图。图片写入、查询和移除由 Repository 管理，UI 仅持有预览数据。


## 阶段 07 边界

- `features/security` 统一访问控制与隐私状态。根界面在 Android 原生策略读取或解锁完成前遮蔽内容，金额隐藏通过共享 UI 作用域传递。Kotlin 管理密码验证、生物识别、截图策略、任务预览与敏感设置。
- `features/backup` 管理备份文件、目录和受验证的数据库替换。`core/security` 负责可移植归档的密码学封装，界面仅通过用例调用。恢复后刷新账本、账务、预算和扩展任务。备份与周期账单共享下一次系统维护调度。
- `features/import_export` 映射列、生成预览与逐行错误报告；现有 Repository 校验目标、标记来源并原子入账。原生 Storage Access Framework 流式处理用户选择的文件，无需广泛存储授权。 [Android 文件访问框架](https://developer.android.com/training/data-storage/shared/documents-files)

## 阶段 08 边界

- `features/sync/data` 分别提供 WebDAV 传输、完整备份、账单因果收件与可选媒体流。账务接收重用目录与分录规则，Drift 负责 Outbox、收件、游标和租约事务。服务端没有自建接口需求。
- `features/sync/application` 按配置编排独立任务、重试与日志。Android 通过 Keystore 管理授权配置，通过系统网络能力读取 Wi-Fi，通过现有维护调度运行任务。


## 阶段 09 边界

- Android 的 `FeatureBridge` 负责原生入口、通知授权、图片解码及 OCR；通知监听器只持久化经过来源和内容筛选的字段。平台回调由 Dart 生命周期在应用解锁和恢复后接收，候选数据库写入完成后才确认原生队列项。
- `features/auto_entry` 负责解析原生结果、待确认查询和复核流程；快记编辑器及 Ledger Repository 负责原有财务校验和正式入账。同一个 SQLite 事务消费候选并写入账务、来源键及 Outbox。
- 原生每日和信用提醒独立调度，信用还款日由前台账本应用层提供。桌面和通知组件只携带导航目标，提醒内容不展示金额或账本数据。

## 阶段 10 边界

- 流水展示层用懒加载视口组织账单、日期标题与翻页。存储层维持已有游标和读事务，文本搜索在 SQLite 解析匹配名称，报表和日期小计继续以分录为准。
- 性能工具以独立 Android 应用 ID 构建并验证私有目录，运行与开发版共用的 UI 和 Repository。合成数据和 VM Service 扩展只由测试入口启用。

## 阶段 11 边界

- Android 私有配置桥接管理外观、语言和账本默认账户。Riverpod 加载本机快照，按提交顺序保存变更。财务数据库、应用锁和 WebDAV 授权各用既有存储。
- 关于页读取当前安装包元数据和包内许可文本。正式构建入口只注册业务路由，调试实验入口继续供开发验证。
