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
