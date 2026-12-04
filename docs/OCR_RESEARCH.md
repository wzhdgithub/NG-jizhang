# 图片识别源码调研与选型

## 旧版失效点

在 `v0.1.1` 的 Android 原生入口复现用户提供的支付宝支付消息截图。Tesseract 读出了三个主金额，但漏掉三个时分及第一家商户，另一家商户有错字。旧版稀疏复读在较密集的页面跳过，数字区域复读只能补大字号金额。应用层将页面压成整段文本，只有出现「使用…支付」或相对日期时才拆卡。这个页面没有这些字段，「提现」又触发普通收支排除条件，最终没有候选。

## 参考源码

| 来源和版本 | 阅读的实现与取舍 |
| --- | --- |
| [BeeCount `67c2b54`](https://github.com/TNT-Likely/BeeCount/tree/67c2b544a1e954c686c5511ae239ded2ce374e05) | `pubspec.yaml`、`pubspec.lock`、`lib/services/ai/billing_image_service.dart`、`lib/ai/core/ai_extraction_engine.dart`、`lib/services/ai/ai_bookkeeper.dart` 及 `test/services/ai/billing_image_service_test.dart`。图片服务在本地生成识别副本，默认提取器走视觉供应商接口。也核对了 `3.9.0` 的仓库树及 OCR 演示。所查版本未找到可独立复用的 Flutter 中文 OCR 模型推理模块。其自定义许可证包含商业限制。 |
| [AutoAccounting `ed5c2ad`](https://github.com/AutoAccountingOrg/AutoAccounting/tree/ed5c2ad94b152f7351d76fcd33f9099a5f7532eb) | `ocr/build.gradle.kts`、`gradle/libs.versions.toml`、`ocr/…/OcrProcessor.kt`、`app/…/OcrService.kt`、`OcrTools.kt`、`server/…/OCRIntent.kt`、`JsExecutor.kt`、`RuleGenerator.kt` 及分类和 OCR 测试。该版本使用 PP-OCRv5 Mobile NCNN，实际初始化走 CPU，`OcrProcessor` 对外返回合并文本。规则执行器在独立 QuickJS Context 中注入 `data`。支付事件适配和截图入口的系统集成、规则运行环境以及 OCR 模型是不同层。仓库根为 GPL-3.0，OCR 封装的源码头引用不存在的 Apache 3.0，被依赖的 `equationl/paddleocr4android` v1.3.0 未找到覆盖封装代码的根许可证，本项目未分发它们。 |
| [RapidOcrAndroidOnnx `56c0044`](https://github.com/AutoAccountingOrg/RapidOcrAndroidOnnx/tree/56c004426248affff3f6273a161b7945249e79be) | `OcrLibrary/build.gradle`、`OcrEngine.kt`、`OcrResult.kt`、`OcrLite.cpp`、`OcrUtils.cpp`、`OcrResultUtils.cpp`、测试及 PP-OCRv3 det/rec/cls 模型目录。它提供 OpenCV/ONNX 的检测、裁切、方向分类及 CTC 识别，返回带位置的文本块，没有支付语义解析。Apache-2.0。Windows 对照由 RapidOCR 的 Python 发行包运行。 |
| [AutoRuleSubmit `0f4bdd5`](https://github.com/AutoAccountingOrg/AutoRuleSubmit/tree/0f4bdd500e96e9412a9c41c541dba4ceb0fde512) | MIT。`src/issue-test.js`、`src/release.js` 及 `package.json`。规则样本由提交端取回并交给规则仓库测试，属于发布和测试自动化。 |
| [autocoin `88b068b`](https://github.com/hnkjdaxzzq/autocoin/tree/88b068b2a9a33c3d51525ae16edf583fe7faa3aa) | MIT。`autocoin/services/image_recognizer.py`、`autocoin/parsers/`、`pyproject.toml`、`tests/test_image_recognizer.py` 和 `tests/test_parsers.py`。图片识别调用 OpenAI 或 Gemini，账单文件由独立解析器读取。第三方视觉调用和默认补日期的行为与本项目约束不同。 |
| [jizhang-helper `19f69f0`](https://github.com/Aaron-Cui-ZJU/jizhang-helper/tree/19f69f06ef694f3e42be31adfd767c06d67be8c0) | MIT。`jz/fetch/alipay.py`、`jz/fetch/wechat.py`、`jz/learn/trainer.py`、`jz/classify/labeler.py`、`requirements.txt`、`tests/test_parsers.py` 和 `tests/test_trainer.py`。它从导出账单提取结构化字段，从历史用户分类训练商户/说明关联。 |
| [一木记账截图导入手册](https://www.yimuapp.com/doc/import/screenshot.html) | 手册区分微信支付宝账单列表批量导入与第三方视觉识别。逐条复核可按商户记住分类、账户、账本。本项目采用逐条确认和账本范围内的商户记忆。 |

## 集成方案

- 直接复用 [官方 PaddleOCR Android SDK `5cf9233`](https://github.com/PaddlePaddle/PaddleOCR/tree/5cf92330404ea5860077b488557bdce2268e980e/deploy/ppocr-android/ppocr-sdk/src/main/java/com/paddle/ocr)，保留源码版权头及 Apache-2.0 许可证。复用其图像预处理、DB 检测后处理、四边形裁切、ONNX 推理和 CTC 解码。Android 适配分片读取长图、保留原图坐标并合并跨片重叠文本。CPU 两线程，模型只在识别期间加载。
- 模型使用官方 [PP-OCRv6 tiny 检测](https://huggingface.co/PaddlePaddle/PP-OCRv6_tiny_det_onnx/tree/2ba1506c0380b8f0b03dd142459aac66d4421f6c)及 [PP-OCRv6 tiny 识别](https://huggingface.co/PaddlePaddle/PP-OCRv6_tiny_rec_onnx/tree/2612ab37152ae0a677521bae4e1e3d4fb4cf7c30) 的同名 BOS 渠道发行包，模型及字典约 6.25 MB，Apache-2.0。固定 ONNX Runtime Android 1.21.1（MIT）和 OpenCV Android 4.12.0（Apache-2.0）。JNI 包含本项目的三种发行 ABI。版本 1.21.1 的许可证与第三方声明取自对应版本的官方 Python 发行包。应用内开源声明包含 OCR 源码、模型和运行时声明。 [ONNX Runtime Maven 坐标](https://central.sonatype.com/artifact/com.microsoft.onnxruntime/onnxruntime-android/1.21.1) · [OpenCV 源码](https://github.com/opencv/opencv/tree/4.12.0)
- 支付解析留在 Dart。按交易状态、临近金额、商户和时分划分消息，按行解析有方向的账单金额，详情及小票复用现有精确金额、时间和去重逻辑。过滤金额干扰行。金额、日期或账户不全时进入逐笔复核。转账选择两端账户，退款明确关联原支出，写入沿用已校验的复式分录事务。
- 相册批选、系统分享、待确认与图片预览继续使用现有入口。修正记录按账本、商户、交易方向保存，账户建议还核对支付方式提示。候选和记忆都属于本机数据，从同步和便携备份排除。识别引擎、模型替换后移除旧版 Tesseract 打包内容。
