# DisplayTune 文档

[返回项目首页](../README.md)

本文档面向 DisplayTune 的用户、显示器兼容性贡献者和开发者。项目仍处于公开测试阶段，
请先了解 DDC/CI、ColorSync 和软件校准的适用范围，再将其用于重要工作流。

## 我应该先看哪一页

| 你的目标 | 推荐文档 |
|---|---|
| 从源码构建并安装 | [安装与构建](installation.md) |
| 完成第一次配置 | [使用指南](usage.md) |
| 使用 iPhone 摄像头辅助匹配 | [iPhone 摄像头辅助匹配](iphone-camera-calibration.md) |
| 解决颜色、DDC 或分辨率问题 | [问题排查](troubleshooting.md) |
| 理解 ICC、VCGT、sRGB 和 Display P3 | [色彩管理](color-management.md) |
| 判断扩展坞或显示器是否支持 DDC | [DDC/CI 设计](ddc-ci.md) |
| 查看已收录品牌、VID/PID 和 OSD 建议 | [显示器兼容性](monitor-compatibility.md) |
| 阅读代码或开发新功能 | [架构说明](architecture.md)与[开发指南](development.md) |
| 贡献新显示器策略 | [贡献指南](../CONTRIBUTING.md) |
| 查看计划中的能力 | [路线图](roadmap.md) |

## 用户文档

- [安装与构建](installation.md)：系统要求、源码构建、应用打包、签名和 ArgyllCMS。
- [使用指南](usage.md)：显示器选择、推荐配置、分辨率、DDC、视觉匹配、校色仪和自动化。
- [iPhone 摄像头辅助匹配](iphone-camera-calibration.md)：Continuity Camera、ICC 多色矩阵、
  TrueDepth 配套应用、配对、质量判断和恢复。
- [色彩管理](color-management.md)：解释“显示得像 Mac”和“测量准确”为什么不是同一件事。
- [DDC/CI 设计](ddc-ci.md)：VCP 探测、多显示器映射、安全写入和连接链路限制。
- [问题排查](troubleshooting.md)：按症状定位常见故障，并说明如何恢复系统设置。

## 开发者文档

- [架构说明](architecture.md)：模块职责、状态流、持久化和安全边界。
- [开发指南](development.md)：本地命令、检查程序、策略扩展方法和发布清单。
- [显示器兼容性](monitor-compatibility.md)：当前策略数据、证据等级和 OSD 起点。
- [路线图](roadmap.md)：候选方向，不代表交付承诺。
- [致谢与参考项目](acknowledgements.md)：调研参考和外部工具。

## 项目治理

- [贡献指南](../CONTRIBUTING.md)
- [行为准则](../CODE_OF_CONDUCT.md)
- [安全策略](../SECURITY.md)
- [变更记录](../CHANGELOG.md)
- [MIT License](../LICENSE)

## 当前边界

- macOS 13 Ventura 及以上。
- Apple Silicon 已进行硬件验证；Intel 的 DDC 路径仍需要社区实机报告。
- DDC 依赖未公开保证稳定性的 macOS IOKit/IOAVService 符号。
- 软件视觉匹配不能替代实体校色仪。
- 项目不包含互联网服务、遥测或云端账户；可选 iPhone 配套应用只使用加密本地对等连接。
- 当前没有官方 Developer ID 签名和 Apple 公证发行版。
