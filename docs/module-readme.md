# HyperServo v3.0.3（正式版）

面向 **Xiaomi / REDMI / POCO（HyperOS / MIUI）** 的通用智能场景调度模块，自适应骁龙 / 天玑 / 玄戒多核多簇架构。
Magisk / KernelSU / APatch 通用，**高频核心（常驻守护、调参引擎、电源控制与实时遥测）采用原生静态 Rust 二进制（`hyperservod`），低频管理命令与 Framework 联动保留 Shell**，全参数可一键还原。

> 本模块为作者独立原创开发，支持 **天玑 8100 / 骁龙 7 Gen 3 / 骁龙 7+ Gen 2 / 骁龙 8 Gen 1 / 玄戒 O1** 及以上芯片的小米 / REDMI / POCO 机型（涵盖小米 12–18 系列、15S Pro、K50–K100 系列、Turbo 3–5、Pad 6S/7/8/K Pad 等），并扩展兼容 **Note 13 系列主流芯片**（骁龙 7s Gen 2、天玑 7200-Ultra、Helio G99、天玑 6080）。
> **不满足品牌或芯片门槛的设备会被安全拦截，不会写入任何节点。刷入前请备份。**

## v3.0.3 核心特性与修复

- **原生 Rust 核心（`hyperservod`）**：纯 Rust 标准库零外部依赖静态编译（`arm64-v8a`，约 581 KB），直接读写 sysfs/cgroup 节点。
  - **更低切档开销**：K70 至尊版实测核心 `rust_apply` 约 0–20 ms，完整 `ctl.sh apply` 链路约 430 ms（原纯 Shell 为 5–37 秒）。
  - **亮屏 2 秒守望切片**：前台切游戏或突发高载时自动中断休眠并快速复查，突发升档约 2–4 秒，降档保留迟滞防抖。
  - **原生零 fork GPU 让位**：均衡档默认 `GPU_BALANCED_PCT=70`（省电默认保留，可设为 `0` 不限），检测到原厂温控或系统已下压更低上限时自动让位，绝不顶穿原厂限制。
  - **原生高速 JSON 遥测**：`ctl.sh telemetry` 顶部直接 `exec hyperservod telemetry`，绕开 `common.sh` 加载与 `dumpsys` 阻塞。
- **游戏全联动与安全闭环**：
  - 守护自动切档、分应用刷新率变化与周期重刷统一走 `ctl.sh link` 全联动路径（含 `perf_fence` / `Joyose` / 120Hz 刷新率锁），默认配置下游戏升档也会建立围栏对抗锁 60 帧。
  - `apply.lock` 互斥锁由 Rust 与 Shell 共享；`mine.boot_id` 与 Shell 完全对齐，同 boot 覆盖升级不会误删归属记录。
  - 内置守护看门狗：若 `hyperservod` 异常退出，自动清理可能残留的深睡 `force-idle` 并最多重试 3 次，仍失败或二进制缺失时自动回退 Shell `scened.sh`。
  - 旁路供电保持移除；恒温快充采用 `charge_control_limit` + `sconfig` 双节点写入与严格还原校检。
- **配套客户端**：推荐搭配 **HyperServo App `v3.0.3`**（`com.hyperservo.app`）。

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
