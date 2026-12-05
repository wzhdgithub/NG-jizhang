# Android 桌面小组件

管理入口位于「我的 → Android 系统集成 → 管理桌面小组件」。系统支持时可从管理页提交添加请求，否则在桌面长按空白处，从小组件列表拖出 NG 记账。已有实例可从管理页选择后重新配置，支持重配置的启动器也可打开同一页面。管理页显示的尺寸用于预览，实际格数由启动器决定。

## 组件与数据范围

| 组件 | 预览尺寸 | 内容 |
| --- | --- | --- |
| 记一笔 | 3×1、4×2 | 快记与识图入口，沿用旧 Widget Provider 标识 |
| 识图记账 | 2×1、2×2 | 进入原有离线识图和待确认 |
| 今日支出 | 2×2 | 本地自然日净支出、普通账单笔数、快捷记支出 |
| 月度收支 | 4×2 | 本月收入、净支出和结余 |
| 预算进度 | 2×2、4×2 | 正在执行的总预算或指定预算、含结转金额和已用比例 |
| 记账日记 | 2×2、4×2 | 按普通收支、退款和转账日期去重，显示累计、连续和本周打卡 |
| 消费趋势 | 2×2、4×2 | 本周、本月或今年的净支出柱图与同期变动 |
| 资产概览 | 2×2、4×2 | 与统计页同口径，使用入账历史折算值计算期末净资产和走势 |
| 消费分类 | 2×2、4×2 | 与统计页同口径，环图按正净支出分类计算占比，其余正净支出合并为「其他」 |
| 最近账单 | 4×2、4×4 | 在所选周期显示近期账单，支持逐行打开详情 |
| 快捷记账工具栏 | 4×1、4×2 | 支出、收入、识图与转账四个入口 |
| 攒钱目标 | 2×2、4×2 | 在组件中配置目标名称、金额和资产账户，以该账户原币余额计算进度 |

涉及金额合计的全部账本汇总按选定本位币分组。记账日记可跨币种计算日期，最近账单可跨币种列出原账本计价。攒钱目标配置随桌面实例保存，账务继续在已有账户管理。恢复默认后需要重新选择关联账户与目标。点开组件涉及账务时，沿用应用锁。启用应用锁或全局金额隐藏后，桌面停止显示账务数据和图表。实例也可单独隐藏。主卡点击和独立快捷按钮分别配置或保留原有功能。

## 外观和实现

六种主题共用原生主题参数和布局。浅色、深色及跟随系统独立于配色选项。动态主题在 Android 12 起使用系统配色，旧版使用类别默认色。半透明玻璃通过颜色、描边和低透明度装饰绘制，成本与壁纸截图和实时模糊无关。自定义图片使用系统文件选择器，可调缩放和横纵裁剪位置，叠加深色覆盖层稳定文字对比度。图片等比例采样到最长边 640 像素，JPEG 内容哈希去重，私有目录最多 12 MB。配置替换与删除会回收无引用图片，未使用的选择草稿会过期清理。

桌面和管理页共用 Android RemoteViews、文本、间距、图表和点击配置。宽版月度收支用三列，紧凑版用纵向。目标宽版有环图，紧凑版使用进度条。最近账单按实际高度决定行数。放大系统字号或在较短的格子中，优先保留文字与操作。Android 12 起使用 Launcher 回报的尺寸，最多提交两套有界视图。旧系统使用宽高选项与横竖布局组合。金额一直以精确最小单位聚合，只有图表坐标和比例需要浮点转换。

本次沿用 RemoteViews。Glance 最终也派发 RemoteViews，仍受宿主布局、启动器和位图传输约束。本项目已有原生提供器与 Flutter 管理界面，Glance 会增加 Compose 和组件状态集成成本。折线、柱状、环图、波形与背景由有界原生画布绘制，文字和操作保留 Android 视图与辅助功能语义。未新增 Dart 或 Gradle 运行时依赖。

### 视觉与流程重设计

