<p align="center">
  <img src="MiniWatts/Assets.xcassets/AppIcon.appiconset/AppIcon-Light.png" width="112" alt="WattTrace 应用图标">
</p>

<h1 align="center">WattTrace</h1>

<p align="center">
  面向 iPhone / iPad 的实时充电监测、电池健康与历史数据分析工具。
</p>

<p align="center">
  <a href="https://github.com/HamizDev/WattTrace/releases"><strong>下载 IPA</strong></a> ·
  <a href="https://github.com/HamizDev/WattTrace/actions/workflows/build.yml">构建记录</a> ·
  <a href="README.md">English</a> ·
  <a href="LICENSE">Apache-2.0</a>
</p>

WattTrace 基于 [MiniWatts](https://github.com/ResistanceTo/MiniWatts) 二次开发，
是独立维护的个人开源工具，集成实时功率监测、发热分析、充电记录对比，
并在 v0.0.12 开发版中加入基于 Apple Analytics 日志的电池健康分析。

> **仅通过 GitHub 分发与自签安装。** 本项目使用 iOS 私有传感器 API，
> 不以上架 App Store 为目标。IPA 未签名，安装前请使用自己的签名凭据。

## 下载及安装

| 渠道 | 版本 | 下载 |
| --- | --- | --- |
| 已发布预览版 | v0.0.11 | [Release / 未签名 IPA](https://github.com/HamizDev/WattTrace/releases/tag/v0.0.11) |
| 电池健康开发版 | v0.0.12（尚未发布） | [已通过 CI 的测试包](https://github.com/HamizDev/WattTrace/actions/runs/49018704645/artifacts/16635229870) · [PR #14](https://github.com/HamizDev/WattTrace/pull/14) |

1. 从 Releases 下载未签名 IPA。开发测试版需登录 GitHub 下载 Actions 构建产物，
   解压 ZIP 后获得 `WattTrace-unsigned.ipa`。
2. 使用 LCSign 等自签工具及自己的签名凭据进行签名安装。
3. 打开 WattTrace。体验新版电池健康功能，请安装开发测试版并进入 **设备 → 电池健康**。

上述测试包对应提交 [9d2b101](https://github.com/HamizDev/WattTrace/commit/9d2b101ea1ee4cdda02c8665fe27248fc9189c3d)，
已通过自动化回归测试、IPA 编译及许可证打包校验。
未打标签的测试包使用 Xcode 工程版本，因此应用内可能不显示 0.0.12。
编译通过不代表真机安装、签名兼容、传感器精度或日志兼容性已验证。
Actions 构建产物有保留期限，链接失效时请查看 [最新构建记录](https://github.com/HamizDev/WattTrace/actions)。

## 主要功能

| 模块 | 功能 |
| --- | --- |
| 实时功率 | 可用的 USB-C 输入及电池侧电压、电流、有符号功率；实时曲线、充电状态及 80%/满电时间估算。 |
| 发热分析 | 电池与各部件温度、系统热压力、热力图、传感器覆盖及原始数据。 |
| 充电器 | 可用的 USB-C PD 档位、协商功率上限及充电路径测量。 |
| 历史分析 | 充电会话、5%/10% SOC 分段分析、会话对比、温度与功率关系、CSV/JSON 导出。 |
| 设备诊断 | 配件可用电量、音频路由、标准蓝牙电池服务检查、iPhone 17 Pro Max 专项配置及系统监测。 |
| 快捷查看 | 小组件、实时活动、悬浮窗、快捷指令实时读数。 |
| Apple Watch | 内置伴侣 App：本地电池记录、充满时间估算、实验性功率/温度/健康度探测、自选系统后台刷新及 WatchConnectivity 同步。硬件读数以真机权限和传感器可用性为准。 |
| 电池健康（v0.0.12 开发版） | Analytics 日志解析、容量/循环/健康度趋势、寿命遥测、Ra、安全事件、本地历史及报告导出。 |

支持深浅色主题及 iPhone/iPad 自适应布局。实时传感器和导入的历史日志保持独立。

## 电池健康 · v0.0.12 开发版

入口：**设备 → 电池健康**。

- 日志健康度、循环次数、设计容量、NCC、原始最大容量、FCC、Qmax、容量比率及容量差值。
- 满充容量、原始容量、健康度、循环次数及每日电量区间趋势。
- 加权 Ra 与可用内阻表；寿命电压/电流极值、温度及累计工作时长原值、ChemID、固件编码。
- 生产周编码、序列变化、意外关机、安全事件计数及字段覆盖率；不直接作为原装或安全判定依据。
- 系统注册表的可选实时读数，与每日历史数据分开展示。
- 本地日期归档、去重、同日无冲突字段补全、选定原始字段复制及 CSV/JSON 导出。

### 三种导入方式

| 方式 | 操作 |
| --- | --- |
| 手动导入 | 在「设置 → 隐私与安全性 → 分析与改进 → 分析数据」将 Analytics 日志保存到文件；进入 WattTrace 选择导入分析日志。 |
| 分享菜单 | 在快捷指令中一次性创建接收文件的分享快捷指令，添加 WattTrace 的「导入电池分析日志」操作，并传入快捷指令输入；以后从日志分享菜单调用。 |
| 授权文件夹 | 选择保存日志的 Files 文件夹；打开电池健康页时自动刷新其中最新的 45 份匹配日志，也可手动刷新。 |

如没有日志，必要时开启「共享 iPhone 分析」并等待每日分析报告生成。
请仅导入同一台设备的日志；切换设备前解除目录关联并清空历史，
应用无法验证日志所属设备。

当前不包含 hotd0g，也不会自动访问受保护的系统日志目录。
分享菜单需要一次性配置，普通文件导入始终可用。
仅归档选定的数值字段及日志日期，不持久保存或上传原始日志；
可选的目录书签独立保存，可随时解除关联。

[电池健康使用说明与字段口径](docs/BATTERY_HEALTH.md)

## 兼容性与测量限制

- 系统部署目标：iOS/iPadOS 17.0+、watchOS 11.0+。
- iPhone 17 Pro Max（iPhone18,2）支持实体 SIM / 纯 eSIM 电池能量预设和历史温度样本回归测试，但不代表所有传感器已完成校准。[机型验证说明](docs/DEVICE_COMPATIBILITY.md)。
- USB-C 输入功率指手机端电源轨测量，不是墙插功率；PD 协商功率是上限，不是实际功耗。
- 输入功率减电池侧功率包含系统自身负载和充电路径损耗，不能直接作为发热功率。
- MagSafe 可能缺失输入电流；无法测量的输入功率、能量及效率不显示为 0。
- 电池健康日志是历史汇总，并非实时采样；温度、累计时长及 Ra 的部分原始单位仍需真机核实，缺失字段保持未知，不将独立电压/电流极值相乘伪装为实测峰值功率。
- AirPods 4 等配件电量依赖系统实际返回的记录；看到音频设备不代表可以读取其电量。
- 小组件、实时活动和手表数据同步受系统控制，不保证持续后台采样，也不保证普通侧载工具可以安装内置 Watch App。

## 源码构建

需要 macOS、Xcode 26 或更新版本，以及 Swift 6.2 或更新版本。

~~~bash
git clone https://github.com/HamizDev/WattTrace.git
cd WattTrace
bash scripts/test-soc-analysis.sh
bash scripts/test-thermal-replay.sh
./scripts/build-ipa.sh
~~~

默认生成 `build/export/WattTrace-unsigned.ipa`。
也可以打开 [Actions → Build](https://github.com/HamizDev/WattTrace/actions/workflows/build.yml)，
选择分支手动构建；PR 和发布标签也会触发 CI。
本地 Xcode 签名请打开 `MiniWatts.xcodeproj`，选择共享 WattTrace Scheme，
为主 App、小组件、Watch 配置自己的开发者 Team。

| 目标 | 标识符 |
| --- | --- |
| iPhone/iPad | `com.hamizdev.WattTrace` |
| Widget | `com.hamizdev.WattTrace.Widget` |
| Watch | `com.hamizdev.WattTrace.watchkitapp` |
| App Group | `group.com.hamizdev.WattTrace` |

Xcode 内部 target 与源码目录保留 MiniWatts 命名，以便后续同步上游。
主分支为 main，上游更新采用人工审查、手动合并方式。
[Xcode Cloud 配置](XCODE_CLOUD.md) · [上游同步流程](docs/UPSTREAM_SYNC.md)。

## 项目文档

| 文档 | 内容 |
| --- | --- |
| [电池健康](docs/BATTERY_HEALTH.md) | 导入方式、字段口径、隐私及验证 |
| [设备兼容性](docs/DEVICE_COMPATIBILITY.md) | iPhone 17 Pro Max 与传感器验证 |
| [导出格式](docs/EXPORT_SCHEMA.md) | 充电记录字段、单位及历史限制 |
| [配件诊断](docs/ACCESSORY_DIAGNOSTICS.md) | 蓝牙与 AirPods 可见性 |
| [Apple Watch](docs/WATCH_COMPANION.md) | 安装、签名及同步限制 |
| [开发记录](WATTTRACE.md) | WattTrace 独立改动 |
| [工程笔记](CLAUDE.md) | 上游传感器实现说明 |

## 开源许可证与致谢

WattTrace 遵循 [Apache License 2.0](LICENSE)，原始版权及第三方授权保留于 [NOTICE](NOTICE)。

- [MiniWatts](https://github.com/ResistanceTo/MiniWatts)：上游原项目，Apache-2.0。
- [ChargeSpeed](https://github.com/gregsramblings/ios-charging-monitor)：上游已引入的传感器实现，MIT。
- [Batsie](https://github.com/leptos-null/Batsie)：接口参考，未引入源码。
- [BattLab](https://github.com/huami1314/BattLab)：电池健康功能参考，GPL-3.0，未引入源码。

v0.0.12 开发版已在应用中内置完整 LICENSE / NOTICE，
可从 **设置 → 关于 → 开源许可证** 离线查看。
WattTrace 为独立维护项目，并非 MiniWatts 或 BattLab 官方版本。

### v0.0.14

- 手表全量传感器诊断、零值筛选、主动同步 iPhone 与 TXT 导出，补充 IOPS 诊断。
- 可选每日刷新已授权的 Files 日志目录（系统调度，打开 App 可补跑），不直接访问受保护的系统日志。
- hotd0g（GPL-3.0）仅作为研究参考鸣谢，未内置源码；S10 电气传感器映射待实机报告确认。
