<div align="center">
  <img src="assets/logo.svg" width="132" alt="HyperServo" />

  <h1>HyperServo</h1>

  <p><b>HyperServo for Xiaomi / Redmi / POCO</b><br />
通用智能场景调度模块 · Rust 守护 · 天玑 / 骁龙</p>

  <p>
    <a href="README.en.md">English</a>
    ·
    <a href="https://leaves-body.github.io/HyperServo/">官网</a>
    ·
    <a href="https://github.com/leaves-body/HyperServo/releases">Releases</a>
    ·
    <a href="https://github.com/leaves-body/HyperServo/issues">反馈</a>
  </p>

  <p>
    <a href="https://github.com/leaves-body/HyperServo/releases/latest"><img alt="release" src="https://img.shields.io/github/v/release/leaves-body/HyperServo?label=release&color=2f3640&labelColor=555" /></a>
    <a href="https://github.com/leaves-body/HyperServo/stargazers"><img alt="stars" src="https://img.shields.io/github/stars/leaves-body/HyperServo?label=stars&color=2f3640&labelColor=555" /></a>
    <a href="https://github.com/leaves-body/HyperServo/issues"><img alt="issues" src="https://img.shields.io/github/issues/leaves-body/HyperServo?label=issues&color=2f3640&labelColor=555" /></a>
    <img alt="android" src="https://img.shields.io/badge/Android-14%2B-3ddc84?labelColor=555" />
    <img alt="root" src="https://img.shields.io/badge/Magisk%20KernelSU%20APatch-8b5cf6?labelColor=555" />
    <img alt="version" src="https://img.shields.io/badge/version-v3.0.4-3277f6?labelColor=555" />
  </p>
</div>

---

## 简介

**HyperServo** 是面向 **Xiaomi / Redmi / POCO** 的通用智能场景调度模块（天玑 / 骁龙双平台，HyperOS 含 HyperOS 4），模块 id `hyperservo`，配套 App `com.hyperservo.app`，当前 **v3.0.4 正式版**。Rust 原生守护负责调度/调参/遥测，Shell 负责围栏/Joyose/刷新率联动（围栏默认关闭、由用户在 App 中自行选择开启），配置契约 81 项。
Magisk / KernelSU / APatch 通用，全参数可一键还原。

刷入即用、无需任何设置——模块会**自动识别你在干什么**（日常 / 游戏 / 息屏 / 夜间 / 低电量 / 过热 / 充电），实时在「均衡 / 省电 / 性能」三档间切换，**日常省电常驻、负载升均衡、游戏满血、过热自动降温**，全参数可还原，开机失败自动回滚，临时 Root 也安心。

> 本模块为作者独立原创开发，在 Redmi K70 至尊版实测校准并通用化适配。
> **不支持的功能会自动置灰、缺失节点自动让位。刷入前请备份。**


## 为什么选它

| 特性 | 说明 |
|---|---|
| **开箱即用** | 默认 `auto` 档，刷入重启即生效，无需任何配置 |
| **智能场景调度** | 三档自动切换 + 分应用策略，识别游戏 / 日常 / 息屏 / 夜间 / 低电量 / 过热 / 充电 |
| **省电流畅兼得** | 日常轻负载压功耗、前台秒升频不卡顿，游戏满血输出，续航与流畅同时兼顾 |
| **深度温控** | CPU / 电池分口径测温避免误降频，过热自动降档；充电温控（46°C 协同阈值）保护电池 |
| **GPU 智能限频** | 省电档自动限频 45%、均衡档 70%、性能档满血，天玑 GED / 骁龙 GPU 后端 |
| **WebUI 轻量入口 + Manager** | 模块 WebUI 提供状态与应急入口；完整遥测、设置与诊断由 HyperServo Manager 管理器 App 提供 |
| **安全可逆** | 全参数备份还原，开机失败 5 次自动回滚并保存现场快照，能力探测与冲突模块检测，不动分区 |

## 它做什么

一个模块解决四件事：**日常轻负载省电、分应用独立调度、游戏满血、一切可逆**。

| 档位 | 何时自动启用 | 主要动作 |
|---|---|---|
| **均衡** balanced | 日常亮屏使用 | top-app 唤醒加速（uclamp.min=32），后台组适度压制，其余保持原厂 |
| **省电** powersave | 息屏 / 夜间 / 低电量 / CPU 或电池过热 / 省电白名单应用 | 大核封顶（**只降不升**）、升频放缓（上去慢下来快）、GPU 限频 45%、后台收小核 |
| **性能** performance | 前台运行游戏或性能应用（含 60s 粘滞） | 解除全部封顶、uclamp 抬升、GPU 满血、A720 地板保护 |

