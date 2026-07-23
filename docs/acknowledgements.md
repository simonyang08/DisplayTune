# 致谢与参考项目

[返回文档目录](index.md)

DisplayTune 的实现和兼容性调研参考了以下开源项目、数据库和工具。它们帮助理解 macOS
显示器控制、EDID、DDC/CI 和校色工作流。

## 开源项目与数据库

- [MonitorControl](https://github.com/MonitorControl/MonitorControl)：macOS 外接显示器
  DDC 控制、兼容性讨论和工程实践参考。
- [Lunar](https://github.com/alin23/Lunar)：macOS 多显示器亮度和自适应控制思路参考。
- [displayplacer](https://github.com/jakehilborn/displayplacer)：macOS 显示布局和模式切换
  行为参考。
- [ddcutil](https://github.com/rockowitz/ddcutil)：DDC/CI、MCCS 和显示器兼容性生态参考。
- [ddccontrol-db](https://github.com/ddccontrol/ddccontrol-db)：社区显示器 VCP/型号资料。
- [Linux Hardware EDID Repository](https://github.com/linuxhw/EDID)：公开 EDID 样本，
  用于交叉核对 VID/PID。

## 外部工具

- [ArgyllCMS](https://www.argyllcms.com/)：DisplayTune 可选调用 `dispcal` 和 `spotread`
  完成实体校色仪工作流。

## 关系说明

- 上述项目不是 DisplayTune 的捆绑 Swift 依赖。
- DisplayTune 不复制第三方项目的品牌、图标或发行包。
- 显示器策略中的社区资料只用于识别和保守建议，不能替代当前硬件的逐项 DDC 探测。
- ArgyllCMS 需要用户单独安装，并遵守其自身许可证和设备支持说明。
- 如发现遗漏的署名、许可证问题或错误引用，请提交 issue。
