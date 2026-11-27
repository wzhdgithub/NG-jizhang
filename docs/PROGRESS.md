# 项目进度

## 阶段 00 · 已完成（2026-11-27）

- 从空 Git 工作区创建 Flutter Android 工程，接入 Prism 主题、Riverpod、go_router、中英 l10n 与玻璃渲染探针。独立引入 Drift 兼容性测试，不创建业务数据库。
- 本机 Windows 11 25H2；Flutter 3.50.1 / Dart 3.14.0；另有 JDK 21.0.12，Flutter Android 构建实际选用 Android Studio JBR 21.0.10；Android SDK 包含 Platform 36、Build Tools 36.0.0、NDK 28.2.13676358；SDK ADB 37.0.0；Gradle Wrapper 9.7.1；Git 2.45.1。
- ADB 发现 Redmi K20 Pro（Android 14 / API 34）。Doctor 报告系统 PATH 缺 Flutter/Dart、存在两个 ADB、部分 Android SDK 许可未接受。构建优先使用已安装组件；没有升级全局环境。
- 格式、静态分析、3 项测试、Android Debug 构建均通过。在 Redmi K20 Pro 的 Impeller OpenGLES 路径看到玻璃随背景移动更新。APK 元数据、SHA-256 及截图见 [测试记录](TESTING.md)。
- 阶段 01 待用户确认。验收任务包含独立 Playground、四个主页面、快速记账原型、悬浮导航交互、主题与降级、真机 Profile 验证。实际 Android Drift 业务查询和迁移在阶段 02 验证。Prism GPL-3.0 的正式分发方案待确认。
