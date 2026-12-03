# 发布候选验收

当前候选使用「NG 记账」、用户提供的 Logo、版本 0.1.0+1、包名 `dev.localfinance.accounting`、minSdk 24 和 targetSdk 36。正式密钥仍由发布者保管。标签自动化、更新签名和备用源配置见 [Android 应用更新与发布](ANDROID_RELEASE.md)。正式发布还需确认匿名下载权限及分发许可。

阶段 11 之后的 [产品体验审计](PRODUCT_AUDIT.md) 记录了新版候选的修复、设备覆盖、仍待验收的功能和测试证据。

## 功能与数据

| 范围 | 已验证的实现与证据 | 发布验收待补 |
| --- | --- | --- |
| 记账、流水与分类 | 精确整数复式记账、退款、回收站、拆分、模板、草稿、日历与组合查询、两级分类和标签已有单元、Widget 和设备回归。十万条合成数据全量分页，并核对删账、恢复及余额。 | 核对常用分类及最近账户的使用频率排序，当前分类顺序和默认账户由配置控制。 |
| 资产、账本与统计 | 账户原币余额、历史汇率、本金区分、跨账本币种汇总、趋势与分类下钻、预算周期和结转已在先前及当前回归中覆盖。 | 任意账本与任意交易的跨账本迁移仍有财务兼容性限制，见数据模型。 |
| 扩展、提醒与系统入口 | 周期任务、报销、模板、附件、识图确认、桌面入口、每日和信用还款提醒已有自动及设备证据。OCR 两个模型随包。 | 真实支付通知模板及 ColorOS、HyperOS、OriginOS 后台送达需受控设备实测。 |
| 备份、CSV 和隐私 | 加密及明文归档可选，恢复事务保留安全快照。十万条压力测试验证加密归档、坏口令与第二库恢复。公开格式的微信和支付宝输入有夹具覆盖。 | 有授权的真实支付样本和系统强生物识别成功路径需补测。 |
| WebDAV | 分离完整备份与双向增量。回环 HTTPS 和独立数据库覆盖权限、回读、冲突、重复、断网及删除。 | 坚果云实地权限、移动网络与额度需要授权测试账号。 |
| 设置和关于 | 主题、玻璃、动效、系统色、自定义色、触感、语言和账本默认入账账户保存在本机。关于页读取实际安装包元数据，提供自动和手动更新、版本跳过和系统安装。 | 独立日期和金额格式偏好、全局默认币种仍待补齐。正式签名 APK 与实际 Releases 自动推广待验收。 |
| 体验、性能及设备 | 阶段 10 的 Redmi K20 Pro 90 Hz Profile、预测性返回、窄屏及大字验证和本阶段压力测试。 | 60 Hz、120 Hz、低版本 Android 和多厂商设备测试矩阵，及 16 KiB 页设备安装运行。 |

## 分发许可

- 核对锁定生产入口依赖图及本地安装包许可证。主体依赖包含 BSD、MIT、Apache-2.0、SQLite 公共领域和 GPL 第 3 版组件。二进制 APK 需要保留适用声明。Prism UI 0.1.3 的 GPL 正文经 Flutter 依赖许可证随包，上游 NOTICE 单独打包；应用内可阅读两者。 [Prism UI v0.1.3 许可证](https://github.com/chen08209/prism_ui/blob/v0.1.3/LICENSE) · [Prism UI v0.1.3 NOTICE](https://github.com/chen08209/prism_ui/blob/v0.1.3/NOTICE)
- Android OCR 归档及模型声明随包并可在关于页查看。Tesseract4Android、Tesseract 与模型为 Apache-2.0；Leptonica 为 BSD-2-Clause；libjpeg 与 libpng 的各自声明在包内，来源及校验见 [技术决策](DECISIONS.md#阶段-09)。
- 正式对外分发前需由权利人确认 GPL 兼容的发布方式、对应源码交付与构建说明，或取得覆盖所选分发方式的授权。当前没有为项目选择正式分发许可证。 [GNU GPL FAQ](https://www.gnu.org/licenses/gpl-faq.html#IfLibraryIsGPL)

## 构建与签名

- 使用锁定的 SDK 和依赖执行 `flutter build apk --release --target-platform android-arm,android-arm64,android-x64`。Flutter 在准备目标平台时为 Release 重新生成插件注册表。先构建 Debug 后直接以 `--no-pub` 生成 Release 可能复用调试注册表。
- 对候选包检查元数据、ABI、APK 与 ELF 对齐、运行时权限、非调试构建、模型和许可证。对未签名候选运行 `apksigner verify` 应明确报告无签名。Android 安装需要签名。 [Flutter Android 构建](https://docs.flutter.dev/deployment/android) · [Android 应用签名](https://developer.android.com/studio/publish/app-signing) · [Android 16 KiB 页支持](https://developer.android.com/guide/practices/page-sizes)
- 正式标识和签名一并确认后重新构建并核对签名证书。若包名或开发签名与正式包不同，使用应用内备份和恢复迁移。签名版本完成安装、升级、迁移、权限和基本工作流验证后再决定发布。
