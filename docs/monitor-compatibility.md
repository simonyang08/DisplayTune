# 显示器兼容性与策略数据

调研日期：2026-07-23

这份清单用于给 `MonitorStrategyCatalog` 提供首批型号种子，也供用户提交新显示器兼容
报告时参考。它不是一份“跳过探测、直接写 DDC”的白名单。

## 数据解释

- `VID` 是 EDID/EISA 三字母厂商代码编码后的 16 位数值，和 macOS
  `CGDisplayVendorNumber` 使用的数值一致。
- `PID` 是 EDID Product Code。同一个销售型号可能因为 HDMI、DisplayPort、USB-C、
  HDR、PBP/PIP 或不同硬件修订而有多个 PID。
- `0x10 / 0x12 / 0x16 / 0x18 / 0x1A` 分别是亮度、对比度和 R/G/B Gain。
- OSD 中存在亮度或 RGB 菜单，不代表对应 VCP 一定可读写。
- 转接器、扩展坞、固件和当前输入源都可能改变 DDC/CI 结果。

可信度：

- `A`：有实机读取或完整 capabilities dump。
- `B`：有社区 DDC 数据库型号配置或具体功能报告。
- `C`：EDID 与厂商 OSD 资料可信，但五项 VCP 尚无完整 dump。

DisplayTune 的写入规则保持不变：只有某个 VCP 在当前 Mac、当前线材、当前输入下读取
成功，才会启用该参数。

## EDID 与策略种子

| 品牌 / 型号 | EDID 厂商代码 / VID | Product ID | 五项 VCP 资料 | 安全 OSD 起点 | 可信度 |
|---|---:|---|---|---|---|
| ViewSonic VG2481-4K | `VSC / 0x5A63` | `0x453F` | `10/12/16/18/1A` 当前设备全部实读成功 | Standard/Native、6500K、Gamma 2.2；HDR/护眼/动态对比关闭 | A |
| Dell U2720Q / U2720QM | `DEL / 0x10AC` | `41B0, 41B1, 41B3, 41B4, 41B5, 41B7, 41B9, 41BA, 41BC, 41BD, 41BE, 41C0` | capabilities 明确含 `10/12/16/18/1A` | sRGB 内容用 sRGB；P3/原生工作流用 Custom Color + ICC；HDR 关闭 | A |
| Dell U2723QE | `DEL / 0x10AC` | `4267, 426A, 426D, 4277, 4278, 4279` | 数据库有亮度、对比度、色温预设与输入源；RGB Gain 仍需实读 | sRGB 或 Custom Color；6500K；HDR/ComfortView 关闭 | B |
| LG UltraFine 4K/5K 系列 | `GSM / 0x1E6D` | `5B10, 5B11, 5B74` | 不预设标准 DDC；亮度通常由 macOS 经 USB 控制 | 无传统 OSD；保留原生/Display P3，由 macOS 控亮度；Night Shift/HDR 关闭后比较 | B |
| GIGABYTE M28U | `GBT / 0x1C54` | `2800` | 有 DDC 功能使用报告，但五项 capabilities 未完整公开 | sRGB 或 Custom、Normal、Gamma 2.2；HDR/动态对比关闭 | C |
| GIGABYTE M32U | `GBT / 0x1C54` | `3204` | 逐项探测 | sRGB 或 Custom、Normal、Gamma 2.2；优先保留高刷；HDR 关闭 | C |
| BenQ PD2725U | `BNQ / 0x09D1` | `8038` | 有 DDC 部分功能报告，不能假定所有 VCP 均存在 | 并排匹配先试 M-book；受管线内容选择 Display P3 或 sRGB；HDR/Low Blue Light 关闭 | B |
| BenQ PD2705U | `BNQ / 0x09D1` | `8039` | 逐项探测 | M-book 或 sRGB；6500K；HDR/Low Blue Light 关闭 | C |
| ASUS ProArt PA279CV | `AUS / 0x06B3` | `2768` | 逐项探测；部分 ProArt 预设会锁定亮度/RGB | sRGB/Rec.709、6500K、Gamma 2.2；需要 RGB 时改 User 模式 | C |
| Samsung Odyssey G70B | `SAM / 0x4C2D` | `7231, 7232` | 逐项探测，固件和输入源差异风险较高 | SDR 使用 Custom/Graphic 类模式；HDR、动态对比、护眼色温关闭 | C |
| AOC Q27G3XMN | `AOC / 0x05E3` | `B326` | 有样本不返回 capabilities 字符串；必须直接读取每个 VCP | sRGB/User、Normal、Gamma 2.2；SDR 校色时关闭 HDR 与局部调光 | C |
| Philips 279M1RV | `PHL / 0x410C` | `C254` | 逐项探测 | SmartImage Off 或 sRGB/User、6500K、Gamma 2.2；HDR 关闭 | C |
| ViewSonic VP2786-4K | `VSC / 0x5A63` | `073D` | 逐项探测；专业用途优先硬件校准 | 有校色仪时使用硬件校准；否则按内容选 sRGB 或 Native/P3，关闭 HDR/低蓝光 | C |
| HP Z27k G3 | `HPN / 0x220E` | `36D3, 36D4` | 逐项探测 | sRGB/Neutral；Low Blue Light 与动态对比关闭 | C |
| Lenovo ThinkVision P27u-20 | `LEN / 0x30AE` | `62CB` | 逐项探测 | sRGB、Display P3/DCI-P3 或 Native 按内容选择；6500K；HDR/护眼关闭 | C |
| MSI MAG274UPF | `MSI / 0x3669` | `5CC2` | 逐项探测 | User/sRGB、Normal、Gamma 2.2；HDR 与动态增强关闭 | C |
| Acer Nitro XV275K P3 | `ACR / 0x0472` | `0A8B` | 逐项探测 | sRGB/User、Normal、Gamma 2.2；SDR 校色时关闭 HDR、动态对比与局部调光 | C |

