# 架构说明

[返回文档目录](index.md)

## 总览

DisplayTune 是一个 Swift Package 构建的 SwiftUI 菜单栏应用。代码分为核心纯逻辑、ICC
生成逻辑、macOS 应用层和两个可执行检查程序。项目当前没有第三方 Swift Package 依赖。

```mermaid
flowchart LR
    UI["SwiftUI 菜单与校色窗口"] --> Manager["DisplayManager"]
    Manager --> CG["Core Graphics<br/>显示器与分辨率"]
    Manager --> DDC["DDCController<br/>IOKit / IOAVService"]
    Manager --> CS["ColorProfileManager<br/>ColorSync"]
    Manager --> LUT["DisplayTransferController<br/>GPU LUT"]
    Manager --> Store["UserDefaults<br/>每屏配置与自动化"]
    Manager --> Policy["DisplayTuneCore<br/>分类、模式与策略"]
    Manager --> Argyll["ArgyllCMSManager<br/>外部 dispcal / spotread"]
    Manager --> Camera["CameraCalibrationManager<br/>Continuity Camera / iPhone peer"]
    Camera --> Protocol["DisplayTuneCameraProtocol<br/>采样、质量、矩阵解算、消息"]
    Camera --> iPhone["DisplayTuneCamera iOS<br/>TrueDepth / Multipeer"]
    CS --> ICC["DisplayTuneColorProfiles<br/>ICC / VCGT 生成与验证"]
    Policy --> Checks["DisplayTuneCoreChecks"]
    ICC --> ICCChecks["DisplayTuneICCChecks"]
```

## 模块

| 模块 | 主要职责 |
|---|---|
| `DisplayTune` | SwiftUI、App 生命周期、显示器枚举、DDC、ColorSync、LUT、自动化和 ArgyllCMS |
| `DisplayTuneCore` | 可测试的数据模型、显示器分类、模式推荐、DDC 能力和策略目录 |
| `DisplayTuneColorProfiles` | Mac Match、sRGB Target、Apple Display P3 ICC、VCGT、相机矩阵和 Argyll 输出解析 |
| `DisplayTuneCameraProtocol` | 跨 macOS/iOS 的相机数据模型、质量评估、矩阵解算和配对消息 |
| `DisplayTuneCoreChecks` | 不依赖测试框架的核心逻辑回归检查 |
| `DisplayTuneICCChecks` | ICC 生成、ColorSync 验证、VCGT 与解析逻辑检查 |
| `DisplayTuneCameraChecks` | 相机聚合、质量、矩阵拟合和消息编解码检查 |
| `iOSCompanion/DisplayTuneCamera` | iOS 16+ TrueDepth/前置摄像头和 Multipeer 配套应用 |

入口和包定义见 [`Package.swift`](../Package.swift)。

## 主状态流

```mermaid
sequenceDiagram
    participant App as AppDelegate / SwiftUI
    participant M as DisplayManager
    participant CG as CoreGraphics
    participant D as DDCController
    participant C as ColorSync
    participant S as ProfileStore

    App->>M: 启动
    M->>CG: 枚举活动显示器与模式
    M->>M: 解析 EDID 身份、显示器类型和策略
    M->>S: 读取该显示器保存的配置
    M->>D: 映射 IORegistry 服务并逐项读取 VCP
    D-->>M: 映射状态与每项能力
    M->>C: 读取当前 ICC
    M-->>App: 发布可观察状态
    App->>M: 保存并应用
    M->>CG: 切换模式并启动 15 秒回滚
    M->>C: 应用 ICC 并恢复 ColorSync LUT
    M->>D: 仅写入已探测且映射安全的 VCP
    M->>S: 保存配置
```

## 关键类型

- [`DisplayManager`](../Sources/DisplayTune/DisplayManager.swift)：应用协调器和单一 UI
  状态来源。
- [`DisplayDevice`](../Sources/DisplayTune/DisplayDevice.swift)：显示器身份、模式和策略。
- [`ModeSelection`](../Sources/DisplayTuneCore/ModeSelection.swift)：推荐分辨率排序。
- [`MonitorStrategyCatalog`](../Sources/DisplayTuneCore/MonitorStrategyCatalog.swift)：厂商和
  型号策略。
