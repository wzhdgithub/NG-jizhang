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

## 阶段 01

- 保留 Prism Glass Shader 和 `FloatingNavigationBar` 的原生弹簧、悬停、按住拖动与松手提交。项目只封装固定位置、底部 inset、实体/减弱动效外观和独立快记按钮。滚动内容和底栏位于同一个 Host，原型分支各维护自己的导航栈。
- 自动材质在支持 Shader 且 Android 未标记为低内存的设备上用标准质量。细致档可手动开启。渲染器缺少 Shader 支持时使用实体样式。减弱动效使用固定选中样式和无位移的页面切换。系统配色通过 API 31 起的 Android 公开色彩资源作为 Prism 种子；保持语义提示色与余额对比。
- 路由动画与预测性返回共用 Flutter 路由动画控制器。IME 有下边距时隐藏悬浮组；搜索单独调整可滚动区域。系统安全区由 ViewPadding 和页面内边距处理。
- 未加入第三方依赖。动态配色和低内存判定走小型 Kotlin 桥接，设置和快记内容仅在原型会话内存活。 [Flutter 路由文档](https://api.flutter.dev/flutter/widgets/PredictiveBackRoute-class.html) · [Android 动态配色](https://developer.android.com/develop/ui/views/theming/dynamic-colors)。

## 阶段 02

- 将 `drift 2.35.4` 晋升为运行时直接依赖，复用 `sqlite3 3.9.2` 的原生资产，并直接引用其 SQLite 错误码。账务模型用显式版本化 SQLite SQL，通过 Drift 执行事务与查询。SQLite 激活外键加 WAL，原生 Drift 写事务使用 `BEGIN IMMEDIATE`。 [Drift 平台支持](https://drift.simonbinder.eu/platforms/) · [迁移文档](https://drift.simonbinder.eu/migrations/)。
- 将已解析的 `uuid 4.6.0` 晋升为直接依赖，核对发布包 MIT 许可证及 `Uuid.v4` 接口。账单、版本、操作及本地设备使用独立 UUID。 `integration_test` 由已锁定 Flutter SDK 提供，仅开发依赖。 [UUID 发布包](https://pub.dev/packages/uuid/versions/4.6.0) · [Flutter 集成测试](https://docs.flutter.dev/testing/integration-tests)。
- 账本采用独立账户。资金分录保持原币与账本币两份整数金额，跨币种估值差使用独立桶。来源键保存规范化原始请求以区分重试与冲突；API 使用版本比较保护并发修改。

## 阶段 03

- 复用现有 Prism 组件和已锁定依赖。正常启动读取本地账务，独立 UI Playground 保留可重复的合成场景。流水按发生时间分组，采用 30 条主键游标分页。
- 快记、编辑和退款分别保存本地草稿。编辑检查原版本；连续记账保留类型与相关账户、分类和汇率，刷新时间和提交 UUID。已保存多分类拆分支持保留金额与分摊后编辑时间、备注；拆分编辑器由阶段 06 交付。
- 部分退款从原账详情发起。原支出采用多分类拆分时，一次表单选择一个可退分类。删除进入回收站，撤销和恢复重新检查账务规则；彻底删除的保留规则随同步墓碑及隐私清理设计验收。

## 阶段 04

- 继续使用锁定的 Flutter、Prism、Riverpod、go_router 和 Drift 依赖。多账本拥有独立账户，账本币种创建时确定。跨账本总览按账本币种分组，资产估值使用用户输入的当前汇率。
- 分类合并使用别名保留原分录和退款引用。标签关联属于账单版本快照。归档保留历史引用；未使用的分类和标签可以删除。
- 借贷本金和信用还款复用转账。还款日遇到短月取当月最后一天。系统级还款提醒交给阶段 09 调度；本阶段保存设置。
- 迁移在同一事务新建目标账单与标签关联，并软删除原账。目标按名称、会计方向和币种唯一匹配账户；差异需要先修正目标目录。账本币种不同或账单有关联退款、期初或校准时拒绝迁移，并保留原数据。

## 阶段 05

- 固定 fl_chart 1.3.1 与解析出的 equatable 3.0.0，两者均为 MIT。对照官方 Pub 压缩包 SHA-256 检查中国镜像锁文件，核对发布包内许可证、Flutter ≥3.27.4、Dart ≥3.6.2 及 LineChart、PieChart 触摸 API。 [fl_chart 发布包](https://pub.dev/packages/fl_chart/versions/1.3.1) · [equatable 发布包](https://pub.dev/packages/equatable/versions/3.0.0)。
- 账本币范围保持可核对。趋势使用历史分录估值，报告同比与环比在旧值为零时显示无比较基数。金额以最小单位及 BigInt 计算，只有绘制坐标和百分比进度被缩放为 Double。
- 月度预算显式按月创建，自定义周期与月度预算分别执行。超支通过首页和预算执行视图反馈；预算历史可复核和修订。

## 阶段 05 验收修订

- 在现有 Prism 主题上实现共享日历网格和选择器，复用锁定依赖。范围选择按本地日转换为开始日包含、结束日次日零点排除的查询条件，保留历史补记的本地时分。预算周期、信用账单日与还款日继续使用原有财务校验。
- 流水按页加载账单并按整日查询当天收支，同一次 SQLite 读取事务内组装结果。每日小计与统计共享退款和本金转账口径，跨页展示同一天时金额一致。
- 新账本随创建事务写入 12 个支出、6 个收入大类及 44 个二级预设。现有账本通过管理入口主动补充，按账本、收支类型、父分类及中英文名称匹配。已有分类保留名称、图标、顺序及状态，多重匹配或隐藏、归档、合并的父分类下跳过补充。资料写入沿用 v5 表结构和分类校验。

## 阶段 06

- Android 使用持久化单次 JobScheduler 任务，在下一次到期时启动无界面的 Flutter 引擎。调度无需网络或精确闹钟权限，前台启动和恢复执行相同的补记用例。阶段 06 沿用锁定依赖，无新增第三方库。系统和厂商可以延迟任务，强行停止应用后需重新打开才能恢复调度。[Android 调度 API](https://developer.android.com/reference/android/app/job/JobInfo.Builder) · [FlutterEngine](https://api.flutter.dev/javadoc/io/flutter/embedding/engine/FlutterEngine.html)
- 报销到账采用与原支出关联的冲减分录，可选相同币种的未归档收款账户。普通退款继续使用原账户，两者共享可退款额度。部分到账按原分摊顺序冲减，保留历史汇率与累计舍入。已生成的到账记录可删除和恢复。
- 使用 Android 文件选择器逐张导入图片，重新编码为最长边不超过 2048 像素的 JPEG，同时生成 320 像素缩略图。图片不再引用原始文件，可在应用内离线查看和移除。每笔账单最多 12 张，单张压缩图上限 4 MiB。[Android 文件访问](https://developer.android.com/training/data-storage/shared/documents-files)
- 新账本预设分类沿用原有匹配、排序和保留规则，改为在同一个 SQLite 事务中批量写入，减少新账本创建和旧账本补充时的数据库往返。


## 阶段 07

- Android 私有凭据加密存储（CE）及系统文件级加密保护本地 SQLite，账务库依旧是普通 SQLite 文件。应用锁在 UI 层阻挡读取，密码校验使用 Android Keystore 中的 HMAC 密钥、随机盐和失败退避。指纹由系统强生物识别提示和认证绑定密钥验证。关闭系统自动云备份，并在 Android 12+ 规则中排除账务数据和设备直传。锁和隐私设置留在当前设备。最近任务同时处理系统快照和活动窗口失焦，避免 Android 15 的实时任务预览显示账本。 [Android 文件级加密](https://source.android.com/docs/security/features/encryption/file-based) · [自动备份](https://developer.android.com/identity/data/autobackup) · [BiometricPrompt CryptoObject](https://developer.android.com/reference/android/hardware/biometrics/BiometricPrompt.CryptoObject) · [最近任务快照 API](https://developer.android.com/reference/android/app/Activity#setRecentsScreenshotEnabled(boolean))
- 完整备份取自 SQLite `VACUUM INTO` 一致快照。便携格式默认加密。恢复先鉴别文件、匹配预期模式，再在隔离库中迁移和检查；替换事务先为原数据保留安全快照。自动备份借用现有 JobScheduler，每日到期运行并保留最近七份，恢复口令只在设备 Keystore 保护下供任务使用。 [SQLite VACUUM INTO](https://www.sqlite.org/lang_vacuum.html)
- 锁定 `cryptography 2.9.0`（Apache-2.0）、`crypto 3.0.8`（BSD-3-Clause）、`csv 6.0.0`、`archive 4.7.1` 和 `xml 6.6.1`（均 MIT）。新增传递依赖 `posix 6.5.4`、`petitparser 7.1.0`（均 MIT）。核对实际归档的 LICENSE、Dart API 和锁文件与官方发布 SHA-256 元数据；Windows 测试和 Android 构建使用同一锁文件。 [密码库](https://pub.dev/packages/cryptography/versions/2.9.0) · [CSV](https://pub.dev/packages/csv/versions/6.0.0) · [Archive](https://pub.dev/packages/archive/versions/4.7.1) · [XML](https://pub.dev/packages/xml/versions/6.6.1)
- 微信个人账单支持公开示例的交易时间、交易类型、交易对方、商品、收/支、金额（元）、支付方式、当前状态、交易单号、商户单号、备注；读取 UTF-8 或 GB18030 CSV 以及第一工作表的 XLSX。支付宝个人 CSV 按公开示例的交易时间、交易分类、商品说明、收/付款方式、交易状态和交易订单号等字段识别。依据关键表头字段识别，其他 CSV 可手动映射。钱包账单按中国标准时间解析，导入同币种的人民币账本，仅将已完成的普通收入和支出记入正式账单。退款、转账、还款、未完成记录及异常行列入报告。ZIP 邮件附件需先解压，PDF 和旧版 XLS 不接收。 [微信导入说明](https://github.com/TNT-Likely/BeeCount/wiki/%E5%BE%AE%E4%BF%A1%E8%B4%A6%E5%8D%95%E5%AF%BC%E5%85%A5/f740b7d3291c196d1134ac7b5362aa42eae4070b) · [微信公开解析源码](https://github.com/run-liyi/wechatpay) · [支付宝公开表头示例](https://github.com/jiegec/china_bean_importers/blob/master/README.md) · [支付宝个人账单说明](https://aipay.alipay.com/article/2923)

## 阶段 08

- 用户选择本地和云端内容加密，默认开启。两种保护方式的历史归档可并存，云传输统一要求验证证书的 HTTPS。模式切换使用独立增量路径，不原地转换云端旧数据。
- 用标准库 Dart HttpClient 和已锁定的 XML、密码学依赖实现 WebDAV。请求不跟随重定向，上传通过唯一内容摘要与回读验证，兼容忽略或拒绝条件请求及缺少 MOVE 的实现。无新增生产依赖。 [Dart HttpClient](https://api.dart.dev/dart-io/HttpClient-class.html) · [RFC 4918](https://www.rfc-editor.org/rfc/rfc4918.html)
- 完整备份与增量独立；增量按发布设备和连续序号分段，用收件状态保存因果缺口和冲突，不用修改时间决定覆盖。附件使用独立可关闭的流。同步编排、数据文件和恢复规则详见 [同步协议](SYNC_SPEC.md)。


## 阶段 09

- 桌面小组件和静态快捷方式由 Android 原生提供，直接打开快记或识图。图片接收使用系统授权的 `content://` URI，经缩放及方向校正后在应用私有缓存暂存。用户点击识别才启动 OCR。分享、桌面入口和通知操作使用明确的应用路由，应用锁通过后才显示账本或待确认内容。 [App Widgets](https://developer.android.com/develop/ui/views/appwidgets) · [Android 快捷方式](https://developer.android.com/develop/ui/compose/system/shortcuts/creating-shortcuts) · [接收分享](https://developer.android.com/develop/ui/compose/sharing/receive)
- 固定 Tesseract4Android 4.9.0 标准构建（Apache-2.0）。从官方项目的 JitPack 坐标取得原 AAR 随仓库保存，运行时无需 JitPack。验证 TessBaseAPI 的实际包名、初始化、分段和释放方法。项目支持 Android API 21+；应用最低 SDK 由现有 Flutter 配置决定。该 AAR 包含 Tesseract 5.5.1（Apache-2.0）、Leptonica 1.85.0（BSD-2-Clause）、libjpeg v9f（IJG）与 libpng 1.6.48（libpng-2.0）。模型为 tessdata_fast 4.1.0 的简体中文和英文（Apache-2.0），随 APK 本地分发；引擎和模型许可随安装包分发。 [固定版本源码及文档](https://github.com/adaptech-cz/Tesseract4Android/tree/15c534717b1cb58261b58d4e4c1200c7f81f668c) · [简中及英文模型](https://github.com/tesseract-ocr/tessdata_fast/tree/65727574dfcd264acbb0c3e07860e4e9e9b22185) · [Leptonica 许可证](https://github.com/DanBloomberg/leptonica/blob/1.85.0/leptonica-license.txt) · [libpng 许可证](https://github.com/pnggroup/libpng/blob/v1.6.48/LICENSE) · [IJG 源码归档](https://www.ijg.org/files/jpegsrc.v9f.tar.gz)
- This software is based in part on the work of the Independent JPEG Group.
- SHA-256：AAR `bce5d6413a1a5ae3d7240033fbbc851ba3217d0a08d9769400e17a077f42cb2a`，简中模型 `a5fcb6f0db1e1d6d8522f39db4e848f05984669172e584e8d76b6b3141e1f730`，英文模型 `7d4322bd2a7749724879683fc3912cb542f19906c83bcc1a52132556427170b2`。Android 主机测试额外使用 JUnit 4.13.2（EPL-1.0）及 hamcrest-core 1.3（BSD-3-Clause），属于测试配置。 [JUnit 许可证](https://github.com/junit-team/junit4/blob/r4.13.2/LICENSE-junit.txt) · [Hamcrest 发布归档](https://repo.maven.apache.org/maven2/org/hamcrest/hamcrest-core/1.3/)
- 支付通知同时要求应用内选择与 Android 专项授权。仅检查微信和支付宝包名下有明确普通人民币收支语义的通知，摘要、歧义金额、转账和退款跳过。识别规则以公开样例及合成夹具覆盖，支付厂商可随版本更改通知。Android 也会对部分敏感通知做内容遮盖。 [通知监听 API](https://developer.android.com/reference/android/service/notification/NotificationListenerService) · [微信支付通知说明](https://main.qcloudimg.com/raw/document/product/pdf/569_8686_cn.pdf) · [公开通知解析样例](https://github.com/DykiSensei/seamless-bookkeeping) · [Android 15 通知隐私](https://developer.android.com/about/versions/15/behavior-changes-all#otp-redaction)
- 每日和信用还款使用持久化单次 JobScheduler，调度依据本地时钟和通知权限；重启、改时区、改时间及应用恢复时重算。当天超时可补发，同一类型同一本地日只通知一次；还款日短月取月底。同一天多个信用账户合并成不含余额或账户名称的提醒，点击跳转资产页。周期账单保留原有维护任务。省电策略、厂商后台管控、通知渠道屏蔽或强行停止可使提醒延迟或遗漏。 [JobInfo.Builder](https://developer.android.com/reference/android/app/job/JobInfo.Builder) · [Android 通知权限](https://developer.android.com/develop/ui/compose/notifications/notification-permission)

## 阶段 10

- 首页流水、筛选结果和回收站使用按可见范围构建的 sliver 列表，继续通过稳定游标访问 SQLite。日期、金额和批量筛选共用分页。首页日小计与日历复用收支分录聚合，仍在同一读事务中取得分页和全日小计，保留本地日界线、退款冲减与整数精度。
- 文本搜索先一次性找到账户名、分类名、合并目标和标签名匹配的 ID。只有名称命中时才在候选账单上检查关联。备注仍用 SQLite 字面子串匹配，保留百分号等字面搜索和日期、金额、账本等组合筛选。SQLite 已有版本支持 MATERIALIZED，真实 Android 构建和 Drift 查询通过。
- 主导航切换以轻微位移过渡，降低整屏透明混合。键盘打开且底栏收起时暂停 Prism 宿主采样。普通详情按系统预测性返回事件的左右边缘和进度位移缩放，快记录入保留底部滑动。减少动态效果时保持直接切换。
- Profile 工具入口为 `tool/performance_main.dart`，按 Flutter 构建目标选择专用包名 `dev.localfinance.accounting.benchmark`。运行时验证私有目录后才启动测试入口。安装前核验 APK 包名，合成数据、端口和性能产物在独立沙箱及本机忽略目录。测量依据 Profile 帧时间、DevTools 时间线和 Android 启动事件。 [Flutter 性能分析](https://docs.flutter.dev/perf/ui-performance) · [DevTools Performance](https://docs.flutter.dev/tools/devtools/performance) · [Android 预测性返回](https://docs.flutter.dev/platform-integration/android/predictive-back)

## 阶段 11

- 外观、语言和账本默认账户存入 Android 私有 SharedPreferences。首次构建按保存值初始化，写入按顺序确认。失败时界面回到最近一次已保存的状态。账本默认账户只参与新草稿选择，已保存草稿及指定转账来源优先，归档或不存在的账户自动跳过。
- Android 原生配置桥接使用 Flutter 背景任务队列。触感开关控制 Flutter Android 引擎用于系统触感的 DecorView 设置。应用版本来自包管理器；关于页合并 Flutter 许可证列表、OCR 许可及上游 Prism NOTICE。 [Flutter Android PlatformPlugin](https://github.com/flutter/flutter/blob/4d35714800/engine/src/flutter/shell/platform/android/io/flutter/plugin/platform/PlatformPlugin.java) · [Prism UI 0.1.3 NOTICE](https://github.com/chen08209/prism_ui/blob/v0.1.3/NOTICE)
- 依用户选择保留原开发标识生成未签名 Release。Release 入口隐藏 Playground 和原型路由，Flutter 构建的 Release 注册表排除调试集成插件。正式签名和 GPL 分发方案需要确认。 [发布候选验收](RELEASE_ACCEPTANCE.md)

## 发布前产品体验审计

- 保留 Prism 宿主、四项目的地、快记按钮及常规尺寸下的弹簧透镜。窄窗口和放大字号采用同一玻璃材质下的分项选中样式，给每个图标和标签独立空间。短屏先展示金额和键盘，极短窗口使用一条滚动路径到达保存及其余控件。
- 流水分页与汇总共享 SQL 条件，合计按账本币种分开。统计下钻明确拆分贡献与整笔金额。跨账本迁移在原事务按完整分类路径建映射。历史预算、模板和周期规则引用参与分类删除校验。
- 本地清空前确认 WebDAV 已断开，继续由数据库事务排除运行中的同步任务。附件同步区分远端已发布事件和本地待上传序列，允许旧备份重放。变更沿用 SQLite v8 及锁定依赖。

## 全场景动效升级

- 以 Flutter / Prism / go_router 实际架构承接全局 Motion System。常用时长为 120/220/320 ms，局部控件、页面和弹簧落点复用集中配置。Android 观察系统 Animator duration scale，本机减弱动效、平台禁用动画及零比例走即时状态。非标准比例的底栏用能缩放时常的 Prism 玻璃表面和自有移动透镜。
- 保留分支栈、输入控件和滚动位置。预测性返回和底部把手共用路由进度，确认从当前进度反向，保持上下层一致；触点取消独立回到原状态。仅活跃分支与离场分支能绘制，底层玻璃在键盘及其他路由覆盖时暂停采样。
- 账务操作和定量值采用现有仓储事务、整数格式化和账务口径。淡出内容隔离触摸焦点与语义，金额遮蔽和锁屏瞬时生效。没有新增业务数据、依赖或数据库迁移。 [复扫矩阵](MOTION_AUDIT.md)

## 产品级体验整改

- 流水分类汇总按匹配的拆分金额计算，原账及排序保留完整凭证。月度首页和进行中的报表截至当地当天，报告用相同已历天数计算比较段，并保留已结束周期的完整区间。净资产沿用分录经济方向，现况估值使用账户手动汇率，历史使用分录入账汇率。
- 保持 SQLite v8 与现有依赖。新退款和修改退款日期不能早于原支出。存量日期、已有还款规则和同步协议不重写。预算删除按最新修订执行，后续剩余及结转派生重算。
- 系统无衬线负责中文与拉丁混排，统一字号、字重、金额特性和点击区域。单选对话改用行式列表。底栏在所有宽度共用手势和弹簧透镜，保留 Prism 背景采样与设备降级。 [覆盖矩阵](PRODUCT_AUDIT.md#产品级整改与覆盖矩阵)

## 视觉参考重构

- 最近一次底栏改版由 `7e84ccb` 引入。从其父提交 `712e11b` 直接恢复 `ledger_dock.dart`、`ledger_shell.dart` 及原 58 dp 高度。页面字体和主题颜色由新全局样式提供。现有业务、账本结构和同步协议沿用。
- 原 LedgerType 没有指定字体，Flutter Text、EditableText 和 Prism 组件分别依赖其继承环境与系统字体。在应用、Prism 和自定义 token 统一字体源，打包 Inter、Noto Sans SC 与各自 SIL OFL 1.1 文件，并登记到应用许可证视图。无新增 Dart 运行时依赖。[Inter 上游](https://github.com/google/fonts/tree/main/ofl/inter) · [Noto Sans SC 上游](https://github.com/google/fonts/tree/main/ofl/notosanssc)


## 录屏专项 UI 与动效

- 共享转场以实际可见的账单行或缩略图为起点，在目标路由内部裁切容器及内容。源位置来自渲染对象，不保留组件上下文或栅格快照。删除、尺寸变化、离屏及深链落入普通页面转场。
- 通过 Flutter 的预测性返回观察器驱动当前路由的 Navigator 控制器。预先读取现有返回限制，同一控制器负责自定义进出、手势、取消和提交。路由保留稳定的组件父级，输入和滚动状态跨过渡持续存在。
- 底栏维持 `a13444a` 所用的 Prism 底栏源码，改动在导航宿主的采样时点、透明度与可操作性。账务、数据、权限、同步协议和依赖保持现有版本。 [实现及覆盖](MOTION_AUDIT.md#录屏专项整改--2026-12-03)

## UI 与动效专项重构

- 路由在最终尺寸布局详情与查看器。渲染层分别绘制容器、固定尺寸的页面内容和配对视觉。账单使用图标、分类、金额三个槽位，附件按插值后的宽高比重算裁切。配对视觉使用同帧布局坐标，目标控件的合成透明层在飞行期间隐藏对应视觉。源位置、视口和目标可见性决定能否共享。
- 账单列表经 ViewModel 预读详情与目录。预读上限为 120 ms，超时或目标不可用时以常规页面打开。附件解码成功后再启动查看器。已加载详情在账务修订期间保留，读取失败仍支持重试。
- Navigator 控制器继续负责路由提交。程序进入、程序退出、手势直连、取消和确认使用各自的映射。边缘方向改变容器的中段轨迹，起止坐标由源和目标决定。快记、对话和普通页面分别使用垂直位移、局部浮入和短距离滑入。
- 底栏可绘制状态由路由覆盖、键盘过渡、可见高度和最终透明度共同决定。导航宿主用它同步 Prism 采样与底栏离场，并在覆盖期间隔离触摸、焦点和语义。58 dp 基础高度和现有透镜由原底栏组件提供。

## 快记界面与动效专项

- 分类树沿用目录中的父级、颜色与图标。一级网格按需构建，所属类型与分支各自记录滚动位置。二级与更深层分类使用同一横向选择区，极短窗口允许随网格滚动到达。
- 快记共用固定顶部、自适应中间视口和底部操作区。键盘与交易信息在紧凑窗口可滚动，保存始终位于末行。备注与汇率采用原有输入弹层处理系统键盘，抽屉在弹层后保持稳定。
- 同币种交换保持原金额与汇率，跨币种交换按转出和转入币种对调金额与汇率。继续沿用既有精确金额、保存事务和重复提交保护。
- 类型、分类分支和状态提示使用集中动效参数。抽屉与遮罩由同一路由进度协调，入口使用现有的导航宿主和 Prism 底栏。草稿正常关闭时自动保留，持久化失败时关闭会请求确认。

## 首页卡片弹性交互

- 从 KernelSU 录屏量测卡片边缘、背景和回弹时间。以卡片尺寸的比例设定形变，单个透视平面同步绘制圆角、边框和内容。手势距离经饱和函数映射到位移，连续弹簧保留位置和速度。长按停稳后暂停逐帧更新。
- 手势竞技场优先响应普通纵向滚动，横向拖动取得卡片控制权后可连续换向。月度概览静止按住 260 ms 后也可直接沿任意方向拖动。预算采用较轻的形变，保留 Prism 的点按、键盘和语义激活，长按策略允许由卡片内容决定。
- 动画时长和减弱动效沿用现有动效配置。分支失活、路由覆盖及应用失去前台时清除当前形变。卡片内容使用独立绘制边界，底色按当前主题提供按压反馈。 [逐帧量测和回归记录](TESTING.md#首页卡片弹性交互)

## 设置页面专项整改

- 共享滚动视口先扣除系统状态栏。固定标题和表单操作区在视口外布局，连接设置额外扣除键盘占用区域。「我的」通过滚动尺寸驱动固定标题收缩，底部避让沿用现有底栏尺寸。常规路由与共享转场降级路径使用实底横移，继续由现有 Navigator 控制器驱动出入和预测性返回。
- 复用 Prism Switch 和 Checkbox，以及原有行式单选。设置页和账务管理表单使用相同的触摸与语义规则。长管理弹窗固定标题与提交操作，屏幕剩余空间用于滚动字段。
- 云偏好与连接页共用原生安全存储来源，写入确认后更新可观察配置。连接检测继续使用 WebDAV 随机探针目录。恢复沿用归档原始密钥和本地安全快照。成功时间取本机已有任务日志。前台操作显示实际阶段，后台增量状态读取既有租约。SQLite、远端路径约定和加密封装沿用现有实现。

## 核心功能专项修复

- 自动 WebDAV 任务依据应用默认网络的能力执行流量策略。状态不明或 VPN 无法确认 Wi-Fi 承载时，自动仅 Wi-Fi 任务等待。手动请求在网络状态获取失败时仍尝试发起 HTTPS，并显示请求诊断。远端布局、同步包及加密格式保持兼容。
- CSV 以文件内容及记录位置生成来源键，微信和支付宝导入继续按平台作用域哈希交易号。旧通用指纹用于提示历史冲突。覆盖通过版本校验、账务用例和 Outbox 更新同一账单。完全一致的分录和标签保留现有版本。单行财务校验失败时回滚该行，显式取消或事务失败回滚整个批次。
- Excel 97–2003 读取限 OLE/BIFF8。设置文件大小、解压规模、工作表、行和单元格上限。XLSX 文本字段以内联字符串保存，CSV 对风险前缀做转义。便携账单与完整备份有独立入口。[Microsoft BIFF 规范](https://download.microsoft.com/download/5/0/1/501ED102-E53F-4CE0-AA6B-B0F93629DDC6/Office/Excel97-2007BinaryFileFormat%28xls%29Specification.pdf)
- SQLite v9 增加识图字段和本机候选图片表。图片清理按最后一个关联候选处理，并限制缓存总量为 24 MiB。快照从便携库清除识图内容和草稿，保留可供 v8 读取的归档结构。账务、删除标记及同步版本继续沿用现有表。
- Tesseract、ML Kit 和 PaddleOCR 的非同平台性能数据不互相替代。生产继续使用已有 Tesseract 本地依赖。替换引擎须有更广泛的样本与设备证据。[ML Kit Android 文档](https://developers.google.cn/ml-kit/vision/text-recognition/v2/android?hl=en) · [PaddleOCR 模型文档](https://rapidai.github.io/RapidOCRDocs/main/en/model_list/)

## 全局动效统一

- 大型概览由 `LedgerBalancePanel` 统一提供双轴弹性。短横拖直接跟手，长按后可以沿纵向拖动，先发生的竖向滑动保留页面滚动权。小型卡片按尺寸降低形变。无底色的管理组使用原有表面的绘制变换，绘制范围与命中范围各自保持原有约束。
- 跟手和压感复用 `LedgerMotion` 的幅度、时长与减弱动效。移动只改变变换，底色由单独的按压进度触发重绘。双线性采样限带裁切的主概览，平面目录使用普通变换。图表绘制区、输入焦点、原生键盘和玻璃底栏沿用自身控制链。
- 统计区间及粒度切换时，在同一账本和币种内保持图表实例，采用上一个完整结果直到新查询返回。等待期间旧范围不会发起下钻。账本或币种改变及查询失败清除旧结果。金额遮蔽直接移除金额及进度的绘制。
- 确定型进度按真实分子和总量绘制，共用于预算、账单导入和识图。备份、WebDAV 继续显示已知阶段和已有结果。动画不参与财务写入和任务提交。


## 顶部导航统一

- `WidgetsApp` 使用全屏页面与透明状态栏，当前页面无需 `Scaffold` 补偿。常规路由的 `LedgerScroll` 消费系统安全区一次，固定页头、滚动视口和表单操作共享横向约束。系统图标根据主题过渡中正在绘制的背景亮度选择颜色。底部导航的系统安全区、位置和玻璃采样沿用现有实现。
- 原首页、统计与资产把导航放在普通列表项里，滚动会把标题和操作完全移出视口，露出刚好被视口顶边裁切的概览。我的使用独立的 `SliverResizingHeader`，部分二级页也把返回放进列表。四个主页面现统一使用 Flutter 的浮动、固定 `SliverPersistentHeader`，从同一滚动位置计算标题大小和高度。共用原生手势与惯性控制，减弱动效固定紧凑尺寸。长业务页面的返回和操作固定在正文视口之外。

## Android 发行更新

- 客户端使用既有 Dart HTTPS、crypto、cryptography 和 Riverpod。清单使用独立 Ed25519 签名，包身份及版本取 Android 元数据。更新偏好保存在 Android 私有配置，APK 分段保存在不参与系统备份的私有目录。
- APK 验证要求同包名、更高 versionCode、符合清单的版本名及最低 API、当前证书集合一致。系统安装会话通过显式非导出接收器回传状态。必要更新允许关闭和访问账单，保留系统确认及未知来源授权。
- GitHub Actions 先公开并匿名回读 APK，再原子推广已签名清单至独立分支。正式密钥缺失时保留可复核的候选包。 [协议与发布](ANDROID_RELEASE.md)
- 首版使用新的持久发行证书和独立 Ed25519 清单密钥。发行 Secrets 位于 GitHub `android-release`，公开证书指纹及清单公钥位于仓库级 Variables。已发布 APK 源码对应 `v0.1.0` 固定标签。工作流支持从 `main` 手动选取已有标签重试，保留原源码提交。

## 全量工程审计

- 退款的原币分摊不变时保留已入账的本位币折算。恢复时按原单最新日期校验。原生账单表格以可选列携带报销标记与到账类型，继续读取没有该列的表格。
- 按同步空间的 Inbox 操作 ID 确认已接收或发布的账务操作。旧快照恢复后的本地序号可能与远端发布顺序不同，按 ID 选待发送项。流格式与数据库结构保持兼容。设备轮询位置沿用同步状态表。
- 单选与确认只关闭仍处于栈顶的弹窗。导入期间保留显式取消入口。更新提示避开隐私锁和外层页面，导航返回首页后重新检查显示条件。
- 详情打开不以财务查询结束为前提。首个转场帧具备配对元素时使用共享转场，其余情况使用现有滑入和加载反馈。在过渡帧之间复用底栏子树，离屏后暂停其 ticker。
- 恢复及同步后的账本、目录与扩展数据由同一入口刷新。隐私监听仅响应锁状态，读取 Android 桌面入口期间被锁定时延后导航。发行沿用现有应用 ID、v9 库结构、正式证书和更新清单公钥。

## 图片识别记账专项

- 同图基线确认支付截图同时存在 OCR 字段漏读和解析未分单的问题。引擎替换为官方 PaddleOCR Android SDK 的 PP-OCRv6 tiny，复用其检测、裁切、识别和排序组件。模型、运行时与分发许可见 [OCR 源码调研](OCR_RESEARCH.md)。
- 日期未知时按候选存空值，时分单独保留。提现通过双账户转账入账，退款需指向原支出。商户记忆以账本、商户、方向为范围，账户还匹配之前确认的支付方式提示。SQLite v10 同步迁移候选及本地学习表，便携备份继续使用 v8。

## 稳定性与轻量化专项

- 主 Activity 从应用的 Android 包元数据发布最近任务名称和图标，避免 Flutter 本地化标题覆盖原生标识。窗口背景和失焦遮盖共用同一品牌资源。API 33+ 保持最近任务禁止截图，失焦以及用户开启的截图保护继续使用 `FLAG_SECURE`。启动器可根据隐私标记显示自己的占位图。
- 正式构建保留 Flutter 的 R8、资源收缩和 Android 原生符号分离。ONNX Runtime 1.21.1 按上游规则保留 JNI 反射类。OCR 模型、原生运行时、字体和 ABI 支持沿用现有版本。独立 ABI 包沿用通用包版本号及签名策略，ARM64 提供 Android 官方 JNI 压缩方式的下载包。[ONNX Runtime Android 构建](https://onnxruntime.ai/docs/build/android.html#note-proguard-rules-for-r8-minimization-android-app-builds-to-work)
- 前台和后台工作引擎在新进程启动时共用一次崩溃遗留清理，范围限已知工作目录、原生文件选择暂存、旧 OCR 模型和 Release 中不再使用的 Flutter 调试快照。实际工作继续在原有 `finally` 回收。WebDAV 回读边传边核对 SHA-256，SQLite 由自身检查点回收 WAL 空间。清理设置只操作更新缓存，备份和账务数据由其原有入口管理。

## 账单交互专项

- 账单行将首帧所需的标题、图标和金额随路由传入。详情与目录仍异步读取。共享动画沿用原有曲线，源行离屏时按原有页面横移过渡。返回时重新解析当前行位置，再由 Navigator 控制器处理普通和预测性返回。
- 长按使用 Prism 锚定弹层。复制在原账本创建独立草稿，预填日期、金额、账户、分类、拆分、汇率及备注。附件、标签和原账单的报销、退款关联保留在原账单。分类快捷操作适用于具备可选分类的单分类收支，拆分可在完整编辑页调整。

## Android 桌面小组件升级

- 兼容修复与新版功能共用 AppWidgetProvider、统一 RemoteViews、实例配置、图库和事件刷新。保持旧类组件标识。Pin 使用显式非导出成功接收器，验证回调属于当前请求和提供器后才落盘应用配置。
- 管理页沿用 Prism 和现有路由，在 Android 端用桌面渲染器生成预览。普通文本和点击使用原生视图，位图限背景与图表。AppWidget 的动态玻璃使用静态透明材质，沿用现有依赖。
- 储蓄基础采用实例目标加现有资产账户余额。报表从 Drift 读取并按范围合并，不增加业务数据库版本。金额和其他敏感内容服从应用全局隐私及实例配置。 [组件设计及兼容性](WIDGETS.md)

## 国内更新分发

- Gitee Releases 用于三种 ABI 产物与稳定签名清单，GitHub 同发相同 ABI 文件并保留通用包。可信清单并行读取，按 versionCode 选新版本，同版出现不同包时拒绝，用户可更改同版的源优先顺序。
- 发布流水线复用原流水线和签名。Gitee 先以预览发行作为暂存，验证匿名回读后同步 Ed25519 信封，再提升两站稳定入口。Gitee 的公开目标独立于 GitHub 的开发分支。 [发布流程](ANDROID_RELEASE.md)
- Gitee 实测可匿名完整下载 APK，部分下载链路忽略 Range。已下载分段先交给清单内其他同散列地址尝试续传。正式暂存前增加 Android Release Lint，保留未发布候选的标签和产物记录。

## 桌面小组件视觉重设计

- 将组件浏览、编辑器与已安装实例拆开。应用继续用 Prism 和现有页面过渡，Flutter 绘制界面控件，原生预览通道返回与 Launcher 同布局的卡片。主题缩略图独立限制输出尺寸，预览任务与桌面提交和实例管理分开排队。
- Android 系统原生无衬线负责中文字形回退及数字字宽。按真实字形测量金额，按宿主尺寸及系统字体缩放选择信息密度。背景和图表各自有位图上限，不引入新的字体包、渲染库或后台服务。 [源码对照及设计规范](WIDGETS.md#视觉与流程重设计)
