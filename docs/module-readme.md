# HyperServo v3.0.4（正式版）

面向 **Xiaomi / REDMI / POCO（HyperOS / MIUI）** 的通用智能场景调度模块，自适应骁龙 / 天玑 / 玄戒多核多簇架构。
Magisk / KernelSU / APatch 通用，**高频核心（常驻守护、调参引擎、电源控制与实时遥测）采用原生静态 Rust 二进制（`hyperservod`），低频管理命令与 Framework 联动保留 Shell**，全参数可一键还原。

> 本模块为作者独立原创开发，支持 **骁龙 7s Gen 2（含 Note 13 Pro 5G）/ 天玑 7200-Ultra（Note 13 Pro+）/ 天玑 8100 / 骁龙 8 系 / 玄戒 O1** 及以上芯片的小米 / REDMI / POCO 机型。低于芯片线的型号仍会在安装时安全拦截。
> **不满足品牌或芯片门槛的设备会被安全拦截，不会写入任何节点。刷入前请备份。**

## v3.0.4 核心特性与修复

- **用户刷新率锁不让位系统省电**：开启刷新率锁或游戏围栏后，系统省电期保持 SurfaceFlinger 物理高刷锁并保护 settings 原值快照。
- **骁龙还原闭环修复**：补回 `bus_dcvs` `boost_freq` 还原、`idle_timer`/`core_ctl` 默认兜底还原、原厂温控钳频不误报失败，卸载清理 `dev_therm.active`。
- **支持芯片扩充**：新增骁龙 7s Gen 2（SM7435 / parrot）、7s Gen 3、7 Gen 1、7 Gen 3 与天玑 7200-Ultra（MT6886），安装与运行门禁同步。
- **双簇细分**：双簇低频簇硬件最高频 ≥2.6GHz 按性能簇比例调参，否则按小核簇处理。
- **配套客户端**：推荐搭配 **HyperServo App `v3.0.4`**（versionCode 62，`com.hyperservo.app`）。

## 档位策略概览

| 档位 | 何时自动启用 | 主要动作 |
|---|---|---|
| **省电** `powersave` | 日常轻载底档 / 息屏 / 夜间 / 低电量 / 过热 / 系统省电 / 省电分应用 | 大核/超大核按百分比封顶（**只降不升**）、GPU 限频（原厂更低则让位）、后台压制 |
| **均衡** `balanced` | 日常中载活跃使用 | `top-app` 唤醒加速（`uclamp.min=28`），后台组适度压制（`background=50`、`system-background=75`），GPU 默认 70% 封顶 |
| **息屏深睡** `deep_sleep` | 开启「息屏极致省电」且满足息屏时长 | 进一步压低休眠频率并协同 Deep Doze，听歌/导航豁免，亮屏自动还原 |
| **性能** `performance` | 前台游戏或性能分应用（含 60s 粘滞） | 解除我方封顶（仍遵守原厂温控让位）、`uclamp.min=64`、GPU 满血、建立游戏围栏与刷新率联动 |

## 常用命令与应急回退

- 查看状态：`su -c 'sh /data/adb/modules/hyperservo/bin/ctl.sh status'`
- 重载配置：`su -c 'sh /data/adb/modules/hyperservo/bin/ctl.sh reload'`
- 一键还原：`su -c 'sh /data/adb/modules/hyperservo/bin/ctl.sh restore'`
- 导出诊断：`su -c 'sh /data/adb/modules/hyperservo/bin/ctl.sh dumplog'`
- **强制回退纯 Shell 模式（应急排障）**：执行 `su -c 'HYPERSERVO_FORCE_SHELL=1 sh /data/adb/modules/hyperservo/bin/ctl.sh reload'` 即可跳过 `hyperservod`，临时切回纯 Shell 守护与调参。
- **避免模块冲突**：请勿同时启用其他改频、写 `cpuctl`/`uclamp` 或后台高频轮询 `dumpsys` 的模块（如 Scene 频率控制、常驻 `dumpsys` 循环脚本等）。
