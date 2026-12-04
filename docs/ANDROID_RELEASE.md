# Android 应用更新与发布

应用显示 Android 包管理器提供的名称、版本、构建号、包名和最低 API。当前正式构建沿用应用 ID `dev.localfinance.accounting`，名称为「NG 记账」。发布标签、`pubspec.yaml` 及最终 APK 的版本必须对应。

## 发布配置

项目源码按 GPL-3.0-only 授权，正式发行随 Release 提供对应标签的源码。后续更新继续使用首版发行证书。开发版如果使用不同证书，Android 会拒绝覆盖安装，可通过应用内备份和恢复迁移账本。 [许可证](../LICENSE) · [第三方许可和对应源码](RELEASE_ACCEPTANCE.md#分发许可)

在仓库的 `android-release` 环境保存下表 Secrets，在仓库级 Actions 设置保存下表 Variables。工作流使用 GitHub 给当前作业分配的 `GITHUB_TOKEN` 和 `contents: write` 权限。 [GitHub Actions Secrets](https://docs.github.com/en/actions/how-tos/write-workflows/choose-what-workflows-do/use-secrets)

| 类型 | 名称 | 值 |
| --- | --- | --- |
| Secret | `RELEASE_KEYSTORE_BASE64` | 已有发行 keystore 的 Base64。 |
| Secret | `RELEASE_STORE_PASSWORD` | keystore 密码。 |
| Secret | `RELEASE_KEY_ALIAS` | 已有发行私钥的别名。 |
| Secret | `RELEASE_KEY_PASSWORD` | 该别名对应的密码。 |
| Secret | `UPDATE_MANIFEST_PRIVATE_KEY` | 独立的 Ed25519 更新清单私钥，PKCS#8 PEM。 |
| Variable | `UPDATE_PUBLIC_KEY` | 同一 Ed25519 密钥的 32 字节原始公钥，以标准 Base64 编码。APK 内置此值。 |
| Variable | `RELEASE_CERT_SHA256` | 已有发行证书的 SHA-256 指纹，64 位十六进制且省略分隔符。通过已发布 APK 的 `apksigner verify --print-certs` 核对。 |
| Variable，可选 | `ACCOUNTING_UPDATE_PRIMARY`、`ACCOUNTING_UPDATE_FALLBACK` | 完整 HTTPS 清单 URL。主源默认使用本仓库 `updates/stable.json` 的 GitHub Raw URL。备用源可留空。 |
| Variable，可选 | `APK_FALLBACK_URLS` | 当前发行版备用 APK 完整 HTTPS URL 的 JSON 数组。最多三个，默认空数组。 |
| Variable，可选 | `MINIMUM_SUPPORTED_VERSION_CODE` | 默认 `1`。低于此值的版本按必要更新提示。 |
| Variable，可选 | `FORCE_UPDATE` | 默认 `false`。仅在确认兼容性或安全需求后设为 `true`。 |

发布者可使用其现有的更新签名材料。首次建立清单签名机制时，由发布者在仓库外保管独立 Ed25519 私钥。Node.js 可将私钥导出为 `pkcs8` PEM，并通过 `createPublicKey(key).export({format: 'jwk'}).x` 取得 Base64URL 公钥字段。用 `Buffer.from(x, 'base64url').toString('base64')` 转换成 Variable 要求的标准 Base64。保管好私钥备份。当前客户端保守地要求 APK 的实际签名证书集合相同，签名轮换需要独立兼容性设计和设备验收。更换内置清单公钥也需要受旧公钥信任的过渡构建。

## 标签发布

1. 完成分发许可和设备验收。在 `pubspec.yaml` 设置实际的 `version: X.Y.Z+N`，将本次发布说明写入 `docs/releases/vX.Y.Z.md`，合入 `main`。后续新 APK 使用严格递增的整数 `N`。
2. 确认仓库具备匿名 Releases 及 Raw 访问能力，环境已配置。在将要发布的 `main` 提交上创建并推送 `vX.Y.Z`。此操作触发正式发布。
3. Actions 构建正式签名通用 APK 和 ARM64、ARMv7、x86_64 独立安装包，核对包名、标签版本、证书、APK 对齐和 SHA-256，上传 APK 和校验文件至草稿 Release。公布 Release 后以普通匿名 HTTPS 请求完整下载四个 APK，并再次核对摘要与签名。若配置 APK 备用源，则逐个核对镜像已可匿名下载且字节一致。
4. 工作流使用 GitHub 记录的 `publishedAt` 和版本说明签署清单。通过 GitHub API 原子更新 `updates/stable.json`，首次发布自动建独立分支。同版本重跑只允许相同 APK，失败时已有清单继续有效。若 Release 已公开而清单推广失败，修复配置后重跑现有作业会复用已发布的 APK。 [GitHub Releases](https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository)

如需使用 `main` 上修复后的工作流恢复发布，可手动选择已有的版本标签。工作流从标签读取并构建源码，校验该标签对应提交属于 `main` 历史。

本地 Debug 构建可使用设备原有的调试签名。没有正式签名变量时，常规 Release 构建输出未签名包。若要求本地构建正式包，使用环境变量 `ACCOUNTING_RELEASE_KEYSTORE`、`ACCOUNTING_STORE_PASSWORD`、`ACCOUNTING_KEY_ALIAS`、`ACCOUNTING_KEY_PASSWORD`、`ACCOUNTING_REQUIRE_RELEASE_SIGNING=true`，并传入与环境一致的 Dart Defines。工作流默认锁定 Flutter 3.50.1、JDK 21、Android API 36、Build Tools 36.0.0 和 NDK 28.2.13676358。依赖来源匹配仓库中的 `pubspec.lock`。

- 手动下载按设备 ABI 选择 `ng-jizhang-arm64-v8a.apk`、`ng-jizhang-armeabi-v7a.apk` 或 `ng-jizhang-x86_64.apk`。`ng-jizhang.apk` 支持三种架构，稳定更新清单保留它供旧版和无匹配架构的设备下载。所有 APK 使用相同应用 ID、版本号和发行证书。
- 本地生成独立安装包使用 `flutter build apk --release --split-per-abi`。发布用 ARM64 包额外通过 `ORG_GRADLE_PROJECT_ledgerCompactArm64=true` 和 `flutter build apk --release --target-platform android-arm64 --split-per-abi` 构建。它压缩 APK 中的 JNI 库，Android 安装时会解压，因此安装占用大于 ARM64 直载包。通用、ARMv7 和 x86_64 发行件继续直接从 APK 加载 JNI 库。

## 清单协议 1

清单外层 JSON 有两个字段。 `payload` 是载荷的 UTF-8 原始字节的 Base64，`signature` 是同一字节序列 Ed25519 签名的 Base64。签名验证先于载荷解析。如下为载荷字段。

| 字段 | 类型及规则 |
| --- | --- |
| `schemaVersion` | 整数，当前为 `1`。 |
| `channel` | 字符串，正式版为 `stable`。客户端只接受构建所配置的频道。 |
| `packageName` | 字符串，必须与本机应用 ID 一致。 |
| `versionName` | 字符串，对用户显示，与 APK 元数据一致。 |
| `versionCode` | 正整数，比较更新的依据，与 APK 元数据一致。 |
| `publishedAt` | UTC ISO 8601 发布时间。 |
| `releaseNotes` | 纯文本显示，最多 16,000 字符。 |
| `apkUrl`、`fallbackApkUrls` | 主地址和有序备用地址，必须为 HTTPS。 |
| `apkBytes` | 安装包长度。服务无法提供时可为 `null`。正式工作流从实际文件获取字节数。 |
| `sha256` | 安装包 SHA-256，小写十六进制 64 字符。 |
| `apkVariants` | 可选。以 ABI 为键的安装包对象，每项包含 `apkUrl`、`fallbackApkUrls`、`apkBytes` 和 `sha256`。签名时核对每个包的版本、最低 API 和实际 ABI。 |
| `minimumAndroidApi` | APK 的真实最低 Android API。 |
| `minimumSupportedVersionCode` | 仍受支持的最低应用构建号。 |
| `forceUpdate` | 布尔值，省略时默认关闭。 |

清单及 APK 请求逐跳验证 HTTPS，接受系统信任的证书，每条源有连接、响应或流读取超时。备用配置源必须提供同一可信密钥签名的清单。任何配置镜像都应同步保存原始签名信封。备用 APK 可以来自独立的 HTTPS 主机，只要内容与已签名清单一致。构建参数 `ACCOUNTING_UPDATE_CHANNEL` 可为隔离测试构建选择其他频道，同时配置独立的主源和公钥。正式工作流只发布 `stable`。

## 客户端行为

- 冷启动首帧后异步检查，自动请求间隔 12 小时。缓存保留已验证的清单，并拒绝回退到较低发布号。手动检查可以重新联网。普通更新可跳过单个 versionCode。「稍后更新」延后 12 小时提示。必要更新不提供跳过，抽屉可随时返回本地账单。
- 从 `0.1.4` 起，按 Android `SUPPORTED_ABIS` 的优先顺序选择清单中匹配的独立安装包。旧清单或无匹配时使用通用包。下载、续传和校验均使用所选包的摘要及长度。同一发布号不能更换任意架构包。`0.1.3` 及更早版本只读取通用包字段，用户也可用对应架构的签名 APK 覆盖升级一次。
- 下载由应用级 Riverpod 控制器持有。关页后继续，在 Android 保留应用进程时可在后台运行。进程被系统终止后，可重新检查并恢复私有目录中保存的分段。范围响应校验 Content-Range。服务忽略 Range 时自动完整重传。取消保留当前分段。缓存只保留一个安装包或分段，七天过期，已安装版本的缓存随下次验证清单清理。下载期间检查容量并为安装暂存预留空间。「我的 → 存储占用」可清理空闲更新缓存。
- SHA-256 验证传输字节。独立签名清单验证发布者信任，Android PackageManager 核对包元数据和证书，PackageInstaller 提供系统安装确认与最终签名验证。用户主动进入未知来源授权页，系统确认后才执行覆盖安装。 [Android PackageInstaller SessionParams](https://developer.android.com/reference/android/content/pm/PackageInstaller.SessionParams#setRequireUserAction(int))
- 仓库已公开，`android-release` 为正式发布环境。每个发行标签保留同版本的工作流、锁文件和构建说明，以便获得与 APK 对应的源码。详见 [发布候选验收](RELEASE_ACCEPTANCE.md)。
