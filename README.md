# NG 记账

Android 本地优先个人记账软件，支持收支、转账、退款、多账本、分类标签、预算、统计及本地备份。可选 WebDAV 备份与同步。正式发行版支持 Android 7.0（API 24）及以上，应用 ID 为 `dev.localfinance.accounting`。 [下载](https://github.com/wzhdgithub/NG-jizhang/releases)

开发基线为 Flutter 3.50.1、Dart 3.14.0、JDK 21 和 Android SDK Platform 36。用现有 SDK，在当前终端配置 `PATH`、`JAVA_HOME` 和 `ANDROID_HOME`。锁文件使用 Flutter 中国镜像，以下环境变量仅作用于当前终端。

```powershell
$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

开发版可从「我的 → 玻璃实验室」打开 Playground，也可运行 `flutter run -t lib/playground_main.dart`。项目约定和验证见 [AGENTS.md](AGENTS.md)、[进度](docs/PROGRESS.md) 和 [测试](docs/TESTING.md)。

## 许可证与对应源码

NG 记账的项目源码按 GNU GPL 3.0（仅此版本，`GPL-3.0-only`）授权。第三方组件及素材沿用各自的许可和声明。每个 Release 提供对应发行标签的源码归档。SDK 与依赖版本、内置 OCR 上游源码以及 APK 构建说明见发布文档。 [GNU GPL 3.0 正文](LICENSE) · [Android 发行文档](docs/ANDROID_RELEASE.md) · [第三方组件](docs/RELEASE_ACCEPTANCE.md#分发许可)
