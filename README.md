# 记账（开发版）

Android 本地优先个人记账软件。当前工程使用临时应用 ID `dev.localfinance.accounting`。阶段 02 提供 Drift 账务基础，Android 开发版启动时初始化应用私有 SQLite。四个主页面、快记和玻璃实验室仍提供标记清楚的界面原型。

开发基线为 Flutter 3.50.1、Dart 3.14.0、JDK 21 和 Android SDK Platform 36。用现有 SDK，在当前终端配置 `PATH`、`JAVA_HOME` 和 `ANDROID_HOME`。锁文件使用 Flutter 中国镜像，以下环境变量仅作用于当前终端。

```powershell
$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

在应用的「我的 → 玻璃实验室」打开 Playground，也可从独立入口运行 `flutter run -t lib/playground_main.dart`。签名、正式应用标识和分发许可证待发布决策。项目约定见 [AGENTS.md](AGENTS.md)，阶段状态与验证记录见 [进度](docs/PROGRESS.md) 和 [测试](docs/TESTING.md)。
