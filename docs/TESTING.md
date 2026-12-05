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

## 阶段 01

| 验证 | 2026-11-27 结果 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed .` | 通过，30 个 Dart 文件，0 项变更 |
| `flutter analyze --no-pub` | 通过，0 项问题 |
| `flutter test --no-pub --reporter expanded` | 7/7，通过。保留 Drift 兼容性测试，覆盖导航按住拖动和分支状态、快记临时反馈、英文搜索和 IME inset、320dp / 165% 字号、实体与减弱动效、独立 Playground 和平台返回事件的取消与完成。 |
| `flutter build apk --debug --no-pub` | 通过，196,644,100 字节，三种 ABI。 |
| `flutter build apk --profile --no-pub --target-platform=android-arm64,android-x64` | 通过，59,017,190 字节。 |
| Redmi K20 Pro 真机，Android 14 / API 34 | 安装和启动成功，Impeller OpenGLES。ADB 操作覆盖四页切换、底栏横向拖动、快记金额及左缘返回、滚动背景采样、深色实体、动态配色和 Playground。 |

APK 位于 `build/app/outputs/flutter-apk/`。Debug SHA-256 为 `e9bcadd98d741e8c24d2f835e051b1c9ce49a0944eeeeb2718460d9cee1c9c5c`，Profile SHA-256 为 `c5ea612e2fdb0abeeea60fae3131620e9989db2d43568c7dc394ddccbf56b78a`。

### 真机 Profile

实测 90 Hz，单阶段帧预算 11.11 ms。Playground 每次先等待 1 秒让按钮反馈结束，再采集 6 秒。超预算定义为构建或光栅耗时高于该预算。结果只代表这台设备和对应场景。

| 场景 | 帧数 | 构建 P95 | 光栅 P95 | 超预算 |
| --- | ---: | ---: | ---: | ---: |
| 动态背景，标准玻璃 | 531 | 1.67 ms | 9.68 ms | 4 |
| 静止，标准玻璃 | 0 | — | — | 0 |
| 动态背景，实体 | 547 | 1.54 ms | 12.03 ms | 183 |
| 动态背景，标准玻璃复测 | 539 | 1.71 ms | 9.30 ms | 0 |

另经 Flutter VM Service 采集六次真实账单滚动的时间线，`GPURasterizer::Draw` 159 个区间，P95 5.41 ms，最大 6.60 ms。时间线为 `.phase01/profile-90-scroll.timeline.json`，Playground 原始结果为 `.phase01/profile-final.txt`。动态实体预览的成本需要再排查，当前无速度优于玻璃的结论。面板 60 Hz 模式存在，测试切换后运行速率仍为 90 Hz，原设置已恢复。设备未报告 120 Hz 模式。真机未覆盖设备级低内存、实体键盘和预测性返回动画逐帧对比。

### 截图与验收

`.phase01/screens/` 保留账单、统计、资产、我的、快记、Playground、深色实体、系统配色和滚动采样画面，以及三种 Profile 状态和一次复测。截图对应明确标记的示例数据。需人工确认悬浮尺寸、透镜跟手、浅深色可读性和单手快记后再进入阶段 02。

## 阶段 02

| 验证 | 2026-11-27 结果 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed .` | 通过，46 个 Dart 文件，0 项变更。 |
| `flutter analyze --no-pub` | 通过，0 项问题。 |
| `flutter test --no-pub --reporter expanded` | 29/29，通过。覆盖金额精度和溢出、普通收支桶、跨币种差额、分摊、退款额度与恢复、快照和来源去重、聚合回算、游标、外键及完整性。 |
| 并发和回滚 | 独立原生连接竞争首次开库、同版本编辑和同原账退款均通过；故障注入验证账单、分录、拆分、来源、设备和 Outbox 一起回滚；迁移失败保持 v1 和原记录，可重试至 v2。 |
| `flutter test --no-pub integration_test/ledger_android_test.dart -d <设备ID>` | Redmi K20 Pro，Android 14 / API 34，2/2。验证私有磁盘写入、重开、余额回算、Outbox，以及真机 v1→v2 持久迁移。 |
| `flutter build apk --debug --no-pub` | 通过，206,208,792 字节。普通入口 APK 已通过 ADB 安装启动，确认应用私有 SQLite 文件初始化。 |

Debug APK 位于 `build/app/outputs/flutter-apk/app-debug.apk`，SHA-256 为 `0e4d586203c1ee91403ae3fbfe23b51381bfa40d766de802ced6c6e9ad56ef1d`。并发测试有意为相同文件分别创建独立原生执行器，Drift 会输出多实例调试提示。真机测试数据隔离在临时测试目录。跨设备同步、加密及十万条压力测试属于后续阶段。

## 阶段 03

| 验证 | 2026-11-28 结果 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed .` | 通过，60 个 Dart 文件，0 项变更。 |
| `flutter analyze --no-pub` | 通过，0 项问题。 |
| `flutter test --no-pub --reporter expanded` | 38/38。新增精确表达式、日期校验、金额显示、空库初始化、草稿恢复、连续提交、草稿与账务一起回滚、旧版本编辑保护，以及 v2→v3 迁移。 |
| `flutter test --no-pub integration_test/ledger_android_test.dart -d <设备ID>` | Redmi K20 Pro，Android 14 / API 34，2/2。私有库写入、关闭重开及 v1→v3 迁移。 |
| `flutter test --no-pub integration_test/entry_workflow_android_test.dart -d <设备ID>` | 同一真机，1/1。从实际界面验证草稿恢复、历史日期和备注、连续收支、转账、编辑、部分退款关联、撤销删除、回收站恢复，并核对 SQLite 账单、收支和完整性。 |
| `flutter build apk --debug --no-pub` | 普通入口 Debug APK 构建成功，206,208,792 字节。ADB 覆盖安装并启动成功，出现真实空账本和快记界面。 |
| `git diff --check` | 通过。 |

APK 位于 `build/app/outputs/flutter-apk/app-debug.apk`，SHA-256 为 `888f53cd045bf20e635289f5e74f58468595a8750d33ca5972843a374b5703e7`。真机截图位于本地 `.phase03/screens/`，包含 `00-ledger.png` 与 `01-entry.png`。工作流测试使用隔离的私有临时库。Profile 性能、跨设备及十万条账单的压力测试将在对应阶段验证。

## 阶段 04

| 验证 | 2026-11-28 结果 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed .` | 78 个 Dart 文件，0 项变更。 |
| `flutter analyze --no-pub` | 0 项问题。 |
| `flutter test --no-pub --reporter expanded` | 46/46。覆盖精确金额筛选、稳定游标、日汇总、分类合并、历史引用归档、标签版本、余额校准、还款本金、手动估值、批量回滚及 v1/v2/v3→v4 迁移。 |
| `flutter test --no-pub integration_test/management_android_test.dart integration_test/entry_workflow_android_test.dart integration_test/ledger_android_test.dart -d <设备ID> --reporter expanded` | 4/4。Redmi K20 Pro，Android 14 / API 34。隔离库验证日历、搜索、批量改备注、二级分类、标签、账户期初、校准、信用卡还款及跨账本迁移。阶段 03 核心记账与 Android 私有库持久化回归通过。 |
| `flutter build apk --debug --no-pub` | 普通入口构建成功，206,208,792 字节。ADB 覆盖安装并冷启动成功。 |
| `git diff --check` | 通过。 |

APK 位于 `build/app/outputs/flutter-apk/app-debug.apk`，SHA-256 为 `2a08bf764d5a4f8f93fd336da4f8fe83a8132e62b0d03c68b652719779613e85`。普通入口真机截图位于 `.phase04/screens/`，含日历、资产、分类和账本。修正资产列表排版后复跑 46 项主机测试及阶段 04 真机工作流。本阶段使用单台设备，Profile 性能和十万条压力测试留在路线图规定的阶段。

## 阶段 05

| 验证 | 2026-11-28 结果 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed .` | 87 个 Dart 文件，0 项变更。 |
| `flutter analyze --no-pub` | 0 项问题。 |
| `flutter test --no-pub --reporter expanded` | 51/51。核对退款、合并口径、历史汇率、同币种跨账本比较、闰年、自定义周期、预算结转、版本冲突及 v1/v2/v3/v4→v5 迁移。 |
| `flutter test --no-pub --no-uninstall --dart-define=INSIGHT_SCREENSHOTS=true integration_test/insights_android_test.dart -d <设备ID> --reporter expanded` | Redmi K20 Pro，Android 14 / API 34，1/1。用隔离的 SQLite 合成账本验证真实图表、点按图表下钻、年度报告、预算写入和快记触发超支。 |
| `flutter test --no-pub --no-uninstall integration_test/management_android_test.dart integration_test/entry_workflow_android_test.dart integration_test/ledger_android_test.dart -d <设备ID> --reporter expanded` | 同一真机 4/4。回归账单管理、核心记账、私有 SQLite 重开及旧库迁移。 |
| `flutter build apk --debug --no-pub` | 普通入口构建成功，206,208,792 字节，已在真机安装并启动。 |
| `git diff --check` | 通过。 |

APK 位于 `build/app/outputs/flutter-apk/app-debug.apk`，SHA-256 为 `e890d3941788093f884f09d5ff101f6612ee66ecf8b628b93ff760aabb476125`。截图位于 `.phase05/screens/`，趋势、分类及超支画面均由真机运行的隔离测试账本生成。阶段 05 仅有单机 Debug 证据，Profile 性能与压力测试按路线图进行。

本阶段最初的设备测试使用了 Flutter 默认卸载行为。测试 APK 与开发版共包名，导致测试完成时移除了应用。本地私有数据可能随卸载移除，未发现可用恢复副本。后续设备测试已验证 `--no-uninstall` 能保留安装及测试截图，开发约定已明确该参数。

## 阶段 05 验收修订

| 验证 | 2026-11-28 结果 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed .` | 96 个 Dart 文件，0 项变更。 |
| `flutter analyze --no-pub` | 0 项问题。 |
| `flutter test --no-pub --reporter expanded` | 55/55。新增日小计跨页一致性，以及窄屏大字号、跨月闰日、时间滚轮和可清空日号的测试。 |
| `flutter test --no-pub --no-uninstall --dart-define=REVIEW_SCREENSHOTS=true integration_test/review_suite.dart -d <设备ID> --reporter expanded -v` | Redmi K20 Pro，Android 14 / API 34，6/6。验证快记二级分类、历史补记和日小计，以及草稿、退款、流水管理、图表下钻、预算联动和旧库迁移。 |
| `flutter build apk --debug --no-pub` | 普通入口构建成功，206,208,792 字节，真机覆盖安装并启动。 |
| `git diff --check` | 通过。 |

普通入口 APK 位于 `build/app/outputs/flutter-apk/app-debug.apk`，验收副本位于 `.phase05-review/app-debug.apk`，SHA-256 为 `4f848f14fd7dac9a53a6d6af048a9392f84fcb725a38a646eebd0495cb7596af`。截图位于 `.phase05-review/screens/`，包含首页、快记、浅色及深色日期时间选择。截图使用真机隔离账本与合成数据，首页启用了低内存实体底栏。第一次真机测试时设备锁屏、测试服务断开，解锁后重跑通过。Profile 和其他机型留待后续阶段。

## 阶段 05 常用分类补充

| 验证 | 2026-11-28 结果 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed .` | 最终 97 个 Dart 文件，0 项变更。 |
| `flutter analyze --no-pub` | 0 项问题。 |
| `flutter test --no-pub --reporter expanded` | 58/58。新增核对新账本预设、中英名称别名、防重复、旧分类和分录保留、异常回滚。 |
| `flutter test --no-pub --no-uninstall --dart-define=REVIEW_SCREENSHOTS=true integration_test/review_suite.dart -d <设备ID> --reporter expanded -v` | Redmi K20 Pro，Android 14 / API 34，6/6。验证旧账本补充并保留原账单、重复补充、二级分类记账、创建新账本，以及现有记账和统计流程。 |
| `flutter build apk --debug --no-pub` | 普通入口构建成功，206,208,792 字节。真机已覆盖安装并启动。 |
| `git diff --check` | 通过。 |

验收 APK 位于 `.phase05-categories/app-debug.apk`，SHA-256 为 `546b6e363b95ad27854bfc632c1615afd99f704d0db6f97941bbac344f24a53c`。主分类和二级分类的真机截图分别位于 `.phase05-categories/screens/categories.png` 和 `.phase05-categories/screens/entry.png`，来自隔离的合成账本。锁屏中断后，解锁并临时保持亮屏完成测试，随后恢复设备亮屏设置。

## 阶段 06 记账扩展

| 验证 | 2026-12-01 结果 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed .` | 109 个 Dart 文件，0 项变更。 |
| `flutter analyze --no-pub` | 0 项问题。 |
| `flutter test --no-pub --reporter expanded` | 64/64。新增拆分草稿、模板、闰年和短月、两个数据库连接并发补记去重、写入失败回滚、报销和附件回收、v5→v6 迁移。 |
| `flutter build apk --debug --no-pub` | 普通入口 206,208,792 字节，Android 15 模拟器覆盖安装并打开实际页面。 |
| `flutter test --no-pub --no-uninstall --no-enable-impeller --dart-define=CAPTURE_EXTENSIONS=true integration_test/extensions_android_test.dart -d emulator-5560 --reporter expanded` | Android 15 / API 35 x86_64 模拟器，1/1。验证拆分、模板、报销和到期补记。 |
| `flutter test --no-pub --no-uninstall --no-enable-impeller integration_test/review_suite.dart -d emulator-5560 --reporter expanded` | 同一模拟器，6/6。回归首页、草稿、退款、旧账本补类、分类与账单管理、统计和 SQLite 迁移。 |
| `git diff --check` | 通过。 |
| Android 文件选择器 | 导入 2250×3000 合成图片，SQLite 保存 1536×2048 压缩图和 240×320 缩略图，缩略图与大图预览均已打开。 |
| Android JobScheduler | 配置周期规则并通过系统弹窗授权通知，记录到期前游标和来源数量。应用进程退出后，在到期时从系统命令触发已登记的任务。观察到 1 笔新分录、游标从 0 到 1、下月任务已登记、Android 通知已发送，以及 SQLite `quick_check` 通过。 |

验收 APK 位于 `.phase06/app-debug.apk`，SHA-256 为 `5778cecaf4111ae98824bfd4ddb5097e1b150624f2a061789c9d6ccceab94ba0`。截图位于 `.phase06/screens/`，包括拆分、模板、部分报销、附件预览和周期管理，均来自模拟器的合成数据。实体设备、自然调度时延及厂商后台限制留待真机验收。


## 阶段 07 数据安全与迁移

