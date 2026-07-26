# DisplayTune

[**简体中文**](README.md) · [English](README.en.md) · [文档目录](docs/index.md) ·
[兼容性](docs/monitor-compatibility.md) ·
[问题排查](docs/troubleshooting.md)

DisplayTune 是一个面向 macOS 13 及以上版本的 SwiftUI 菜单栏显示器工具，聚焦外接显示器
的分辨率、DDC/CI 硬件控制、ColorSync ICC、视觉匹配、iPhone 摄像头辅助匹配、
校色仪工作流和日夜自动化。

> **项目状态：公开测试版。** 分辨率和 ICC 操作已提供恢复机制，但 DDC/CI 依赖显示器、
> 接口、线材、扩展坞和 macOS 私有接口。第一次使用前请阅读
> [安全边界](#安全边界)。

![DisplayTune 菜单栏界面](docs/images/displaytune-menu.png)

## 功能概览

- 识别多台物理外接显示器，并按 VID、PID、序列号和产品名称保存独立配置。
- 自动区分 1080p、1440p、4K、5K、超宽屏和高刷新率显示器。
- 根据原生像素、宽高比、HiDPI 和刷新率推荐显示模式。
- 分辨率切换后显示 15 秒确认倒计时，超时自动回滚。
- 逐项探测 DDC/CI 亮度、对比度、R/G/B Gain，仅写入读取成功的 VCP。
- 在多显示器场景中匹配 Core Graphics 显示器与 IORegistry DDC 服务；映射不明确时禁止写入。
- 支持面板原生、sRGB 和 Display P3 三种色域目标。
- 生成独立的 Mac Match、sRGB Target 和 Apple Display P3 ICC。
- 将视觉白点、RGB 和 Gamma 修正保存为 ICC 的 `3 × 256` 点 VCGT。
- 提供与 Mac 内建屏或另一台参考显示器并排比较的视觉匹配向导。
- 提供自动寻色：循环扫描 RGB、亮度和 Gamma，用户满意时停止并保存。
- 支持直接使用 macOS Continuity Camera 依次测量参考屏和外接屏。
- 使用 10 个灰阶/彩色色块拟合白点、Gamma、亮度比和 `3 × 3` RGB 修正矩阵。
- 提供 iOS 16+ TrueDepth 配套应用，通过加密本地连接传输 RGB、质量和距离数据。
- 将相机白点/灰阶写入 VCGT，将多色修正写入 ICC `rXYZ/gXYZ/bXYZ`，并提供 20 秒回滚。
- 可通过 ArgyllCMS 接入实体校色仪。
- 支持登录时启动、显示器重连恢复和日夜定时。
- 内置可扩展的厂商/型号策略库，并为未知型号保留安全通用策略。

## 系统要求

| 项目 | 要求 |
|---|---|
| macOS | 13 Ventura 或更高版本 |
| 架构 | Apple Silicon 已验证；Intel 可编译，但 DDC 路径尚未实机验证 |
| 构建工具 | Xcode Command Line Tools、Swift 6 |
| iPhone 摄像头 | Continuity Camera 无需安装配套应用；TrueDepth 模式需要 iOS 16+ 和完整 Xcode |
| 校色仪 | 可选；需要实体硬件和 ArgyllCMS |
| DDC/CI | 显示器和连接链路必须支持；USB-C 扩展坞可能阻断 |

## 快速开始

```bash
cd DisplayTune

./scripts/check.sh
./scripts/build-app.sh
open dist/DisplayTune.app
```

建议将应用复制到 `/Applications` 后再开启“登录时启动”：

```bash
cp -R dist/DisplayTune.app /Applications/
open /Applications/DisplayTune.app
```

详细说明见[安装与构建](docs/installation.md)。

## 第一次使用

1. 在显示器 OSD 中开启 DDC/CI。
2. 临时关闭 Night Shift、True Tone、HDR、低蓝光、动态对比和自动亮度。
3. 点击菜单栏中的 DisplayTune 图标并选择目标显示器。
4. 检查显示器名称、VID/PID、原生像素和 DDC 匹配状态。
5. 点击刷新按钮，等待五项 VCP 分别完成探测。
6. 先使用“一键 Mac 推荐配置”，确认色彩目标和推荐分辨率。
7. 点击“保存并应用”；如果切换了分辨率，请在 15 秒内确认保留。
8. 需要进一步匹配时，打开“显示器校准”，选择视觉匹配、iPhone 摄像头或实体校色仪。

完整工作流见[使用指南](docs/usage.md)。

## 色彩目标怎么选

| 目标 | 适合场景 | 说明 |
|---|---|---|
| 面板原生 | 有原厂/实测 ICC、摄影和专业工作流 | 保留面板原色，由 ICC 描述真实显示器 |
| sRGB | 网页、办公、普通 SDR 内容 | 兼容性最好，但会限制广色域目标 |
| Display P3 | 原生色域接近 P3 的广色域显示器 | 不能让窄色域面板产生物理上不存在的颜色 |

厂商菜单中的 `DCI-P3` 不一定等于 Apple Display P3。详细原理和限制见
[色彩管理](docs/color-management.md)。

## DDC/CI 安全模型

DisplayTune 当前使用以下 VCP：

| 参数 | VCP |
|---|---|
| 亮度 | `0x10` |
| 对比度 | `0x12` |
| Red Gain | `0x16` |
| Green Gain | `0x18` |
| Blue Gain | `0x1A` |

应用不会根据品牌猜测 VCP 支持，也不会猜测最大值。某项功能只有在当前显示器、当前输入
和当前连接链路上读取成功后才允许写入。多显示器 DDC 映射存在歧义时，所有硬件写入都会
被禁用。

实现细节见 [DDC/CI 设计](docs/ddc-ci.md)。

## 显示器策略库

匹配顺序：

```text
VID + PID 精确匹配
→ 产品名称回退
→ 1080p / 1440p / 4K / 5K / 超宽屏通用策略
```

首批收录 Dell、LG、GIGABYTE、BenQ、ASUS、Samsung、AOC、Philips、ViewSonic、
HP、Lenovo、MSI 和 Acer 的代表型号。策略库只提供识别、分辨率和 OSD 起始建议；
DDC 写入权限仍来自运行时逐项探测。

查看完整列表：[显示器兼容性与策略数据](docs/monitor-compatibility.md)。

## iPhone 摄像头辅助匹配

校色窗口的 **iPhone 摄像头** 页面提供三个逐步增强的阶段：

1. **Continuity Camera：**不安装 iPhone App，macOS 直接把 iPhone 当作外接摄像头。
2. **ICC 多色矩阵：**自动显示 10 个色块，拟合白点、灰阶、亮度和 `3 × 3` RGB 修正矩阵。
3. **TrueDepth 配套应用：**仓库包含
   `iOSCompanion/DisplayTuneCamera.xcodeproj`，可把距离和画面质量一起传回 Mac。

推荐先选择“匹配 Mac 内建屏”：对内建屏完成一轮测量后，将 iPhone 移到外接显示器前，
保持相同距离和角度，再继续第二轮。结果保存到独立 ICC，并启动 20 秒确认倒计时；
未确认会恢复之前的 ICC、GPU LUT 和可选 DDC 硬件亮度。

相机匹配属于 **Beta 相对匹配**。iPhone 摄像头不是标准色度计，其光谱响应、自动图像处理、
屏幕 PWM、环境光和观察角度都会带来误差。详细步骤见
[iPhone 摄像头辅助匹配](docs/iphone-camera-calibration.md)。

## 校色仪

“校色仪”不是纯软件模拟，而是 USB 光学测量硬件。DisplayTune 通过 ArgyllCMS 调用
`dispcal` 和 `spotread`：

```bash
brew install argyll-cms
```

需要连接 Calibrite、X-Rite、Datacolor Spyder 等受 ArgyllCMS 支持的设备。没有硬件时
仍可使用视觉匹配和自动寻色，但结果不属于测量级校准。

![DisplayTune 视觉匹配与校色窗口](docs/images/displaytune-calibration.png)

## 安全边界

- DDC 使用 macOS 中未公开保证稳定性的 IOKit/IOAVService 路径，系统更新后可能失效。
- ICC 和软件 Gamma 主要影响使用 ColorSync 的 SDR 内容；HDR、游戏或视频管线可能绕过。
- 软件无法测量面板老化、背光光谱、环境光和个体视觉差异。
- iPhone 摄像头只能做相对辅助匹配，不能输出可信 Delta E 或替代实体校色仪。
- 自动寻色只是在安全范围内扫描参数，不会判断“客观正确颜色”。
- 使用视觉匹配前请固定参考显示器亮度，并确保两块屏幕显示相同色域内容。
- 对摄影、印刷、影视调色等高要求用途，应使用实体校色仪生成当前显示器和当前接口的 ICC。
- 项目目前没有官方 Developer ID 公证发行版；自行构建版本采用 ad-hoc 签名。

## 文档

- [文档目录](docs/index.md)
- [安装与构建](docs/installation.md)
- [使用指南](docs/usage.md)
- [架构说明](docs/architecture.md)
- [色彩管理](docs/color-management.md)
- [DDC/CI 设计](docs/ddc-ci.md)
- [显示器兼容性](docs/monitor-compatibility.md)
- [问题排查](docs/troubleshooting.md)
- [开发指南](docs/development.md)
- [路线图](docs/roadmap.md)
- [致谢与参考项目](docs/acknowledgements.md)
- [安全策略](SECURITY.md)

## 开发和测试

```bash
./scripts/check.sh
```

该脚本依次执行：

```bash
swift run DisplayTuneCoreChecks
swift run DisplayTuneICCChecks
swift run DisplayTuneCameraChecks
./scripts/check-ios-companion.sh
swift build -Xswiftc -warnings-as-errors
```

贡献新型号策略前，请同时添加 EDID 匹配测试，并明确标注 VCP 证据等级。参见
[贡献指南](CONTRIBUTING.md)。

## 贡献

欢迎提交：

- 新显示器 VID/PID 和不同接口的 EDID 别名
- 实际 VCP 读取结果
- Apple Silicon 和 Intel Mac 的兼容性报告
- 扩展坞、转接器和线材兼容性报告
- ICC、ColorSync、分辨率切换和睡眠唤醒问题
- 文档、翻译和无障碍改进

提交前请阅读 [CONTRIBUTING.md](CONTRIBUTING.md) 和
[CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)。

## 版本

当前版本：**0.8.0（Build 13）**

变更记录见 [CHANGELOG.md](CHANGELOG.md)。

## 许可证

DisplayTune 以 [MIT License](LICENSE) 开源。
