# 项目进度

## 阶段 00 · 已完成（2026-11-27）

- 从空 Git 工作区创建 Flutter Android 工程，接入 Prism 主题、Riverpod、go_router、中英 l10n 与玻璃渲染探针。独立引入 Drift 兼容性测试，不创建业务数据库。
- 本机 Windows 11 25H2；Flutter 3.50.1 / Dart 3.14.0；另有 JDK 21.0.12，Flutter Android 构建实际选用 Android Studio JBR 21.0.10；Android SDK 包含 Platform 36、Build Tools 36.0.0、NDK 28.2.13676358；SDK ADB 37.0.0；Gradle Wrapper 9.7.1；Git 2.45.1。
- ADB 发现 Redmi K20 Pro（Android 14 / API 34）。Doctor 报告系统 PATH 缺 Flutter/Dart、存在两个 ADB、部分 Android SDK 许可未接受。构建优先使用已安装组件；没有升级全局环境。
- 格式、静态分析、3 项测试、Android Debug 构建均通过。在 Redmi K20 Pro 的 Impeller OpenGLES 路径看到玻璃随背景移动更新。APK 元数据、SHA-256 及截图见 [测试记录](TESTING.md)。
- 实际 Android Drift 业务查询和迁移在阶段 02 验证。Prism GPL-3.0 的正式分发方案待确认。

## 阶段 01 · 用户放行（2026-11-27）

- 完成 Prism 设计 tokens、统一控件、稳定的四项悬浮导航和独立快记按钮。四个主页面、预算入口、搜索、日历、统计下钻和快记均已连通，使用明确标记的示例。外观和快记输入是会话内原型状态。
- Playground 支持独立入口，提供动态背景、光学调节、不同画布宽度、浅深色、Android 系统配色、实体和减弱动效控制。
- 格式、静态分析、7 项测试、Debug 和 Profile 构建通过。Redmi K20 Pro 真机完成导航拖动、快记、返回、系统配色、实体降级及滚动截图。90 Hz 下实际采集帧时序，结果和 APK、截图见 [测试记录](TESTING.md)。
- 90 Hz 的动态实体 Playground 样本出现超预算帧。60 Hz 尝试切换时设备实际仍运行在 90 Hz，设备没有报告 120 Hz 模式。多设备低内存、不同刷新率和性能精修留待后续验证。
- 用户随后明确要求继续下一未完成阶段。本轮将该指令作为阶段 01 放行，进入阶段 02。

## 阶段 02 · 技术交付完成，待验收（2026-11-27）

- Drift SQLite v2、精确金额、历史汇率、多币种与复式分录已实现。账单使用 UUID，支持 Repository 写入、编辑、软删除、恢复、退款、期初、校准和实时余额回算。
- 可重复处理的来源键、版本检查、稳定设备 ID 与不可变 Outbox 跟随本地事务。应用私有文件由 Android 正常启动入口初始化。
- 格式检查、静态分析、29 项主机测试、2 项 Redmi K20 Pro 真机集成测试及 Debug APK 构建通过。实机验证磁盘重开、v1→v2 迁移和开发版启动初始化。 [验证记录](TESTING.md)。
- 数据库加密在阶段 07 验证，远端同步在阶段 08 验证。阶段 03 待确认后接入实际记账界面。
