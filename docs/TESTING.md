# 测试与验收

## 阶段 00

| 验证 | 2026-11-27 结果 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed .` | 通过，11 个 Dart 文件，0 项变更 |
| `flutter analyze --no-pub` | 通过，0 项问题。Flutter 3.50.1 会生成已弃用的默认 Material/Cupertino delegates，生成文件头仅屏蔽这类弃用提示；应用显式使用 Widgets 与项目自己的 delegates。 |
| `flutter test --no-pub --reporter expanded` | 3/3，通过。中英文、路由返回及玻璃背景控件状态、Windows 上 Drift 内存 SQLite 参数绑定。 |
| `flutter build apk --debug --no-pub` | 通过。开发版 0.1.0+1，minSdk 24 / targetSdk 36，arm64-v8a、armeabi-v7a、x86_64，167,311,444 字节。 |
| 真机烟测 | Redmi K20 Pro，Android 14 / API 34，ADB 安装和启动成功，日志记录 Impeller OpenGLES。进入探针并移动背景条，玻璃内采样、模糊过渡及边缘变形随条纹更新。 |

APK 路径为 `build/app/outputs/flutter-apk/app-debug.apk`，SHA-256 为 `042760f1f6afba4c7e62ccaff270fee0c633c9f95ee826b696b2d977e258cd70`。

设备截图位于本地 `.phase00/screens/`，包含 `00-start.png`、`00-glass-left.png` 和 `00-glass-right.png`。这次只测单设备 Debug 渲染，完整悬浮导航、低性能回退、跨设备与 Profile 指标待后续验收。

## 后续策略

| 测试层 | 范围 |
| --- | --- |
| 领域单元 | 币种精度、舍入、历史汇率、分录平衡、转账/还款/借贷、部分退款、拆分、预算和账户回算 |
| Drift 集成 | 外键、按版本迁移、并发编辑和重复提交、注入故障后的回滚、快照、游标分页、十万条合成数据 |
| Widget | 记账校验、搜索筛选、账单更正、日历、图表下钻、本地化、主题、大字体、语义、键盘和视觉降级 |
| 设备集成 | 从真实入口创建并恢复账单，无网络和无 GMS；验证权限、分享、通知去重、提醒、返回手势、OEM 调度 |
| 同步 | 双库、乱序、并发、断网、脏包、重复操作、删除传播、权限变更、额度中断、恢复失败保持旧数据 |
| 性能 | 真机 Profile，记录型号、OS、刷新率、构建与样本量，测冷启动、GPU、稳态、长列表和查询 |

回归测试使用合成数据。支付格式使用可核验脱敏夹具。阶段 01 的 APK、截图、设备与人工意见必须写入验收记录。