| 验证 | 2026-12-01 结果 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed .` | 通过，125 个 Dart 文件，0 项变更。 |
| `flutter analyze --no-pub` | 0 项问题。 |
| `flutter test --no-pub --reporter expanded` | 71/71。覆盖错误口令、截断与篡改、恢复目标设备 ID、WAL 原始状态、附件和报销恢复、注入写入失败后回滚、资金分录与来源去重、公开支付格式、CSV 公式防护及后台切换后重锁。 |
| `flutter test --no-pub --no-uninstall --no-enable-impeller integration_test/data_security_android_test.dart integration_test/extensions_android_test.dart integration_test/review_suite.dart -d emulator-5560 --reporter expanded` | Android 15 / API 35 x86_64，8/8。从界面恢复合成加密备份，再恢复其安全快照。其余七项回归覆盖旧库迁移、核心记账、管理、统计与扩展。测试账务位于各自的隔离临时库。最近任务修复后复跑两项 Android 工作流，2/2。 |
| `flutter build apk --debug --no-pub` | 通过，206,208,872 字节。普通入口 APK 已在同一模拟器覆盖安装并启动。 |
| `git diff --check` | 通过。 |

验收 APK 位于 `.phase07/app-debug.apk`，SHA-256 为 `e2d80165f8e4604ed0b408be35dabcb940f0a44dc218b640be7eeb13a8819d9b`。隔离模拟器中用不同应用密码验证错误拒绝及正确解锁，按 Home 后返回再次要求解锁。实际窗口确认 `FLAG_SECURE`，首页及周期账单列表隐藏金额。Android 15 首次测试发现最近任务可直接显示活动窗口。加入失焦遮盖及窗口保护后重新覆盖安装，最近任务卡片显示为黑色，重新打开可正常显示账单。系统后台任务生成每日加密归档，手动归档也出现在备份历史。

普通入口使用 Android 文件选择器打开混合换行符的合成微信 CSV，预览标出 1 笔普通支出和 1 笔不支持的退款。确认后再次预览，已导入单号被识别为重复。通过系统保存入口导出，核对实际 CSV 中 18.25 元账单仅出现一次，账户为微信钱包。微信 XLSX 及支付宝 CSV 解析使用按公开字段构造的测试数据。截图位于 `.phase07/screens/`，含 `lock.png`、`masked-home.png`、`backup-history.png`、`import-preview.png` 和 `recent-tasks.png`。

Drift Debug 在独立打开暂存库时会提示多个数据库实例；主库和暂存库使用不同的文件和原生执行器。实体设备、本机实际生物特征、无 GMS 真机与厂商后台调度行为留待实体设备验证。


## 阶段 08 WebDAV 与可选加密

| 验证 | 2026-12-01 结果 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed .` | 通过，0 项变更。 |
| `flutter analyze --no-pub` | 0 项问题。 |
| `flutter test --no-pub --reporter expanded` | 80/80。包含两库同步、乱序依赖、恢复后中继、重复识别、上传回执中断、冲突合并、删除传播、附件选择与删除、授权失败、限流、Wi-Fi 限制、坏口令、两种云归档、安全快照、自动明文备份、连接表单密码字段及选择明文的回归。 |
| `flutter test --no-pub --no-uninstall --no-enable-impeller integration_test/data_security_android_test.dart integration_test/extensions_android_test.dart integration_test/review_suite.dart -d <设备ID> --reporter expanded` | Redmi K20 Pro / Android 14，8/8。独立私有临时库覆盖加密恢复、旧库迁移、记账、回收站、管理、预算、统计与扩展。 |
| `flutter build apk --debug --no-pub --target-platform android-arm,android-arm64,android-x64` | 普通入口三架构 Debug APK，206,208,872 字节。Redmi K20 Pro 已覆盖安装并启动，亮屏设置在测试后恢复，未卸载应用。 |
| `git diff --check` | 通过。 |

主机 WebDAV 测试通过回环 HTTPS 使用即时生成的自签测试证书，只将该证书加入测试 HttpClient 的信任上下文。测试证书及临时私钥由 Git for Windows 自带 OpenSSL 或系统 OpenSSL 生成，测试结束时删除。生产 APK 走标准证书信任。用自建测试夹具分别验证 ETag、条件请求和 MOVE 返回，以及缺失 MOVE、拒绝条件请求时的不可变文件回读验证。未向真实坚果云发送请求。

Android 15 模拟器使用合成账本从设置关闭内容加密，确认无恢复口令输入，并保存测试配置。检查原生私有设置中无可读授权材料。通过本地首页启用每日明文备份，Android 后台任务写出 `ACCTBK01` 模式 0 归档。模拟器截图位于 `.phase08/screens/`，包括 `cloud-settings.png`、`cloud-encryption-choice.png`、`cloud-actions.png` 和 `automatic-encryption-choice.png`。

普通入口验收 APK 位于 `.phase08/app-debug.apk`。SHA-256 为 `9e8de97d008934c0930c58054619d3cdd085c5824965fcd16a8e42676e949b3d`。APK 内已查验 `armeabi-v7a`、`arm64-v8a`、`x86_64`。真实账户权限、目标服务限额状态和多厂商后台时序留待验收。

## 阶段 09 Android 系统集成

