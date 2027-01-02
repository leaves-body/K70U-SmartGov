//! Native Rust kernel parameter applier (`tune.sh` + `gpu.sh` fast-path replacement).
//! Preserves strict OEM thermal yield (`[guard]`), first-write backup (`backup.tsv`),
//! cross-cluster monotonic frequency guard, A720 floor guard, uclamp readback verify,
//! cpuset subset-only narrowing, VM/IO, MTK FPSGO/GED/MIgT, and GPU OPP cap.
//! Pure Rust `std` — zero external dependencies.

use std::collections::HashSet;
use std::fs;
use std::path::Path;
#[cfg(test)]
use std::path::PathBuf;
use std::process::Command;

use crate::config::{Config, Profile};
use crate::guard::{GuardContext, WriteOutcome};
use crate::sensor::{self, CpuPolicy, CpuTopology};
use crate::sysfs;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum ClusterRole {
    Eff,
    Big,
    Prime,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum CapResult {
    Applied,
    Yielded,
    Failed,
}

fn pct_for_role(
    cfg: &Config,
    p: Profile,
    role: ClusterRole,
    pol_cnt: usize,
    eff_hw_khz: u64,
    ultra: bool,
) -> u8 {
    // 2-cluster all-big-core (e.g. Snapdragon 8 Elite, eff >= 2.6GHz) uses mid ratios;
    // 2-cluster traditional big.LITTLE (e.g. SM7435 / MT6886, A55/A510 ~2.0GHz) uses little ratios.
    let two_cluster_all_big = pol_cnt == 2 && eff_hw_khz >= 2_600_000;
    let raw = match (p, role) {
        (Profile::GameSustain, ClusterRole::Eff) => {
            if two_cluster_all_big {
                cfg.game_sustain_mid_pct
            } else {
                cfg.game_sustain_little_pct
            }
        }
        (Profile::GameSustain, ClusterRole::Big) => cfg.game_sustain_mid_pct,
        (Profile::GameSustain, ClusterRole::Prime) => cfg.game_sustain_big_pct,
        (Profile::Balanced, ClusterRole::Eff) => {
            if two_cluster_all_big {
                cfg.bal_pct_mid
            } else {
                cfg.bal_pct_little
            }
        }
        (Profile::Balanced, ClusterRole::Big) => cfg.bal_pct_mid,
        (Profile::Balanced, ClusterRole::Prime) => cfg.bal_pct_big,
        (Profile::DeepSleep, ClusterRole::Eff) => 30,
        (Profile::DeepSleep, ClusterRole::Big) => 1,
        (Profile::DeepSleep, ClusterRole::Prime) => 1,
        (Profile::Powersave, ClusterRole::Eff) => {
            if two_cluster_all_big {
                if ultra { 40 } else { cfg.pow_pct_mid }
            } else if ultra {
                60
            } else {
                cfg.pow_pct_little
            }
        }
        (Profile::Powersave, ClusterRole::Big) => {
            if ultra { 40 } else { cfg.pow_pct_mid }
        }
        (Profile::Powersave, ClusterRole::Prime) => {
            if ultra { 35 } else { cfg.pow_pct_big }
        }
        _ => 100,
    };
    raw.min(100) as u8
}

fn cluster_guard_pct(my_hw_khz: u64, my_pct: u8, ceiling_khz: u64) -> u8 {
    if my_hw_khz == 0 || my_pct == 0 || ceiling_khz == 0 {
        return my_pct;
    }
    let clamped_pct = my_pct.min(100) as u64;
    if (my_hw_khz * clamped_pct / 100) > ceiling_khz {
        let max_pct = ((ceiling_khz * 100) / my_hw_khz).clamp(1, 100) as u8;
        max_pct.min(my_pct)
    } else {
        my_pct
    }
}

fn snap_freq_down(avail: &[u64], target: u64) -> u64 {
    let mut best = 0u64;
    for &f in avail {
        if f <= target && f > best {
            best = f;
        }
    }
    if best > 0 { best } else { target }
}

fn snap_freq_up(avail: &[u64], floor_khz: u64, ceiling_khz: u64) -> u64 {
    for &f in avail {
        if f >= floor_khz {
            if ceiling_khz == 0 || f <= ceiling_khz {
                return f;
            }
            break;
        }
    }
    floor_khz
}

fn cap_policy(
    ctx: &GuardContext,
    pol: &CpuPolicy,
    pct: u8,
    floor_khz: u64,
    allow_stale_unlock: bool,
    dev_override: bool,
) -> CapResult {
    if pct >= 100 {
        return if release_policy_cap(ctx, pol, allow_stale_unlock, dev_override) {
            CapResult::Applied
        } else {
            CapResult::Failed
        };
    }
    if pct == 0 {
        return CapResult::Applied;
    }
    let hwmax = pol.hw_max_khz;
    if hwmax == 0 {
        return CapResult::Applied;
    }
    let mut target = (hwmax * pct as u64) / 100;
    if floor_khz > 0 && target < floor_khz {
        target = floor_khz;
    }
    if !pol.avail_khz.is_empty() {
        target = snap_freq_down(&pol.avail_khz, target);
    }
    if target > hwmax {
        target = hwmax;
    }

    let max_node = pol.path.join("scaling_max_freq");
    let max_path = max_node.to_string_lossy().to_string();
    let cur = match sysfs::read_u64(&max_node) {
        Some(v) => v,
        None => return CapResult::Yielded,
    };

    let mkey = format!("cpu.{}", pol.name);
    let mine = ctx.mine_get(&mkey);

    if cur == target {
        if mine.is_some() || cur == hwmax {
            ctx.mine_set(&mkey, target);
        }
        return CapResult::Applied;
    }

    // Strict OEM thermal yield: never raise above an OEM-lowered cap that we do not own.
    if cur > 0 && cur < target && mine != Some(cur) && !dev_override {
        let is_xres = sysfs::read_trim(pol.path.join("scaling_governor"))
            .map(|g| g.eq_ignore_ascii_case("xres"))
            .unwrap_or(false);
        if !is_xres {
            ctx.log_yield(&format!(
                "原厂优先(正常): {} 系统当前上限 {}MHz 低于模块目标 {}MHz，保持原厂限制",
                pol.name,
                cur / 1000,
                target / 1000
            ));
        }
        return CapResult::Yielded;
    }

    match ctx.write_node(&max_path, &target.to_string()) {
        WriteOutcome::Ok(_) => {
            ctx.mine_set(&mkey, target);
            CapResult::Applied
        }
        WriteOutcome::Clamped(got_str) => {
            if let Ok(got) = got_str.parse::<u64>() {
                if got > 0 && got < cur {
                    ctx.mine_set(&mkey, got);
                    return CapResult::Applied;
                }
            }
            CapResult::Yielded
        }
        WriteOutcome::Failed => {
            ctx.warn_always(&format!(
                "CPU 节点不可写/受系统保护({}): 当前上限 {}MHz，请排查是否与其他调度或温控模块冲突",
                pol.name,
                cur / 1000
            ));
            CapResult::Yielded
        }
    }
}

fn release_policy_cap(
    ctx: &GuardContext,
    pol: &CpuPolicy,
    allow_stale_unlock: bool,
    dev_override: bool,
) -> bool {
    let mkey = format!("cpu.{}", pol.name);
    let fkey = format!("floor.{}", pol.name);
    let max_node = pol.path.join("scaling_max_freq");
    let max_path = max_node.to_string_lossy().to_string();

    let cur = sysfs::read_u64(&max_node);
    let hwmax = pol.hw_max_khz;
    let mine = ctx.mine_get(&mkey);

    if !dev_override {
    if let Some(mval) = mine {
        match cur {
            Some(cval) if cval < mval => {
                let is_xres = sysfs::read_trim(pol.path.join("scaling_governor"))
                    .map(|g| g.eq_ignore_ascii_case("xres"))
                    .unwrap_or(false);
                if !is_xres {
                    ctx.log_yield(&format!(
                        "原厂优先(正常): {} 放宽时系统上限 {}MHz 低于上次记录 {}MHz，保持原厂限制",
                        pol.name, cval / 1000, mval / 1000
                    ));
                }
                ctx.mine_del(&mkey);
                ctx.mine_del(&fkey);
                return true;
            }
            None => {
                ctx.log_yield(&format!(
                    "原厂优先(正常): {} 当前上限暂不可读，保持当前状态",
                    pol.name
                ));
                ctx.mine_del(&mkey);
                ctx.mine_del(&fkey);
                return true;
            }
            // cval == mval（我方自有封顶）或 cval > mval（原厂已主动抬高上限，非温控压频）：正常放开至目标上限
            _ => {}
        }
    } else if let Some(cval) = cur {
        if hwmax > 0 && cval > 0 && cval < hwmax && !allow_stale_unlock {
            ctx.warn_always(&format!(
                "放宽跳过: {} 存在非我方限制 {}MHz，保持不动",
                pol.name,
                cval / 1000
            ));
            return true;
        }
    }
    }

    let mut target = if dev_override && hwmax > 0 {
        hwmax
    } else {
        ctx.node_orig(&max_path)
            .and_then(|s| s.parse::<u64>().ok())
            .unwrap_or(hwmax)
    };
    if hwmax > 0 && target > hwmax {
        target = hwmax;
    }
    if target == 0 {
        return false;
    }
    if let Some(cval) = cur {
        if target < cval {
            return true;
        }
    }

    match ctx.write_node(&max_path, &target.to_string()) {
        WriteOutcome::Ok(_) => {
            ctx.mine_del(&mkey);
            ctx.mine_del(&fkey);
            true
        }
        WriteOutcome::Clamped(got_str) => {
            if let Ok(got) = got_str.parse::<u64>() {
                ctx.mine_set(&mkey, got);
            }
            true
        }
        WriteOutcome::Failed => true,
    }
}

fn uclamp_write(ctx: &GuardContext, path: &Path, val: &str) {
    if !path.exists() {
        return;
    }
    let p = path.to_string_lossy().to_string();
    if let Some(cur) = sysfs::read_trim(path) {
        if sysfs::norm_eq(&cur, val) {
            return;
        }
    }
    if matches!(ctx.write_node(&p, val), WriteOutcome::Ok(_)) {
        return;
    }
    if !val.is_empty() && val.bytes().all(|b| b.is_ascii_digit()) {
        let fval = format!("{}.00", val);
        if matches!(ctx.write_node(&p, &fval), WriteOutcome::Ok(_)) {
            return;
        }
    }
    let got = sysfs::read_trim(path).unwrap_or_else(|| "空".to_string());
    ctx.warn_always(&format!(
        "uclamp 写入未生效: {} 写 {} 回读 {}（内核拒绝或被其他模块改回）",
        p, val, got
    ));
}

fn apply_uclamp(ctx: &GuardContext, p: Profile, ultra: bool) {
    let (tmin, bmax, boost, lat, sbmax) = match p {
        Profile::GameSustain => ("15", "60", "0", "1", "80"),
        Profile::Balanced => ("8", "50", "0", "1", "75"),
        Profile::DeepSleep => ("0", "10", "0", "0", "20"),
        Profile::Powersave => {
            if ultra {
                ("0", "15", "0", "1", "30")
            } else {
                ("0", "30", "0", "1", "50")
            }
        }
        Profile::Performance | Profile::Auto => ("25", "max", "5", "1", "max"),
    };

    for base in ["/dev/cpuctl", "/dev/cpuctl_ksu"] {
        let bpath = Path::new(base);
        if !bpath.is_dir() {
            continue;
        }
        let top = bpath.join("top-app");
        if top.is_dir() {
            uclamp_write(ctx, &top.join("cpu.uclamp.max"), "max");
            uclamp_write(ctx, &top.join("cpu.uclamp.min"), tmin);
            uclamp_write(ctx, &top.join("cpu.uclamp.latency_sensitive"), lat);
        }
        let fg = bpath.join("foreground");
        if fg.is_dir() {
            uclamp_write(ctx, &fg.join("cpu.uclamp.max"), "max");
        }
        let bg = bpath.join("background");
        if bg.is_dir() {
            uclamp_write(ctx, &bg.join("cpu.uclamp.min"), "0");
            uclamp_write(ctx, &bg.join("cpu.uclamp.max"), bmax);
        }
        let sbg = bpath.join("system-background");
        if sbg.is_dir() {
            uclamp_write(ctx, &sbg.join("cpu.uclamp.max"), sbmax);
            uclamp_write(ctx, &sbg.join("cpu.uclamp.min"), "0");
        }
    }

    for base in ["/dev/stune", "/dev/stune_ksu"] {
        let bpath = Path::new(base);
        if !bpath.is_dir() {
            continue;
        }
        for grp in ["top-app", "foreground", "background"] {
            let d = bpath.join(grp);
            if d.is_dir() {
                let bnode = d.join("schedtune.boost");
                if bnode.exists() {
                    ctx.write_node(&bnode.to_string_lossy(), boost);
                }
                let pnode = d.join("schedtune.prefer_idle");
                if pnode.exists() {
                    ctx.write_node(&pnode.to_string_lossy(), "0");
                }
            }
        }
    }
}

fn cpuset_is_subset(a: &str, b: &str) -> bool {
    let sa: HashSet<u32> = match sensor::expand_cpu_list(a) {
        Some(v) => v.into_iter().collect(),
        None => return false,
    };
    let sb: HashSet<u32> = match sensor::expand_cpu_list(b) {
        Some(v) => v.into_iter().collect(),
        None => return false,
    };
    sa.is_subset(&sb)
}

fn apply_cpuset(ctx: &GuardContext, cfg: &Config, topo: &CpuTopology, p: Profile) {
    if !topo.ok {
        return;
    }
    let eff_cpus = &topo.policies[topo.eff_idx].related_cpus;
    if eff_cpus.is_empty() {
        return;
    }
    let eff_range = if eff_cpus.len() == 1 {
        eff_cpus[0].to_string()
    } else {
        format!("{}-{}", eff_cpus[0], eff_cpus[eff_cpus.len() - 1])
    };

    // background
    let bg_path = "/dev/cpuset/background/cpus";
    if Path::new(bg_path).exists() {
        if matches!(p, Profile::Performance | Profile::GameSustain) {
            ctx.restore_node(bg_path);
        } else if let Some(cur) = sysfs::read_trim(bg_path) {
            let cur_clean: String = cur.chars().filter(|c| !c.is_whitespace()).collect();
            if cur_clean != eff_range {
                let orig = ctx.node_orig(bg_path);
                if orig.as_deref() == Some(eff_range.as_str())
                    || cpuset_is_subset(&eff_range, &cur_clean)
                {
                    ctx.write_node(bg_path, &eff_range);
                }
            }
        }
    }

    // system-background
    let sbg_path = "/dev/cpuset/system-background/cpus";
    if Path::new(sbg_path).exists() {
        if matches!(p, Profile::Performance | Profile::GameSustain) {
            ctx.restore_node(sbg_path);
        } else {
            let present_max = sysfs::read_trim("/sys/devices/system/cpu/present")
                .and_then(|s| sensor::expand_cpu_list(&s))
                .and_then(|v| v.into_iter().max())
                .unwrap_or(7);
            let pri_first = if present_max >= 9 {
                8
            } else {
                topo.policies[topo.prime_idx]
                    .related_cpus
                    .first()
                    .copied()
                    .unwrap_or(7)
            };
            let auto_sbg = if pri_first > 1 {
                format!("0-{}", pri_first - 1)
            } else if pri_first == 1 {
                "0".to_string()
            } else {
                "0-6".to_string()
            };
            let target = if cfg.cpuset_sysbg.is_empty()
                || cfg.cpuset_sysbg == "auto"
                || (cfg.cpuset_sysbg == "0-6" && pri_first <= 6)
            {
                auto_sbg
            } else {
                cfg.cpuset_sysbg.clone()
            };
            if let Some(cur) = sysfs::read_trim(sbg_path) {
                let cur_clean: String = cur.chars().filter(|c| !c.is_whitespace()).collect();
                if cur_clean != target {
                    let orig = ctx.node_orig(sbg_path);
                    if orig.as_deref() == Some(target.as_str())
                        || cpuset_is_subset(&target, &cur_clean)
                    {
                        ctx.write_node(sbg_path, &target);
                    }
                }
            }
        }
    }
}

fn apply_vm_and_io(ctx: &GuardContext, cfg: &Config, p: Profile) {
    let (sw, dwb, de, vfs, ra) = match p {
        Profile::GameSustain | Profile::Balanced => ("100", "1500", "3000", "100", "128"),
        Profile::DeepSleep => ("60", "6000", "12000", "130", "32"),
        Profile::Powersave => ("80", "3000", "6000", "120", "64"),
        Profile::Performance | Profile::Auto => ("100", "500", "1500", "80", "256"),
    };

    if !(cfg.dev_mode && cfg.dev_zram_enable) {
        ctx.write_node("/proc/sys/vm/swappiness", sw);
    }
    ctx.write_node("/proc/sys/vm/dirty_writeback_centisecs", dwb);
    ctx.write_node("/proc/sys/vm/dirty_expire_centisecs", de);
    ctx.write_node("/proc/sys/vm/vfs_cache_pressure", vfs);

    if let Ok(rd) = fs::read_dir("/sys/block") {
        for entry in rd.flatten() {
            let name = entry.file_name().to_string_lossy().to_string();
            if name.starts_with("loop")
                || name.starts_with("ram")
                || name.starts_with("zram")
                || name.starts_with("dm-")
            {
                continue;
            }
            let q = entry.path().join("queue");
            let add_rand = q.join("add_random");
            if add_rand.exists() {
                ctx.write_node(&add_rand.to_string_lossy(), "0");
            }
            let ra_node = q.join("read_ahead_kb");
            if ra_node.exists() {
                ctx.write_node(&ra_node.to_string_lossy(), ra);
            }
        }
    }
    ctx.write_node("/proc/sys/net/ipv4/tcp_moderate_rcvbuf", "1");
}

fn apply_mtk_game_nodes(
    ctx: &GuardContext,
    cfg: &Config,
    p: Profile,
    nodes_lines: &mut Vec<String>,
) {
    let nodes: [(&str, &str, &str, &str); 4] = [
        ("fpsgo_gcc", "/sys/module/mtk_fpsgo/parameters/gcc_enable", "1", "0"),
        ("fpsgo_aff", "/sys/module/mtk_fpsgo/parameters/boost_affinity", "1", "0"),
        ("ged_margin", "/sys/kernel/ged/hal/dvfs_margin_value", "599", "520"),
        ("migt_perf", "/sys/module/migt/parameters/perf_mod", "2", "1"),
    ];

    for (key, path, perf_val, pow_val) in nodes {
        if !Path::new(path).exists() {
            nodes_lines.push(format!("{}=unsupported|missing", key));
            continue;
        }
        if !cfg.mtk_game_tune {
            if ctx.node_orig(path).is_some() {
                ctx.restore_node(path);
                let cur = sysfs::read_trim(path).unwrap_or_default();
                nodes_lines.push(format!("{}=restored|{}", key, cur));
            } else {
                let cur = sysfs::read_trim(path).unwrap_or_else(|| "na".into());
                nodes_lines.push(format!("{}=disabled|untouched:{}", key, cur));
            }
            continue;
        }

        match p {
            Profile::Performance | Profile::GameSustain => {
                match ctx.write_node(path, perf_val) {
                    WriteOutcome::Ok(v) => nodes_lines.push(format!("{}=ok|{}", key, v)),
                    WriteOutcome::Clamped(v) => {
                        nodes_lines.push(format!("{}=mismatch|want={},got={}", key, perf_val, v))
                    }
                    WriteOutcome::Failed => {
                        let cur = sysfs::read_trim(path).unwrap_or_else(|| "na".into());
                        nodes_lines.push(format!("{}=unsupported|readonly:{}", key, cur));
                    }
                }
            }
            Profile::Powersave | Profile::DeepSleep => {
                match ctx.write_node(path, pow_val) {
                    WriteOutcome::Ok(v) => nodes_lines.push(format!("{}=ok|{}", key, v)),
                    WriteOutcome::Clamped(v) => {
                        nodes_lines.push(format!("{}=mismatch|want={},got={}", key, pow_val, v))
                    }
                    WriteOutcome::Failed => {
                        let cur = sysfs::read_trim(path).unwrap_or_else(|| "na".into());
                        nodes_lines.push(format!("{}=unsupported|readonly:{}", key, cur));
                    }
                }
            }
            _ => {
                if ctx.node_orig(path).is_some() {
                    ctx.restore_node(path);
                    let cur = sysfs::read_trim(path).unwrap_or_default();
                    nodes_lines.push(format!("{}=restored|{}", key, cur));
                } else {
                    let cur = sysfs::read_trim(path).unwrap_or_else(|| "na".into());
                    nodes_lines.push(format!("{}=disabled|untouched:{}", key, cur));
                }
            }
        }
    }
}

fn gpu_norm_mhz(raw: u64) -> Option<u64> {
    if raw == 0 {
        return None;
    }
    if raw > 10_000_000 {
        Some(raw / 1_000_000)
    } else if raw > 10_000 {
        Some(raw / 1_000)
    } else {
        Some(raw)
    }
}

fn gpu_read_cap_mhz() -> Option<u64> {
    let mut best: Option<u64> = None;
    let mut acc = |v: Option<u64>| {
        if let Some(m) = v.and_then(gpu_norm_mhz) {
            best = Some(match best {
                Some(cur) => cur.min(m),
                None => m,
            });
        }
    };
    acc(sysfs::read_u64("/sys/class/kgsl/kgsl-3d0/max_gpuclk"));
    acc(sysfs::read_u64("/sys/module/ged/parameters/gpu_cust_upbound_freq"));
    acc(sysfs::read_u64("/proc/gpufreqv2/fix_target_freq"));
    acc(sysfs::read_u64("/proc/gpufreq/gpufreq_opp_freq"));
    if Path::new("/sys/class/devfreq/gpufreq/max_freq").exists() {
        acc(sysfs::read_u64("/sys/class/devfreq/gpufreq/max_freq"));
    } else if let Ok(rd) = fs::read_dir("/sys/class/devfreq") {
        for entry in rd.flatten() {
            let d = entry.path();
            let dname = entry.file_name().to_string_lossy().to_ascii_lowercase();
            let n = sysfs::read_trim(d.join("name"))
                .unwrap_or_default()
                .to_ascii_lowercase();
            let hay = format!("{} {}", dname, n);
            if hay.contains("gpu")
                || hay.contains("mali")
                || hay.contains("kgsl")
                || hay.contains("adreno")
                || hay.contains("immortalis")
                || hay.contains("panthor") || hay.contains("xring")
            {
                acc(sysfs::read_u64(d.join("max_freq")));
            }
        }
    }
    best
}

fn gpu_opp_top_mhz() -> Option<u64> {
    // Fast native read of top OPP frequency for percentage estimation
    if let Some(line) = sysfs::read_trim("/sys/class/kgsl/kgsl-3d0/gpu_available_frequencies") {
        let top = line
            .split_whitespace()
            .filter_map(|t| t.parse::<u64>().ok())
            .filter_map(gpu_norm_mhz)
            .max();
        if top.is_some() {
            return top;
        }
    }
    if let Some(line) = sysfs::read_trim("/sys/class/devfreq/gpufreq/available_frequencies") {
        let top = line
            .split_whitespace()
            .filter_map(|t| t.parse::<u64>().ok())
            .filter_map(gpu_norm_mhz)
            .max();
        if top.is_some() {
            return top;
        }
    }
    if let Ok(rd) = fs::read_dir("/sys/class/devfreq") {
        for entry in rd.flatten() {
            let d = entry.path();
            let dname = entry.file_name().to_string_lossy().to_ascii_lowercase();
            let n = sysfs::read_trim(d.join("name"))
                .unwrap_or_default()
                .to_ascii_lowercase();
            let hay = format!("{} {}", dname, n);
            if hay.contains("gpu")
                || hay.contains("mali")
                || hay.contains("kgsl")
                || hay.contains("adreno")
                || hay.contains("immortalis")
                || hay.contains("panthor") || hay.contains("xring")
            {
                if let Some(line) = sysfs::read_trim(d.join("available_frequencies")) {
                    let top = line
                        .split_whitespace()
                        .filter_map(|t| t.parse::<u64>().ok())
                        .filter_map(gpu_norm_mhz)
                        .max();
                    if top.is_some() {
                        return top;
                    }
                }
            }
        }
    }
    for f in [
        "/proc/gpufreqv2/gpu_avail_opp_table",
        "/proc/gpufreqv2/gpu_working_opp_table",
        "/proc/gpufreq/gpufreq_opp_dump",
    ] {
        if let Ok(text) = fs::read_to_string(f) {
            let mut max_m = 0u64;
            for tok in text.split(|c: char| !c.is_ascii_digit()) {
                if let Ok(v) = tok.parse::<u64>() {
                    if (200_000..=3_000_000).contains(&v) {
                        max_m = max_m.max(v / 1000);
                    }
                }
            }
            if max_m > 0 {
                return Some(max_m);
            }
        }
    }
    None
}

fn apply_gpu_profile(ctx: &GuardContext, cfg: &Config, p: Profile, allow_stale_unlock: bool, dev_override: bool) -> bool {
    let mine = ctx.mine_get("gpu.max");
    let has_state = ctx.gpu_state_path().exists();

    if !cfg.gpu_ctrl && !has_state && mine.is_none() {
        return true;
    }
    if p == Profile::Balanced && cfg.gpu_balanced_pct == 0 && !has_state && mine.is_none() {
        return true;
    }
    if p == Profile::Performance && cfg.gpu_game_max_mhz == 0 && !has_state && mine.is_none() {
        let gpu_stuck_low = allow_stale_unlock
            && gpu_read_cap_mhz()
                .zip(gpu_opp_top_mhz())
                .map(|(cur, top)| cur > 0 && cur + 50 < top)
                .unwrap_or(false);
        if !gpu_stuck_low {
            return true;
        }
    }

    // Zero-fork OEM yield check: avoids 2-3s `sh gpu.sh` fork whenever OEM thermal
    // already holds GPU lower than our target (or modified our cap).
    if !dev_override { if let Some(cur_cap) = gpu_read_cap_mhz() {
        if let Some(m) = mine {
            if cur_cap != m && !(p == Profile::Performance && allow_stale_unlock) {
                ctx.log_yield(&format!(
                    "原厂优先(正常): GPU 系统上限 {}MHz 与上次记录 {}MHz 不一致，保持原厂状态",
                    cur_cap, m
                ));
                return true;
            }
        } else {
            let pct_opt = match p {
                Profile::Powersave | Profile::DeepSleep => Some(cfg.gpu_powersave_pct),
                Profile::Balanced if cfg.gpu_balanced_pct > 0 && cfg.gpu_balanced_pct < 100 => {
                    Some(cfg.gpu_balanced_pct)
                }
                Profile::GameSustain
                    if cfg.game_sustain_gpu_pct > 0 && cfg.game_sustain_gpu_pct < 100 =>
                {
                    Some(cfg.game_sustain_gpu_pct)
                }
                _ => None,
            };
            if let Some(pct) = pct_opt {
                if let Some(top) = gpu_opp_top_mhz() {
                    let est_target = (top * pct as u64) / 100;
                    if cur_cap < est_target {
                        ctx.log_yield(&format!(
                            "原厂优先(正常): GPU 系统上限 {}MHz 低于目标约 {}MHz，保持原厂限制",
                            cur_cap, est_target
                        ));
                        return true;
                    }
                }
            } else if p == Profile::Performance && cfg.gpu_game_max_mhz > 0 {
                if cur_cap < cfg.gpu_game_max_mhz as u64 {
                    ctx.log_yield(&format!(
                        "原厂优先(正常): GPU 系统上限 {}MHz 低于目标 {}MHz，保持原厂限制",
                        cur_cap, cfg.gpu_game_max_mhz
                    ));
                    return true;
                }
            }
        }
    }

    }
    let gpush = ctx.modroot.join("bin").join("gpu.sh");
    if gpush.exists() {
        let fail_flag = ctx.rundir.join("gpu.fail_boot");
        let cur_boot = sysfs::read_trim("/proc/sys/kernel/random/boot_id")
            .unwrap_or_else(|| "boot".into());
        if let Some(prev_boot) = sysfs::read_trim(&fail_flag) {
            if prev_boot == cur_boot {
                return true;
            }
        }
        let ok = Command::new("sh")
            .arg(&gpush)
            .arg("apply")
            .arg(p.as_str())
            .env("HYPERSERVO_ROOT", &ctx.modroot)
            .env("HYPERSERVO_DEV_THERM_OVERRIDE", if dev_override { "1" } else { "0" })
            .status()
            .map(|s| s.success())
            .unwrap_or(false);
        if !ok {
            let _ = fs::write(&fail_flag, format!("{}
", cur_boot));
            ctx.log_yield(&format!(
                "原厂优先(正常): GPU 限频节点受内核保护或只读（apply {}），本次开机已自动静默让位，不影响 CPU 调度",
                p.as_str()
            ));
            return true;
        } else {
            let _ = fs::remove_file(&fail_flag);
        }
        return ok;
    }
    true
}

/// Apply a scheduling profile natively in Rust (zero-fork CPU/uclamp/cpuset/VM/IO/MTK).

fn restore_if_backed_up(ctx: &GuardContext, node: &str) -> bool {
    if !Path::new(node).exists() || ctx.node_orig(node).is_none() {
        return true;
    }
    ctx.restore_node(node)
}

fn restore_or_default(ctx: &GuardContext, node: &str, default_val: &str) -> bool {
    if !Path::new(node).exists() {
        return true;
    }
    if ctx.node_orig(node).is_some() {
        return ctx.restore_node(node);
    }
    if let Some(cur) = sysfs::read_trim(node) {
        if sysfs::norm_eq(&cur, default_val) {
            return true;
        }
    }
    // Never fail profile switch on a node we never modified/backed up
    true
}

fn apply_vendor_extras(ctx: &GuardContext, cfg: &Config, p: Profile) -> bool {
    let mut all_ok = true;

    // 1) MTK Dimensity 9300 DDR Floor Boost
    let ddr_node = "/sys/class/devfreq/mtk-dvfsrc-devfreq/userspace/set_freq";
    let ddr_stamp = ctx.rundir.join("ddr_floor.active");
    if cfg.dev_mode
        && cfg.ddr_floor_boost
        && Path::new(ddr_node).exists()
        && matches!(p, Profile::Performance | Profile::GameSustain)
    {
        if matches!(
            ctx.write_node(ddr_node, "5500000000"),
            WriteOutcome::Ok(_) | WriteOutcome::Clamped(_)
        ) {
            let _ = sysfs::write_atomic(&ddr_stamp, "1\n");
        }
    } else if ddr_stamp.exists() {
        if restore_if_backed_up(ctx, ddr_node) {
            let _ = fs::remove_file(&ddr_stamp);
        } else {
            all_ok = false;
        }
    }

    // 2) QCOM Adreno GPU Tune (throttling / bus_split / idle_timer)
    // Only restore nodes that HyperServo actually modified & backed up (prevents rc=1 on stock GKI defaults).
    let kgsl = Path::new("/sys/class/kgsl/kgsl-3d0");
    let qg_stamp = ctx.rundir.join("qcom_gpu.active");
    if cfg.qcom_gpu_tune && kgsl.is_dir() {
        let mut touched = Vec::new();
        match p {
            Profile::Performance if cfg.dev_mode => {
                for (n, v) in [("throttling", "0"), ("bus_split", "0"), ("idle_timer", "80")] {
                    let np = kgsl.join(n);
                    if np.exists()
                        && matches!(
                            ctx.write_node(&np.to_string_lossy(), v),
                            WriteOutcome::Ok(_) | WriteOutcome::Clamped(_)
                        )
                    {
                        touched.push(n);
                    }
                }
            }
            Profile::Powersave | Profile::DeepSleep => {
                if !restore_if_backed_up(ctx, &kgsl.join("throttling").to_string_lossy()) {
                    all_ok = false;
                }
                for (n, v) in [("bus_split", "1"), ("idle_timer", "48")] {
                    let np = kgsl.join(n);
                    if np.exists()
                        && matches!(
                            ctx.write_node(&np.to_string_lossy(), v),
                            WriteOutcome::Ok(_) | WriteOutcome::Clamped(_)
                        )
                    {
                        touched.push(n);
                    }
                }
            }
            Profile::Balanced => {
                if !restore_if_backed_up(ctx, &kgsl.join("throttling").to_string_lossy()) {
                    all_ok = false;
                }
                if !restore_if_backed_up(ctx, &kgsl.join("idle_timer").to_string_lossy()) {
                    all_ok = false;
                }
                let np = kgsl.join("bus_split");
                if np.exists()
                    && matches!(
                        ctx.write_node(&np.to_string_lossy(), "1"),
                        WriteOutcome::Ok(_) | WriteOutcome::Clamped(_)
                    )
                {
                    touched.push("bus_split");
                }
            }
            _ => {
                for n in ["throttling", "bus_split", "idle_timer"] {
                    if !restore_if_backed_up(ctx, &kgsl.join(n).to_string_lossy()) {
                        all_ok = false;
                    }
                }
            }
        }
        if touched.is_empty() {
            if all_ok {
                let _ = fs::remove_file(&qg_stamp);
            }
        } else {
            let _ = sysfs::write_atomic(&qg_stamp, &format!("{}\n", touched.join(" ")));
        }
    } else if qg_stamp.exists() {
        let mut qg_ok = true;
        for n in ["throttling", "bus_split", "idle_timer"] {
            if !restore_if_backed_up(ctx, &kgsl.join(n).to_string_lossy()) {
                qg_ok = false;
            }
        }
        if qg_ok {
            let _ = fs::remove_file(&qg_stamp);
        } else {
            all_ok = false;
        }
    }

    // 2.5) QCOM bus_dcvs DDR/LLCC boost (DEV_MODE && QCOM_BUS_BOOST && Performance/GameSustain)
    let qb_stamp = ctx.rundir.join("qcom_bus.active");
    if cfg.dev_mode
        && cfg.qcom_bus_boost
        && matches!(p, Profile::Performance | Profile::GameSustain)
    {
        let mut touched = Vec::new();
        for domain in ["DDR", "LLCC"] {
            let base_d = Path::new("/sys/devices/system/cpu/bus_dcvs").join(domain);
            if !base_d.is_dir() {
                continue;
            }
            let avail = sysfs::read_trim(base_d.join("available_frequencies"))
                .map(|s| {
                    let mut v: Vec<u64> = s
                        .split_whitespace()
                        .filter_map(|t| t.parse::<u64>().ok())
                        .collect();
                    v.sort_unstable();
                    v
                })
                .unwrap_or_default();
            if avail.len() < 2 {
                continue;
            }
            let floor_val = avail[avail.len() / 2];
            if let Ok(rd) = fs::read_dir(&base_d) {
                for entry in rd.flatten() {
                    let mf = entry.path().join("min_freq");
                    let bf = entry.path().join("boost_freq");
                    let target_node = if mf.exists() {
                        Some(mf)
                    } else if bf.exists() {
                        Some(bf)
                    } else {
                        None
                    };
                    if let Some(np) = target_node {
                        let s = np.to_string_lossy().to_string();
                        if matches!(
                            ctx.write_node(&s, &floor_val.to_string()),
                            WriteOutcome::Ok(_) | WriteOutcome::Clamped(_)
                        ) {
                            touched.push(s);
                        }
                    }
                }
            }
        }
        if !touched.is_empty() {
            let _ = sysfs::write_atomic(&qb_stamp, &format!("{}\n", touched.join(" ")));
        }
    } else if qb_stamp.exists() {
        let mut qb_ok = true;
        if let Ok(prev) = fs::read_to_string(&qb_stamp) {
            for tok in prev.split_whitespace() {
                if !restore_if_backed_up(ctx, tok) {
                    qb_ok = false;
                }
            }
        }
        if qb_ok {
            let _ = fs::remove_file(&qb_stamp);
        } else {
            all_ok = false;
        }
    }

    // 3) QCOM core_ctl min_cpus anti-offline (DEV_MODE && QCOM_CORE_CTL && Performance)
    let qc_stamp = ctx.rundir.join("qcom_corectl.active");
    if cfg.dev_mode && cfg.qcom_core_ctl && p == Profile::Performance {
        let mut touched = Vec::new();
        for cpu in 1..=7 {
            let node = format!("/sys/devices/system/cpu/cpu{}/core_ctl/min_cpus", cpu);
            let max_node = format!("/sys/devices/system/cpu/cpu{}/core_ctl/max_cpus", cpu);
            if Path::new(&node).exists() {
                if let Some(mx) = sysfs::read_u64(&max_node) {
                    if mx >= 1 {
                        let fl = ((mx + 1) / 2).max(1);
                        if matches!(
                            ctx.write_node(&node, &fl.to_string()),
                            WriteOutcome::Ok(_) | WriteOutcome::Clamped(_)
                        ) {
                            touched.push(node);
                        }
                    }
                }
            }
        }
        if !touched.is_empty() {
            let _ = sysfs::write_atomic(&qc_stamp, &format!("{}\n", touched.join(" ")));
        }
    } else if qc_stamp.exists() {
        let mut qc_ok = true;
        if let Ok(prev) = fs::read_to_string(&qc_stamp) {
            for tok in prev.split_whitespace() {
                if tok.starts_with("/sys/devices/system/cpu/cpu") {
                    if !restore_or_default(ctx, tok, "0") {
                        qc_ok = false;
                    }
                }
            }
        }
        if qc_ok {
            let _ = fs::remove_file(&qc_stamp);
        } else {
            all_ok = false;
        }
    }

    all_ok
}

/// 4-state apply outcome distinguishing full success, partial success,
/// intentional OEM thermal yield, and hard failure.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ApplyOutcome {
    FullSuccess,
    PartialSuccess,
    YieldedToOem,
    Failed,
}

impl ApplyOutcome {
    pub fn as_str(self) -> &'static str {
        match self {
            ApplyOutcome::FullSuccess => "full_success",
            ApplyOutcome::PartialSuccess => "partial_success",
            ApplyOutcome::YieldedToOem => "yielded_to_oem",
            ApplyOutcome::Failed => "failed",
        }
    }

    /// Whether the profile took effect at least partially (not a hard failure).
    pub fn is_effective(self) -> bool {
        !matches!(self, ApplyOutcome::Failed)
    }

    /// Whether no follow-up reconciliation retry is needed (FullSuccess or intentional OEM yield).
    pub fn is_settled(self) -> bool {
        matches!(self, ApplyOutcome::FullSuccess | ApplyOutcome::YieldedToOem)
    }
}

pub fn apply_profile(ctx: &GuardContext, cfg: &Config, raw_profile: Profile, is_k70u: bool) -> bool {
    let allow_stale_unlock = if raw_profile == Profile::Performance && ctx.test_root.is_none() {
        let mut ts = sensor::ThermalSampler::default();
        let (t_cpu, t_valid, _, t_batt, _) = ts.sample();
        t_valid && t_cpu < cfg.thermal_guard_c && (t_batt <= 0 || t_batt < cfg.game_batt_sustain_c)
    } else {
        false
    };
    apply_profile_inner(ctx, cfg, raw_profile, is_k70u, allow_stale_unlock).is_effective()
}

pub fn apply_profile_with_thermal_outcome(
    ctx: &GuardContext,
    cfg: &Config,
    raw_profile: Profile,
    is_k70u: bool,
    safe_thermal: bool,
) -> ApplyOutcome {
    apply_profile_inner(
        ctx,
        cfg,
        raw_profile,
        is_k70u,
        raw_profile == Profile::Performance && safe_thermal,
    )
}

#[allow(dead_code)]
pub fn apply_profile_with_thermal(
    ctx: &GuardContext,
    cfg: &Config,
    raw_profile: Profile,
    is_k70u: bool,
    safe_thermal: bool,
) -> bool {
    apply_profile_with_thermal_outcome(ctx, cfg, raw_profile, is_k70u, safe_thermal).is_effective()
}

fn apply_profile_inner(
    ctx: &GuardContext,
    cfg: &Config,
    raw_profile: Profile,
    is_k70u: bool,
    allow_stale_unlock: bool,
) -> ApplyOutcome {
    let t0 = sysfs::uptime_ms();
    if ctx.module_disabled() {
        return ApplyOutcome::FullSuccess;
    }
    let _apply_lk = ctx.acquire_dir_lock("apply.lock", 5000);
    if _apply_lk.is_none() {
        ctx.warn_always("获取 apply.lock 超时，跳过本次并发 apply");
        return ApplyOutcome::Failed;
    }
    let p = if raw_profile == Profile::Auto {
        Profile::Balanced
    } else {
        raw_profile
    };
    let ultra = cfg.powersave_ultra && p == Profile::Powersave;
    let dev_therm_override = cfg.dev_mode && cfg.dev_therm_enable;
    let floor_exempt = p == Profile::DeepSleep || ultra;

    let topo = sensor::discover_cpu_topology(&ctx.cpubase);
    let mut cpu_applied: usize = 0;
    let mut cpu_yielded: usize = 0;
    let mut cpu_failed: usize = 0;
    let mut aux_failed = false;

    let mut nodes_lines = Vec::new();
    if topo.ok {
        nodes_lines.push(format!("cpu_topology=ok|{}", topo.reason));
    } else {
        nodes_lines.push(format!("cpu_topology=invalid|{}", topo.reason));
        ctx.warn_always(&format!(
            "CPU 拓扑校验失败({}): 跳过 CPU 限频、A720 地板与 cpuset 绑定",
            topo.reason
        ));
    }

    // Build cross-cluster cap table (monotonic guard: prime >= big >= eff)
    let pol_cnt = topo.policies.len();
    let mut cluster_caps: Vec<u64> = Vec::with_capacity(pol_cnt);
    if topo.ok && p != Profile::DeepSleep {
        for (i, pol) in topo.policies.iter().enumerate() {
            let role = if i == topo.eff_idx {
                ClusterRole::Eff
            } else if i == topo.prime_idx {
                ClusterRole::Prime
            } else {
                ClusterRole::Big
            };
            let eff_hw_khz = topo.policies[topo.eff_idx].hw_max_khz;
            let pct = pct_for_role(cfg, p, role, pol_cnt, eff_hw_khz, ultra);
            let cap = if pct > 0 && pct < 100 {
                (pol.hw_max_khz * pct as u64) / 100
            } else {
                pol.hw_max_khz
            };
            cluster_caps.push(cap);
        }
    }

    let ceiling_above = |idx: usize| -> u64 {
        if cluster_caps.is_empty() {
            return 0;
        }
        let mut c = 0u64;
        for (i, &cap) in cluster_caps.iter().enumerate() {
            if i > idx && cap > 0 && (c == 0 || cap < c) {
                c = cap;
            }
        }
        c
    };

    if topo.ok {
        for (i, pol) in topo.policies.iter().enumerate() {
            let role = if i == topo.eff_idx {
                ClusterRole::Eff
            } else if i == topo.prime_idx {
                ClusterRole::Prime
            } else {
                ClusterRole::Big
            };
            let eff_hw_khz = topo.policies[topo.eff_idx].hw_max_khz;
            let mut pct = pct_for_role(cfg, p, role, pol_cnt, eff_hw_khz, ultra);
            let ceil = ceiling_above(i);
            if ceil > 0 {
                pct = cluster_guard_pct(pol.hw_max_khz, pct, ceil);
            }
            let mut eff_floor = 0u64;
            if is_k70u && role == ClusterRole::Eff && p != Profile::Performance && !floor_exempt {
                if cfg.cpu_floor_mhz > 0 {
                    eff_floor = cfg.cpu_floor_mhz as u64 * 1000;
                    if ceil > 0 && eff_floor > ceil {
                        eff_floor = ceil;
                    }
                }
            }
            match cap_policy(ctx, pol, pct, eff_floor, allow_stale_unlock, dev_therm_override) {
                CapResult::Applied => cpu_applied += 1,
                CapResult::Yielded => cpu_yielded += 1,
                CapResult::Failed => cpu_failed += 1,
            }
        }
    }

    // A720 floor guard status
    let floor_status = if !topo.ok {
        format!("skipped|topology_invalid:{}", topo.reason)
    } else if !is_k70u || cfg.cpu_floor_mhz == 0 {
        "disabled|off".to_string()
    } else if p == Profile::Performance {
        "ok|perf_unrestricted".to_string()
    } else if floor_exempt {
        format!("skipped|exempt_{}", p.as_str())
    } else {
        let eff = &topo.policies[topo.eff_idx];
        let mut fkhz = (cfg.cpu_floor_mhz as u64 * 1000).min(eff.hw_max_khz);
        let ceil = ceiling_above(0);
        if ceil > 0 && fkhz > ceil {
            fkhz = ceil;
        }
        if !eff.avail_khz.is_empty() {
            fkhz = snap_freq_up(&eff.avail_khz, fkhz, ceil);
        }
        let mx = sysfs::read_u64(eff.path.join("scaling_max_freq")).unwrap_or(0);
        if mx >= fkhz {
            format!("ok|{}MHz", mx / 1000)
        } else if mx > 0 {
            let cmine = ctx.mine_get(&format!("cpu.{}", eff.name));
            if dev_therm_override || cmine.map(|m| mx >= m).unwrap_or(false) {
                let path = eff.path.join("scaling_max_freq");
                ctx.write_node(&path.to_string_lossy(), &fkhz.to_string());
                let got = sysfs::read_u64(&path).unwrap_or(0);
                if got >= fkhz {
                    ctx.mine_set(&format!("floor.{}", eff.name), got);
                    ctx.mine_set(&format!("cpu.{}", eff.name), got);
                    format!("ok|{}MHz", got / 1000)
                } else {
                    format!("mismatch|want={}MHz,got={}MHz", fkhz / 1000, got / 1000)
                }
            } else {
                ctx.log_yield(&format!(
                    "原厂优先(正常): {} 当前上限 {}MHz 低于地板 {}MHz，保持原厂限制",
                    eff.name,
                    mx / 1000,
                    fkhz / 1000
                ));
                format!("yield|oem_{}MHz", mx / 1000)
            }
        } else {
            "unsupported|unreadable".to_string()
        }
    };
    nodes_lines.push(format!("a720_floor={}", floor_status));

    // Only touch system-wide /dev/cpuctl, /dev/cpuset, /proc/sys/vm, /sys/block, MTK, GPU
    // when NOT running in isolated test_root mode.
    if ctx.test_root.is_none() {
        apply_uclamp(ctx, p, ultra);
        apply_cpuset(ctx, cfg, &topo, p);
        apply_vm_and_io(ctx, cfg, p);
        apply_mtk_game_nodes(ctx, cfg, p, &mut nodes_lines);
        if !apply_gpu_profile(ctx, cfg, p, allow_stale_unlock, dev_therm_override) {
            aux_failed = true;
        }
        if !apply_vendor_extras(ctx, cfg, p) {
            aux_failed = true;
        }
    }

    let floor_yielded = floor_status.starts_with("yield|");
    let floor_mismatch = floor_status.starts_with("mismatch|");
    let outcome = if !topo.ok || (cpu_failed > 0 && cpu_applied == 0 && cpu_yielded == 0) {
        ApplyOutcome::Failed
    } else if cpu_failed > 0 || aux_failed || floor_mismatch {
        ApplyOutcome::PartialSuccess
    } else if cpu_yielded > 0 || floor_yielded {
        ApplyOutcome::YieldedToOem
    } else {
        ApplyOutcome::FullSuccess
    };

    nodes_lines.push(format!("apply_outcome={}", outcome.as_str()));
    let mut nodes_body = nodes_lines.join("\n");
    nodes_body.push('\n');
    let _ = sysfs::write_atomic(ctx.nodes_state_path(), &nodes_body);

    let elapsed = sysfs::uptime_ms().saturating_sub(t0);
    if outcome.is_effective() {
        let _ = sysfs::write_atomic(ctx.state_path(), &format!("{}\n", p.as_str()));
        let _ = sysfs::write_atomic(
            ctx.rundir.join("last_apply.ok"),
            &format!("{}|{}|{}\n", p.as_str(), sysfs::now_epoch_sec(), outcome.as_str()),
        );
        ctx.log_module(
            "profile",
            &format!(
                "applied {} via rust (outcome={} topo={} {}ms)",
                p.as_str(),
                outcome.as_str(),
                topo.ok,
                elapsed
            ),
        );
        ctx.log_timing("apply", "rust_apply", elapsed, 0);
    } else {
        ctx.log_module(
            "guard",
            &format!(
                "apply {} failed via rust (topo={} cpu_ok={} cpu_yield={} cpu_fail={} {}ms)",
                p.as_str(),
                topo.ok,
                cpu_applied,
                cpu_yielded,
                cpu_failed,
                elapsed
            ),
        );
        ctx.log_timing("apply", "rust_apply", elapsed, 1);
    }
    outcome
}

/// Expose helper for `hyperservod apply` stdout summary.
pub fn format_apply_summary(ctx: &GuardContext, p: Profile) -> String {
    let topo = sensor::discover_cpu_topology(&ctx.cpubase);
    if topo.ok {
        let big_lbl: Vec<&str> = topo
            .big_indices
            .iter()
            .filter_map(|&i| topo.policies.get(i).map(|pol| pol.name.as_str()))
            .collect();
        let big_s = if big_lbl.is_empty() {
            "-".to_string()
        } else {
            big_lbl.join("+")
        };
        format!(
            "已应用档位: {} [Rust] | 簇({}c): {} / {} / {}",
            p.as_str(),
            topo.policies.len(),
            topo.policies[topo.eff_idx].name,
            big_s,
            topo.policies[topo.prime_idx].name
        )
    } else {
        format!(
            "已应用档位: {} [Rust] | CPU 簇校验失败已安全跳过 ({})",
            p.as_str(),
            topo.reason
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn setup_mock_soc(tag: &str) -> (PathBuf, GuardContext) {
        let dir = std::env::temp_dir().join(format!(
            "hyperservo_apply_{}_{}",
            tag,
            std::process::id()
        ));
        let _ = fs::remove_dir_all(&dir);
        let ctx = GuardContext::for_test(&dir);

        // Mock 3-cluster Dimensity 9300+ (A720 2.0GHz / X4 2.85GHz / X4 3.4GHz)
        let clusters = [
            ("policy0", 2_000_000u64, "0 1 2 3", "900000 1200000 1400000 1600000 1840000 2000000"),
            ("policy4", 2_850_000u64, "4 5 6", "1000000 1425000 1852500 2400000 2850000"),
            ("policy7", 3_400_000u64, "7", "1200000 1530000 2040000 2800000 3400000"),
        ];
        for (name, hwmax, cpus, avail) in clusters {
            let p = ctx.cpubase.join(name);
            fs::create_dir_all(&p).unwrap();
            fs::write(p.join("cpuinfo_max_freq"), format!("{}\n", hwmax)).unwrap();
            fs::write(p.join("scaling_max_freq"), format!("{}\n", hwmax)).unwrap();
            fs::write(p.join("related_cpus"), format!("{}\n", cpus)).unwrap();
            fs::write(p.join("scaling_available_frequencies"), format!("{}\n", avail)).unwrap();
        }
        (dir, ctx)
    }

    #[test]
    fn powersave_caps_and_performance_releases_back_to_original() {
        let (dir, ctx) = setup_mock_soc("cap_rel");
        let cfg = Config::default();

        assert!(apply_profile(&ctx, &cfg, Profile::Powersave, true));
        // policy0: 80% of 2000000 = 1600000; policy4: 50% of 2850000 = 1425000; policy7: 45% of 3400000 = 1530000
        // Note: monotonic guard caps policy0 to <= min(1425000, 1530000) = 1425000 -> snapped down to 1400000!
        let p0 = sysfs::read_u64(ctx.cpubase.join("policy0/scaling_max_freq")).unwrap();
        let p4 = sysfs::read_u64(ctx.cpubase.join("policy4/scaling_max_freq")).unwrap();
        let p7 = sysfs::read_u64(ctx.cpubase.join("policy7/scaling_max_freq")).unwrap();
        assert_eq!(p0, 1_400_000, "monotonic guard keeps policy0 <= policy4");
        assert_eq!(p4, 1_425_000);
        assert_eq!(p7, 1_530_000);

        // Now switch to performance -> must release all 3 back to 2.0/2.85/3.4GHz
        assert!(apply_profile(&ctx, &cfg, Profile::Performance, true));
        assert_eq!(
            sysfs::read_u64(ctx.cpubase.join("policy0/scaling_max_freq")),
            Some(2_000_000)
        );
        assert_eq!(
            sysfs::read_u64(ctx.cpubase.join("policy4/scaling_max_freq")),
            Some(2_850_000)
        );
        assert_eq!(
            sysfs::read_u64(ctx.cpubase.join("policy7/scaling_max_freq")),
            Some(3_400_000)
        );
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn oem_thermal_yield_never_overrides_lower_oem_cap() {
        let (dir, ctx) = setup_mock_soc("oem_yield");
        let cfg = Config::default();

        // Simulate OEM thermal capping policy0 to 900MHz (without HyperServo owning it)
        fs::write(ctx.cpubase.join("policy0/scaling_max_freq"), "900000\n").unwrap();

        // Applying Balanced (wants ~1840MHz) MUST yield to OEM's 900MHz cap!
        assert!(apply_profile(&ctx, &cfg, Profile::Balanced, true));
        assert_eq!(
            sysfs::read_u64(ctx.cpubase.join("policy0/scaling_max_freq")),
            Some(900_000),
            "must yield to OEM 900MHz thermal cap"
        );
        // Switching to Performance MUST ALSO preserve OEM's 900MHz cap!
        assert!(apply_profile(&ctx, &cfg, Profile::Performance, true));
        assert_eq!(
            sysfs::read_u64(ctx.cpubase.join("policy0/scaling_max_freq")),
            Some(900_000),
            "release must never override OEM thermal cap"
        );
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn safe_thermal_performance_unlocks_stale_cap() {
        let (dir, ctx) = setup_mock_soc("stale_unlock");
        let cfg = Config::default();

        fs::write(ctx.cpubase.join("policy0/scaling_max_freq"), "1300000
").unwrap();

        assert!(apply_profile_with_thermal(&ctx, &cfg, Profile::Performance, true, false));
        assert_eq!(
            sysfs::read_u64(ctx.cpubase.join("policy0/scaling_max_freq")),
            Some(1_300_000)
        );

        assert!(apply_profile_with_thermal(&ctx, &cfg, Profile::Performance, true, true));
        assert_eq!(
            sysfs::read_u64(ctx.cpubase.join("policy0/scaling_max_freq")),
            Some(2_000_000)
        );
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn release_unlocks_when_oem_raised_above_cap_but_yields_when_lowered() {
        let (dir, ctx) = setup_mock_soc("rel_raise_lower");
        let cfg = Config::default();
        // Balanced caps policy0 to 1840000 and policy4 to 1852500 -> snapped 1840000 / 1852500
        apply_profile(&ctx, &cfg, Profile::Balanced, false);
        // Simulate OEM raising policy0 higher than our cap (1900000 > 1840000)
        fs::write(ctx.cpubase.join("policy0/scaling_max_freq"), "1900000\n").unwrap();
        // Simulate OEM thermally throttling policy4 lower than our cap (1200000 < 1852500)
        fs::write(ctx.cpubase.join("policy4/scaling_max_freq"), "1200000\n").unwrap();

        apply_profile(&ctx, &cfg, Profile::Performance, false);
        assert_eq!(
            sysfs::read_u64(ctx.cpubase.join("policy0/scaling_max_freq")),
            Some(2_000_000),
            "OEM raising above our cap should allow full unlock on Performance"
        );
        assert_eq!(
            sysfs::read_u64(ctx.cpubase.join("policy4/scaling_max_freq")),
            Some(1_200_000),
            "OEM throttling below our cap must still yield"
        );
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn dev_thermal_override_lifts_oem_cap_when_enabled() {
        let (dir, ctx) = setup_mock_soc("dev_therm_ovr");
        let mut cfg = Config::default();
        cfg.dev_mode = true;
        cfg.dev_therm_enable = true;

        // Simulate OEM thermal capping policy0 to 900MHz and policy7 to 1800MHz
        fs::write(ctx.cpubase.join("policy0/scaling_max_freq"), "900000\n").unwrap();
        fs::write(ctx.cpubase.join("policy7/scaling_max_freq"), "1800000\n").unwrap();

        // With DEV_MODE=1 && DEV_THERM_ENABLE=1, Performance lifts both to hardware max
        assert!(apply_profile_with_thermal(&ctx, &cfg, Profile::Performance, true, false));
        assert_eq!(
            sysfs::read_u64(ctx.cpubase.join("policy0/scaling_max_freq")),
            Some(2_000_000),
            "dev thermal override must lift OEM cap on policy0 to hwmax"
        );
        assert_eq!(
            sysfs::read_u64(ctx.cpubase.join("policy7/scaling_max_freq")),
            Some(3_400_000),
            "dev thermal override must lift OEM cap on policy7 to hwmax"
        );

        // And Balanced lifts OEM cap to target pct rather than yielding
        fs::write(ctx.cpubase.join("policy0/scaling_max_freq"), "900000\n").unwrap();
        assert!(apply_profile(&ctx, &cfg, Profile::Balanced, true));
        let got0 = sysfs::read_u64(ctx.cpubase.join("policy0/scaling_max_freq")).unwrap();
        assert!(got0 > 900_000, "dev thermal override must lift policy0 above OEM 900MHz, got {}", got0);
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn two_cluster_midrange_uses_little_pct_while_all_big_uses_mid_pct() {
        let cfg = Config::default();
        // Note 13 Pro / Pro+ (2-cluster, policy0 = 2.0GHz A55/A510) -> little pct (92 / 80)
        assert_eq!(pct_for_role(&cfg, Profile::Balanced, ClusterRole::Eff, 2, 2_000_000, false), 92);
        assert_eq!(pct_for_role(&cfg, Profile::Powersave, ClusterRole::Eff, 2, 2_000_000, false), 80);
        // Snapdragon 8 Elite (2-cluster, policy0 = 3.53GHz Oryon) -> mid pct (65 / 50)
        assert_eq!(pct_for_role(&cfg, Profile::Balanced, ClusterRole::Eff, 2, 3_532_800, false), 65);
        assert_eq!(pct_for_role(&cfg, Profile::Powersave, ClusterRole::Eff, 2, 3_532_800, false), 50);
    }
}
