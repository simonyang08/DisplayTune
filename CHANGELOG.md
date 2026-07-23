# Changelog

本项目的主要变更记录在此文件中。

格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循
[Semantic Versioning](https://semver.org/lang/zh-CN/)。

## [Unreleased]

### Planned

- 收集更多显示器、扩展坞和 Intel Mac 的实机兼容性报告。
- 建立正式签名、公证和 GitHub Release 流程。

## [0.7.1] - 2026-07-23

### Added

- 多显示器识别、每屏配置保存和重连自动恢复。
- 1080p、1440p、4K、5K、超宽屏和高刷新率分类。
- 基于原生像素、宽高比、HiDPI 和刷新率的推荐分辨率。
- 分辨率切换 15 秒确认倒计时和自动回滚。
- DDC/CI 亮度、对比度、Red/Green/Blue Gain 独立能力探测。
- Core Graphics 显示器到 IORegistry DDC 服务的安全映射状态。
- 面板原生、sRGB 和 Display P3 色域目标。
- Mac Match、sRGB Target 和 Apple Display P3 独立 ICC 生成。
- `3 × 256` 点 VCGT 视觉校正、GPU LUT 写入和回读验证。
- 与 Mac 内建屏或参考显示器并排比较的视觉匹配向导。
- 同时扫描 RGB、亮度和 Gamma 的自动寻色。
- 通过 ArgyllCMS 接入实体校色仪的测量工作流。
- 登录时启动和日夜自动切换。
- 13 个品牌、17 个型号家族的可扩展显示器策略种子。
- 中文项目文档、英文 README、贡献规范、Issue 模板和 macOS CI。

### Changed

- 型号策略不再作为 DDC 白名单；所有 VCP 必须在当前连接链路读取成功后才允许写入。
- 多显示器映射存在歧义时，DDC 自动进入只读安全状态。
- 一键 Mac 推荐配置默认保留对比度和 RGB Gain，仅在验证后调整背光。

### Fixed

- 修复菜单入口不明确导致“自动寻色 / 校色仪”难以发现的问题。
- 修复 ICC 只切换描述但视觉曲线未实际写入的工作流缺口。
- 构建脚本可正确写入自定义版本、构建号、Bundle ID 和最低系统版本。