- [`DDCController`](../Sources/DisplayTune/DDCController.swift)：私有运行时加载、多显示器
  映射、VCP 读取/写入、校验和重试。
- [`ColorProfileManager`](../Sources/DisplayTune/ColorProfileManager.swift)：可用 ICC、选择、
  安装、ColorSync 应用和恢复。
- [`DisplayTransferController`](../Sources/DisplayTune/DisplayTransferController.swift)：
  捕获、写入和回读验证 GPU Gamma 表。
- [`ArgyllCMSManager`](../Sources/DisplayTune/ArgyllCMSManager.swift)：发现并运行外部测量工具。
- [`CameraCalibrationManager`](../Sources/DisplayTune/CameraCalibrationManager.swift)：参考屏/
  目标屏状态机、色块序列、采集重试和解算。
- [`ContinuityCameraManager`](../Sources/DisplayTune/ContinuityCameraManager.swift)：macOS
  AVFoundation 摄像头发现、预览、自动控制锁定和采样。
- [`CameraPeerReceiver`](../Sources/DisplayTune/CameraPeerReceiver.swift)：加密 Multipeer 广播、
  六位码验证和 iPhone 样本接收。
- [`CameraProfileCorrection`](../Sources/DisplayTuneColorProfiles/CameraProfileCorrection.swift)：
  将相机矩阵和 VCGT 写入并验证 ICC。

## 显示器身份和配置持久化

每台显示器的配置由 `ProfileStore` 以 JSON 编码保存到应用的 `UserDefaults`。身份键会使用
可获得的厂商 ID、产品 ID、序列号和名称；适配器隐藏序列号或改写 EDID 时，键可能改变。

保存内容包括：

- 推荐显示模式；
- 软件亮度和色温；
- DDC 亮度、对比度、RGB Gain；
- DDC 是否自动应用；
- 色域目标、ICC 选择和自定义 ICC 路径；
- 连接时是否自动恢复。

日夜时间表由 `AutomationStore` 单独保存。登录项由 `SMAppService.mainApp` 管理。

项目没有互联网客户端、遥测 SDK 或远程配置。iPhone 模式使用
MultipeerConnectivity 在本地网络发现设备，要求系统加密并增加六位应用层配对码。
传输的是数值样本，不是照片或视频。ICC 文件写入 `~/Library/ColorSync/Profiles/`；
ArgyllCMS 临时测量文件写入系统临时目录。

## 安全边界

### 分辨率

使用 Core Graphics session 配置切换，并保留原模式；未确认时 15 秒后回滚。应用异常终止、
系统崩溃或底层驱动失效仍可能超出该恢复机制。

### DDC

Core Graphics 显示器必须先与 IORegistry DDC 服务建立足够明确的映射。多显示器映射存在
歧义时禁止写入。每个 VCP 必须在当前链路读取成功，写入后重新探测。

### ICC 和 LUT

ICC 交给 ColorSync 关联到显示设备。临时视觉调整直接写 GPU LUT，并进行抽样回读验证。
视觉会话取消或应用退出时会尝试恢复开始前的 ICC 和 LUT。

相机校准在开始时备份当前生成 ICC 和每屏配置。保存后启动 20 秒倒计时；取消、超时或
窗口关闭会恢复 ICC、LUT、配置以及相机流程可选改动的 DDC 亮度。

### 并发

`DisplayManager` 运行在 `MainActor`。DDC I/O 和 ArgyllCMS 进程工作在后台，结果再发布到
主线程。DDC 服务和读取缓存由锁保护。

## 为什么检查程序是 executable

项目涉及 ColorSync、Core Graphics 和私有 DDC 运行时。当前回归检查使用三个可执行目标，
避免在不同 Xcode/SwiftPM 环境中引入额外测试宿主配置：

```bash
swift run DisplayTuneCoreChecks
swift run DisplayTuneICCChecks
swift run DisplayTuneCameraChecks
```

它们会在断言失败时返回非零退出码，因此可直接用于 CI。