档位由守护进程按优先级自动判定：
`锁定档 > 绝对温度兜底 > 游戏/性能应用 > CPU/电池温度保护 > 分应用(省电/均衡) > 充电 > 低电量 > 息屏/夜间 > 均衡`

## 工作原理

1. **场景识别**：守护进程持续采样前台应用、CPU / 电池温度、电量、时段与充电状态，按优先级链判定当前档位；前台识别走 LSPosed 毫秒级通道，拿不到再走 dumpsys 兜底。
2. **参数下发**：CPU 百分比精确封顶、升频节奏、uclamp、GPU 频率、后台分组逐项下发；写入仅走白名单节点并校验路径，杜绝误写。
3. **与原厂温控协作**：坚持「只收紧、不放宽」——原厂温控压频时自动让位不覆盖；解除限制时只解本模块加的限制，永远不放宽原厂上限。
4. **全程可逆**：每个节点写入前备份（PPM 兼容三种节点格式），我方写入值单独记账；`restore` 只撤自己的改动，不碰原厂设置。

## WebUI 轻量入口 & HyperServo Manager

- **模块 WebUI（轻量入口）**：在模块管理器点「打开 WebUI」查看实时状态与应急操作
- **HyperServo Manager 管理器 App（完整控制）**：实时遥测仪表盘（CPU 各簇频率 / 温度 / 功率 / GPU 趋势图）、可视化设置（锁定档位、夜间时段、低电量阈值、分应用策略、充电档位、稳帧参数、日志开关）、场景日志与一键导出诊断、开发者模式联动开关与场景预设
- 管理器兼作 LSPosed 模块（FgHook 实时前台通道，毫秒级前台识别），未启用时自动回退系统兼容模式

## 安全机制

- **开机守卫**：连续 5 次开机未完成自动停用回滚，触发时保存现场快照 `log/guard-snapshot.log`
- **通用适配**：按拓扑与节点能力探测适配，不支持功能置灰、缺失节点让位；冲突模块检测提醒
- **备份还原**：全部写入前备份，`ctl.sh restore` 一键还原；卸载自动清理并还原全部改动
- **写入白名单**：仅允许写入受支持的内核节点，拒绝异常路径

---

## 下载（v3.0.4 正式版）