| 验证 | 2026-12-01 结果 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed .`、`flutter analyze --no-pub`、`git diff --check` | 通过。 |
| `flutter test --no-pub --reporter expanded` | 83/83，新增中文小票解析、同源去重、人工确认、失败回滚与备份排除。 |
| `android/gradlew.bat :app:testDebugUnitTest`（Android Studio JBR 21） | 5/5，覆盖支付消息白名单、去重、非普通收支排除、每日跨年和短月还款日。 |
| `flutter test --no-pub --no-uninstall --no-enable-impeller` 在 Android 15 模拟器执行 `android_capture_test.dart`、`data_security_android_test.dart`、`extensions_android_test.dart` 和 `review_suite.dart` | 9/9，关闭 Wi-Fi 与移动数据并停用 Google Play 服务。使用隔离私有账本。 |
| 同命令在 Redmi K20 Pro / Android 14 执行 `integration_test/android_capture_test.dart` | 1/1。验证原生中文识别、精确金额和日期、手动确认前无账单及确认后账务完整性。真机首次把合成小票的 10:32 读成 10:52，改用清晰等宽数字后保留精确断言重跑通过。 |
| `flutter build apk --debug --no-pub --target-platform android-arm,android-arm64,android-x64` | 普通入口 Debug APK 240,101,648 字节，位于 `.phase09/app-debug.apk`。SHA-256 `8a8050588aa34ee52239b9f75875004016da68d26d568f10dd0bddcf46409b30`。 |

普通 APK 已在 Redmi K20 Pro 覆盖安装并启动，测试后恢复原亮屏设置。开发 APK 为 minSdk 24、targetSdk 36。普通 APK 内查验了 armeabi-v7a、arm64-v8a 和 x86_64 的 Flutter、SQLite 与 OCR 库，以及简中、英文模型和许可证。APK 通过 `zipalign -c -P 16 4`，arm64 ELF 装载段对齐至少 16 KiB。16 KiB 内核设备运行仍待测。真机 Debug 启动日志出现掉帧提示，启动与帧耗时留待阶段 10 使用 Profile 实测。

Android 15 模拟器通过系统授权界面授予通知访问，验证无授权和已授权状态，应用拒收模拟器 shell 发送的同文案通知。每日提醒配置为 13:00，信用账户设置每月 1 日还款。调度任务按测试时钟触发或由 ADB 促发，系统通知中心确认 `daily_ledger` 和 `credit_due`，每日任务续排次日。启动器实际添加小组件，「Add entry」打开快记。长按图标列出两个快捷入口。系统边缘返回手势从账户详情回到资产页。

在系统 Files 分享一张合成小票，普通入口等待用户选择识别，复核页显示 ¥29.80 与 2026-12-01 10:32。确认后待确认列表清空，首页支出更新为 ¥29.80。测试后恢复模拟器 Wi-Fi、移动数据和 Google Play 服务。截图位于 `.phase09/screens/`，包括 `android-settings.png`、`shared-receipt.png`、`shared-ocr-review.png`、`desktop-widget.png`、`launcher-shortcuts.png`。模拟器重新安装普通入口时，Flutter install 重置了测试沙箱。真机测试显式使用 `--no-uninstall`，账务在独立临时库执行。真实微信、支付宝交易通知样式、多厂商后台送达和预测性返回动画体验待进一步验收。

## 阶段 10 体验和性能

### Redmi K20 Pro / Android 14 Profile

基线业务代码为阶段 09 的 `1b218f6`。基线和当前版本均通过 `flutter build apk --profile --no-pub --target-platform android-arm64 -t tool/performance_main.dart` 生成，包名均为 `dev.localfinance.accounting.benchmark`。通过 VM Service 执行 `ext.accounting.profile` 的 `seed`、`query`、`start`、`stop` 操作。同一个私有合成库含 100,000 条人民币支出，种子校验包含 SQLite、外键、分录、拆分及版本引用。金额排序夹具故意使用相同金额。

| 场景 | 基线 | 当前 |
| --- | ---: | ---: |
| 首页分页，七次中位耗时 | 3.73 ms | 1.81 ms |
| 第 75,000 条后的游标分页 | 2.20 ms | 1.32 ms |
| 最近账单搜索 | 0.88 ms | 0.71 ms |
| 按金额排序 | 87.85 ms | 89.76 ms |
| 全局文本搜索无匹配 | 393.82 ms | 38.55 ms |
| 组合资产查询 | 71.11 ms | 74.05 ms |
| Android 首次显示，两次进程冷启动 | 872 / 699 ms | 822 / 670 ms |
| Flutter 首帧光栅结束，以上两次 | 373 / 269 ms | 345 / 249 ms |
| 滚动 UI P95 | 1.04 ms | 1.63 ms |
| 滚动光栅 P95 | 9.90 ms | 9.96 ms |
| 滚动超预算帧 | 3 / 346 | 5 / 373 |
| 静止六秒新增帧 | 0 | 0 |

使用 Impeller OpenGLES，实际刷新率 90 Hz。进程冷启动每次停止测试包后使用 `flutter run --profile --trace-startup`，分别记录系统 Displayed 事件和 Flutter 首帧。完整账本可交互时刻留待进一步测量。滚动采集同一设备、分辨率和玻璃主题下六次 480 ms 手势，构建或光栅任一线程超过 11.11 ms 计为超预算。分页查询与全局无匹配检索的改善可在该夹具复查，滚动光栅耗时接近基线。

DevTools 2.61.0 Performance 连接真机验证帧图和 Impeller，`.phase10/devtools-performance.png` 记录界面。VM Service 两份滚动时间线和逐帧原始数据位于 `.phase10/*-scroll.timeline.json` 与 `.phase10/*-scroll.json`。Android 内存单次快照基线 PSS 171,619 KiB、交换 PSS 74,900 KiB，当前 PSS 211,629 KiB、交换 PSS 9,131 KiB。两次快照的系统内存状态差异较大，稳态内存和厂商 GPU 计数器需专门复测。

### 构建与界面

- 格式检查及静态分析通过。主机 `flutter test --no-pub` 84/84，包含惰性布局及翻页回顶、分类合并文字查找、已归档标签匹配、整日小计、退款、窄屏大字号和预测性返回取消及完成。
- `android/gradlew.bat :app:testDebugUnitTest --rerun` 使用 Android Studio JBR 21，5/5。
- Redmi K20 Pro 使用 `flutter test --no-pub --no-uninstall --no-enable-impeller` 逐项验证九项隔离集成场景。合跑八项通过，日历管理场景随惰性列表改为实际滚动核对账单并返回页首，再单独运行通过。覆盖 OCR、加密恢复、拆分报销、快记、退款、回收站、管理、图表预算和旧库迁移。
- Debug APK 240,108,605 字节，验收路径 `.phase10/app-debug.apk`，SHA-256 `16f97e96b6c0a551ecec8f946fc8ac3488bae35deedb9afe50e179671a1b4b66`。独立性能包位于 `.phase10/optimized-profile.apk`。
- 真机使用合成库验证了账单、统计、资产、我的、快记及账单详情，截图位于 `.phase10/screens/`。Android 左缘返回实际显示底下的账单页并完成返回，手势中途画面见 `predictive-back.png`。
- 初次隔离构建的包名配置被 Gradle 覆盖，首次安装占用了常规开发包位。合成种子仅在核验独立目录后写入，误安装期间未执行种子写入。随后覆盖恢复阶段 09 APK。后续 Profile 构建在安装前通过 APK 元数据核验独立包名。真机开发应用沙箱全程保留。
- 普通 Debug APK 已覆盖安装并启动，原亮屏设置已恢复。真机结果仅覆盖 90 Hz。60 Hz、120 Hz、完整回归压力矩阵和发布 APK 留待后续验收。外观偏好当前在会话内生效，跨进程持久化列入发布验收。

## 阶段 11 发布候选

2026-12-02，Flutter 3.50.1、Windows 开发机。候选包沿用开发标识 `记账（开发版）`、`dev.localfinance.accounting`、版本 0.1.0+1、minSdk 24、targetSdk 36。

| 命令及场景 | 实际结果 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed .` 和 `flutter analyze --no-pub` | 通过。零格式改动，静态分析无问题。 |
| `flutter test --no-pub --reporter expanded` | 87/87，含偏好存储失败回退、默认入账账户与存量记账回归。 |
| `android/gradlew.bat :app:testDebugUnitTest --rerun` | Kotlin 5/5。Gradle 提示现有用法在 Gradle 10 将不兼容。 |
| `flutter test --no-uninstall --no-enable-impeller integration_test/release_suite.dart -d emulator-5554 --reporter expanded` | Android 15 模拟器 320×640、mdpi、4 KiB 页，9/9。含中文 OCR、加密恢复、拆分报销、日小计、退款及回收站、账户与分类管理、预算下钻和迁移。前两轮的小屏问题在调整快记可用高度、固定详情返回及修正滚动交互后重跑通过。 |
| `git diff --check` 和 `git diff --cached --check` | 通过。 |

Debug 备份测试会产生 Drift 多实例提示。相关实例使用不同的临时数据库文件，测试核对了恢复失败时的原账和恢复后的完整性。Redmi K20 Pro 本阶段未复验，按用户要求先完成主机和构建验收。16 KiB 模拟器尚未取得 ADB 授权，实际运行待测。

### 十万条合成账单

`flutter test --no-pub --reporter expanded tool/release_stress_test.dart` 通过。种库及初次完整性检查 3,576 ms；500 页各 200 条的全量有序遍历 750 ms。搜索最旧校验样本、删除再恢复、重算余额及收支均通过。加密归档生成用时 10,113 ms、101,886,089 字节，坏口令未替换当前账本，恢复到第二独立数据库用时 15,929 ms。恢复保留安全快照，核对了收支、余额、记录数与外键。用时来自 Windows 单次运行。真机 Profile 数据见阶段 10。

### 设置回归

Android 15 模拟器以 `--dart-define=ACCOUNTING_SETTINGS_SANDBOX=true` 运行 `integration_test/settings_android_test.dart`。确认包名为 `dev.localfinance.accounting.settingsqa` 后才写入偏好。第一次测试写入深色主题、关闭玻璃和触感、主题色、减少动态效果、语言和默认入账账户，并核对关于页和原生 OCR 许可证。强制停止该测试包后执行独立测试入口，读取 Android 本机偏好并核对，最后重置测试偏好。两次各 1/1。实际运行截图位于 `.phase11/screens/about.png`。

### APK 和打包审查

两种构建执行 `flutter build apk --release --target-platform android-arm,android-arm64,android-x64` 和对应的 `--debug` 命令。

| 产物 | 字节 | SHA-256 |
| --- | ---: | --- |
| `.phase11/app-release-unsigned.apk` | 88,301,936 | `65728dcbf43391c76a65ef94d29e809b0b4bcdd6d866c39b9d74b8176101e74e` |
| `.phase11/app-debug.apk` | 214,109,529 | `0367cba71dee6f437af66855ccd12e1915bbee647c44494ace47b576c0aea2ad` |

Release 通过三个 ABI、`zipalign -c -P 16 4`、64 位 ELF 的 16 KiB 装载段、Flutter 和原生许可证、两种 OCR 语言模型及无调试标志与调试集成插件检查。`apksigner verify --verbose` 按预期报告缺少签名。清单关闭 Android 系统备份和明文网络，不申请共享文件读写权限。网络状态、通知、启动调度和生物识别权限与对应功能相符。锁定依赖图源文件审查覆盖 66 个解析条目，含 Flutter SDK 关联项。

常规 Debug APK 已使用默认 Impeller 在 Android 15 模拟器覆盖安装并启动。通过系统无障碍树确认首页及快记实际可达，截图位于 `.phase11/screens/home-320.png` 与 `.phase11/screens/quick-entry-320.png`。签名和分发许可待用户后续确认，Release 运行和从候选向正式包的迁移待签名包验证。

## 发布前产品体验审计

2026-12-02。使用 Flutter 3.50.1、Windows、Android 15 API 35 4 KiB 模拟器，竖屏 320×640、mdpi。Android 操作通过隔离的 `dev.localfinance.accounting.settingsqa` 及独立 SQLite 测试库执行。实体 Redmi 在初查时连接，回归时已从 ADB 断开。

| 命令或场景 | 结果 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed lib test integration_test tool`、`flutter analyze --no-pub`、`git diff --check` | 格式和分析通过，无静态分析问题。 |
| `flutter test --no-pub --reporter expanded` | 100/100。新增分类层级迁移、跨账本筛选合计及拆分下钻、周期引用修复、隐私和本地清空、旧备份附件同步、窄底栏及预测性返回回归。 |
| `android/gradlew.bat :app:testDebugUnitTest --rerun` | JBR 21，5/5。Gradle 仍报告未来 Gradle 10 兼容性提示。 |
| `flutter test --no-pub --no-uninstall --no-enable-impeller --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true integration_test/release_suite.dart -d emulator-5554 --reporter expanded` | 基线 9/9，审计版断网回归 10/10，最后一批布局修复后重跑 10/10。新增空账本下四个主导航及「我的」各组页面的实际到达和返回。覆盖中文 OCR 复核、加密恢复、拆分报销、退款回收站、历史补记、统计预算和旧库。断网批次在 Wi-Fi 和移动数据关闭时运行，随后恢复原设置。 |
| `flutter test --no-pub --reporter expanded tool/release_stress_test.dart` | 1/1，100,000 笔合成账单的 500 页、搜索、余额和汇总、删除恢复、加密归档、坏口令原账保护及第二库迁移。建库及检查 4,348 ms，全量分页 1,087 ms，备份 14,852 ms，第二库恢复 26,006 ms。Windows 单次记录。 |
| 普通启动和进程重开 | 实际系统键盘打开即聚焦。两笔连续操作后月支出为 ¥3.00；Home 进入后台后强制结束进程并重新启动，原合计与未提交的 7 元草稿均保留。使用独立测试包和合成记录。 |
| 系统字号和横屏 | 默认 Android 渲染设置下切换为 1.65 倍字号。320×640 下四个底栏项均可点击，640×320 横屏可在打开快记后输入首位，向下滚动可达保存。复测进程未出现 `RenderFlex overflowed`，旋转和字体恢复原设置。 |
| 系统外观和返回 | 普通启动验证系统深色、系统取色开关及 Android `KEYCODE_BACK` 从外观回到我的。预测性返回进度、取消及提交由 Widget 测试验证，模拟器注入边缘滑动未触发返回。 |

### 本地产物

| `build/product-audit/` 下的文件 | 字节 | SHA-256 |
| --- | ---: | --- |
| `app-debug.apk` | 198,495,899 | `886578a8c9d0d6f8276a5199328ac1c2995fe353d45f1c8d84f731c72d28ae5e` |
| `app-release-unsigned.apk` | 88,301,936 | `45bd42a8e2317ba7fd569c63b37b777485dc73be7852c6b2ba74e40110492d9c` |

使用 `flutter build apk --debug --no-pub --target-platform android-arm,android-arm64,android-x64` 和对应的有 Pub Release 构建。Release 核对三个 ABI、API 24/36、`zipalign -c -P 16 4`、64 位 ELF 装载段、原生及 Dart 许可证、OCR 模型、调试插件排除和无签名结果。

`build/product-audit/screens/` 保存小屏前后、我的、深色快记、草稿重新打开、大字竖屏及大字横屏截图。原始运行记录在同目录上一级。图片使用合成账本。

Debug 备份集成仍有 Drift 多实例提示，涉及独立数据库文件，备份恢复事务和原账检查通过。WebDAV 使用回环 HTTPS 测试账号及两个隔离数据库。未联系真实云账号。签名和分发待确认，未签名 APK、实体设备帧率及 16 KiB 设备运行范围详见 [产品体验审计](PRODUCT_AUDIT.md)。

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

## 全场景动效升级

2026-12-02，基线为 69d88df。范围、实现和合理即时更新见 [动效覆盖矩阵](MOTION_AUDIT.md)。APK 和合成测试证据存放在本机忽略目录 build/motion-qa/。

### 格式、分析和主机回归

| 命令 | 结果 |
| --- | --- |
| dart format --output=none --set-exit-if-changed lib test integration_test | 163 个 Dart 文件，无变更。 |
| flutter analyze --no-pub | 通过。 |
| flutter test --no-pub --reporter github | 107/107。新增覆盖紧凑底栏拖放与取消、面板跟手与取消、连续列表增删和金额遮蔽、图表拖拽取消、拆分中途增删和附件共享放大/取消及确认删除。 |
| android/gradlew.bat -p android :app:testDebugUnitTest | 5/5 Kotlin 测试。 |
| git diff --check | 通过。 |

### Android 运行

- Android 15 / API 35，320×640、mdpi 模拟器。迭代首轮发现切换减弱动效时快记调用上下文失效，以及退场内容被强制压到当前高度造成溢出。两处修复后，系统 0.5× 比例跑通 11 项场景。恢复系统比例至 1× 后，用最终代码重跑 11/11。
- 设备命令为 flutter test --no-pub --no-uninstall --no-enable-impeller --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true integration_test/release_suite.dart -d emulator-5554 --reporter expanded。加 MOTION_EXPECTED_SCALE 检查原生 Android 比例实际进入 Flutter，加 MOTION_SCREENSHOTS、REVIEW_SCREENSHOTS、INSIGHT_SCREENSHOTS 和 PRODUCT_AUDIT_SCREENSHOTS 保存合成截图。
- Redmi K20 Pro 的动效专项 1/1。运行 flutter test --no-pub --no-uninstall --no-enable-impeller --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true --dart-define=MOTION_EXPECTED_SCALE=1.0 integration_test/motion_android_test.dart -d <设备ID> --reporter expanded。核对常规宽度 Prism 底栏、拖动取消、快速输入及减弱动效，隔离安装和临时 SQLite 保留普通开发包的沙箱。
- 隔离 SQLite 用例覆盖 OCR、备份恢复、模板、周期规则、拆分报销、历史日期与突然切换减弱动效、草稿、退款、删除、撤销、账户、分类、标签、日历与批量、报表下钻、预算和数据库迁移。新增用例核对底栏拖动取消、面板拖动取消保留金额及连续数字输入。Android 触点通过测试绑定注入。主机回归通过系统手势通道模拟预测性返回的进度、取消和提交。
- 普通 Debug APK 在模拟器覆盖安装，ADB 返回 Status ok。已确认主 Activity 和 Impeller OpenGLES 启动。单次冷启动的 ADB TotalTime 为 9545 ms，记录于 build/motion-qa/debug-launch.txt。
- 截图路径为 build/motion-qa/screens/，含快记、日历、趋势图、环图、预算超支、深色主题、主要设置入口与 Profile 账本。覆核时发现底层页面位移露出边缘底色，已用主题背景填充壳层，并在覆盖期间暂停下层玻璃采样。

### 构建产物

| 命令 | 产物 | SHA-256 |
| --- | --- | --- |
| flutter build apk --debug --no-pub | build/motion-qa/app-debug.apk，198,569,283 字节 | 554a437865d620d00c8848fb4af850238b29d4eda23e0f94fca6d8807ad538ad |
| flutter build apk --profile --target-platform android-x64 --target tool/performance_main.dart --no-pub | build/motion-qa/motion-profile.apk，70,193,196 字节 | 7f12a358ac82fddb2cfa2ddccd19b45bc3132aa65a0c4ef17445897c3efb4352 |
| flutter build apk --profile --target-platform android-arm64 --target tool/performance_main.dart --no-pub | build/motion-qa/redmi-profile.apk，61,007,560 字节 | 0bbca05f24a9146243794334bfd3605cba9ecdb20a0c10777b85e7db143677df |

### Profile 测量

- Android 15 x86_64 模拟器、60 Hz、Impeller OpenGLES。在独立 benchmark 沙箱中由现有性能入口写入十万条合成账单。滚动流水、快速切换 Tab、拖动底栏、拉起快记、连续点按并返回。使用 Flutter FrameTiming 收集构建和光栅时长。
- 默认玻璃模式，静止六秒采得 0 个新增帧。交互共 201 帧，构建 P95 4.53 ms、光栅 P95 27.41 ms，84 帧的构建或光栅用时超过 16.67 ms。原始样本为 build/motion-qa/profile-idle.json、profile-active.json。
- 同一模拟器切换实体材质后，静止六秒仍为 0 帧。交互 252 帧，构建 P95 4.86 ms，光栅 P95 27.09 ms，105 帧超过 16.67 ms。样本为 build/motion-qa/profile-solid-idle.json、profile-solid-active.json。测后恢复自动材质。
- Redmi K20 Pro 重连后，Android 14 / API 34、1080×2340、90 Hz、Impeller OpenGLES。使用独立合成账本复跑同类操作，并以真实设备触点注入从屏幕边缘返回。空闲采得 0 帧。交互共 365 帧，构建 P95 4.52 ms，光栅 P95 11.29 ms，35 帧超过 11.11 ms 预算。原始样本为 build/motion-qa/profile-redmi-idle.json、profile-redmi-active.json。已核对快记金额和返回后的界面截图。单次 Profile 冷启动的 ADB TotalTime 为 996 ms。
- 120 Hz、低端 GPU、触感强度、多设备稳态内存及功耗待实测。预测性返回取消使用 Flutter 平台手势通道回归。

## 产品级整改复验

2026-12-02，基线 `712e11b`。界面与账务验证使用隔离应用包、临时 SQLite 和明确标记的合成数据。执行 Android 集成测试一律带 `--no-uninstall`。

| 检查 | 运行证据 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed lib test integration_test`、`flutter analyze --no-pub`、`git diff --check` | 格式化检查、静态分析及 Git 差异检查全部通过。 |
| `flutter test --no-pub --reporter expanded test tool/release_stress_test.dart` | 十万条合成账单，核对 500 页分页、收支、余额、删除恢复、坏口令保护及加密迁移。Windows 并行任务下建库及检查 7,845 ms，全量分页 2,174 ms，备份 25,260 ms，第二库恢复 34,935 ms。 |
| `flutter test --no-pub --no-uninstall --no-enable-impeller --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true integration_test/release_suite.dart -d emulator-5554 --reporter expanded` | Android 15 / API 35，320×640 mdpi。覆盖加密恢复、中文离线 OCR、回收站、连续记账、报销、账户还款、标签、既有库迁移、我的页逐组导航、暗色及快速拖拽取消。11 项合跑时 10 项通过。统计场景原先仍按旧入口查找年度报告，更新为从周期选择进入后单项通过。合计 11 个场景均有通过证据。 |
| `flutter build apk --debug --no-pub --target-platform android-arm,android-arm64,android-x64` | `build/product-qa/app-debug.apk`，开发包名 `dev.localfinance.accounting`，198,593,111 字节。SHA-256 `1276ab83174a893dbb62189c5221761fe38229ddcc37b1627bdd239304b8d8c6`。 |

### 单项回归

- `flutter test --no-pub --reporter expanded` 通过 113/113。新断言覆盖同期区间、分类分摊和退款汇总、余额方向、预算删除重算及过期修订号。
- `flutter test --no-pub --no-uninstall --no-enable-impeller --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true --dart-define=INSIGHT_SCREENSHOTS=true integration_test/insights_android_test.dart -d emulator-5554 --reporter expanded` 通过 1/1。实际操作覆盖选中分类下钻、返回、切换年度、预算联动、删除确认及账单保留。
- `android/gradlew.bat -p android :app:testDebugUnitTest --rerun --offline` 通过 5/5。普通 Debug APK 确认为三 ABI，`zipalign -c -P 16 4` 返回 0。

- Redmi K20 Pro 实体机运行 `flutter test --no-pub --no-uninstall --no-enable-impeller --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true --dart-define=MOTION_SCREENSHOTS=true integration_test/motion_android_test.dart -d <设备ID> --reporter expanded`，1/1。验证拖动取消、连续输入、深色和减弱动效。

Android 模拟器实录保存在忽略目录 `build/product-qa/screens/`。系统手势的 Widget 测试可模拟取消和提交，模拟器渲染数据按实测单列。测试结果与人工视觉验收分别记录。

### Profile 运行与视觉核对

- `flutter build apk --profile --no-pub --target-platform android-arm64,android-x64 --target tool/performance_main.dart` 生成 `build/product-qa/product-profile.apk`，93,075,231 字节，SHA-256 `8dd2e75959ac7c2632fea05fc0a74749c9d67962f4044d901c77b56f6032c3af`。Profile 专用包核对为 `dev.localfinance.accounting.benchmark`。使用现有 Flutter 镜像环境构建两个 APK。
- Redmi K20 Pro，Android 14 / API 34，1080×2340，90 Hz，Impeller OpenGLES。十万笔合成账本，静止六秒记录 0 帧。滚动、连续切页、拖放切换、输入和系统边缘返回共 359 帧，构建 P95 4.75 ms、光栅 P95 11.46 ms。31 帧的构建或光栅超出 11.11 ms 帧预算。边缘返回由系统触点提交，已核对返回资产页的截图。该次 Profile 冷启动的 ADB TotalTime 为 957 ms。
- Android 15 模拟器，60 Hz，Impeller OpenGLES。自动玻璃交互样本 69 帧，构建 P95 11.42 ms、光栅 P95 182.46 ms，超预算 60 帧。实体材质样本 149 帧，构建 P95 3.46 ms、光栅 P95 49.27 ms，超预算 139 帧。静止自动模式 0 帧，实体模式 1 帧。两次独立注入是单次样本，仍有明显卡顿。模拟器用系统返回键退场，预测性提交另在真机验证。
- 已查看模拟器账单、统计、资产、我的、暗色快记及预算截图，也核对了真机十万条流水、负净资产、快记和系统边缘返回画面。可复核截图合集为 `build/product-qa/screens/product-review.png` 和 `build/product-qa/screens/redmi-review.png`。原始帧时序为同目录上一级的 `profile-*-active.json` 和 `profile-*-idle.json`。

### 尚待外场验证

- 人工视觉验收、TalkBack 完整流程、更多屏幕和系统版本、实际 120 Hz、低端 GPU、稳态内存及功耗。
- 真实 WebDAV 账户、真实支付通知、多厂商后台提醒、强生物识别成功路径及不同启动器的组件表现。
- 产品缺口与协议决策见 [整改矩阵](PRODUCT_AUDIT.md#发布前还需决策或验收)。

## 视觉参考复验

2026-12-02，基线 `7e84ccb`。底栏历史来源为其父提交 `712e11b`。`git diff 712e11b --exit-code -- lib/design_system/glass/ledger_dock.dart lib/app/router/ledger_shell.dart` 返回 0；基础高度与历史的 58 dp 一致。应用和账务流程使用独立的合成数据沙箱。

| 检查 | 结果 |
| --- | --- |
| `flutter analyze --no-pub`、`dart format --output=none --set-exit-if-changed lib test integration_test`、`git diff --check` | 静态、格式与差异检查通过。 |
| `flutter test --no-pub --reporter expanded` | 114/114。新增双倍字号下极端外币金额的尺寸、文本语义、符号与小数同一行回归。已有图表点选/取消、宽窄底栏拖动、系统动效设置、账务与同步测试通过。 |
| `flutter test --no-pub --no-uninstall --no-enable-impeller --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true integration_test/release_suite.dart -d emulator-5554 --reporter expanded` | Android 15 / API 35，320×640 mdpi，连续两轮 11/11，包含两轮截图和对照。第二轮将概览卡片压低，日期控件按整行缩放，保留实际统计轴与选点。 |
| 同样的隔离设置运行 `integration_test/product_audit_android_test.dart`，启用 `PRODUCT_AUDIT_SCREENSHOTS=true` | 同一模拟器临时设为 390×844，系统字体 1.65 倍，1/1。截图含我的下 14 个二级入口、深色外观和快记面板。测试完恢复分辨率和原字体倍率。 |
| `flutter build apk --debug --no-pub --target-platform android-arm,android-arm64,android-x64` | 主入口 APK `build/design-qa/app-debug.apk`，210,907,975 字节，三 ABI，`zipalign -c -P 16 4` 返回 0。SHA-256 `4d149b88a15df3271b2ba423eb8371b10b54bc94ffcc06bb12647759436acdcc`。 |

已逐图查看设备渲染。对照图 `build/design-qa/screens/before-after.png` 使用上一轮和本轮的模拟器截图。`standard-gallery.png` 包含四主页面、账单详情、预算及深色快记，`scaled-gallery.png` 包含放大字号下的二级页面。预算、报销和图表以真实合成账本数据运行，示意中的头像、会员标识、金额及状态未写入业务界面。

打包校验 Inter 字库有 `tnum`、100–900 可变字重，Noto Sans SC 含 30,890 字符映射与同范围字重。两套字体携带 OFL 1.1 文件，分别可在应用许可证视图浏览。字体 SHA-256 分别为 `29160a80ff49ddcab2c97711247e08b1fab27a484a329ce8b813d820dc559031` 和 `a3041811a78c361b1de50f953c805e0244951c21c5bd412f7232ef0d899af0da`。

### 真机视觉与 Profile

- `flutter build apk --profile --no-pub --target-platform android-arm64,android-x64 --target tool/performance_main.dart` 生成 `build/design-qa/product-profile.apk`，128,766,673 字节，SHA-256 `7981e5a240234e8c7176c0c36559fe29e6b41771c0b2a7251ffa2bc7eab5112b`。包名核对为独立的 `dev.localfinance.accounting.benchmark`，渲染器为 Impeller OpenGLES。
- Redmi K20 Pro / Android 14，1080×2340，90 Hz，用十万笔合成数据检查原版 Prism 透镜、拖动切页、快速录入、边缘返回及大负数。静止六秒记录 0 帧；交互 398 帧，构建 P95 6.01 ms、光栅 P95 12.00 ms，48 帧超 11.11 ms 帧预算。边缘返回由设备触点提交。一次冷启动的 ADB TotalTime 为 1,102 ms。
- 同一 Profile APK 在 Android 15 模拟器的 60 Hz 采样记录 142 帧，构建 P95 9.65 ms、光栅 P95 47.65 ms，有 116 帧超 16.67 ms。静止六秒记录 0 帧。模拟器操作回退使用系统返回键。原始帧时序在 `build/design-qa/profile-*-active.json`。
- 已查看 `redmi-gallery.png` 中的首页、拖动后资产、快记与边缘返回后的资产。用独立 benchmark 包启用并恢复“跟随系统配色”，截图 `redmi-color-check.png` 核对了原生设备上的开关状态。不同壁纸配色搭配另需逐设备核验。
- 人工逐图验收、TalkBack 的完整流程、120 Hz、多厂商和低端 GPU 的实际体验仍待复验。帧时序已记录超预算结果。


## 录屏专项 UI 与动效复验

2026-12-03，基线 `a13444a`。Flutter 3.50.1，Android 15 / API 35，360×780 mdpi，系统侧边手势导航。Android 账务回归使用隔离测试包、临时 SQLite 和合成账单。APK 与截图留在被 Git 忽略的 `build/motion-review/`。附件录屏未入库。

| 检查 | 证据 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed lib test integration_test`、`flutter analyze --no-pub`、`git diff --check` | 格式、静态分析和差异检查通过。 |
| `flutter test --no-pub --reporter expanded` | 主机测试 114/114。核对左右边缘、取消和取消回弹中重新接管、提交首帧坐标、附件容器与缩放，以及现有账务和同步单元测试。 |
| `git diff a13444a --exit-code -- lib/design_system/glass/ledger_dock.dart` | 返回 0。Prism 材质、底栏尺寸、选中胶囊和内部手势源码一致，页面覆盖与键盘避让由导航宿主管理。 |

Android 集成命令如下。四项截图开关使用 Flutter 设备渲染，手势通道回归与 Android 原生手势取样分别记录。

```powershell
flutter test --no-pub --no-uninstall --no-enable-impeller `
  --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true `
  --dart-define=MOTION_SCREENSHOTS=true --dart-define=INSIGHT_SCREENSHOTS=true `
  --dart-define=PRODUCT_AUDIT_SCREENSHOTS=true --dart-define=REVIEW_SCREENSHOTS=true `
  integration_test/release_suite.dart -d emulator-5554 --reporter expanded
```


Android 集成套件最终整轮通过 11/11。覆盖中文离线 OCR、加密恢复、迁移、账户与流水、统计下钻、预算、连续记账、备注输入、退款、报销、撤销与回收站。在「我的」逐项进入并返回 14 个二级入口，包含 WebDAV 配置页。对账单详情获取打开中、预测性返回中、确认返回、深色及减弱动效截图。源码覆盖范围见 [动效矩阵](MOTION_AUDIT.md#录屏专项整改--2026-12-03)。

已查看 `screens/motion-gallery.png` 和 `screens/secondary-gallery.png`。首轮样张发现展开中段存在空白，改为让内容在同一个裁切矩形内跟随缩放和平移，随后重跑整轮截图。集成测试另外发现 360×780 视口键盘打开导致备注控件换父级，结果由编辑页接收后复测通过，断言覆盖界面与 SQLite 两端。恢复测试显示原有 Drift 调试提示，整轮断言通过。

`flutter build apk --debug --no-pub --target-platform android-arm,android-arm64,android-x64` 生成 `build/motion-review/app-debug.apk`，核对包名 `dev.localfinance.accounting`、三种 ABI 及 `zipalign -c -P 16 4`。SHA-256 `b16bd3b09db4fe169b9670b3a420f6d9427c9eafcdabca1e832e7e609a5003b6`。


### 原生手势与 Profile

`flutter build apk --profile --no-pub --target-platform android-x64 --target tool/performance_main.dart` 生成 `product-profile.apk`，包名 `dev.localfinance.accounting.benchmark`，SHA-256 `c1a610d7f8f6bfa2665d9525d522da48b40d574bb51b1051d3acef80291cbbcf`。独立包验证十万笔合成账单。

通过 Android 触屏事件从左缘拖入、停留并取消，再从右缘拖入、停留并放开。系统两侧返回箭头和裁切中的详情出现在设备截图。取消前后 PNG 哈希一致，提交回到流水。已查看 `screens/native-back-gallery.png`。连续接管和提交首帧位置另由 Flutter 手势通道测试核对。

Android 15 模拟器使用 Impeller OpenGLES，60 Hz。静止六秒录得 0 帧。详情打开、左侧取消与右侧提交共 135 帧，构建 P95 3.10 ms，光栅 P95 16.68 ms，8 帧超过 16.67 ms 帧预算。原始样本为 `profile-emulator-idle.json` 和 `profile-emulator-active.json`。本轮尚待实体机、厂商手势、完整 TalkBack、真实高刷新率、低端 GPU、多壁纸系统取色及真实云账户复验。


### 放大字号

将同一设备临时设为 390×844、系统字号 1.65 倍，以相同隔离参数单独运行 `integration_test/product_audit_android_test.dart`，通过 1/1。重新进入「我的」下的 14 个二级入口，检查长标题换行、深色外观和深色快记。已查看 `screens/scaled/large-font-gallery.png`，测试后恢复原有模拟器显示设定。

## UI 与动效专项重构

2026-12-03，基线 `3509a93`。Flutter 3.50.1，Android 15 / API 35，360×780 mdpi、60 Hz、左右侧边手势导航。原生录屏和 Profile 使用独立 `dev.localfinance.accounting.benchmark` 包和十万笔合成账单。集成测试使用 `dev.localfinance.accounting.settingsqa` 与临时 SQLite，设备测试均传入 `--no-uninstall`。

### 录屏和关键帧

- `build/ui-motion/predictive-and-dock.mp4` 是 Android `screenrecord` 采集的 33.86 秒录屏。逐帧检查了 1.12–1.42 秒账单行展开、两侧手势停留和取消、右侧提交、25.07–25.34 秒普通返回、Tab 切换、快记与备注输入法。关键帧见同目录的 `keyframes.png` 和 `transition-sequence.png`。
- 第一轮录屏中发现容器裁切了详情正文，金额与时间在手势中段交叠。改为保留正文最终布局，在共享元素接近落位时独立淡入。复拍的左右中段仅绘制图标、分类和金额，详情正文落位后位置稳定。对比取消前后的 360×724 应用区域，左右两组截图像素均一致。
- Profile 使用 Impeller OpenGLES。静止六秒录得 0 帧，展开、左侧取消和右侧提交共 139 帧，构建 P95 5.55 ms，光栅 P95 14.95 ms，1 帧超过 16.67 ms。帧时序留在 `profile-emulator-idle.json` 与 `profile-emulator-active.json`。
- 实体材质对照共 114 帧，构建 P95 8.88 ms、光栅 P95 32.93 ms，26 帧超预算。对照静止段也出现 5 个超预算帧，两个样本不足以分离玻璃自身开销。对应原始时序为 `profile-emulator-solid-*.json`。

### 代码检查与产物

- `dart format --output=none --set-exit-if-changed lib test integration_test`、`flutter analyze --no-pub` 与 `git diff --check` 通过。主机 `flutter test --no-pub --reporter expanded` 通过 114 项。附件测试检查预览内容在展开中和落位后的布局尺寸一致，并覆盖缩放与关闭。
- `git diff a13444a --exit-code -- lib/design_system/glass/ledger_dock.dart` 返回 0。原 58 dp 结构、玻璃参数和内部交互源码一致。
- `flutter build apk --debug --no-pub --target-platform android-arm,android-arm64,android-x64` 产物为 `build/ui-motion/app-debug.apk`。应用 ID 为 `dev.localfinance.accounting`，通过 `zipalign -c -P 16 4`。SHA-256 为 `d43666d02b81f60acc7f57d5e01a7e343d45fbd03476b83442584a0268cab4fe`。
- `flutter build apk --profile --no-pub --target-platform android-x64 -t tool/performance_main.dart` 生成 `build/ui-motion/product-profile.apk`，SHA-256 为 `75a0c947bdb217712a4555cb41a07220083f8c7e97ff881b46f00e238948304`。

### Android 回归

- `flutter test --no-pub --no-uninstall --no-enable-impeller --dds-port 48177 --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true integration_test/release_suite.dart -d emulator-5554 --reporter expanded` 通过 11/11。采集截图时同时启用了 `MOTION_SCREENSHOTS`、`INSIGHT_SCREENSHOTS`、`PRODUCT_AUDIT_SCREENSHOTS` 和 `REVIEW_SCREENSHOTS`。最初运行遇到 DDS 启动失败，关闭 DDS 后黄金图的监听通道不可用，正式结果来自 DDS 正常工作的整轮复测。
- 回归包含 Tab 拖动取消与提交、连续记账、备注键盘、编辑退款、删除恢复、报销拆分、模板、流水与统计下钻、14 个个人页入口，以及合成附件打开与返回。专项测试预读合成账单后核对共享路径，另由原生录屏验证正常点按和系统手势路径。
- 临时启用 320×640 mdpi 与系统字号 1.65 倍，单独运行 `integration_test/product_audit_android_test.dart`，通过 1/1。已查看 `screens/large-profile.png`、`screens/large-quick-entry-dark.png`、`screens/qa-dark-reduced.png` 和 `screens/qa-attachment-viewer.png`。恢复显示尺寸 360×780 和字号 1.0。
- 整套设备回归和常规字号录屏完成后，针对小屏实拍发现的编辑和退款按钮高度差做了等高调整。调整后主机 114 项通过，重新构建 Profile 并复拍 320×640、1.65 倍的深色详情。系统配色开关、底栏和顶部入口实际换色见 `screens/profile-emulator-system-accent.png` 和 `screens/profile-emulator-ledger-system-accent.png`。恢复了测试包的系统主题、自动玻璃和默认配色。
- 最终 Debug APK 覆盖安装后，首次 `adb shell am start -W` 等待超时，随后确认进程在前台、首页已渲染，再次发出启动指令返回 `Status: ok`。首页截图为 `screens/debug-delivery.png`。本轮待验证实体机、厂商手势、不同实际刷新率及玻璃功耗。

## 快记界面与动效专项

2026-12-03，基线 `952cd8a`，Flutter 3.50.1。Android 15 / API 35 模拟器使用 320×640 和 390×844 mdpi、60 Hz、左右边缘手势导航。测试包 `dev.localfinance.accounting.settingsqa` 使用临时 SQLite，Profile 包 `dev.localfinance.accounting.benchmark` 使用独立私有目录。录屏中的账务均为合成测试数据。

| 检查 | 结果 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed lib test integration_test`、`flutter analyze --no-pub` 和 `git diff --check` | 通过。底栏组件和导航宿主相对基线的 diff 为空。 |
| `flutter test --no-pub --reporter expanded` | 115 项通过。新增覆盖 28 个额外分类、三级路径、快速切换时的标题及键盘坐标、跨币种交换往返。已有精确金额、重复提交、事务失败与幂等重试继续通过。 |
| `flutter test --no-pub --no-uninstall --no-enable-impeller --dds-port 48177 --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true integration_test/release_suite.dart -d emulator-5574 --reporter expanded` | 11 项通过。包括收支转账、账户选择与交换、编辑和退款、草稿、连续记账、拆分和模板、报销、识图复核、统计及账单详情。快记手势从平台返回通道实测中段和取消。 |
| 同样参数单独运行 `integration_test/product_audit_android_test.dart`，启用 `PRODUCT_AUDIT_SCREENSHOTS` | 最终 320×640、1.65 倍系统字号，深色和相关入口 1 项通过。 |
| `flutter build apk --debug --no-pub --target-platform android-arm,android-arm64,android-x64` 及 `zipalign -c -P 16 4` | 普通入口 Debug APK 已生成，位于 `build/quick-entry-qa/app-debug.apk`。模拟器覆盖安装成功，`am start -W` 返回 `Status: ok`。 |
| `flutter build apk --profile --no-pub --target-platform android-x64 -t tool/performance_main.dart` | 独立 Profile APK 位于 `build/quick-entry-qa/quick-entry-profile.apk`。 |

- 原录屏用于定位类型栏随分类滚动、子类撑开后续行、交易控件分散及转账留白。对照实拍调整了小屏分类行、交易信息、下方按钮的内边距和横向滚动条的安全区计算。
- 390×844 的 `quick-entry-reviewed.mp4` 记录实际打开、分类切换、金额表达式、账户交换、原生键盘、保存并继续、把手回弹与边缘返回。逐帧核对 `opening-keyframes.jpg`、`return-keyframes.jpg`，并查看隔离用例截取的 `motion-drawer-drag-mid.png`、`motion-drawer-predictive-mid.png` 与 `motion-drawer-cancelled.png`。最终大字深色快记为 `large-font-dark.png`。
- 390×844、Impeller OpenGLES 的 Profile 互动样本共 181 帧，构建 P95 3.19 ms，光栅 P95 17.22 ms。14 帧中至少一个耗时阶段超过 16.67 ms，静止六秒样本为 0 帧。样本在最后的大字尺寸修正前采集。最终采集复跑时模拟器断连，保留已验证的 `profile-active.json` 和 `profile-idle.json`。
- Debug SHA-256 为 `4817d60b292f73d6a68e15a10e76e8662a49a58ff23b9aeeaedecd0071b4cbec`。Profile SHA-256 为 `9514d83e844dd7d17238dfd0f0388510f90d60e4453cc07c0320affd0a3d38cc`。
- Redmi K20 Pro 实体机处于锁屏，隔离测试包安装后未建立测试连接。本轮设备证据来自模拟器，实际系统壁纸配色、90/120 Hz、不同低端 GPU 和功耗仍待验证。

## 首页卡片弹性交互

2026-12-03，基线 `0985b25`。参考为本次所附 KernelSU 录屏，1080×2374，6.03 秒、374 帧。按视频实际时间戳逐帧读取卡片前景范围、直边斜率和无内容区域的底色。关键帧和量测表留在本地 `build/elastic-card/reference/`。

| 参考观察 | 量测结果 |
| --- | --- |
| 按下和停留 | 静止卡片约 1008×330 px。三次停留时横向包围盒约缩小 6%，中部高度约缩小 5%。底色中位数从 RGB 222/248/227 到 199/223/204，色相基本相同。 |
| 拖动方向与透视 | 1.47 秒和 3.20 秒的横向中心相对初始位置分别移动约 32 px 和 −31 px，前沿接近原位，后沿缩进。上下缘斜率不同，持续取样约 2%–4%。第三次卡片中部向上约 17 px，第二次向下约 17 px。文字、圆角及图标跟随同一表面。 |
| 释放和页面滚动 | 以 1.58 秒开始松弛的横向边缘为例，约 130 ms 首次越过原位，约 175 ms 达到 6 px 越界峰值。随后回落至原边缘。页面上下平移同时改变卡片与相邻内容的位置。 |

录屏没有触点显示，无法从画面直接恢复手指轨迹、精确按下时刻及原实现弹簧系数。实现以量测到的位移、色差、透视和回弹表现为目标。

### 设备录屏和量测

- Android 15 / API 35 模拟器，390×844 mdpi、60 Hz。使用独立 Profile 包 `dev.localfinance.accounting.benchmark` 和本地合成账务。通过 Android 原生触屏事件按下、停留、左右换向、松手、重新接管及取消。录屏 `home-no.mp4`、`home-yes.mp4` 及逐帧几何表在 `build/elastic-card/`。
- 月度概览静止时为 358×145 px，拖动停留时为 337×138 px，分别缩小约 5.9% 和 4.8%。卡片中心显示约 ±12.5 px 的横向位移，浅色主题的底色暗约 10%。直边斜率随方向反转，较陡的一侧约 3.5%–3.7%。浅色录屏约 1.63–1.78 秒见换向，2.14–2.48 秒见放开、重新按下和取消后恢复。深、浅两组恢复后的首页卡片区域与各自静止基线逐像素相同。
- 首轮画面中原有 1 dp 分隔线在倾斜时段断续。启用变换时的双线性采样后使用 ANGLE 模拟器和 Skia 复拍，两种主题的分隔线均连续。
- 同一模拟器上连续交互的整页 Profile 样本中，Impeller OpenGLES 采集 116 帧，构建 P95 1.91 ms、光栅 P95 15.78 ms，4 帧至少一个阶段超过 16.67 ms。Skia 采集 122 帧，构建 P95 1.67 ms、光栅 P95 19.32 ms，35 帧超预算。两组静止 3 秒均无新增帧。原始样本为 `profile-*.json`。Redmi K20 Pro 处于锁屏，实体设备的触感、90/120 Hz 帧时序及功耗待验。

### 构建和检查

- `dart format --output=none --set-exit-if-changed lib test integration_test`、`flutter analyze --no-pub`、`git diff --check` 通过。底栏和导航宿主相对 `0985b25` 的差异为空。
- `flutter test --no-pub --reporter expanded` 通过 119 项。新增用例覆盖按住后双轴跟随、换向、回弹中重新接管、滚动和点击竞争、已有长按、取消、应用失活、嵌套路由覆盖及减弱动效。
- Android 使用 `--no-uninstall --no-enable-impeller --dds-port 48177 --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true --dart-define=MOTION_SCREENSHOTS=true -d emulator-5574 --reporter expanded`。`integration_test/release_suite.dart` 首轮通过前 10 项，最后一项的新增滚动断言受测试夹具影响。将卡片用例移到独立的临时账本，并从列表顶部开始纵滑。`integration_test/motion_android_test.dart` 最终 2/2 通过，包含原有动效回归与新增卡片测试。后者核对首页纵向滚动、预算拖动松手不跳转、正常点按进入预算及减弱动效。每项使用独立的临时 SQLite。
- `flutter build apk --debug --no-pub --target-platform android-arm,android-arm64,android-x64` 生成 `build/elastic-card/app-debug.apk`，应用 ID 为 `dev.localfinance.accounting`，通过 `zipalign -c -P 16 4`。模拟器覆盖安装并冷启动成功。SHA-256 为 `d1e41e24570c790e0c0c43dadc2e882dada9064de0a0ea6b3c60ca404d4f0bf5`。
- `flutter build apk --profile --no-pub --target-platform android-x64 -t tool/performance_main.dart` 生成 `build/elastic-card/home-card-profile.apk`，SHA-256 为 `a26ae1da83324e4f65ac4be6d23edeead30991e7d86a1be4edfb37be91955d72`。

## 设置页面专项整改

2026-12-03，基线 `cbe4c2a`。Flutter 3.50.1。Android 测试使用 `dev.localfinance.accounting.settingsqa`、独立临时 SQLite 及合成凭据。发布给用户的 Debug APK 采用普通开发标识 `dev.localfinance.accounting`。

| 命令或场景 | 结果 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed`（改动 Dart 文件）、`flutter analyze --no-pub`、`git diff --check` | 格式、静态分析及差异检查通过。 |
| `flutter test --no-pub --reporter expanded` | 119 项。连接表单回归覆盖字段映射、校验、密码显示、禁止重复请求、未保存退出取消、生成隐蔽恢复密钥、关闭加密确认、保留同步偏好。已有主机 HTTPS 测试覆盖错口令、加密与明文归档兼容、设备间增量、冲突、断网重试及附件。 |
| `flutter test --no-pub --no-uninstall --no-enable-impeller --dds-port 48177 --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true --dart-define-from-file=<本机临时测试证书定义> integration_test/cloud_settings_android_test.dart -d emulator-5574 --reporter expanded` | Android 15 / API 35，1/1。原生保存与回读、未配置、成功读写探测及探针清理、真实加密上传与恢复、延迟请求时的同步中反馈、认证拒绝、重试、断网和断开。测试证书由 OpenSSL 临时签发给 127.0.0.1。测试进程只信任这张证书并使用隔离回环服务。 |
| `flutter test --no-pub --no-uninstall --no-enable-impeller --dds-port 48177 --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true integration_test/release_suite.dart -d emulator-5574 --reporter expanded` | Android 15 隔离回归 12/12。复跑前修正快捷模板弹窗读取已卸载页面的问题，覆盖设置分组逐项导航，以及备份、目录、快记、周期账单、预算、统计和返回。末次危险按钮样式调整后复跑主机测试和 Debug 构建。 |
| `flutter build apk --debug --no-pub` | 通过。普通 Debug APK 位于 `build/settings-review/app-debug.apk`，SHA-256 为 `0C7A5A5F39E90F807411D5A7A531B85D87C2013008A0503AB7B340E757B62DA3`。通过 `zipalign -c -P 16 4`。 |

原始录屏取帧核对到「我的」滚动内容进入状态栏、未配置的云页只有单一入口、连接弹窗标题随表单滚走及按钮充当开关。Android 15 模拟器以 390×844 mdpi 录制了修改后的云页和连接页。对 `build/settings-review/settings-transition.mp4` 检查进入、键盘弹出和退出、左侧预测性返回中段与取消、右侧返回中段与提交。取帧拼图为 `build/settings-review/settings-keyframes.png`。另外在 320×640 mdpi、字号 1.65 倍、系统深色且动画比例为 0 时检查连接页及系统键盘，见 `small-dark.png`、`small-dark-ime.png`。标题和保存操作在键盘打开后可见。录屏使用空的连接字段。另在 `settings-switch.mp4` 检查加密开关形变、相关字段展开收起、退出确认与取消。在模拟器打开系统取色后，外观控制切换为实际系统强调色，见 `system-accent.png`。

仍待实测真实 WebDAV 服务商、厂商系统配色、实体低性能设备帧时间和多刷新率。后台完整备份工作线程当前没有可供 UI 读取的分段进度，只显示已有的完成记录。

## 核心功能专项修复

2026-12-03，基线 `a201927`。Flutter 3.50.1。Android 集成测试使用独立应用 ID `dev.localfinance.accounting.settingsqa`、临时 SQLite 和 `--no-uninstall`。账单原件、异常报告、图片及期望字段存放在本地，测试输出只记录条数、耗时及各字段是否相符。

| 验证 | 结果 |
| --- | --- |
| `flutter test --no-pub --reporter expanded` | 123 项通过，0 项失败，2 个依赖本机私有文件的用例在普通主机套件中跳过。覆盖按来源编号去重、原 ID 覆盖、二次覆盖无写入、保留两笔、撤销删除、取消回滚、XLSX 拆分/转账/退款往返、同步策略及备份校验。 |
| `android/gradlew.bat :app:testDebugUnitTest` | Kotlin 5 项通过，0 项失败。 |
| 两份私有账单，`test/private_bill_samples_test.dart` | UTF-8 CSV 和 OLE/BIFF8 XLS 各入账 287 条。两份文件分别核对独立工具计算的支出总额、各账户余额、二级分类、重复导入无新增及 SQLite 完整性。 |
| 私有异常报告 | 原报告有 6 条重复及 1 条特殊记录。按报告行号用合成账务重放后，原 ID 保留的覆盖为 6 条，修正后的转账新增 1 条。原始七行账单已不可用，报告没有业务字段。 |
| Windows 合成压力场景 | 10,000 笔入账、同文件复预览和再提交、余额及完整性检查通过。测试体 39 秒，命令总耗时约 45 秒。 |
| 真材 OCR，Android 15 模拟器与 Redmi K20 Pro（Android 14） | 交易详情 1 笔，通知图 2 笔。金额、支出方向、三笔商户、详情时间和账户、跨图疑似重复均核对通过。候选关联了本地图片，确认前账务库为空。两张图在模拟器耗时约 9.80 和 5.24 秒，在真机耗时约 38.15 和 22.61 秒。真机时延仍偏高。 |
| `flutter test --no-pub --no-uninstall --no-enable-impeller --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true --dart-define=ACCOUNTING_PRIVATE_RECEIPTS=true --dart-define-from-file=<本机 TLS 定义> -d emulator-5574 integration_test/core_repair_suite.dart` | 整套 14 项通过、1 项失败。通过项包括原生中文小票、真实截图 OCR、导入界面覆盖与修正、WebDAV 回环、删除撤销和 v1 升级。预测性返回时长测试在该轮未命中转场中间帧断言。 |
| 使用同一模拟器单独复跑 `integration_test/motion_android_test.dart` | 默认动效比例和 0.5× 固定延时采样都曾错过打开账单的过渡帧。改用显式驱动测试帧并观察真实过渡进度后，2 项通过、0 项失败。打开帧仍需处于进场中段，后续预测性返回取消和提交断言保留。 |
| 原生 OCR 对照实验 | 同一 Android 15 模拟器使用无 INTERNET 权限的独立 APK，在飞行模式且关闭 Wi-Fi 和移动数据后运行 ML Kit Chinese 16.0.1。完整独立 APK 47,127,332 字节。两张图处理耗时 8.75 和 2.10 秒，3 个金额均读取，第二笔通知商户未匹配。Windows CPU 使用 RapidOCR 1.2.3 的 PP-OCRv3，耗时 7.86 和 5.77 秒，读出了三笔金额、商户及所核对的详情字段。PaddleOCR 这些结果来自桌面运行。 |
| `dart format --output=none --set-exit-if-changed`、`flutter analyze --no-pub`、`git diff --check` | 改动 Dart 文件的格式检查、静态分析和差异检查通过。 |
| `flutter build apk --debug --no-pub` | 普通开发包 `build/core-repair/app-debug.apk`，应用 ID 为 `dev.localfinance.accounting`，211,170,605 字节。通过 `zipalign -c -P 16 4`。SHA-256 为 `DFE1479EC76393D9CD65F1B0FF51DE538CFEA50296F0B9D0DD792C8226BC61E6`。 |

WebDAV 以回环 TLS 验证读写、探针清理、全量备份和恢复、认证失败及重试，通过主机测试验证移动网络和 VPN 分类下的手动请求、自动仅 Wi-Fi 和默认网络切换。真实坚果云账户、运营商网络及实际 VPN 转发仍待验收。OCR 对照实验覆盖两张指定截图。低质量和长截图、其他支付平台及银行凭证的原始样本矩阵待补。账单文件可迁移可辨识的分录和目录信息，附件、周期规则及报销状态通过完整备份迁移。

## 全局动效统一

2026-12-03，基线 `e06f23d`，Flutter 3.50.1。覆盖审查和各项取舍见 [动效矩阵](MOTION_AUDIT.md#全局动效复审--2026-12-03)。所有采集产物均在本地 `build/global-motion/`。

| 检查 | 结果 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed lib test integration_test`、`flutter analyze --no-pub`、`git diff --check` | 格式、静态分析和差异检查通过。相对基线的 `ledger_dock.dart`、`ledger_glass.dart`、`ledger_shell.dart` 差异为空。 |
| `flutter test --no-pub --reporter expanded` | 123 项通过，2 个本机私有样本用例跳过。预算比例限制与隐私遮蔽、弹性卡竞争、图表拖动取消及账单撤销继续通过。 |
| `flutter test --no-pub --no-uninstall --no-enable-impeller --dds-port 48177 --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true --dart-define=MOTION_SCREENSHOTS=true integration_test/release_suite.dart -d emulator-5574 --reporter expanded` | Android 15，390×844 mdpi，12/12。使用独立 `dev.localfinance.accounting.settingsqa` 包和临时库。早期模拟器断连与重新启动时包服务尚未就绪，待系统启动完成后全套通过。 |
| `flutter build apk --debug --no-pub --target-platform android-arm,android-arm64,android-x64` | 普通开发包 `app-debug.apk`，211,175,105 字节，安装、冷启动与 `zipalign -c -P 16 4` 通过。SHA-256 为 `0EE8827E3220C75A00CCF28DF9E6182360F553AEAB13BC33DDBEC24D22950CDC`。 |
| `flutter build apk --profile --no-pub --target-platform android-x64 -t tool/performance_main.dart` | 独立 `dev.localfinance.accounting.benchmark` 包 `app-profile.apk`，SHA-256 为 `DA1957982AA1F7DB6BF5867AE7F33D519A47B7E3C73B1B489B400C9B51A1098F`。 |

### 影像和交互

- `emulator/global-motion.mp4` 为原生录屏。检查首页、统计、资产的按压、换向和松手回弹。统计与资产的回弹前后概览区域分别逐像素相同。`coverage-keyframes.jpg` 与 `android-shots/` 的额外帧来自隔离测试，含真实合成支出、长按拖动、取消后恢复、预测性返回中段及深色减弱动效。
- 真机录屏为 1080×2340。统计和资产回弹后的概览裁切区与按压前逐像素一致。另核对 `redmi/report-motion.mp4` 的日、周粒度往返，查询切换后图表衔接。`redmi/report-keyframes.jpg` 包含选择浮层、图表转换和落位。
- 模拟器操作回归覆盖预算卡片横拖无误跳、竖滑列表、预算点按、统计和资产连续换向及取消。整套回归同时覆盖快记、编辑、退款、模板、报销、日历与筛选、账本切换、统计下钻、备份与原生 OCR。

### Profile 帧时序

使用现有 `ext.accounting.profile` 收集 Flutter FrameTiming。在五秒静止窗口后，用原生触摸事件执行首页概览、预算、统计和资产的按住、双轴换向、松手、重新接管与取消，并切换 Tab 和划动趋势区。录屏和帧时序分开采集。超预算表示该帧至少一个阶段耗时超过设备帧预算。

| 设备 / 渲染器 | 交互帧 | 构建 P95 | 光栅 P95 | 超预算 | 静止帧 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Android 15 模拟器，60 Hz，SwiftShader ANGLE / Impeller OpenGLES | 330 | 5.57 ms | 31.31 ms | 164 | 0 |
| Redmi K20 Pro，Android 14，90 Hz，Impeller OpenGLES，十万笔合成账本 | 815 | 2.99 ms | 10.30 ms | 13 | 0 |

- 逐设备的 `profile-active.json`、`profile-idle.json`、`global-motion.mp4` 和 `keyframes.jpg` 位于 `emulator/` 与 `redmi/`。模拟器使用已有的合成转账，真机使用独立性能账本。60 Hz 软件渲染仍有较多超预算帧，90 Hz 真机也有 13 个超预算帧。两组负载与渲染器各异。
- 实机 ARM64 Profile 使用 Gradle `:app:assembleProfile --offline`，指定 `tool/performance_main.dart` 和 `android-arm64`。镜像依赖解析超时后，临时 Maven 仓仅提供本机已有、版本匹配的 Flutter ARM64 引擎。仓库及全局构建配置沿用。产物 `app-profile-arm64.apk` 的 SHA-256 为 `EEF7EB2F453BE381922C1466A348E14B9F5579CA7EA38FE6D2EB8A0E6F31B0A3`。
- Profile 与整套 Android 回归后修正了账单导入进度的屏幕阅读器标签，最终 Debug APK 和主机检查包含此调整。逐页录屏、实体机 60/120 Hz、低端 GPU、厂商预测性返回差异与实际功耗仍待测。真实 WebDAV、外部授权和系统文件窗口的动画由已有平台流程负责。


## 顶部导航统一

2026-12-04，基线 `d36f58a`，Flutter 3.50.1。以用户录屏为问题证据，在约 2 秒处看到首页标题与搜索、日历入口滚出视口，金额卡片停在安全区顶边被裁切。源码核对包括 Android Edge-to-Edge、窗口键盘调整、`WidgetsApp`、路由和分支宿主、共享滚动容器，以及独立面板和查看器。共有 28 个生产路由模式，另含附件查看器和开发预览。控件布局与覆盖约定见 [顶部导航规范](UI_SPEC.md#顶部导航)。

| 验证 | 结果 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed lib test integration_test`、`flutter analyze --no-pub`、`git diff --check` | 通过。`ledger_dock.dart`、`ledger_glass.dart` 和 `ledger_shell.dart` 相对基线差异为空。 |
| `flutter test --no-pub --reporter expanded` | 123 项通过，2 个本机私有样本用例跳过。首页回归增加非零顶部和侧边安全区、慢拖中间态、反向展开、取消、快速甩动、折叠后仍可点搜索及翻页返回顶部。 |
| `integration_test/release_suite.dart` | Android 15 模拟器，390×844 mdpi，12/12。含四个主页面、设置分组、流水分页、预算和统计下钻、账户、真实 SQLite 录入与编辑退款、识图、账单详情、附件和预测性返回。设置目录回归检查滚动后返回键的坐标和命中。 |
| `integration_test/product_audit_android_test.dart` | Android 15 模拟器，320×640 mdpi、系统字号 1.65 倍及模拟高刘海，专项通过。覆盖分支标题位置、可滚动分支收缩、设置与管理页、连接配置、许可证、深色流水和快记。无可用滚动距离的短页保持展开。完成后恢复模拟器尺寸、字号和刘海设置。 |
| `flutter build apk --debug --no-pub --target-platform android-arm,android-arm64,android-x64` | 普通开发包 `build/top-navigation/app-debug.apk`，应用 ID `dev.localfinance.accounting`，211,176,801 字节，`zipalign -c -P 16 4` 通过。SHA-256 `F263D1DFB6771A8EB2D3D371E74A94DB0FA1217A86FBE261C5414D93675EDC33`。 |

Android 测试使用 `flutter test --no-pub --no-uninstall --no-enable-impeller --dds-port 48177 --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true --dart-define=PRODUCT_AUDIT_SCREENSHOTS=true -d emulator-5574 --reporter expanded`，普通尺寸同时启用 `MOTION_SCREENSHOTS`。测试包 `dev.localfinance.accounting.settingsqa` 使用独立临时 SQLite，截图账务为合成数据。`build/top-navigation/expanded.jpg` 展示普通尺寸四个主页面，`navigation-qa.jpg` 对照首页展开和折叠、深色首页及账单详情。 小屏专项复跑再次通过，ADB 采集 83 张原生画面。`small-status.jpg` 展示浅色首页、统计折叠态及深色首页，系统图标可读，状态栏与页头底色连续。

实体 Redmi K20 Pro（Android 14）有锁屏凭据，本轮画面和交互证据来自 Android 15 模拟器。未对实体机、其他厂商状态栏或帧时序作结论。


## 关于页与远程更新

2026-12-04，Android 构建基线 Flutter 3.50.1、minSdk 24、targetSdk 36。品牌素材与两份用户附件的 SHA-256 一致。关于页读取 Android 实际元数据，使用原有导航、Prism Surface、共同动效和手势路由。测试使用隔离 Android 包 `dev.localfinance.accounting.updateqa`，安装包为同一调试证书签署的构建号 1、2，仅通过模拟器回环 HTTPS 提供签名清单和真实 APK。

| 验证 | 结果 |
| --- | --- |
| 主机功能 | `flutter test --no-pub --reporter expanded` 共 130 项通过，2 个本机私有样本跳过。新增覆盖实际 Ed25519、HTTPS、缺失/错误/不可信清单、配置源超时和回退、整数版本新旧判断、自动和手动缓存、普通和必要更新、跳过和稍后、下载中断、Range、忽略 Range、损坏文件、空间不足及未知长度的确定性约束。 |
| 发布工具 | `node --test test/release_manifest_test.mjs` 通过，涵盖真实签名、同版本重跑、错误标签与证书公钥、摘要一致性和防回退。工作流 YAML 可解析，两段 Bash 通过语法检查。 |
| Android UI | Android 15 模拟器，390×844 mdpi、320×640 mdpi / 字号 1.65 / 系统动画比例 0。截图覆盖冷启动提示、关于页、应用详情、浅深色、下载、取消、重试及后台切回。关闭抽屉与切至后台均未终止在途下载。备用源实际收到 `Range: bytes=9854975-`。 |
| 证据 | 本地 `build/update-qa/`。常规 `about-light.png`、窄屏深色 `about-small-dark.png`、`sheet-small-dark.png`、`update-flow.mp4`。合成测试账单为 758.00 元。 |

Android 15 模拟器通过设置页先拒绝未知来源安装，应用显示拒绝状态。随后在 Android 设置中主动允许，进入系统安装器并取消，应用显示取消状态。重试后在系统界面确认更新，PackageManager 报告 versionCode 从 1 变为 2。安装前后首页均显示同一笔 758.00 元合成支出，SharedPreferences 中关闭自动更新的选项依然存在。证据包括 `permission-denied.png`、`android-cancelled.png`、`ledger-before.png`、`ledger-after.png` 和 `install-flow.mp4`。测试过程只通过覆盖安装，无卸载。

正式证书和分发许可尚待持有人确认。未向正式用户发布，GitHub 上的签名构建、下载和更新清单推广链路待授权后运行。包名和签名不匹配已在主机上验证错误状态传播。设备对不同签名和包名 APK 的拒绝分支、真实同步凭据存续、低 API 和其他厂商系统安装器待补测。

Kotlin 的 `:app:testDebugUnitTest --offline` 共 7 项通过，其中 2 项覆盖 Android APK 元数据、包名、版本、系统兼容性及证书集合拒绝规则。实体 Redmi K20 Pro 已连接但处于安全锁屏。本轮系统安装证据来自模拟器。

未签名 Release 候选 `build/update-qa/app-release-unsigned.apk` 为 106,551,373 字节，SHA-256 `244E5E1CC8D518D49BE19D215BADFC938E181A88280EBE549A81BAA1407C8547`。确认包名 `dev.localfinance.accounting`、名称「NG 记账」、版本 0.1.0+1、minSdk 24、targetSdk 36 和三种 ABI，16 KiB ZIP 对齐通过。Release 使用 Flutter 配置生成后由 Gradle 离线构建，本机临时 Maven 仓使用同版本缓存的 Flutter 引擎。APK 无调试集成插件，签名验证如预期报告无签名。

完整 Android 回归 `flutter test --no-pub --no-uninstall --no-enable-impeller --dds-port 48177 --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true -d emulator-5574 integration_test/release_suite.dart --reporter expanded` 在 Android 15 / 390×844 mdpi 通过 12 项，覆盖记账、报销、备份恢复、统计、设置导航、许可证、深色及共享手势。主机格式检查和静态分析通过，Git 差异检查通过。

最终 Debug APK 位于 build/update-qa/app-debug.apk，213399387 字节。SHA-256 FDFEEB17C8633ADB60F6DAA234618E1265D6B585D2250EC71D23320A649F4228。通用三 ABI 构建及 16 KiB ZIP 对齐通过。

## v0.1.0 正式发行

2026-12-04。源码标签 `v0.1.0` 指向 `6225558`。GitHub 的前两次发布尝试分别在工作流校验和 Android 工具链准备阶段中止。修复作业级上下文和 SDK 安装后，从 `main` 手动调度同一标签。发布、匿名回读、稳定更新清单推广均通过。 [成功的 Actions 运行](https://github.com/wzhdgithub/NG-jizhang/actions/runs/47166600379)

| 验证 | 结果 |
| --- | --- |
| 本机 | Dart 格式检查、静态分析、Flutter 测试 130 项通过，2 项本机私有样本跳过。Node 发布清单测试、Debug 通用 APK、实际签名的本地 Release APK、工作流 actionlint 及 Git 空白检查通过。 |
| 匿名下载 | 正式 `ng-jizhang.apk` 为 106,571,924 字节，SHA-256 `5a53d00b5f227392c9761e19399d23b1d8224994603e2a76c98d0eaa90a4b517`。独立核对公开校验文件、APK 签名证书、16 KiB ZIP 对齐、内置 GPL 正文、三个 ABI、包名、版本 0.1.0+1 及最低 API 24。 |
| 更新信任链 | 匿名读取 `updates/stable.json`，按客户端内置公钥验证 Ed25519，核对下载地址、APK 字节数、摘要、版本、频道、更新说明和默认非强制策略。对应源码 ZIP 可匿名访问。 |
| Android 15 | 全新隔离模拟器 `emulator-5582` 首装本地签名构建，新建 7.58 元合成账单，使用公开 APK 通过 `adb install -r` 覆盖同签名构建并确认账单仍可见。构建号同为 1，高版本覆盖由前一阶段 1→2 隔离用例验证。截图与 APK 位于本地 `build/release-v0.1.0/`。 |

## 全量工程审计

- 数据可靠性。`flutter test --no-pub` 运行金额、仓储、事务注错、管理、统计与预算、账务扩展、数据库迁移、导入导出、备份恢复共 9 个文件，65 项通过。新增断言覆盖退款折算、日期和跨账户报销 XLSX 往返。格式化和 `git diff --check` 通过。
- 功能稳定性。WebDAV、云配置、识图候选、远程更新、账务扩展 29 项 Dart 测试通过。回环 HTTPS 双库覆盖连接策略、冲突、断点、旧档恢复及待发送账单。`gradlew.bat -p android :app:testDebugUnitTest --offline` 通过，覆盖通知金额、提醒日期和安装包身份校验。真实支付通知和外部 WebDAV 服务待验证。
- 全局交互。路由表、共享页头、键盘视口、选择弹层、快记、账务管理和设置流程按源码复核。`flutter analyze --no-pub` 和 23 项页面、键盘和窄屏、快记草稿、导入导出主机测试通过。
- Android 15 模拟器 `emulator-5574` 以 `--no-uninstall --no-enable-impeller --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true` 执行 `integration_test/release_suite.dart`，12/12。孤立测试包与临时账本，核对 27 张浅色、暗色、折叠页头和设置路由截图。
- 动效与性能。组件级动效与导航 21 项通过。离线 Gradle `:app:assembleProfile` 构建隔离的 arm64 性能包，Redmi K20 Pro 90 Hz 实机覆盖首页、详情、底栏拖选、快记、返回及滚动。SurfaceFlinger 保留的 126 个实际呈现时间中，123 个小于 100 ms 的相邻间隔 P95 为 11.12 ms。记录只覆盖合成账本上的短样本。采集方法无法分离 Flutter 构建和光栅阶段，未据此宣称性能提升。产物与截图位于 `build/full-audit/`。

### 0.1.1 最终回归

| 检查 | 结果 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed lib test integration_test tool`、`flutter analyze --no-pub` 和 `git diff --check` | 通过。 |
| `flutter test --no-pub --reporter expanded` | 131 项通过，2 项私有样本跳过。 |
| `flutter test --no-pub --reporter expanded tool/release_stress_test.dart` | 十万笔合成账单通过。全量分页、修改、加密导出、错口令回滚及第二库迁移通过。 |
| `gradlew.bat -p android :app:testDebugUnitTest --offline`、`node --test test/release_manifest_test.mjs` | 8 项 Android 原生测试及 1 项清单测试通过。 |
| `flutter test --no-pub --no-uninstall --no-enable-impeller --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true -d ab8a0317 integration_test/release_suite.dart` | Redmi K20 Pro / Android 14，12/12。使用 `settingsqa` 测试包和临时账本。 |
| `flutter build apk --debug --no-pub`、`flutter build apk --release --no-pub` | 均指定 `android-arm,android-arm64,android-x64` 构建，通过 16 KiB APK 对齐检查。本地 Release 为未签名候选，106,563,892 字节，版本 `0.1.1+2`，包名 `dev.localfinance.accounting`，最低 API 24。产物在 `build/full-audit/`。 |

实体 WebDAV、长期同步运行、真实支付通知、低质量 OCR 样本、不同厂商后台策略与更多刷新率未在本轮覆盖。损坏的远端数据包会按现有协议停止当前同步轮次。Gradle 报告未来版本的弃用提示，当前锁定版本构建通过。

### v0.1.1 正式发行

- `v0.1.1` 指向 `aec73bc`。工作流完成签名、发布和匿名回读，稳定频道已推广。独立匿名下载公开 APK，共 106,571,924 字节。SHA-256 为 `f1c855b9b4f3d6f779261c33326750a2278d0925c35caea012129638007de7dc`。验证正式证书、ZIP 对齐、三个 ABI、包名、版本、最低 API 24 及 GPL 正文。 [Actions](https://github.com/wzhdgithub/NG-jizhang/actions/runs/47263415887)
- 独立读取并验证 `stable.json` 的 Ed25519 签名，核对 APK 摘要、长度、频道、非强制策略、发行公告及对应源码 ZIP。 [正式发行](https://github.com/wzhdgithub/NG-jizhang/releases/tag/v0.1.1) · [稳定清单](https://raw.githubusercontent.com/wzhdgithub/NG-jizhang/updates/stable.json)
- Android 15 模拟器 `emulator-5582` 使用独立 AVD。首装公开 `0.1.0+1` 后录入 17.41 元合成支出。稳定源缓存刷新后应用内识别 `0.1.1+2`。实际下载中断后确认留存的前 9,728,218 字节与公开 APK 一致，再以公开 APK 的正确前缀构造距终点 1 MiB 的断点。应用通过真实 HTTPS 继续下载并完成 APK 验证，按 Android 设置授权和安装器确认升级。包管理器报告构建号 2，原合成账单和月支出金额保留。此轮模拟器验证曾短暂读到缓存的旧清单。证据保存在 `build/full-audit/`。
- `integration_test/import_repair_android_test.dart` 在 Android 15 独立测试包及临时账本通过 1/1，覆盖重复账单覆盖及异常行修正。真机和模拟器的 `flutter test` 均传入 `--no-uninstall`。
| 应用内检查 | 隔离模拟器在缺少可用 DNS 时能提示连接失败。恢复本机 DNS 后，用正式 APK 在关于页访问公开清单，显示「You're up to date」。证据为 `official-apk-update-check.png`。 |

实体 Redmi K20 Pro 仍处于安全锁屏，本轮安装及公开更新检查证据来自 Android 15 模拟器。

## 图片识别记账专项

2026-12-04，基线 `v0.1.1`，候选 `v0.1.2+3`。Flutter 3.50.1 与 Android 15 / API 35 x86_64 模拟器。在飞行模式并关闭 Wi-Fi 和移动数据时通过应用的原生 OCR 通道识图。图片和明文 OCR 中间结果仅用于本机复核，仓库测试使用合成账务。

| 样本和环境 | 账单检出 | 金额准确 | 额外候选 | 单次耗时 |
| --- | --- | --- | --- | --- |
| 用户提供的支付宝支付消息，旧版 Android | 0/3 | 无候选。原始 OCR 读出三个主金额 | 0 | 29.15 秒 |
| 同图，新版 Android | 3/3 | 3/3 | 0 | 9.71 秒 |
| 同图纵向拼接为 1080×4748，验证跨分片 | 6/6 | 6/6 | 0 | 13.17 秒 |

同图用 Windows CPU 的 RapidOCR 1.2.3 运行参考仓库的 PP-OCRv3 检测、分类、识别模型和字典，4.90 秒取得三笔金额、商户标题和时分。该结果是 OCR 原始字段核对。Android 表格结果包含 OCR 和候选解析。未测量稳定功耗或实体机上的耗时。

新版同图逐笔核对商户、金额、时分和方向。提现候选按转账显示，确认前无账务写入。缺失日期保持空值。抵扣、营销金额和积分候选数为零。合成用例覆盖带符号的账单列表、退款、缺金额的部分候选、商户修正记忆、转账复式分录和重复确认。源代码、模型及参考版本见 [专项调研](OCR_RESEARCH.md)。

- `flutter test --no-pub --reporter expanded` 通过 135 项，跳过两项现有私有账单文件用例。Gradle `:app:testDebugUnitTest` 通过 8 项，Node 发布清单测试通过 1 项。
- Android 使用 `--no-uninstall --no-enable-impeller --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true`，账务通过独立包和临时 SQLite 验证。首轮迁移用例的 schema 期望值仍为 9，已更新为 10。
- 复跑原图及拼接长图分别通过 3/3 和 6/6，耗时 10.20 秒及 15.23 秒。[北京师范大学公开说明第 21 页](https://hongwen.bnuzh.edu.cn/docs/2025-03/cf8d8347e23b40868f462bcb5cc67efd.pdf#page=21) 的微信和支付宝详情按截图边界裁切后各检出一笔，金额和支出方向均正确，分别耗时 4.27 和 5.34 秒。支付宝样本只有订单创建时间，交易日期仍待确认。
- 较早回归使用的两张私有样本未在本次环境找到。云闪付与银行规则用合成文本验证。未复测实体机、更多厂商支付界面、弱光票据、批处理峰值内存和功耗。
- Android 首轮通过 13 项，包含原图、长图、中文小票入账及账务交互。更新旧的 schema 期望值后，针对正式 OCR 入口、原图、长图、公开详情、隔离账务建库和 v1 迁移复跑 6/6。
- 改动 Dart 文件格式检查、`flutter analyze --no-pub` 及 Git 差异检查均通过。
- `flutter build apk --debug --no-pub --target-platform android-arm,android-arm64,android-x64` 通过。产物 `build/ng-ocr/app-debug.apk` 为正式应用 ID 的调试包，SDK 24 起，345,691,125 字节。通过 `zipalign -c -P 16 4`。SHA-256 为 `A84FAA12D0FE72EE69E59FCF60447AB4455417C63EBB3A3060A17C50CCF766AB`。arm64 与 x86_64 的新 OCR ELF LOAD 段对齐为 16384 字节。

### v0.1.2 正式发行

- `main` 的功能检查点为 `482c0b5`。从该提交的标签触发 [Android release 工作流](https://github.com/wzhdgithub/NG-jizhang/actions/runs/47325157387)，构建、正式签名、匿名完整回读和稳定频道清单发布均成功。 [Release 与公告](https://github.com/wzhdgithub/NG-jizhang/releases/tag/v0.1.2)
- 正式通用 APK 为 238,670,385 字节，SHA-256 为 `9984c387288a29e0d2751c96efc2e92a0088244b2012146e9edab11e8bc459cd`。匿名回读对应源码 ZIP 的 HEAD 为 HTTP 200。用上一版正式 APK 的内置公钥验证 `updates` 分支 `f5ddf06` 的 Ed25519 清单，版本 0.1.2、构建号 3、API 24、发行公告、长度与 APK 摘要一致。
- Android 设置隔离包补测开源声明 1/1。实际展开「App details」核对包名，进入许可证页打开 PaddleOCR 的 Apache-2.0 文本。

## 稳定性与轻量化专项

2026-12-04。基线从 `2ab44cc` 独立构建。工具链为 Flutter 3.50.1、Android Studio JBR 21、Gradle 9.7.1 和 Build Tools 36.0.0。Android 运行证据取自专用 Android 15 / API 35 模拟器 `emulator-5586`，APK 用本机测试证书签名并覆盖安装。文件对照、屏幕和日志保存在 `build/stability-audit/`。

### APK

| 安装包 | 基线字节 | 候选字节 |
| --- | ---: | ---: |
| 通用 Debug | 345,710,145 | 343,743,962 |
| 通用 Release | 238,676,053 | 237,130,756 |
| ARM64 压缩 JNI Release | 无 | 44,754,985 |
| ARM64 直载 JNI Release | 无 | 83,782,305 |
| ARMv7 Release | 无 | 69,005,503 |
| x86_64 Release | 无 | 120,967,124 |

以上为构建产物的字节数。使用 ZIP 中央目录统计压缩后组成，用 `aapt dump badging` 和 `zipalign -c -P 16 4` 检查各包。三种独立安装包与通用包均为 `dev.localfinance.accounting`、`0.1.2+3`、minSdk 24，独立包只含对应 ABI。ARM64 和 x86_64 的全部 `.so` 经 `llvm-readelf -lW` 检验，LOAD 段对齐至少 16 KiB。APK 内无 `.dm` 或单独的原生符号压缩包。构建保留 R8 和资源收缩。

| APK 内按模块归并 | 通用基线字节 | ARM64 压缩包字节 |
| --- | ---: | ---: |
| OpenCV | 94,918,200 | 9,339,810 |
| ONNX Runtime 及 JNI 桥 | 52,567,288 | 6,459,883 |
| Flutter 引擎 | 32,271,844 | 5,405,008 |
| Dart AOT 应用代码 | 30,231,032 | 3,967,116 |
| Flutter 资源 | 13,036,061 | 12,106,939 |
| OCR 模型、字典及许可 | 5,756,911 | 5,756,704 |
| SQLite | 5,211,800 | 874,145 |
| C++ 运行库 | 3,417,856 | 406,563 |
| Android res | 717,266 | 51,328 |
| DEX | 313,999 | 346,792 |

ARM64 压缩包为 44.75 MB（42.68 MiB），距 40 MB 目标 4.75 MB。OpenCV 和 ONNX Runtime 仍占 15.80 MB，Flutter 与 Dart AOT 占 9.37 MB，字体约 11.76 MB，OCR 资源 5.76 MB。锁定引擎、模型与字体全部保留。通用包节省主要来自去除 Flutter 和 Android 重复装入的原图。稳定更新清单仍指向通用包。

Debug 的多 ABI Flutter 调试引擎占约 109.63 MB，压缩后的 Dart 内核约 34.42 MB，并包含 15.68 MB 的 ARM64 Vulkan 验证层。增量打包曾留下约 34 MB 的 ZIP 空洞。用 `:app:packageDebug --rerun` 重新打包得到表中候选字节数。

### 最近任务与存储

- 基线合并 Manifest 的桌面名称为「NG 记账」，Flutter `Title` 通过系统通道把本地化旧名称写进任务描述。候选合并 Manifest 的应用和启动 Activity 共用同一名称及图标，系统最近任务写盘的标签为「NG 记账」。`dumpsys activity recents` 记录了品牌背景 `#fff4f6ef` 和本包图标资源。Pixel 启动器对受保护任务仍绘制黑色占位。连续 6 轮 Home、最近任务、返回，以及强制停止后冷启，账本界面均可重新进入。
- Release 基线在选取合成小票后于 `OrtSession.run` 触发 JNI `GetMethodID` 的 `SIGABRT`。加入 ONNX Runtime 上游 R8 规则后，同一合成图在断网的 x86_64 Release 连续识别 3 次，每次读出 29.80 元及 10:32，仅保留一条待确认结果。
- ARM64 压缩包通过 `adb install -r --abi arm64-v8a` 覆盖同签名 x86_64 包，系统确认 `primaryCpuAbi=arm64-v8a`。模拟器经 ARM64 转译完成离线识图，金额及时间与 x86_64 一致。独立 Android Instrumentation 在此 Release 上调用 `Activity.recreate()`，确认新 Activity 在原任务中恢复，同进程日志记录了销毁与重建。
- 用 `adb shell du` 读隔离模拟器的实际分配块。缓存合计为 `cache` 与 `code_cache`，持久数据列排除这两个目录。注入场景包含模拟的 Flutter 内核和快照、旧模型、导入及恢复暂存、两代更新下载，以及备份目录保护标记。候选覆盖安装后保留原数据库和保护标记，启动恢复清除遗留文件，设置页再清除剩余一份 8 MiB 更新缓存。

| 模拟器状态 | 安装目录 KiB | 应用数据 KiB | Android 缓存 KiB | 合计 KiB |
| --- | ---: | ---: | ---: | ---: |
| 通用 Release 基线 | 233,744 | 572 | 164 | 234,480 |
| 通用 Release 基线加合成遗留文件 | 233,744 | 132,756 | 164 | 366,664 |
| x86_64 候选覆盖安装并启动 | 118,888 | 8,792 | 164 | 127,844 |
| x86_64 候选清理更新缓存后 | 118,888 | 596 | 164 | 119,648 |
| x86_64 候选重复识图三次后 | 118,888 | 656 | 164 | 119,708 |
| ARM64 压缩包在转译模拟器识图后 | 108,392 | 660 | 164 | 109,216 |

未测量用户原设备报告的约 500 MB。合成遗留目录用于复核清理边界。

### 回归

- `dart format --output=none --set-exit-if-changed lib test integration_test tool`、`flutter analyze --no-pub`、`git diff --check`、发布工作流 YAML 及 APK 校验脚本 Bash 语法检查通过。
- `flutter test --no-pub --reporter expanded` 通过 136 项，现有私有样本 2 项跳过。WebDAV 与更新专项 18 项单独复跑通过，覆盖 HTTPS 双库同步、冲突与重试、完整备份与恢复、下载取消、断点续传和缓存边界。`gradlew :app:testDebugUnitTest` 8 项通过，`node --test test/release_manifest_test.mjs` 1 项通过。
- `flutter test --no-pub --no-uninstall --no-enable-impeller --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true -d emulator-5574 integration_test/release_suite.dart integration_test/import_repair_android_test.dart` 通过 13 项。覆盖识图写账、加密备份恢复、账务交互、设置动效、重复导入覆盖与异常行修正，使用独立测试包和临时账库。
- `flutter test --no-pub --no-uninstall --no-enable-impeller --dart-define-from-file=<本地合成证书设置> -d emulator-5574 integration_test/cloud_settings_android_test.dart` 通过 1 项。在隔离账库和回环 TLS 服务复核了云备份上传校验、恢复、双向同步、权限失败重试及服务断开。首轮加密备份上传在 8 秒的通用测试等待结束时仍在进行，复测为加密备份与恢复单独设定 30 秒测试等待，生产超时沿用原值。
- Release 更新隔离包使用同一测试证书和回环 HTTPS 签名清单。取消下载后保留 884,736 字节，重试从该偏移返回 HTTP 206。完整 APK 为 123,471,847 字节，校验后目录只有这一个文件。通过 Android 系统确认从构建号 1 覆盖升级到 2，既有 SQLite 文件 SHA-256 一致。
- 实体 ARM64/ARMv7、截图所示厂商启动器、16 KiB 系统镜像运行、长周期使用与真实 WebDAV 服务仍待复验。16 KiB 结论来自包和 ELF 对齐检查。

## v0.1.3 发行前架构对照（2026-12-05）

- `python tool/verify_release_payloads.py <通用 APK> <ARM64 APK> <ARMv7 APK> <x86_64 APK>` 对现有 Release 候选通过。各独立安装包 47 项功能内容与通用包对应条目一致，包括 DEX、Dart AOT、字体、Flutter 着色器、OCR 模型、SQLite 和各自的 OCR 原生库。ARM64 的 NativeAssetsManifest 仅列出本架构，SQLite 的映射一致。移除 OCR 检测模型的测试包按预期被拒绝。
- 合并 Manifest 对照一致。ARM64 压缩原生库安装包要求系统解压 JNI，其他属性一致。该项对照和 APK 内容对照均已纳入正式工作流，适用于签名后的实际发行文件。
- Android 15 已实际覆盖安装并离线识图 x86_64 包和经转译运行的 ARM64 压缩包。当前设备不支持 ARMv7，该版本的结论来自包内容对照。

## v0.1.3 正式发行

2026-12-05（北京时间）。正式标签指向 `5b4aae7`，稳定频道提交 `b14ffb2`。Linux 发行工作流通过主机分析、测试、官方签名、四包 Manifest 及功能内容对照、匿名回读通用包，并推广稳定清单。 [Actions](https://github.com/wzhdgithub/NG-jizhang/actions/runs/47376245060)

| 公开文件 | 签名 APK 字节 |
| --- | ---: |
| `ng-jizhang-arm64-v8a.apk` | 44,763,645 |
| `ng-jizhang-armeabi-v7a.apk` | 69,029,299 |
| `ng-jizhang-x86_64.apk` | 120,974,536 |
| `ng-jizhang.apk` | 237,154,552 |

- 公开 Release 的四个 SHA-256 校验文件与 GitHub 资产摘要相符。用原发行公钥复验 Ed25519 清单。版本为 `0.1.3+4`，通用 APK 的摘要、字节数、下载地址及公告与公开 Release 一致。 [正式发行](https://github.com/wzhdgithub/NG-jizhang/releases/tag/v0.1.3) · [签名清单](https://raw.githubusercontent.com/wzhdgithub/NG-jizhang/updates/stable.json)
- Android 17 / API 37 隔离模拟器报告 `getconf PAGE_SIZE=16384`。通用包和 x86_64 独立候选以 x86_64 打开账本，ARM64 候选以 `primaryCpuAbi=arm64-v8a` 转译运行。两个分架构候选在飞行模式下均识别出同一张合成小票的 29.80 元和 10:32。切换模拟器至三键导航后绕过系统合成器的区域采样异常。运行证据位于 `build/release-v0.1.3/`。ARMv7 仍待设备运行验证。

## v0.1.4 应用内分架构更新

- 回环 HTTPS 回归验证签名清单按设备 ABI 优先级选包，兼容通用清单并清理不匹配的续传缓存。ARM64 合成下载只保存独立包，冷启动从缓存恢复相同选择。变造清单、修改同一版本的 ABI 包和非 HTTPS 地址均被拒绝。
- `node --test test/release_manifest_test.mjs` 通过。清单分别签名通用和三个独立安装包的实际摘要、体积和地址。覆盖 ABI 标签不匹配，以及同一构建号替换通用包或独立包被拒绝。
- 更新专项 Dart 测试、静态分析、Debug APK 构建和 Kotlin 单测通过。`0.1.3` 与更早的客户端仍读取清单中的通用包地址。旧版用户可以通过同签名独立 APK 覆盖安装跨过这一次通用包下载。

## v0.1.4 正式发行

2026-12-05（北京时间）。正式源码为 `cecd2bf`，稳定频道提交 `31232fa`。Actions 完成四个 APK 的签名、内容对照、匿名下载、摘要复核和签名清单推广。独立读取公开 Release 的四个 SHA-256 文件并与 GitHub 资产摘要对照，应用默认更新地址已返回通过 Ed25519 验证的 `0.1.4+5`。 [Actions](https://github.com/wzhdgithub/NG-jizhang/actions/runs/47382882732) · [正式发行](https://github.com/wzhdgithub/NG-jizhang/releases/tag/v0.1.4)

## 账单交互专项

- 主机执行 `flutter test --no-pub --reporter expanded`，140 项通过，按现有配置跳过 2 项本机样本。新增验证阻塞详情查询时首帧仍有三个共享元素、双击只打开一层详情、320 dp 与 1.7 倍字号下的对齐，以及首页、搜索、筛选中的菜单、编辑、改分类、复制确认和删除确认。
- `flutter analyze --no-pub`、`dart format --output=none --set-exit-if-changed lib test integration_test tool`、`git diff --check` 和 `node --test test/release_manifest_test.mjs` 通过。
- Android 15 x86_64 模拟器 `emulator-5574` 以 `--no-uninstall --no-enable-impeller --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true` 运行。使用独立测试包和临时合成账库。`integration_test/motion_android_test.dart` 通过 2 项，覆盖冷读转场、预测性返回取消和提交、附件、长按及系统返回关闭。`integration_test/extensions_android_test.dart` 的报销、模板、拆分及周期规则场景通过 1 项。合成数据截图保存在本地 `build/bill-interaction-v0.1.5/`。
- `flutter build apk --debug --no-pub --target-platform android-arm,android-arm64,android-x64` 通过。普通产物为 `build/bill-interaction-v0.1.5/app-debug.apk`，343,767,486 字节，包名 `dev.localfinance.accounting`，版本 `0.1.5+6`，最低 API 24。通过 `zipalign -c -P 16 4`，SHA-256 为 `5254dfd73d3ab54d2056f074e2ecefc2754ad00a41767191d9d1e6c5a455ecef`。
- 模拟器脚本在系统返回关闭菜单后重复注入长按时曾未触发第二次手势。主机测试通过系统返回后重新打开菜单。实体设备的连续长按、触感、厂商系统手势及高刷新率帧时序仍待确认。

- 用正式签名清单对照解码器。`v0.1.3` 选择 237,154,552 字节的通用包，`v0.1.4` 按 ARM64 列表选择 44,765,225 字节的分包。两份结果的版本均为构建号 5。签名清单中各架构的下载地址、文件大小和 SHA-256 均与公开 Release 一致。
- 全量主机回归 138 项通过，2 项私有样本跳过。Android 15 的 `flutter test --no-pub --no-uninstall --no-enable-impeller --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true --dart-define=ACCOUNTING_TEST_ABI=x86_64 -d emulator-5574 integration_test/update_abi_android_test.dart` 通过 1 项，验证原生 ABI 返回和客户端选包。设备测试使用隔离应用 ID。

## v0.1.5 正式发行

- 2026-12-05（北京时间）。标签指向 `9f39ebe`，稳定频道提交为 `9a90058`。GitHub Actions 完成通用和三个独立架构 APK 的签名、内容对照、匿名下载及稳定清单推广。 [Actions](https://github.com/wzhdgithub/NG-jizhang/actions/runs/47400757670)
- 独立匿名回读四份 SHA-256 校验文件并与公开资产摘要对照。默认更新地址返回通过 Ed25519 验证的 `0.1.5+6`，公告、下载地址、字节数及摘要均与公开 Release 一致。ARM64 分包为 44,771,089 字节。 [正式发行](https://github.com/wzhdgithub/NG-jizhang/releases/tag/v0.1.5) · [稳定清单](https://raw.githubusercontent.com/wzhdgithub/NG-jizhang/updates/stable.json)

## 桌面小组件升级

### 主机、构建与渲染

| 命令 | 结果 |
| --- | --- |
| `flutter analyze --no-pub` | 通过 |
| `flutter test --no-pub --reporter expanded` | 143 项通过，2 项按原条件跳过 |
| `flutter test --no-pub test/widget_data_test.dart test/widget_manifest_test.dart` | 3 项通过。覆盖 12 个入口、退款和删除、预算联动、日期滚动、币种与账本隔离、实例元数据和权限。 |
| `flutter test --no-pub -d emulator-5574 --no-uninstall --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true integration_test/widget_render_android_test.dart` | 通过。Android 15 x86_64 上原生加载 12 种组件 × 6 种主题 × 2 种尺寸的 144 张预览，验证尺寸比例和隐藏数据前后一致。自定义图片主题在该测试中覆盖未选图时的降级。统计使用内存中的合成账本。 |
| `flutter build apk --debug --no-pub --target-platform android-x64` | 通过，构建产物 `build/app/outputs/flutter-apk/app-debug.apk` |
| `flutter build apk --debug --no-pub --target-platform android-arm64 --split-per-abi` | 通过，ARM64 产物 `build/app/outputs/flutter-apk/app-arm64-v8a-debug.apk` |
| `gradlew :app:testDebugUnitTest --offline` | 8 项通过，Android Studio JBR 21.0.10。 |
| `dart format --output=none --set-exit-if-changed` | 变更涉及的 16 个 Dart 文件通过。 |
| `git diff --check` | 通过 |

Release 比较以 `2469401` 为基线。两份使用 Flutter 3.50.1、`--release --no-pub --target-platform android-x64 --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true` 构建。APK 长度按未签名产物统计，设备实测使用同一测试签名覆盖安装，保留独立设置验收包的沙箱。设备为 Android 15 / API 35 的 x86_64 模拟器，Pixel Launcher，390×844，160 dpi。构建包含原有 Material/Cupertino 字体族提示，安装和运行通过。候选 x86_64 APK 的 SHA-256 为 `53bc33accd97646762053525b1023a750feda107ed99d5f532cab949579ad5b5`。ARM64 Debug APK 为 160,654,327 B，SHA-256 为 `438b0ca85ae5944688a3d3067ec0cfe852deca13753bc4f2a33571b7bc1edf47`。

| 指标 | 基线 | 候选 |
| --- | ---: | ---: |
| Release APK | 193,447,284 B | 193,600,184 B |
| 已安装应用占用 | 130.79 MiB | 130.92 MiB |
| 应用数据 | 3.12 MiB | 3.12 MiB |
| 系统缓存 | 0.07 MiB | 0.07 MiB |
| 首页 PSS 三次取中位数 | 119,400 KiB | 120,491 KiB |

已安装占用、应用数据和缓存来自 Android StorageStatsManager。PSS 是同一设备首次启动后连续三次 `adb shell dumpsys meminfo dev.localfinance.accounting.settingsqa` 的短样本。旧版样本为 111,602、119,476 和 119,400 KiB，候选样本为 112,589、120,496 和 120,491 KiB。结果只覆盖空测试账本、单个旧快捷组件阶段，未量化长期待机功耗和大量数据组件同时刷新的峰值。

### 已有实例与创建

- Android 15 Pixel Launcher 从基线创建旧快记实例 ID 3。覆盖候选包后 ID 与 Provider 相同，桌面重新渲染，点击「Add entry」打开原快记编辑器。
- Android 15 Pixel Launcher 从应用提交今日支出。原生确认页渲染真实预览。取消后显示结果未知，结束等待后可重试。确认后接收器验证绑定，记录 `pin:added`，得到 ID 4。
- 从 Launcher 长按桌面进入小组件列表，手动添加第二个今日支出 ID 5。两个实例分别保留自定义照片与默认主题。使用系统配置 Activity 打开 ID 4，选取隔离测试图片，设置 156% 缩放和 69% 横向位置，提交后桌面更新。原图移除后私有处理结果继续显示。
- 从桌面强制系统 JobScheduler 任务 ID 62404，数据组件正常刷新。完成后任务恢复为待调度状态，未见活动的 WidgetRefreshService。日期切换在统计测试中验证。这些结果不提供持续待机功耗的测量。
- Android 字体 1.65 倍下复核实拍的旧快记和今日支出。今日支出标题正常换行，金额与账本标签仍可读。测试后恢复了设备原字号。
- 重启 Android 15 模拟器后，确认实例 ID 3、4、5、各自 RemoteViews 和待调度任务恢复。启动过程中 Pixel Launcher 的 TouchInteractionService 超时约 20 秒，消息和电话系统进程也分别报出启动超时。选择等待后 Launcher 恢复。这里记录为模拟器重启异常，现有日志未建立与组件渲染的因果关系。
- 初版验证发现在 Launcher 重用同一个 RemoteViews 时旧子视图会重复累加。渲染器更新时显式清空动态内容后再构造完整视图。
- 截图在 `build/widget-evidence`。原生确认、取消、两实例、照片和大字号分别为 `pin-preview.png`、`pin-unknown.png`、`instances.png`、`photo-home.png` 和 `font-165.png`。基线与候选存储页为 `storage-baseline.png` / `storage-candidate.png`，覆盖前后旧实例为 `legacy-before.png` / `legacy-after.png`，重启恢复为 `reboot.png`。

### 待完成的设备矩阵

ColorOS / OxygenOS、HyperOS、OriginOS、MagicOS、One UI、第三方 Launcher、旧 Android、通话或悬浮窗遮挡、长时间省电及实体机功耗仍需实测。当前聊天附件为三张设计参考图，未收到能复现故障的视频及故障设备 Logcat。旧版缺少绑定回调已确认，原黑屏的系统根因仍待复现。需核对备份恢复、跨时区、批量实例峰值、无引用图片文件回收和旧系统手动配置的设备证据。


## 国内更新与 0.2.0

- 本地 `flutter analyze --no-pub`、格式及 Git diff 通过，Flutter 主机回归 145 项通过，2 项按原条件跳过。原生 `gradlew :app:testDebugUnitTest --offline` 通过。Node 发布清单测试和 Python Gitee 暂存、上传重试、摘要不一致与提升测试通过。
- 三个本地未签名 ABI Release 分包经过 JNI 压缩，分别为 ARM64 44,873,013 B、ARMv7 42,581,423 B、x86_64 60,269,236 B。正式签名产物由 Actions 独立生成和验证。
- Android 15 / API 35 模拟器用隔离 `dev.localfinance.accounting.updateqa` Debug 包从 versionCode 2 覆盖为 7，保留沙箱，覆盖前后账务 SQLite 和更新偏好文件的 SHA-256 一致，更新后能够启动。测试未使用正式应用沙箱内的账本。
- Android 15 x86_64 上用 `--no-uninstall` 运行 `integration_test/update_abi_android_test.dart`，1 项通过。在另一个全新 AVD `emulator-5580` 从 GitHub 读取 0.1.5 和 0.2.0 正式签名分包，核对 SHA-256、应用 ID、ABI、版本号及证书一致性。通过 0.1.5 界面建立合成餐饮账单、月预算和隐藏金额设置。`adb install -r` 从 versionCode 6 升到 7 后，SQLite、WAL 和原生偏好文件散列一致，重启后逐项核对界面保留；Android 拒绝从 7 降级到 6。
- Gitee 官方 API 匿名读取公开仓库与发行元数据成功，另以公开示例 APK 验证了匿名附件重定向与 ZIP 文件头。正式 Gitee 产物仅以发行流水线和其匿名回读为准。
- 匿名完整下载 Gitee 的 0.2.0 ARMv7 APK，回读 42,590,747 B，SHA-256 与 GitHub 签名产物一致。该 Gitee 下载链路实测忽略非零 Range 请求，返回完整文件的 HTTP 200。客户端在此情况下重新下载；回归测试覆盖服务器返回 HTTP 206 时的续传校验。

## 国内更新与 0.2.1

- 0.2.0 候选的 `:app:lintRelease` 暴露了三处旧代码 API 级别检查和两处本机路径转义错误，已停止该版本的推广。0.2.1 在 API 26 分支中读取 Android 存储统计值，保留更早系统的本地统计逻辑。修正本机属性路径转义后，`:app:lintRelease :app:testDebugUnitTest --offline` 两项通过。正式流水线现在要求 Android Release Lint 通过。
- 针对实测 Gitee 忽略非零 Range 的行为，0.2.1 先用仍可验证为同一 APK 的备用地址继续原分段，再向不支持 Range 的源重新下载。回归使用合成分段验证已下载字节未被丢弃。
- `flutter analyze --no-pub` 通过，Flutter 主机回归 146 项通过、2 项按原条件跳过。Node 发布清单测试与 Python 镜像恢复测试均通过。
- `flutter build apk --debug --no-pub --target-platform android-x64 --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true` 通过。用新建 Android 15 AVD `emulator-5582` 和 GitHub 上的两个正式签名 x86_64 APK 直接从 0.1.5 覆盖到 0.2.1，证书、包名与应用名一致，versionCode 从 6 升到 8。合成账单、月预算和隐藏金额设置保留，覆盖前后 SQLite、WAL 和原生设置散列一致。系统拒绝降级到 6。正式应用沙箱未接触实际用户数据。
- 首次 0.2.1 发布的分析、测试、正式构建、原生 Lint、签名和双站 APK 校验通过。最终 Gitee 编辑接口因缺少必填的标签、标题和说明而拒绝提升状态。按公开 Swagger 修正并复跑，复用原签名 APK 和已上传的附件，两个稳定入口成功提升。 [初次运行](https://github.com/wzhdgithub/NG-jizhang/actions/runs/47514960334) · [通过的恢复运行](https://github.com/wzhdgithub/NG-jizhang/actions/runs/47522805741)
- 本机再匿名完整下载三个 Gitee 分包，大小和 SHA-256 与 GitHub 发行资产一致。两站的公开 `stable.json` 逐字节一致，SHA-256 为 `975f994cca8e4c4a11266a81f32cf86e0409612d6b63a01ea0c67735d28b2d42`。用既有发布公钥验签并核对稳定渠道、包名、版本、发布时间与双站 URL。本机共享出口调用 Gitee API 遇到匿名限流，发行成功运行的 API 验证在独立 Actions 执行器通过。
- 国内运营商弱网、Wi-Fi 与蜂窝间切换、正式 ARM 实体机和不同厂商安装器及桌面启动器仍需设备复测。

| 产物 | 0.2.1 字节数 | 相比 0.1.5 | SHA-256 |
| --- | ---: | ---: | --- |
| ARM64 | 44,881,721 | +110,632 | `1575b8b5a423c312c556712a5b92347b4c984544c25540dfc18ec1894406d7ec` |
| ARMv7 | 42,591,775 | −26,453,912 | `d602eba5ca11a9ef1ffb8e9119de14a1e2d8690db4002b80dd9878c675fc4399` |
| x86_64 | 60,275,324 | −60,764,752 | `0ac3172fb75553933449256f97dc39fa2b0413ec43b1450a1615bb7056ec3e7f` |
| 通用（GitHub） | 237,713,756 | +477,280 | `dcbc1af5f028836e55c43c3c22b4deceb299a9f46f6677b41b0051f08e6d7e43` |

## 小组件视觉重设计 0.2.2

- `flutter analyze --no-pub` 无问题。`flutter test --no-pub` 通过 146 项，2 项按原条件跳过。`gradlew :app:lintRelease :app:testDebugUnitTest --offline` 通过。
- Android 15/API 35，Pixel 模拟器 390×844，160 dpi。`flutter test --no-pub --no-uninstall --no-enable-impeller -d emulator-5588 --dart-define=ACCOUNTING_SETTINGS_SANDBOX=true --dart-define=WIDGET_SCREENSHOTS=true --dart-define=WIDGET_QA_LANGUAGE=zh integration_test/widget_render_android_test.dart` 通过 2 项。12 种组件各渲染 6 种主题和 2 组宿主尺寸，合计 144 张原生 PNG。覆盖图片主题未选图、隐藏数据渲染、中文及不同金额长度、商店进入独立编辑器、全尺寸预览、主题切换、分组配置和「我的小组件」。截图来自 Android 执行结果，账务为合成数据。
- 图集和竖屏截图保存在本地 `build/widget-redesign`。0.2.1 对照由同一模拟器上的正式 x86_64 APK 生成，账务为合成测试记录。
- Pixel Launcher 在隔离 Debug 包上验证今日支出主动添加。一次系统未回执，经「结束等待」保留未知状态；再次请求显示系统确认并收到真实绑定回调。另从 Launcher 的 Widgets 列表长按拖出最近账单，验证系统已绑定其 Provider。
- 两个绑定实例独立编辑。今日支出导入一张合成图片、在预览上拖动裁剪并保存，最近账单仍使用极简主题。用同一图像配置比较 164×224 的 Launcher 卡片与编辑器缩放到同尺寸的卡片，内区 RGB 通道平均差异分别为 2.73、2.69、2.65（满量程 255）。图像和前后截图只来自隔离设备。
- 标签提交的两项 Flutter Android 集成测试在新建 `emulator-5590` 复跑通过。已添加组件的测试包在替换为集成测试入口后曾抢先启动后台入口。该次测试未运行，以无既有组件的隔离测试实例重新执行完整测试。
- 在 `emulator-5588` 用正式 x86_64 签名 APK 从 0.2.1 覆盖到 0.2.2。签名、包名、应用名和 ABI 一致，versionCode 从 8 到 9。账务 SQLite 散列一致，原桌面 ID 2 与 ¥86.50 合成支出保留。
- 正式包再添加同类型 ID 6 使用深色主题，原 ID 2 保持极简主题。设备重启后两个 ID 仍绑定。系统字号 1.65 倍时今日支出和金额清晰可见，空间优先用于标题和金额。应用恢复后验证系统深色同步到桌面。对照图为 `compare-gallery.png`、`compare-launcher.png` 和 `preview-launcher-parity.png`。

| 指标 | 0.2.1 | 0.2.2 |
| --- | ---: | ---: |
| ARM64 正式 APK | 44,881,721 B | 44,909,965 B |
| ARMv7 正式 APK | 42,591,775 B | 42,617,807 B |
| x86_64 正式 APK | 60,275,324 B | 60,301,632 B |
| 通用正式 APK | 237,713,756 B | 237,902,340 B |
| 应用私有目录，后台稳定后 | 672 KiB | 684 KiB |
| 应用缓存目录 | 120 KiB | 132 KiB |
| x86_64 前台 PSS，3 次中位数 | 118,978 KiB | 114,981 KiB |
| x86_64 退到桌面 PSS，3 次中位数 | 119,044 KiB | 114,210 KiB |

内存与存储取同一 Android 15、同一正式证书和一笔合成账务。两版均只注册原有的一项组件 Job，取样时未见活动的组件任务。本次未测量实体机电量或长期后台唤醒。

2026-12-06 00:20（北京时间），`v0.2.2` 对应源提交 `2ba6d794fe0b4b1691c82fa0a2928ccf1102e883`。流水线完成编译、分析、测试、Android Release Lint、签名、匿名回读、资产比较及两个稳定入口的提升。本机再次完整匿名回读三个 Gitee 分包并核对 GitHub 摘要。两站稳定清单逐字节相同，SHA-256 `92c5e17db70f950e3127f53715eb90b92525f9e023205098350b0f2e4c31de2a`，已用正式 Ed25519 公钥复验。 [发布流水线](https://github.com/wzhdgithub/NG-jizhang/actions/runs/47533931622) · [GitHub 发行](https://github.com/wzhdgithub/NG-jizhang/releases/tag/v0.2.2) · [Gitee 发行](https://gitee.com/wzhsbwssg/ng-jizhang-release/releases/tag/v0.2.2)

| 正式 APK | SHA-256 |
| --- | --- |
| ARM64 | `859c109ff320e9b227d01c59a7ecea7735f01b8b6e6cdac68dc708332f6767fd` |
| ARMv7 | `8eb89fbf04ddb3092cdeccc16e6f32cc4d4d0913aad7550e6b915e66d7c124b9` |
| x86_64 | `7ba54663c9c64928e73afb3c84f58fc55dd9c97625184c422ad4dcba60f3a41c` |
| 通用（GitHub） | `4d8a20a7f984699887152e4c7b9a2afe34a43a9fdd55606d71b650f0b3cba2d2` |
