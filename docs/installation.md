# 安装与构建

[返回文档目录](index.md)

## 系统要求

| 项目 | 要求 |
|---|---|
| 操作系统 | macOS 13 Ventura 或更高版本 |
| 处理器 | Apple Silicon 已验证；Intel 可编译但 DDC 尚未实机验证 |
| 开发工具 | Xcode Command Line Tools、Swift 6 |
| iPhone 配套应用 | iOS 16+；构建、签名和真机安装需要完整 Xcode |
| 外接显示器 | 使用硬件控制时需要支持 DDC/CI |
| 校色仪 | 可选；需要实体设备和 ArgyllCMS |

确认开发工具：

```bash
xcode-select --install
swift --version
```

## 从源码运行

```bash
cd DisplayTune

./scripts/check.sh
./scripts/run-debug.sh
```

`swift run` 适合开发调试，但“登录时启动”依赖真正的 `.app` 包，因此在命令行运行时会显示
不可用。

## 构建应用包

```bash
./scripts/build-app.sh
open dist/DisplayTune.app
```

脚本会：

1. 执行 Swift release 构建。
2. 创建 `dist/DisplayTune.app`。
3. 生成 `Info.plist`。
4. 默认使用 ad-hoc 签名。

建议复制到 `/Applications` 后再设置登录启动：

```bash
cp -R dist/DisplayTune.app /Applications/
open /Applications/DisplayTune.app
```

首次打开未公证的自行构建应用时，可在 Finder 中右键应用并选择“打开”。不要下载来历不明
的预编译包，也不建议为了绕过 Gatekeeper 而全局关闭系统安全检查。

## 打包参数

`scripts/build-app.sh` 支持以下环境变量：

| 变量 | 默认值 | 用途 |
|---|---|---|
| `APP_VERSION` | `0.8.0` | `CFBundleShortVersionString` |
| `APP_BUILD` | `13` | `CFBundleVersion` |
| `BUNDLE_IDENTIFIER` | `local.superagent.DisplayTune` | 应用 Bundle ID |
| `MIN_MACOS_VERSION` | `13.0` | 最低系统版本 |
| `SIGN_IDENTITY` | `-` | `codesign` 身份，`-` 表示 ad-hoc |

示例：

```bash
APP_VERSION=0.8.0 \
APP_BUILD=13 \
BUNDLE_IDENTIFIER=com.example.DisplayTune \
SIGN_IDENTITY="Developer ID Application: Example Team (TEAMID)" \
./scripts/build-app.sh
```

使用正式签名身份时，脚本会启用 Hardened Runtime 并请求时间戳。正式发布仍需要开发者自行
完成 entitlements 审核、Apple 公证和 stapling；仓库目前不提供自动公证流程。

> 更改 Bundle ID 会创建新的偏好设置命名空间。希望保留当前本机配置时，请继续使用原
> Bundle ID；准备公开发行时，可在发布前确定永久 Bundle ID。

## 安装 iPhone TrueDepth 配套应用

Continuity Camera 模式不需要安装配套应用。只有需要 TrueDepth 距离提示和 iPhone 端
测量状态界面时，才需要：

```bash
open iOSCompanion/DisplayTuneCamera.xcodeproj
```

然后在 Xcode 中：

1. 选择 `DisplayTuneCamera` target。
2. 在 Signing & Capabilities 选择自己的开发团队。
3. 必要时修改 Bundle ID。
4. 连接 iOS 16 或更高版本的 iPhone。
5. 选择真机并运行。
6. 允许相机和本地网络权限。

仓库的检查脚本会在完整 Xcode 可用时构建 iOS Simulator，但 TrueDepth 与配对流程必须
在真机验证。详细使用见
[iPhone 摄像头辅助匹配](iphone-camera-calibration.md)。

## 安装 ArgyllCMS

只有准备使用实体校色仪时才需要：

```bash
brew install argyll-cms
```

验证：

```bash
dispcal -?
spotread -?
```

然后连接 USB 校色仪，在 DisplayTune 中打开“自动寻色 / 校色仪…”，切换到“校色仪
（硬件）”页面并重新检测。

ArgyllCMS 是独立外部工具，不会被打包进 DisplayTune。只安装软件而不连接光学测量硬件，
无法测量屏幕颜色。

## 卸载

1. 在 DisplayTune 中关闭“登录时启动”。
2. 退出应用并删除 `DisplayTune.app`。
3. 如需删除生成的 ICC，打开 `~/Library/ColorSync/Profiles/`，仅删除以
   `DisplayTune ` 开头且确认不再需要的文件。
4. 如需清除偏好设置，可删除对应 Bundle ID 的 `UserDefaults`。执行前建议先备份配置。

应用不会安装内核扩展、系统守护进程或网络服务。