## 色域选择原则

### sRGB

用于网页、办公、普通 SDR 视频和没有完整色彩管理的软件。显示器有原生 sRGB 模式时，
先使用该模式；如果该模式锁定亮度导致无法匹配环境亮度，可改为 User/Custom，然后
由 DisplayTune 的 sRGB ICC 和视觉曲线完成修正。

### Display P3

只建议在显示器原生色域确实覆盖 P3、并且内容和应用支持色彩管理时使用。厂商菜单中的
`DCI-P3` 不一定等于 Apple Display P3：白点和传递曲线可能不同，因此仍需 ICC。

### 面板原生

有实测 ICC 或准备连接校色仪时优先使用。OSD 设为 Standard/User/Custom，关闭会随画面
变化的功能，再让 ICC 描述实际面板。

## 通用 OSD 校准前置条件

1. 先关闭 Night Shift、True Tone、HDR 和第三方护眼滤镜。
2. 显示器使用 Standard、User、Custom 或明确的 sRGB/P3 模式。
3. 白点从 6500K/D65 开始，Gamma 从 2.2 开始。
4. 关闭动态对比、黑色增强、自动亮度、节能调光和低蓝光。
5. SDR 视觉匹配时关闭 Mini-LED 局部调光，避免测试色块改变背光区域。
6. 先固定亮度，再调白点/RGB，最后调 Gamma。
7. OLED/Mini-LED、高刷和 HDR 型号仍保持原生刷新率；刷新率不是色域设置。

## 主要数据来源

- Linux Hardware EDID Repository：
  `https://github.com/linuxhw/EDID`
- ddccontrol monitor database：
  `https://github.com/ddccontrol/ddccontrol-db`
- Dell U2720Q capabilities：
  `https://github.com/ddccontrol/ddccontrol-db/blob/master/db/monitor/DEL41B7.xml`
- Dell U2723QE DDC profile：
  `https://github.com/ddccontrol/ddccontrol-db/blob/master/db/monitor/U2723QE.xml`
- Dell U2723QE 实测讨论：
  `https://github.com/ddccontrol/ddccontrol-db/issues/289`
- MonitorControl BenQ PD2725U DDC 功能报告：
  `https://github.com/MonitorControl/MonitorControl/issues/574`

厂商 OSD 和色域资料来自 Dell、LG、BenQ、ASUS、GIGABYTE、Samsung、AOC、
Philips、ViewSonic、HP、Lenovo、MSI 和 Acer 的对应产品页或用户手册。具体固件菜单
可能随地区和修订变化。