| 参考及检查版本 | 实际检查的实现 | 本项目采用的做法 |
| --- | --- | --- |
| [Tessera](https://github.com/MalicKAbdullah/tessera/tree/2dbdd0ce29) · MIT | `Engine.kt` 的实例与宿主尺寸分发、`Renderer.kt` 的 Canvas 位图预算、`Fonts.kt` 字体回退、`BatteryHistoryChart.kt` 的图文主次、Flutter `native_preview.dart`、商店和编辑器以及宽版历史图截图 | 共用原生渲染入口和真实宿主尺寸。保留 Android 原生标题、金额和快捷操作来支持字号及辅助功能。图库和编辑器用同一张原生视图的不同像素上限。 |
| [Material Photo Widget](https://github.com/fibelatti/photo-widget/tree/07ffbacd62) · Apache-2.0 | `PhotoWidgetConfigureScreen.kt` 的预览、独立操作区和分组页签，`PhotoCropScreen.kt` 的交互，`PhotoWidgetPinningCache.kt` 的系统回执边界，及其应用商店编辑截图 | 让实时预览先于设置。选图、缩放及拖动放在原预览中，保留可用键盘和读屏操作的数值控制。 |
| [Smartspacer](https://github.com/KieronQuinn/Smartspacer/tree/895c048bfc) · 应用 GPL-3.0，SDK Apache-2.0 | `SmartspacerAppWidgetProvider.kt` 的尺寸与删除回调，`AppWidgetRepository.kt` 的宿主能力检查与尺寸选择，`WidgetRepository.kt` 的实例渲染，以及官方设置截图 | 继续由已发布的 Provider 处理启动器回执，保持配置按实例和受限桥接任务隔离。 |
| [Glanceboard](https://github.com/Nielk74/glanceboard/tree/e8d1423) · MIT | `BentoGridLayout.java` 的跨列、`MainActivity.java` 里选择器的原生预览外观、`DashboardPreferences.java` 与 `docs/glanceboard.png` | 按内容比例在商店安排双列或通栏，保留自然尺寸差异，让实际组件成为主要点按区域。 |

[Widgetsmith](https://widgetsmith.app/widgetsmith-faq) 的主题、组件和实例分开，[Color Widgets](https://colorwidgets.app/) 使用可扫描的主题图像，[ColorOS 手册](https://s3.ap-southeast-1.amazonaws.com/sgp-sow-cms-oppo-com/cms/userManual/manual/f888f4f6-4f81-4759-8aaa-115f25e31bb4/ColorOS_14.0_User_Manual_V1.0_20231227.pdf#page=22) 展示启动器独立的选择与添加，[Realbyte Money Manager](https://realbyteapps.com/xe/) 和 [Monefy](https://play.google.com/store/apps/details?id=com.monefy.app.lite) 提供了快速录入与收支信息优先级参考。没有将上游代码、字体、图像或专有界面带入应用。

当前原生规范以 25 dp 外圆角为基准，条形布局保留 8 dp 内距，紧凑和宽版使用 13／16 dp。标题、金额、说明分别采用系统 sans-serif medium、带等宽数字特性的 medium 和 regular。金额按实际字形与列宽选择字号，系统文字放大时优先保留必要信息。收入、支出和结余分别使用语义色与默认高对比文字；预算和目标上限只用于图形填充，文本仍保留真实比例。纯色主题采用低饱和底色，动态、柔和、深色、玻璃和图片各有独立的材质处理。主题缩略图调用同一预览桥，省略大量内置背景。服务端和启动器未参与应用内图片裁剪。

参考 Android 官方 [添加和配置](https://developer.android.com/develop/ui/views/appwidgets/configuration)、[尺寸适配](https://developer.android.com/develop/ui/views/appwidgets/layouts)、[AppWidgetManager](https://developer.android.com/reference/android/appwidget/AppWidgetManager#requestPinAppWidget(android.content.ComponentName,%20android.os.Bundle,%20android.app.PendingIntent))、[Glance](https://developer.android.com/develop/ui/compose/glance) 及 [官方 RemoteViews 示例](https://github.com/android/user-interface-samples/blob/main/AppWidget/README.md)。调研 [My Expenses](https://github.com/mtotschnig/MyExpenses)（GPL-3.0）提供的账务桌面入口和 [Breezy Weather](https://github.com/breezy-weather/breezy-weather)（LGPL-3.0）按需刷新、多个尺寸的原生信息卡。对照 My Expenses 按实例加载配置及观察数据变化，以及 Breezy Weather 的宿主尺寸解析和配置 Activity。实现未引入第三方代码或资源。 [My Expenses Provider](https://github.com/mtotschnig/MyExpenses/blob/master/myExpenses/src/main/java/org/totschnig/myexpenses/widget/BaseWidget.kt) · [My Expenses 数据观察](https://github.com/mtotschnig/MyExpenses/blob/master/myExpenses/src/main/java/org/totschnig/myexpenses/widget/WidgetObserver.kt) · [Breezy Weather 尺寸解析](https://github.com/breezy-weather/breezy-weather/blob/main/app/src/main/kotlin/org/breezyweather/remoteviews/common/WidgetSizeUtils.kt) · [Breezy Weather 配置](https://github.com/breezy-weather/breezy-weather/blob/main/app/src/main/kotlin/org/breezyweather/remoteviews/config/AbstractWidgetConfigActivity.kt)

## 添加结果与诊断

旧代码只将 `requestPinAppWidget` 的布尔值返回 Flutter，且成功回调为空。该布尔值只能表示系统是否接下请求。用户取消时 Android 不回调，因此旧代码无法确认实际绑定或识别无回执。这个源码问题可以独立确认，黑屏的触发点则需要故障设备的系统日志确认。

新的流程校验 API、Launcher 能力与 Activity 前台状态。发送请求时暂存一个有有效期的配置，成功回调携带实例 ID 并验证归属，随后提交到该实例。Android 12 起成功回调使用带显式目标、唯一标记、一次性的可变 PendingIntent，以允许系统填入实例 ID；普通点击使用不可变 PendingIntent。配置 Activity 进入时先返回取消结果，保存后才向宿主确认。回到应用时如果仍没有绑定回执，可显示结果未知并提示检查桌面。主动添加返回失败或无法使用时始终可以手动添加。没有按设备型号走不同代码路径。

诊断可在故障设备通过 `adb logcat -s LedgerWidgets AppWidgetService ActivityTaskManager` 查看。应用日志只记录 SDK、Launcher、音频模式、前后台状态、操作标签和异常类型。音频模式仅供复现时关联通话场景，应用不请求通话或悬浮窗权限。对需要外场验证的设备同时记录系统版本、桌面版本、是否通话或有悬浮层，以及手动添加是否成功。

## 刷新机制

Flutter 正常账务、目录和预算修订共用事件合并机制。定时记账和后台同步完成也提交刷新事件。一个本地快照批次复用 Drift 连接和相同范围的查询，按实例配置发布，避免晚返回的旧查询覆盖新配置。无需新增业务表或独立数据库。桌面尺寸调整复用当前快照。时间、时区、语言、重启和升级广播通过原生入口更新。次日使用一项持久的 JobScheduler 任务尽力刷新，受系统省电策略和强制停止的限制。壁纸、深浅色和系统配置会在宿主更新、应用配置回调或下一次渲染时重算。没有前台常驻服务、轮询或精确闹钟。

验收命令、设备、截图和数据详见 [测试记录](TESTING.md#桌面小组件升级)。
