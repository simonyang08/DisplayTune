# 贡献指南

感谢你帮助改进 DisplayTune。显示器控制涉及真实硬件、私有 macOS 接口和可能造成黑屏或
控制错屏的操作，因此本项目优先考虑可验证证据、保守默认值和可恢复性。

提交前请阅读：

- [行为准则](CODE_OF_CONDUCT.md)
- [开发指南](docs/development.md)
- [DDC/CI 设计](docs/ddc-ci.md)
- [显示器兼容性与策略数据](docs/monitor-compatibility.md)

## 可以贡献什么

- Bug 修复和可复现报告；
- 新显示器 VID/PID、EDID 别名和 OSD 建议；
- 各连接方式下的独立 VCP 读取结果；
- Apple Silicon、Intel、扩展坞、KVM 和转接器兼容性；
- 分辨率、HiDPI、高刷和多显示器模式推荐；
- ICC、ColorSync、VCGT 和 ArgyllCMS 工作流；
- 文档、翻译、可访问性和 UI 改进。

## 本地准备

```bash
cd DisplayTune
./scripts/check.sh
./scripts/build-app.sh
```

项目要求 macOS 13+、Swift 6 和 Xcode Command Line Tools。硬件 DDC 变更需要实际显示器
验证；没有硬件时仍可贡献纯逻辑和文档。

## 分支和 Pull Request

1. 从最新 `main` 创建短生命周期分支。
2. 每个 PR 聚焦一个问题。
3. 保持提交信息清晰，说明“为什么改”，而不只描述文件变化。
4. 添加或更新检查程序和文档。
5. 填写 PR 模板中的硬件、安全和隐私检查项。
6. 确认 CI 通过后再请求评审。

提交前运行：

```bash
./scripts/check.sh
./scripts/build-app.sh
codesign --verify --deep --strict --verbose=2 dist/DisplayTune.app
```

## 显示器兼容性证据

新增策略时请提供尽可能完整的证据：

- Mac 型号、芯片和 macOS 版本；
- 显示器完整销售型号和固件；
- 输入类型与完整连接链路；
- EDID 厂商代码/VID 和 Product ID/PID；
- 当前逻辑/像素分辨率、刷新率和 HiDPI；
- DDC 映射状态；
- `0x10`、`0x12`、`0x16`、`0x18`、`0x1A` 各自的读取结果；
- OSD 色彩模式和影响 DDC 的设置；
- capabilities dump、公开数据库或厂商手册来源。

### 不接受的做法

- 仅因 OSD 中有某个滑块就标记对应 VCP 支持；
- 根据同品牌或同系列猜测 PID；
- 猜测 VCP 最大值；
- 让策略数据绕过运行时读取；
- 用单个测试样本声称所有固件、输入和扩展坞均支持；
- 强制按 IORegistry 枚举顺序控制多台显示器。

证据等级：

- **A**：实机读取或完整 capabilities dump。
- **B**：社区 DDC 数据库型号配置或具体功能报告。
- **C**：EDID 与厂商 OSD 资料可信，但 VCP 未完整验证。

## 代码风格

- 遵循现有 Swift 风格和命名。
- UI 状态由 `DisplayManager` 在 `MainActor` 上协调。
- 硬件 I/O 不阻塞主线程。
- 新操作必须有明确不可用状态、失败消息和恢复路径。
- 保持旧配置可解码；为新增 `Codable` 字段提供默认值。
- 避免无关格式化和大范围重命名。

## 测试要求

- 核心策略、模式和调度逻辑添加到 `DisplayTuneCoreChecks`。
- ICC、VCGT、ColorSync 和解析变更添加到 `DisplayTuneICCChecks`。
- DDC 变更需要描述硬件矩阵和失败模式。
- UI 变更至少手动验证目标显示器切换、不可用状态和恢复操作。

## 文档和隐私

提交前扫描：

```bash
rg -n '/Users/|/var/folders|password|secret|api[_-]?key' .
```

不要提交：

- `.build/`、`dist/`、`artifacts/`；
- ICC、Argyll 测量文件和本机日志；
- 显示器序列号、用户名、个人绝对路径；
- 包含桌面、聊天、文件列表或账户信息的完整截图。

截图应裁剪到 DisplayTune 界面，并在提交前检查角落、背景和窗口标题。

## 安全问题

可能导致任意代码执行、越权、错误控制其他显示器或敏感信息泄露的问题，请不要先发布公开
issue。按照 [SECURITY.md](SECURITY.md) 使用私密报告流程。

## 许可证

从 GitHub 克隆你的 fork 后，提交代码、文档或数据即表示你有权提供这些内容，并同意其按本项目的
[MIT License](LICENSE) 发布。
