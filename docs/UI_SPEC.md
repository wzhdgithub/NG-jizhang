# UI 与液态玻璃

以 Prism 的主题、组件、排版和触感为基础。在设计系统内维护配色、字体/字重、间距、圆角、图标、透明度、玻璃及动效 tokens。金额使用 tabular figures；深色和浅色分别验收。保留清晰信息层级，限制卡片、渐变、玻璃覆盖范围和投影，支持字号放大与减弱动态效果。

## Prism 0.1.3 研究

| 能力 | 源码结论 |
| --- | --- |
| 应用与主题 | 无 `PrismScope`。可用 `PrismApp`、`Theme`、`ThemeData`、`ColorScheme.fromSeed` 和 `ViewScope`。`PrismApp` 内部使用传统 `WidgetsApp`，未暴露 Router 配置。阶段 00 用 `WidgetsApp.router` 加 Prism 主题及独立探针。后续按实际使用的组件接入 `UiLocalizations` 等依赖。 |
| 材质 | `LiquidGlass` 以 `LiquidGlassStyle` 控制厚度、折射、着色和边缘高光。`LiquidGlassScope` 配置是否启用及 `standard` / `ultra`。 |
| 捕获 | `LiquidGlassHost` 在合成时采集其下方的场景，构建共享采样 atlas。场景中一个玻璃片只应有一个 Host。`LiquidGlassGroup` 可将玻璃件放在同一采样层。 |
| Shader | 发布包注册 `shaders/liquid_glass.frag`。宿主使用采样纹理及模糊纹理；Shader 含边缘法线、折射坐标偏移和高光。源码检查 `ImageFilter.isShaderFilterSupported`；不满足条件时可降级为霜化，记录为降级。 |
| 导航 | `NavigationDock` 管理布局与系统下方 inset。`FloatingNavigationBar` 使用 `destinations`、`selectedIndex`、`onSelected`，内部有按压、跟手移动、滑动释放选中、弹簧反馈。公开 API 未提供独立记账按钮、长按专用回调或自定义手势协调。 |

查阅发布包、同名 Git 标签和 README Quick start。v0.1.3 标签与 pub 发布包均没有 `example/`；README 是可用的官方示例，标签含 `liquid_glass_host_test.dart` 等实现测试。阶段 00 以较小的背景采样探针验证 Android 渲染链路。 [官方 API](https://pub.dev/documentation/prism_ui/0.1.3/prism_ui/) · [v0.1.3 源码与示例片段](https://github.com/chen08209/prism_ui/tree/v0.1.3)。

## 阶段 01 验收

- 四项为账单、统计、资产、我的，右侧悬浮快记，预算从首页直达。账单含概览、流水和日历；统计含分析、分类和趋势；资产含账户、余额及负债；我的组织预算、账本和数据设置。
- 在路由 shell 持有稳定导航与共享 Host，正文滚动经过玻璃后方。先用 Prism 导航检验手势；需要扩展时保留 Prism 材质，只在设计系统内补长按、独立按钮和手势协调。
- 测试可见背景移动、模糊、折射、边缘高光、持续清晰的选中内容、按压、长按拖动、松手吸附与弹簧。核对窄屏、系统手势区、IME、切页、浅深色、动态取色、关闭玻璃和降级。关闭时用高对比度实体导航。
- 快记展开/收起、提交反馈、详情、选择器、滚动、抽屉、图表、搜索、主题和预测性返回遵循可中断动效。静止不得维持空转帧。
- Playground 独立可运行且有参数、动效与降级控制；Android 真机 Profile 检查 60/90/120Hz（按设备实际覆盖）、滚动与稳态。交付运行截图和 APK，等人工验收。

## 阶段 01 实现索引

- 设计 tokens 位于 `lib/design_system/tokens.dart`。浅色使用暖白底和森林绿余额区，深色使用深绿灰面和浅色语义文本。金额开启等宽数字特性。
- 底栏沿用 Prism 原生透镜。账单、统计、资产、我的共享一套悬浮组；主页面过渡只影响切入内容。快记单独从底部滑入，完成后显示临时反馈。原型的账单与资产明细、预算、日历、搜索和图表下钻均使用明确标记的示例。
- 在「我的 → 玻璃实验室」或从 `lib/playground_main.dart` 进入。移动采样背景可手工播放和暂停，折射、模糊及边缘高光可调，并可切换画布预设、主题、系统配色、材质与减弱动效。
- 真机验收检查透镜跟手和释放选中、滚动经过底栏、深浅色、实体底栏、快记左右触达、IME 及返回。在同一刷新率下用 Playground 的六秒采样比较动态玻璃、动态实体和静止区间。 [帧采样 API](https://api.flutter.dev/flutter/scheduler/SchedulerBinding/addTimingsCallback.html)。

## 阶段 04 管理界面

- 流水入口提供搜索、日历和筛选。搜索默认跨账本，筛选和日历可限定活动账本。按日期排序时分组显示，金额排序时保留行日期和账单类型。批量模式须先完成选择，再确认写操作。
- 「我的」提供账本、分类和标签管理。资产首页展示真实资产、负债和净值，账户详情提供历史流水、校准及对应的本金转账入口。

## 阶段 05 统计与预算

- 统计页明确账本、币种和时间段。趋势可点选单段并下钻，饼图和对应明细行均提供入口。精确金额、同比环比和日均支出以文字呈现。
- 首页与「我的」提供预算入口。预算按进行中、未来和历史排列，显示用量、剩余、结转、日均可用及超支。超支信息用文字与颜色共同表达。