- **调度模块**：[HyperServo-module.zip](https://github.com/leaves-body/HyperServo/releases/latest/download/HyperServo-module.zip) —— 直链下载，永远指向最新版
- **管理器 App**：[HyperServo-Manager-app.apk](https://github.com/leaves-body/HyperServo/releases/latest/download/HyperServo-Manager-app.apk) —— 直链下载，Android 8.0+
- **国内加速线路**（GitHub 直连慢时使用）：[加速下载模块 ZIP](https://gh-proxy.com/https://github.com/leaves-body/HyperServo/releases/latest/download/HyperServo-module.zip) · [加速下载 App APK](https://gh-proxy.com/https://github.com/leaves-body/HyperServo/releases/latest/download/HyperServo-Manager-app.apk)
---

## 刷入方法

1. 下载最新模块 ZIP（见上方「下载」直链，或 [Releases 页](https://github.com/leaves-body/HyperServo/releases)）
2. 打开 Magisk / KernelSU / APatch → 模块 → 从本地安装，选择 ZIP
3. 重启完成，**无需任何设置**，模块自动开始工作
4. 在模块管理器点「打开 WebUI」查看状态与应急操作；完整设置请使用 HyperServo Manager 管理器 App

> v3.0.0 起为全新模块 id 与 App 包名，不覆盖旧版：旧用户先在旧 App 导出配置、禁用旧模块（k70u_smartgov），再刷新模块、装新 App 并导入配置；新旧模块不要同时开启。同 id 版本之间覆盖刷入即可保留配置。旁路供电 / 充电上限保护已移除；显示围栏默认关闭，需要时在 App 中自行开启。
> 停用/卸载会自动还原全部改动，不留残留。

---

## 更新日志

### v3.0.4（正式版，当前版本）—— 刷新率强制锁 · 骁龙还原闭环 · 全局防闪修复 · 配套 App v3.0.4

- **用户刷新率锁不让位系统省电**：用户在设置或分应用开启刷新率锁后，系统省电模式下不再妥协降回 60Hz，直通 SurfaceFlinger 强制锁定目标帧率，并避免污染 `settings.bak` 快照。
- **骁龙 8+ Gen 1 等平台还原闭环修复**：修复 `qcom_bus` Rust/Shell 节点对齐（`min_freq` 优先回退 `boost_freq`）、`qcom_gpu` / `qcom_corectl` 还原卡死、`mi_thermald` 原厂限频下 CPU 回读误报、`dev_therm.active` 残留标记，以及省电模式下 `restore_settings` 误报失败。
- **App v3.0.4**（versionCode 62）：新增性能模式快捷温控栏、全局弹出层/底栏 Mali GPU 防闪烁修复、液态玻璃悬浮底栏尺寸与透镜优化，同 ID 直接覆盖升级保留配置。

### v3.0.3（历史正式版）—— Rust 原生调参与遥测 · 亮屏 2 秒守望切片 · GPU 原厂温控让位 · 配套 App v3.0.3
- **Rust 原生核心**：常驻守护、调参引擎、电源控制与实时遥测迁移至静态 Rust 二进制 `hyperservod`；`rust_apply` 约 0–20ms，`ctl.sh telemetry` 直接 exec 原生 JSON 遥测。
- **亮屏 2 秒守望切片**：前台切游戏或突发高载自动中断休眠复查，突发升档约 2–4 秒，降档保留迟滞防抖。
- **GPU 让位**：均衡档默认 `GPU_BALANCED_PCT=70`（可设 0 不限），原厂温控或系统压更低时自动让位。
- **安全闭环**：自动切档与刷新率统一走 `ctl.sh link`；Rust/Shell 共享 `apply.lock` 与 `boot_id`；守护看门狗异常最多重试 3 次并自动回退 Shell `scened.sh`；支持 `HYPERSERVO_FORCE_SHELL=1` 应急回退纯 Shell。
- **App v3.0.3**（versionCode 61）：版本同步 v3.0.3，同 ID 直接覆盖升级保留配置。

### v3.0.2（正式版）—— 四态调参结果与有界对账 · 联动冷却去陈旧 · 高通总线提频 · 配套 App v3.0.2
- **四态调参结果**：区分 FullSuccess / PartialSuccess / YieldedToOem / Failed，原厂温控让位不再触发失败重试；部分成功按 1→3→8 tick 有界对账，硬失败按 0→1→4 退避。
- **还原更精准**：只还原本模块修改且有备份的节点，避免原厂 GKI 默认节点 rc=1。
- **联动冷却去陈旧**：`ctl.sh link` 失败保留 pending 不伪造 `last_applied_hz`，目标变化立即丢弃旧任务按当前档位/Hz 重发；背光恒 0 设备避免快循环空转。
- **高通总线提频**：DEV_MODE + `QCOM_BUS_BOOST` 开启时性能/游戏档支持 bus_dcvs DDR/LLCC 提频。
- **App v3.0.2**（versionCode 60）：版本同步至 v3.0.2，同 ID 直接覆盖升级保留配置。

### v3.0.1（正式版）—— GPU 限频兼容增强 · 芯片与机型库扩充 · 配套 App v3.0.1
- **GPU 限频加固**：devfreq 频率节点自动识别 Hz / kHz / MHz 单位，优先使用 `/sys/class/devfreq/gpufreq`，写入前校验可写性。
- **SoC 识别扩充**：新增玄戒 O1 ASIC 变体、玄戒 O2 / O3，以及多款天玑 / 骁龙中端 SoC 映射，修正玄戒缓存名误判。
- **App v3.0.1**：大幅扩充小米 / REDMI / POCO 机型代号与型号映射（versionCode 59），推荐模块版本同步至 v3.0.1。
- **平滑升级**：从 v3.0.0 覆盖刷入模块、覆盖安装 App 即可保留配置。

### v3.0.0（正式版）—— Rust 守护 · 全改名 · 通用化 · 配套 App v3.0.0
- **Rust 守护**：调度/调参/遥测迁入 Rust 原生守护，保存热重载不重启，看门狗区分崩溃与主动停用；围栏/Joyose/刷新率联动仍由 Shell 负责。
- **通用化**：Xiaomi / Redmi / POCO 通用，天玑/骁龙双平台，适配 HyperOS（含 HyperOS 4），不支持功能自动置灰、缺失节点让位，冲突模块检测。
- **省电默认**：日常省电常驻、负载升高自动升均衡，均衡 GPU 上限 70%。
- **旁路移除**：旁路供电 / 充电上限保护已删除，旧配置相关键忽略并恒为 0。
- **围栏默认关**：游戏显示围栏（刷新率/Joyose 联动）默认关闭，不强制接管显示策略，由用户在 App 中自行选择开启。
- **全改名**：模块 id `hyperservo`、App `com.hyperservo.app`，全新模块与新 App，不覆盖旧版；旧用户禁用旧模块、旧 App 导出配置、新 App 导入，新旧不同开。契约 81 项。

### v2.3.4—— 守护竞态修复 · 节点读取加固 · 更名 HyperServo · 配套 Manager v1.3.4
- **守护与节点**：修复守护重启竞态（清理死进程残留 `scened.lock`、旧守护卡死复核强杀、等待窗口加长）；节点读取加固（`read` 失败 `head -n 1` 兜底，只写节点空读判定 `writeonly` 如实返回）。
- **品牌**：产品更名为 **HyperServo**（原 K70U SmartGov），当时包名与模块 id 保持不变（v3.0.0 起已全改，见上）。
- **配套 Manager v1.3.4**：移动端触控优化（tap-highlight / touch-action）+ reload 命令串行队列（防并发 reload 竞态）。

### v2.3.3 —— 系统省电防焊死守卫补齐 · FgHook dual-hook · 配套 Manager v1.3.3
- **省电守卫**：补齐防 60 焊死四环节——`sys_powersave_on` 三探针（低电量 + HyperOS 省电 + 超级省电）、ctl 写入让位（apply_refresh / perf_fence）、防脏备份 `is_refresh_setting_key`、`saver_guard_tick` 退出沿自动恢复（失败重试）。
- **配套 Manager v1.3.3**：FgHook dual-hook（setState + setResumedActivity 双挂，防 HyperOS / Android API 变动失效）；备份导出回退与版本兜底修复。

### v2.3.2 —— 省电防焊死守卫回归 · powersave 快照完善 · 配套 Manager v1.3.2
- 补回系统省电防 60 焊死守卫（省电感知 / 防脏备份 / 还原暂缓 / 退出沿恢复 / `perf_fence` 让位）；powersave 档完整快照与恢复四项刷新率 + 解 SF 锁；温控 45°C 即时回差；分应用锁步长优化。
- **配套 Manager v1.3.2**：PNG 多密度图标、启动屏、相册选择器；FgHook 亮屏心跳改用 `PowerManager.isInteractive`（写锁 + 30s 节流）；Android 8/9 备份导出回退应用专属目录。

### v2.3.1 —— 小蝶桌宠 · 恢复与卸载加固 · 配套 Manager v1.3.1
- **恢复与卸载**：恢复失败输出精准摘要（如实标注未还原节点，不误报「全部还原成功」）；节点只写不盲写（路径校验 + 写后回读）；`uninstall` 跳过内核节点、只清模块自身键，绝不碰系统设置。
- **配套 Manager v1.3.1**：像素风小蝶桌宠上线（待机 / 挥手 / 跳跃 / 坐 / 趴 / 睡 / 比心 / 工作 8 动作，hero / dock / float 三模式，可拖拽、夜间模式）；桥接安全加固补全（启动环境探针白名单修正、FgHook 亮屏 60s 心跳保活、`openRootManager` 白名单拉起 Root 管理器、外链 http/https 校验、全部 JS 桥接 `isTrustedPage` 校验、Android 8/9 备份导出回退应用专属目录）。

### v2.3.0 —— 恢复链、机型守卫、状态机与调校修复合集 · 配套 Manager v1.3.0
- **恢复与守卫**：CPU/GPU 释放写回原值、不再越原厂上限；恢复链保留现场（4 列 `settings.bak` 精确还原、失败不删快照）；移除 Joyose 盲写、按归属还原；机型守卫全链路落实（非 rothko 只装文件不生效）；Bootloop 保护加固；不再反复覆盖用户配置。
- **状态机与 API**：`settings` 备份/恢复闭环（区分缺失/空值/null）；刷新率还原不破坏固定 60Hz；Joyose AppOps 真实备份；温度传感器有效性校验与保守降级；节点写入统一回读；CPU 三簇严格拓扑校验；`setbatch_reload` 退出码约定（2/3/4，APPLY_ERR 如实提示「已保存未回滚」）；`SMARTGOV_API_VERSION=2` 显式契约。
- **调校与体验**：`REFRESH_LOCK_SCOPE` 刷新率锁作用范围可选；省电档 CPU 封顶 45/50/80、GPU 省电档 45%；游戏稳帧门 41→46°C；退出分应用 60Hz 锁 ≤3 秒恢复；孤儿低刷键清理收窄到接管键；60Hz 重申仅在 >60Hz 时触发；温控映射补全（`chgheat_unknown` / `game_heat` / `sensor_unknown` 等）。
- **配套 Manager v1.3.0**：门禁页一键打开 Root 管理器；APPLY_ERR 相位提示；GPU 临时封顶待应用标记；温控状态映射补全；FgHook 亮屏心跳；停用判定补齐；桥接安全加固。

### v2.2.2 —— HyperOS 增强联动 · ZRAM 调校 · 守护与开机显示补齐
- 新增开发者模式 HyperOS 增强联动：游戏旁路供电、充电上限保护 80/85/90/95%、性能档 `speed_mode` 与关闭智能动态刷新率、DDR 总线地板、待机内核追踪与日志降噪，关闭或卸载自动还原；新增 ZRAM 调校（swappiness 10–100），原值独立备份，停用/卸载回读校验还原。
- 守护启动增加 PID/cmdline 确认；自动切档 `nofence` 仍下发 HyperOS / Joyose 联动，新增 `ctl.sh display` 补齐开机 framework 就绪后的刷新率策略与联动；Bootloop 回滚支持 PPM 原值 `-1`，节点原值备份改为精确匹配。配套管理器 v1.2.2：开发者模式温控 / CPU / ZRAM 子开关与一键场景预设、应用名原生读取、修复充电上限高亮与更新弹窗滚动。

### v2.1.8 —— 稳定性修复
- 修 `restore_all` 尚有待恢复节点时误报“全部还原成功”，失败如实返回；`restore` / `disable` 状态按实际结果显示，停用即停调度、保留备份与归属记录。刷新率 `min_refresh_rate` 交还系统管理，守护停止提速并防 PID 误杀。配套 App v0.8.13。

### v2.1.7 —— 前台检测修复 · 游戏电池前置稳帧
- 无 LSPosed 通道时走轻量 dumpsys 并扩充游戏包名，根治前台显示「无」；`GAME_BATT_SUSTAIN_C=41` 电池 41°C 提前平顺削峰；遥测补齐 thermal_stage 等诊断字段。

### v2.1.6 —— 恢复闭环缺陷修复与 GPU 归属保护
- 修 uninstall 兜底误报、无 PPM 节点 3 条误报、restore_all 单簇失败阻塞清理；CPU/GPU 严格归属 + 原厂温控让位；WebUI 与配置细节修正。配套 App v0.8.11。

### v2.1.5 —— PPM 归属与恢复闭环加固
- PPM 写前严格比对、失败关闭、写后回读；恢复不盲目清理归属记录；卸载兜底不猜值；安装不再动原厂限制。

### v2.1.2 —— PPM 归属重构与节点回读验证
- PPM 归属制 + 原厂温控优先；卸载严格按归属恢复；A720 地板吸附真实频点；MTK 节点写后回读；配置校验加固。

### v2.1.1 —— 省电与防误判修复
- 修 A720 地板失效；息屏省电提速；前台识别防误判；温度回差防震荡；新增 MTK FPSGO / GED / MIgT 联动。

### v2.1.0 —— CPU/PPM 温控协同与状态恢复重构
- 围栏只管显示策略，不再反击 CPU/PPM；PPM 按簇恢复原值；原厂温控保留最终控制权。配套 App v0.8.0。

### v2.0.18 —— 修日常小卡 + 高功耗
- 游戏粘滞 240s→60s；围栏顶 CPU 只在游戏前台；电池 42°C 停顶 CPU；uclamp 写入回读验证。

### v2.0.17 —— 修「拨开关关模块不还原」
- 停用判定统一，识别 disable / remove 标记；拨开关最迟 5 秒全量还原并停手。

### v2.0.16 —— 修游戏周期性掉帧
- SF 模式锁只探测一次，稳态围栏零开销；不再强制 min_refresh_rate；PPM 按需写入。

### v2.0.15 —— 根治游戏锁 60 帧
- 刷新率防御与温度解耦全程在线；备份防污染；SF 显示模式硬锁；边充边玩走 game_sustain 稳帧档。

### v2.0.14 —— 根治性能档死锁低频
- 先解 PPM 再写频率；让位不焊死低频；释放回硬件满血；GPU 写后回读校验。

### v2.0.13 —— 修游戏锁 60 帧 + 保存不生效
- GPU 解锁写满血频率；移除刷新率强制接管；配置加锁 + 原子替换 + 写后校验。

### v2.0.12 —— 安全与恢复加固
- PPM 按备份还原（兼容三种格式）；CPU 封顶只收紧不放宽；guard 保存现场快照。

### v2.0.11 —— 原厂温控优先 + 游戏稳帧档
- 充电电池温控前置；game_sustain 温和稳帧档；默认不抑制 Joyose。

### v2.0.10 —— 修复 guard 误停用
- 补齐丢失的启动脚本，boot_count 不再误判开机失败。

### v2.0.9 —— LSPosed 接入与游戏高刷
- 管理器兼作 Xposed 模块，毫秒级前台识别；游戏锁 120Hz。

### v2.0.8 —— 修复 11 处遗漏
- 充电还原漏网、备份锁死、PPM 索引 / 单位 / 格式纠错。

### v2.0.7 —— 流畅度回调
- 封顶回调平衡点；uclamp.min 提升修打字卡顿；GPU 均衡上限 85%。

### v2.0.6 —— 均衡档功耗收紧
- 均衡档 CPU 封顶收紧，日常功耗 5.2W → 3-4W。

### v2.0.5 —— 修复 PPM 残留
- 卸载 / 还原后 PPM 硬锁不留残留；A720 地板移至封顶后执行。

### v2.0.4 —— 修复充电断续
- 旁路关闭不再误写充电节点；配置热加载。

### v2.0.3 —— 充电模块协同
- 充电温控阈值 46°C，兼容「满血充电」类模块。

### v2.0.2 —— 修复亮屏切不回均衡
- 硬温控口径收窄 CPU/SoC/GPU；阈值上调 85°C + 回差。

### v2.0.1 —— 修复游戏帧率乱跳
- 硬温控加回差；切档日志带触发原因；一键导出诊断日志。

### v2.0 —— 融合智能限频精华
- 百分比精确封顶、PPM 第二道锁、A720 硬下限、只撤自己的帽。

### v1.1.x —— 早期修复合集
- 修 uclamp 限频、息屏误判、夜间高温冻结、游戏帧率乱跳等；v1.1.0 为首个功能版。
---

## 常用命令（su -c 执行）

```sh
sh /data/adb/modules/hyperservo/bin/ctl.sh status     # 查看状态
sh /data/adb/modules/hyperservo/bin/ctl.sh telemetry  # 输出 JSON 实时遥测
sh /data/adb/modules/hyperservo/bin/ctl.sh doctor     # 只读自检（核对适配）
sh /data/adb/modules/hyperservo/bin/ctl.sh cycle      # 循环切档（= Action 按钮）
sh /data/adb/modules/hyperservo/bin/ctl.sh apps list  # 查看分应用策略
sh /data/adb/modules/hyperservo/bin/ctl.sh apps set <包名> <performance|balanced|powersave>  # 给应用设档
sh /data/adb/modules/hyperservo/bin/ctl.sh restore    # 一键还原全部改动
sh /data/adb/modules/hyperservo/bin/ctl.sh disable    # 停用并还原
```

---

## 注意事项

- **Xiaomi / Redmi / POCO 通用**（天玑 / 骁龙，HyperOS 含 HyperOS 4）；按拓扑与节点能力探测适配，不支持的功能自动置灰、缺失节点让位。
- 刷入前建议备份；虽支持一键还原与开机回滚，仍请自担风险。
- 与同类调度/温控模块**不要叠加使用**，避免参数互相覆盖；「满血充电」类模块可正常协同（充电温控阈值 46°C）。
- 默认配置即为日常最优，普通用户无需改动任何设置。

---

## 常见问题

- **刷入后需要设置吗？** 不需要。默认 `auto` 档全自动运行，想调参再用 HyperServo Manager。
- **会更耗电吗？** 日常以均衡 / 省电档压功耗，前台游戏才放开满血，正常使用续航只增不减。
- **游戏过热会怎样？** 进入 `game_sustain` 温和稳帧档（参数可配），平滑降帧不骤降；配合充电温控保护电池。
- **出问题怎么办？** guard 开机守卫自动停用回滚（现场快照留在 `log/guard-snapshot.log`），也可 `ctl.sh restore` 一键还原，卸载不留残留。

---

**署名：酷安@神策ovo**
