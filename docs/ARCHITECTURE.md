# 架构

- `app/bootstrap` 启动 Riverpod、国际化与应用根节点；`app/router` 管理 go_router；`app/theme` 统一注入 Prism 主题。
- `design_system` 集中维护 tokens、Prism 适配、玻璃、导航、动效、公共组件与独立 Playground。阶段 01 通过独立入口和应用内路由复用 Playground，主导航持有一套共享玻璃捕获。
- `features/<feature>` 按功能组织，复杂功能按需增加 `presentation`、`application`、`domain`、`data`。Widget 订阅 ViewModel，ViewModel 调应用用例，Repository 在数据层实现。跨模块由应用层协调。
- `core/money` 与领域规则为纯 Dart；`core/database` 管理 Drift 实体、连接与迁移；`core/security` 管理安全基础设施。数据库事务边界位于 Repository 和应用用例之间。
- `services` 提供文件、通知、后台任务、OCR、小组件及 Kotlin 平台桥接。平台输入统一转换成用例接受的请求。计划任务无网络时可恢复。
- `l10n` 管理 ARB 与生成器配置。应用内业务文字通过本地化访问。目前验证中文与英文。

阶段 01 的 `features/prototype` 仅承载屏幕和明确标记的合成示例。阶段 02 起逐步建立正式业务模块。领域对象与分录构建不导入 Flutter 或 Drift。UI 通过用例访问数据，SQLite 为单机数据权威，远端增量在校验后由同一事务入口应用。附件、OCR 和通知权限按需接入。
