# 技术决策

## 阶段 00

- 复用已安装 Flutter 3.50.1 和 Dart 3.14.0。Android 使用 Flutter 生成的 Kotlin 工程与 SDK 36，JDK 21。应用显示名“记账（开发版）”，包名 `dev.localfinance.accounting`，最低 SDK 暂跟 Flutter。版本与命名仅供开发。
- 使用 Android 官方 AGP 9.3.1 及模板 Kotlin 2.4.20。模板 Gradle 9.5.0 下载遇到证书链错误，项目 Wrapper 固定本机已有的 Gradle 9.7.1，并记录官方 SHA-256。 [AGP 9.3 兼容性](https://developer.android.com/build/releases/agp-9-3-0-release-notes) · [Gradle 校验和](https://gradle.org/release-checksums/)。
- pub.dev 下载部分归档超时，Android 引擎包从默认 Maven 源下载缓慢。阶段 00 在当前终端使用 Flutter 文档列出的中国 Pub 和引擎镜像，Drift、Riverpod 和 Prism 包哈希与 pub.dev 元数据核对。锁文件固定 Pub 宿主和哈希，镜像用于开发期下载。 [Flutter 中国网络文档](https://docs.flutter.dev/community/china)。
- 保持 go_router，采用 `WidgetsApp.router` 加项目维护的 Prism 主题适配。阶段 00 探针用真实 `LiquidGlassHost` 和 `LiquidGlass`。阶段 01 对比 Prism 原生导航与满足长按、独立快记所需的最小扩展。
- Prism UI 采用 GPL-3.0，保留分发许可审查事项。分发前确认 GPL 兼容的发布方案与对应源码、版权声明等义务；若需要其他分发许可，先取得权利人授权，再决定后续路径。当前没有为本项目指定正式分发许可证。 [Prism LICENSE 和 NOTICE](https://github.com/chen08209/prism_ui/tree/v0.1.3) · [GNU GPL FAQ](https://www.gnu.org/licenses/gpl-faq.html#IfLibraryIsGPL)。

| 项目 | 锁定版本或来源 | 上游许可证 |
| --- | --- | --- |
| [Flutter](https://github.com/flutter/flutter/tree/3.50.1) / Flutter l10n | SDK 3.50.1 | BSD-3-Clause |
| [Dart](https://github.com/dart-lang/sdk) | SDK 3.14.0 | BSD-3-Clause |
| [Prism UI](https://pub.dev/packages/prism_ui/versions/0.1.3) | 0.1.3；Flutter >=3.47.0；发布包 SHA-256 `160540501b25d6c1d8e06d8f0e67d964f649fa5ee09ca55f31b6a988ee9a0b69` | GPL-3.0，个别适配文件许可证见 NOTICE |
| [flutter_riverpod](https://pub.dev/packages/flutter_riverpod/versions/3.5.0) | 3.5.0；Dart ^3.12 | MIT |
| [go_router](https://pub.dev/packages/go_router/versions/18.1.4) | 18.1.4；Flutter >=3.44.0 | BSD-3-Clause |
| [Drift](https://pub.dev/packages/drift/versions/2.35.4) | 2.35.4；阶段 00 仅测试引入 | MIT |
| [SQLite](https://sqlite.org/copyright.html) | Drift 原生适配使用 [sqlite3](https://pub.dev/packages/sqlite3/versions/3.9.2) 3.9.2 | SQLite 本体 Public Domain，Dart 包 MIT |
| [intl](https://pub.dev/packages/intl/versions/0.20.3) | 0.20.3；与 Flutter l10n 一致 | BSD-3-Clause |

go_router 间接解析到 `material_ui`、`cupertino_ui`，当前界面由 Flutter Widgets 和 Prism 构建。后续按阶段验证 Secure Storage、WorkManager、fl_chart、文件库、OCR 和密码学库。OCR 重点查离线中文、可分发模型许可证、APK 体积与设备速度。

## 后续须实测的方案

- 数据库位于应用私有目录。阶段 07 独立评估设备静态数据、系统备份、调试/ROOT、SQLite 加密、密钥生命周期及迁移。应用锁只约束 UI 访问。
- 生产发布标识、最低 Android 版本和签名需用户确认。Debug APK 使用调试签名。
