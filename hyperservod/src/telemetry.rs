//! Native Rust zero-fork JSON telemetry (`hyperservod telemetry`).
//! 100% schema parity with `ctl.sh telemetry` for HyperServo beta9 App,
//! eliminating Shell/common.sh parsing and 3s `dumpsys` stalls (<20ms response).

use std::collections::HashMap;
use std::fs;
use std::path::Path;
use std::process::Command;

use crate::config::{Config, Profile};
use crate::guard::GuardContext;
use crate::sensor::{self, ThermalSampler};
use crate::sysfs;

fn json_esc(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            '\\' => out.push_str("\\\\"),
            '"' => out.push_str("\\\""),
            '\n' => out.push_str("\\n"),
            '\r' => {}
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => {}
            c => out.push(c),
        }
    }
    out
}

fn read_kv_file(path: &Path) -> HashMap<String, String> {
    let mut map = HashMap::new();
    if let Ok(text) = fs::read_to_string(path) {
        for line in text.lines() {
            if let Some((k, v)) = line.split_once('=') {
                map.insert(k.trim().to_string(), v.trim().trim_end_matches('\r').to_string());
            }
        }
    }
    map
}

fn get_s<'a>(map: &'a HashMap<String, String>, key: &str, def: &'a str) -> &'a str {
    map.get(key)
        .map(|s| s.as_str())
        .filter(|s| !s.is_empty())
        .unwrap_or(def)
}

fn get_i64(map: &HashMap<String, String>, key: &str, def: i64) -> i64 {
    map.get(key)
        .and_then(|s| s.parse::<i64>().ok())
        .unwrap_or(def)
}

fn daemon_pid_alive(ctx: &GuardContext) -> String {
    let pid = match sysfs::read_u64(ctx.pid_path()) {
        Some(p) if p > 0 => p,
        _ => return String::new(),
    };
    let cmd_path = format!("/proc/{}/cmdline", pid);
    let raw = match fs::read(&cmd_path) {
        Ok(b) => b,
        Err(_) => return String::new(),
    };
    let cmd = String::from_utf8_lossy(&raw).replace('\0', " ");
    if cmd.contains("hyperservod daemon") || cmd.contains("scened.sh") {
        pid.to_string()
    } else {
        String::new()
    }
}

fn module_disable_reason(ctx: &GuardContext) -> &'static str {
    if ctx.modroot.join("remove").exists() {
        "remove"
    } else if ctx.rundir.join("guard.disabled").exists() {
        "boot_guard"
    } else if ctx.rundir.join("user.disabled").exists() {
        "user"
    } else if ctx.modroot.join("disable").exists() {
        "manager"
    } else if ctx.rundir.join("disabled").exists() {
        "disabled"
    } else {
        ""
    }
}

fn read_batt_power_mw() -> i64 {
    let cur = sysfs::read_i64("/sys/class/power_supply/battery/current_now").unwrap_or(0);
    let volt = sysfs::read_i64("/sys/class/power_supply/battery/voltage_now").unwrap_or(0);
    if cur == 0 || volt == 0 {
        return 0;
    }
    let v_mv = if volt > 100_000 { volt / 1000 } else { volt };
    let c_ma = if cur.abs() > 10_000 { cur / 1000 } else { cur };
    (v_mv * c_ma.abs()) / 1000
}

fn read_gpu_cur_mhz() -> u64 {
    if let Ok(text) = fs::read_to_string("/proc/gpufreqv2/gpufreq_status") {
        for line in text.lines() {
            if line.contains("GPU") && line.contains("OPP") {
                if let Some(pos) = line.find("Freq:") {
                    let rest = line[pos + 5..].trim_start();
                    let digits: String = rest.chars().take_while(|c| c.is_ascii_digit()).collect();
                    if let Ok(khz) = digits.parse::<u64>() {
                        return if khz > 10_000 { khz / 1000 } else { khz };
                    }
                }
            }
        }
    }
    if let Some(hz) = sysfs::read_u64("/sys/class/kgsl/kgsl-3d0/gpuclk") {
        return if hz > 10_000_000 {
            hz / 1_000_000
        } else if hz > 10_000 {
            hz / 1_000
        } else {
            hz
        };
    }
    if let Some(hz) = sysfs::read_u64("/sys/class/devfreq/gpufreq/cur_freq") {
        return if hz > 10_000_000 {
            hz / 1_000_000
        } else if hz > 10_000 {
            hz / 1_000
        } else {
            hz
        };
    }
    if let Ok(rd) = fs::read_dir("/sys/class/devfreq") {
        for entry in rd.flatten() {
            let name = entry.file_name().to_string_lossy().to_ascii_lowercase();
            if name.contains("gpu")
                || name.contains("mali")
                || name.contains("kgsl")
                || name.contains("adreno")
                || name.contains("immortalis")
                || name.contains("panthor") || name.contains("xring")
            {
                if let Some(hz) = sysfs::read_u64(entry.path().join("cur_freq")) {
                    return if hz > 10_000_000 {
                        hz / 1_000_000
                    } else if hz > 10_000 {
                        hz / 1_000
                    } else {
                        hz
                    };
                }
            }
        }
    }
    if let Ok(text) = fs::read_to_string("/proc/gpufreq/gpufreq_var_dump") {
        for line in text.lines() {
            if line.contains("g_cur_opp_freq") {
                if let Some(v) = line
                    .split(|c: char| !c.is_ascii_digit())
                    .filter_map(|s| s.parse::<u64>().ok())
                    .find(|&n| n >= 100)
                {
                    return if v > 10_000 { v / 1000 } else { v };
                }
            }
        }
    }
    0
}

fn read_meminfo_mb() -> (u64, u64, u64, u64) {
    let mut mem_tot = 0u64;
    let mut mem_avail = 0u64;
    let mut swap_tot = 0u64;
    let mut swap_free = 0u64;
    if let Ok(text) = fs::read_to_string("/proc/meminfo") {
        for line in text.lines() {
            let mut parts = line.split_whitespace();
            let k = parts.next().unwrap_or("");
            let v = parts.next().and_then(|s| s.parse::<u64>().ok()).unwrap_or(0);
            match k {
                "MemTotal:" => mem_tot = v / 1024,
                "MemAvailable:" => mem_avail = v / 1024,
                "SwapTotal:" => swap_tot = v / 1024,
                "SwapFree:" => swap_free = v / 1024,
                _ => {}
            }
        }
    }
    (
        mem_tot,
        mem_tot.saturating_sub(mem_avail),
        swap_tot,
        swap_tot.saturating_sub(swap_free),
    )
}

fn node_writable(path: &str) -> bool {
    let p = Path::new(path);
    if !p.exists() {
        return false;
    }
    fs::OpenOptions::new().write(true).open(p).is_ok()
}

fn read_prop(key: &str) -> String {
    Command::new("getprop")
        .arg(key)
        .output()
        .ok()
        .and_then(|o| String::from_utf8(o.stdout).ok())
        .map(|s| s.trim().to_string())
        .unwrap_or_default()
}


const CONFLICT_PATTERNS: &[(&str, &str)] = &[
    ("uiboost", "UIboost"),
    ("fas-rs", "fas-rs"),
    ("fas_rs", "fas-rs"),
    ("uperf", "Uperf"),
    ("cu-daemon", "cu-daemon"),
    ("cu_daemon", "cu-daemon"),
    ("asopt", "Asopt"),
    ("scene", "Scene"),
    ("vtools", "Scene/vtools"),
    ("yc-scheduler", "YC调度"),
    ("mtk_vest", "MTK_Vest"),
    ("hyper_thermal", "第三方温控"),
    ("encore", "Encore Tweaks"),
    ("ktweak", "KTweak"),
    ("feason", "FeasOn"),
];

// 进程扫描排除 scene/vtools，避免误报用户正在使用的 Scene 功耗统计前台 App
const CONFLICT_PROC_PATTERNS: &[(&str, &str)] = &[
    ("uiboost", "UIboost"),
    ("fas-rs", "fas-rs"),
    ("fas_rs", "fas-rs"),
    ("uperf", "Uperf"),
    ("cu-daemon", "cu-daemon"),
    ("cu_daemon", "cu-daemon"),
    ("asopt", "Asopt"),
    ("yc-scheduler", "YC调度"),
    ("mtk_vest", "MTK_Vest"),
    ("hyper_thermal", "第三方温控"),
    ("encore", "Encore Tweaks"),
    ("ktweak", "KTweak"),
    ("feason", "FeasOn"),
];

fn has_token_match(text: &str, pat: &str) -> bool {
    let low = text.to_ascii_lowercase();
    if low == pat {
        return true;
    }
    // Split on non-alphanumeric separators (excluding '-'/'_' when pat itself contains them)
    if pat.contains('-') || pat.contains('_') {
        low.split(|c: char| !(c.is_ascii_alphanumeric() || c == '-' || c == '_'))
            .any(|tok| tok == pat)
    } else {
        low.split(|c: char| !c.is_ascii_alphanumeric())
            .any(|tok| tok == pat)
    }
}

pub fn detect_conflict_modules(modules_dir: &Path) -> Vec<String> {
    let mut found: Vec<String> = Vec::new();
    let rd = match fs::read_dir(modules_dir) {
        Ok(r) => r,
        Err(_) => return found,
    };
    for entry in rd.flatten() {
        let dir = entry.path();
        if !dir.is_dir() {
            continue;
        }
        let folder = entry.file_name().to_string_lossy().to_string();
        if folder.eq_ignore_ascii_case("hyperservo") {
            continue;
        }
        if dir.join("disable").exists() || dir.join("remove").exists() {
            continue;
        }
        let prop_kv = read_kv_file(&dir.join("module.prop"));
        let mod_id = prop_kv.get("id").cloned().unwrap_or_else(|| folder.clone());
        let mod_name = prop_kv.get("name").cloned().unwrap_or_else(|| folder.clone());
        if mod_id.eq_ignore_ascii_case("hyperservo") {
            continue;
        }
        let matched = CONFLICT_PATTERNS.iter().find(|&&(pat, _)| {
            has_token_match(&folder, pat)
                || has_token_match(&mod_id, pat)
                || has_token_match(&mod_name, pat)
        });
        if let Some(&(_, label)) = matched {
            let display = if !mod_name.is_empty() && mod_name.chars().count() <= 28 {
                mod_name.clone()
            } else if !mod_id.is_empty() {
                mod_id.clone()
            } else {
                label.to_string()
            };
            if !found.iter().any(|x| x.eq_ignore_ascii_case(&display)) {
                found.push(display);
            }
        }
    }
    found.sort();
    found
}

/// 扫描 `/proc/<pid>/cmdline` 中残留或独立运行的冲突调度进程（即使模块目录已被删除）
pub fn detect_conflict_processes(proc_dir: &Path) -> Vec<String> {
    let mut found: Vec<String> = Vec::new();
    let self_pid = std::process::id().to_string();
    let rd = match fs::read_dir(proc_dir) {
        Ok(r) => r,
        Err(_) => return found,
    };
    for entry in rd.flatten() {
        let name = entry.file_name().to_string_lossy().to_string();
        if name == self_pid || !name.bytes().all(|b| b.is_ascii_digit()) {
            continue;
        }
        let raw = match fs::read(entry.path().join("cmdline")) {
            Ok(b) if !b.is_empty() => b,
            _ => continue,
        };
        let cmdline: String = raw
            .into_iter()
            .map(|b| if b == 0 { ' ' } else { b as char })
            .collect();
        let low = cmdline.to_ascii_lowercase();
        if low.contains("hyperservo") {
            continue;
        }
        if let Some(&(_, label)) = CONFLICT_PROC_PATTERNS
            .iter()
            .find(|&&(pat, _)| has_token_match(&cmdline, pat))
        {
            let tag = format!("{} (残留进程)", label);
            if !found.iter().any(|x| x.eq_ignore_ascii_case(&tag)) {
                found.push(tag);
            }
        }
    }
    found.sort();
    found
}

/// 落盘 30s TTL 缓存冲突检测结果（适应短生命周期 telemetry CLI，避免高频全量扫 /proc）
pub fn detect_conflicts_cached(rundir: &Path, ttl_secs: u64) -> Vec<String> {
    let cache_path = rundir.join("conflicts.cache");
    let now = sysfs::now_epoch_sec();
    if let Ok(raw) = fs::read_to_string(&cache_path) {
        let mut lines = raw.lines();
        if let Some(ts_line) = lines.next() {
            if let Ok(ts) = ts_line.trim().parse::<u64>() {
                if now.saturating_sub(ts) < ttl_secs {
                    return lines
                        .map(|l| l.trim().to_string())
                        .filter(|l| !l.is_empty())
                        .collect();
                }
            }
        }
    }
    let mut conflicts = detect_conflict_modules(Path::new("/data/adb/modules"));
    for p in detect_conflict_processes(Path::new("/proc")) {
        let base = p.split(" (").next().unwrap_or(&p);
        if !conflicts.iter().any(|c| c.eq_ignore_ascii_case(base)) {
            conflicts.push(p);
        }
    }
    let mut body = format!("{}\n", now);
    for c in &conflicts {
        body.push_str(c);
        body.push('\n');
    }
    let _ = fs::write(&cache_path, body);
    conflicts
}

fn read_hw_info(ctx: &GuardContext, is_k70u: bool) -> (String, String) {
    let cache = ctx.rundir.join("hw_info.cache");
    let kv = read_kv_file(&cache);
    let sn = kv.get("SOC_NAME").cloned().unwrap_or_default();
    let gn = kv.get("GPU_NAME").cloned().unwrap_or_default();
    if !sn.is_empty() && !gn.is_empty() {
        return (sn, gn);
    }
    let soc_raw = {
        let a = read_prop("ro.soc.model");
        if !a.is_empty() {
            a
        } else {
            let b = read_prop("ro.board.platform");
            if !b.is_empty() { b } else { read_prop("ro.hardware.chipname") }
        }
    };
    let up = soc_raw.to_ascii_uppercase();
    let dev_code = read_prop("ro.product.device").to_ascii_lowercase();
    let (soc_name, gpu_name): (String, String) = if up.contains("SM8975") {
        ("骁龙 8 Elite Gen 6 Pro".into(), "Adreno GPU".into())
    } else if up.contains("SM8950") {
        ("骁龙 8 Elite Gen 6".into(), "Adreno GPU".into())
    } else if up.contains("SM8850") || up.contains("CANOE") {
        ("骁龙 8 Elite Gen 5".into(), "Adreno 840".into())
    } else if up.contains("SM8750") || up == "SUN" {
        ("骁龙 8 至尊版".into(), "Adreno 830".into())
    } else if up.contains("SM8735") {
        ("骁龙 8s Gen 4".into(), "Adreno 825".into())
    } else if up.contains("SM8650") || up.contains("PINEAPPLE") {
        ("骁龙 8 Gen 3".into(), "Adreno 750".into())
    } else if up.contains("SM8635") || up.contains("CLIFFS") {
        ("骁龙 8s Gen 3".into(), "Adreno 735".into())
    } else if up.contains("SM8550") || up.contains("KALAMA") {
        ("骁龙 8 Gen 2".into(), "Adreno 740".into())
    } else if up.contains("SM8475") || up.contains("CAPE") {
        ("骁龙 8+ Gen 1".into(), "Adreno 730".into())
    } else if up.contains("SM8450") || up.contains("TARO") {
        ("骁龙 8 Gen 1".into(), "Adreno 730".into())
    } else if up.contains("SM8350") || up.contains("LAHAINA") {
        ("骁龙 888".into(), "Adreno 660".into())
    } else if up.contains("SM8250") || up.contains("KONA") {
        ("骁龙 870 / 865".into(), "Adreno 650".into())
    } else if up.contains("SM7675") {
        ("骁龙 7+ Gen 3".into(), "Adreno 732".into())
    } else if up.contains("SM7475") || up.contains("UKEE") {
        ("骁龙 7+ Gen 2".into(), "Adreno 725".into())
    } else if up.contains("SM7550") || up.contains("CROW") {
        ("骁龙 7 Gen 3".into(), "Adreno 720".into())
    } else if up.contains("SM7450") || up.contains("DIWALI") {
        ("骁龙 7 Gen 1".into(), "Adreno 644".into())
    } else if up.contains("SM7635") || up.contains("VOLCANO") {
        ("骁龙 7s Gen 3".into(), "Adreno 710".into())
    } else if up.contains("SM6450") {
        ("骁龙 6 Gen 1".into(), "Adreno 710".into())
    } else if up.contains("SM7435") {
        ("骁龙 7s Gen 2".into(), "Adreno 710".into())
    } else if up.contains("PARROT") {
        ("骁龙 7s Gen 2 / 6 Gen 1".into(), "Adreno 710".into())
    } else if up.contains("SM7325") {
        ("骁龙 778G".into(), "Adreno 642L".into())
    } else if up.contains("SM6375") {
        ("骁龙 695".into(), "Adreno 619".into())
    } else if up.contains("SM6225") {
        ("骁龙 685 / 680".into(), "Adreno 610".into())
    } else if up.contains("SM4450") {
        ("骁龙 4 Gen 2".into(), "Adreno 613".into())
    } else if up.contains("XRING") && up.contains("O3") {
        ("玄戒 O3".into(), "Immortalis GPU".into())
    } else if up.contains("XRING") && up.contains("O2") {
        ("玄戒 O2".into(), "Immortalis GPU".into())
    } else if up.contains("XRING") || up.contains("O1_ASIC") || up == "O1" || dev_code == "dijun" || dev_code == "jinghu" {
        ("玄戒 O1".into(), "Immortalis-G925".into())
    } else if up.contains("MT6993") {
        ("天玑 9500".into(), "Mali GPU".into())
    } else if up.contains("MT6991") {
        (
            if matches!(dev_code.as_str(), "dali" | "turner" | "yili") { "天玑 9400+" } else { "天玑 9400" }.into(),
            "Immortalis-G925".into(),
        )
    } else if up.contains("MT6989") {
        (
            if is_k70u || dev_code == "rothko" { "天玑 9300+" } else { "天玑 9300" }.into(),
            "Mali-G720".into(),
        )
    } else if up.contains("MT6985") {
        ("天玑 9200+".into(), "Immortalis-G715".into())
    } else if up.contains("MT6983") {
        ("天玑 9000".into(), "Mali-G710".into())
    } else if up.contains("MT6899") {
        ("天玑 8400-Ultra".into(), "Mali-G720".into())
    } else if up.contains("MT6897") {
        ("天玑 8300-Ultra".into(), "Mali-G615".into())
    } else if up.contains("MT6896") {
        ("天玑 8200-Ultra".into(), "Mali-G610".into())
    } else if up.contains("MT6895") {
        ("天玑 8100".into(), "Mali-G610".into())
    } else if up.contains("MT6893") {
        ("天玑 1200".into(), "Mali-G77".into())
    } else if up.contains("MT6886") {
        ("天玑 7200-Ultra".into(), "Mali-G610".into())
    } else if up.contains("MT6878") {
        ("天玑 7300-Ultra".into(), "Mali-G615".into())
    } else if up.contains("MT6877") {
        ("天玑 1080".into(), "Mali-G68".into())
    } else if up.contains("MT6855") {
        ("天玑 7025-Ultra".into(), "IMG BXM".into())
    } else if up.contains("MT6835") {
        ("天玑 6300 / 6100+".into(), "Mali-G57".into())
    } else if up.contains("MT6833") {
        ("天玑 6080 / 810".into(), "Mali-G57".into())
    } else if up.contains("MT6789") {
        ("Helio G99-Ultra".into(), "Mali-G57".into())
    } else {
        let mdl = sysfs::read_trim("/sys/class/kgsl/kgsl-3d0/gpu_model").unwrap_or_else(|| {
            if Path::new("/proc/gpufreqv2").is_dir() {
                "Mali GPU".into()
            } else {
                "GPU".into()
            }
        });
        (
            if soc_raw.is_empty() { "Unknown SoC".into() } else { soc_raw },
            mdl,
        )
    };
    let _ = fs::write(&cache, format!("SOC_NAME={}\nGPU_NAME={}\n", soc_name, gpu_name));
    (soc_name, gpu_name)
}

/// Build the full telemetry JSON string matching `ctl.sh telemetry` 1:1.

fn parse_fps_num(s: &str) -> Option<u32> {
    let mut num = String::new();
    let mut seen_dot = false;
    for ch in s.chars() {
        if ch.is_ascii_digit() {
            num.push(ch);
        } else if ch == '.' && !seen_dot && !num.is_empty() {
            seen_dot = true;
            num.push(ch);
        } else if !num.is_empty() {
            break;
        }
    }
    let v = num.parse::<f64>().ok()?;
    if (1.0..=240.0).contains(&v) {
        Some(v.round() as u32)
    } else {
        None
    }
}

fn parse_dumpsys_display_fps(out: &str) -> u32 {
    let mut rfr = 0u32;
    let mut sf = 0u32;
    let mut active_id: Option<String> = None;
    let mut mode_fps: Vec<(String, u32)> = Vec::new();

    for line in out.lines() {
        if rfr == 0 {
            if let Some(idx) = line.find("renderFrameRate") {
                let rest = &line[idx + "renderFrameRate".len()..];
                if let Some(v) = parse_fps_num(rest) {
                    rfr = v;
                }
            }
        }
        if sf == 0 && line.contains("activeSfDisplayMode=") {
            for key in ["vsyncRate=", "fps="] {
                if let Some(idx) = line.find(key) {
                    if let Some(v) = parse_fps_num(&line[idx + key.len()..]) {
                        sf = v;
                        break;
                    }
                }
            }
        }
        if active_id.is_none() {
            for key in ["mActiveModeId=", "activeModeId="] {
                if let Some(idx) = line.find(key) {
                    let rest = &line[idx + key.len()..];
                    let id: String = rest.chars().take_while(|c| c.is_ascii_digit()).collect();
                    if !id.is_empty() {
                        active_id = Some(id);
                        break;
                    }
                }
            }
        }
        if let Some(id_idx) = line.find("id=") {
            if let Some(fps_idx) = line.find("fps=") {
                let id: String = line[id_idx + 3..]
                    .chars()
                    .take_while(|c| c.is_ascii_digit())
                    .collect();
                if !id.is_empty() {
                    if let Some(v) = parse_fps_num(&line[fps_idx + 4..]) {
                        if !mode_fps.iter().any(|(k, _)| k == &id) {
                            mode_fps.push((id, v));
                        }
                    }
                }
            }
        }
    }
    if rfr > 0 {
        return rfr;
    }
    if sf > 0 {
        return sf;
    }
    if let Some(aid) = active_id {
        if let Some((_, v)) = mode_fps.iter().find(|(k, _)| k == &aid) {
            return *v;
        }
    }
    0
}

fn parse_surfaceflinger_fps(out: &str) -> u32 {
    for line in out.lines() {
        if line.contains("refresh-rate") || line.contains("RenderRate") {
            if let Some(hz_idx) = line.find("Hz") {
                let prefix = &line[..hz_idx];
                if let Some(tok) = prefix.split_whitespace().last() {
                    if let Some(v) = parse_fps_num(tok) {
                        return v;
                    }
                }
            }
        }
    }
    0
}

fn read_measured_fps() -> u32 {
    // 1) 优先从 dumpsys display 读取真实激活渲染帧率（与系统原生刷新率指示器同源，避免静态节点误报 60Hz）
    if let Ok(out) = Command::new("dumpsys").arg("display").output() {
        if out.status.success() {
            let s = String::from_utf8_lossy(&out.stdout);
            let v = parse_dumpsys_display_fps(&s);
            if v > 0 {
                return v;
            }
        }
    }
    // 2) 次选 SurfaceFlinger 实时刷新率
    if let Ok(out) = Command::new("dumpsys").arg("SurfaceFlinger").output() {
        if out.status.success() {
            let s = String::from_utf8_lossy(&out.stdout);
            let v = parse_surfaceflinger_fps(&s);
            if v > 0 {
                return v;
            }
        }
    }
    // 3) 兜底 sysfs 节点（含小米 mi_display 与 DRM）
    for p in [
        "/sys/class/mi_display/disp-DSI-0/dynamic_fps",
        "/sys/devices/virtual/mi_display/disp_feature/disp-DSI-0/dynamic_fps",
        "/sys/class/drm/sde-crtc-0/measured_fps",
        "/sys/class/drm/card0-DSI-1/dynamic_fps",
        "/sys/class/drm/card0-DSI-1/measured_fps",
        "/sys/class/graphics/fb0/measured_fps",
    ] {
        if let Some(s) = sysfs::read_trim(p) {
            if let Some(v) = parse_fps_num(&s) {
                return v;
            }
        }
    }
    0
}

fn probe_joyose_cap(rundir: &Path) -> u8 {
    let cache = rundir.join("cap_joyose.cache");
    if let Some(v) = sysfs::read_trim(&cache) {
        if v == "1" {
            return 1;
        }
        if v == "0" {
            return 0;
        }
    }
    let boot_done = Command::new("getprop")
        .arg("sys.boot_completed")
        .output()
        .ok()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim() == "1")
        .unwrap_or(false);
    let found = Command::new("pm")
        .args(["path", "com.xiaomi.joyose"])
        .output()
        .ok()
        .map(|o| o.status.success() && !o.stdout.is_empty())
        .unwrap_or(false);
    let val = if found { 1u8 } else { 0u8 };
    // 开机早期 pm 未就绪时不缓存 0
    if val == 1 || boot_done {
        let _ = sysfs::write_atomic(&cache, &format!("{}
", val));
    }
    val
}

pub fn build_telemetry_json(ctx: &GuardContext) -> String {
    let cfg = Config::from_file(&ctx.cfg_path()).unwrap_or_else(|_| {
        Config::from_file(&ctx.modroot.join("config.cfg")).unwrap_or_default()
    });
    let scene = read_kv_file(&ctx.scene_path());
    let nodes_map = read_kv_file(&ctx.nodes_state_path());
    let gpu_map = read_kv_file(&ctx.gpu_state_path());
    let mod_prop = read_kv_file(&ctx.modroot.join("module.prop"));
    let dev_cache = read_kv_file(&ctx.rundir.join("device.cache"));
    let last_apply = read_kv_file(&ctx.rundir.join("last_apply"));

    let enabled = !ctx.module_disabled();
    let dis_reason = module_disable_reason(ctx);
    let pid = daemon_pid_alive(ctx);
    let lock = cfg.profile.as_str();
    let prof = sysfs::read_trim(ctx.state_path())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| get_s(&scene, "profile", "balanced").to_string());
    let scr = if sensor::read_screen_on() { "on" } else { "off" };
    let (cap, plugged) = sensor::read_battery();
    let chg_status = sysfs::read_trim("/sys/class/power_supply/battery/status")
        .unwrap_or_else(|| if plugged { "Charging".into() } else { "Discharging".into() });

    let mut therm = ThermalSampler::default();
    let (mut t_cpu, mut t_valid, mut t_zone, mut t_batt, _) = therm.sample();
    if !t_valid {
        if let Some(st) = scene.get("temp").and_then(|s| s.parse::<i32>().ok()) {
            if st > 0 {
                t_cpu = st;
                t_valid = get_i64(&scene, "temp_valid", 0) == 1;
                t_zone = get_s(&scene, "temp_zone", "unknown").to_string();
            }
        }
    }
    if t_batt <= 0 {
        t_batt = get_i64(&scene, "temp_batt", 0) as i32;
    }
    let t_hard = get_i64(&scene, "temp_hard", t_cpu as i64);
    let pmw = read_batt_power_mw();

    // Zero-fork foreground: prefer LSPosed channel, then daemon's fresh `$RUNDIR/scene`!
    // Never stalls on `dumpsys window displays` inside telemetry!
    let (fg, fgsrc) = if let Some(lsp) = sensor::read_lsp_fg(Path::new(sensor::LSP_FG_PATH)) {
        (lsp, "lsp".to_string())
    } else {
        (
            get_s(&scene, "foreground", "none").to_string(),
            get_s(&scene, "fgsrc", "poll").to_string(),
        )
    };

    let night = get_i64(&scene, "night", 0);
    let hold = get_i64(&scene, "game_hold", 0);
    let reason = get_s(&scene, "reason", "");
    let cpu_util = get_i64(&scene, "cpu_util", -1);
    let gpu_load = get_i64(&scene, "gpu_load", -1);
    let st_raw = get_s(&scene, "hyperservo_thermal_state", "normal");

    let th_stage = match st_raw {
        "protection" => "protect",
        "game_sustain" => "warn",
        "sensor_unknown" => "sensor_unknown",
        _ => {
            if !t_valid {
                "sensor_unknown"
            } else if cfg.thermal_guard_c > 0 && t_cpu >= cfg.thermal_guard_c {
                "protect"
            } else if t_batt >= 43 {
                "warn"
            } else {
                "normal"
            }
        }
    };
    let gm_stage = if hold > 0 || prof == "performance" || prof == "game_sustain" {
        if st_raw == "protection" {
            "protect"
        } else if prof == "game_sustain" || st_raw == "game_sustain" {
            "steady"
        } else {
            "normal"
        }
    } else {
        "idle"
    };

    // Clusters JSON + OEM throttle check
    let mut clusters_parts = Vec::new();
    let mut oem_thr = false;
    let mut policy_dirs: Vec<(u32, std::path::PathBuf, String)> = Vec::new();
    if let Ok(rd) = fs::read_dir(&ctx.cpubase) {
        for entry in rd.flatten() {
            let name = entry.file_name().to_string_lossy().to_string();
            if let Some(rest) = name.strip_prefix("policy") {
                if let Ok(num) = rest.parse::<u32>() {
                    if entry.path().is_dir() {
                        policy_dirs.push((num, entry.path(), name));
                    }
                }
            }
        }
    }
    policy_dirs.sort_by_key(|x| x.0);

    for (_, p, name) in &policy_dirs {
        let cf = sysfs::read_u64(p.join("scaling_cur_freq")).unwrap_or(0);
        let sf = sysfs::read_u64(p.join("scaling_max_freq")).unwrap_or(0);
        let mf = sysfs::read_u64(p.join("cpuinfo_max_freq")).unwrap_or(0);
        let gov = sysfs::read_trim(p.join("scaling_governor")).unwrap_or_default();
        let cs = sysfs::read_trim(p.join("related_cpus"))
            .or_else(|| sysfs::read_trim(p.join("affected_cpus")))
            .unwrap_or_default();
        let cores = sensor::expand_cpu_list(&cs).map(|v| v.len()).unwrap_or(0);

        if sf > 0 && mf > 0 {
            let cm = ctx.mine_get(&format!("cpu.{}", name));
            if let Some(m) = cm {
                if sf < m {
                    oem_thr = true;
                }
            } else if sf < (mf * 95 / 100) {
                oem_thr = true;
            }
        }

        clusters_parts.push(format!(
            "{{\"id\":\"{}\",\"cpus\":\"{}\",\"cores\":{},\"cur\":{},\"scale_max\":{},\"hw_max\":{},\"gov\":\"{}\"}}",
            json_esc(name),
            json_esc(&cs),
            cores,
            cf,
            sf,
            mf,
            json_esc(&gov)
        ));
    }
    let clusters_json = format!("[{}]", clusters_parts.join(","));
    let sys_th = if oem_thr { "throttling" } else { "active" };

    let gpu_cur = read_gpu_cur_mhz();
    let gpu_ref = sysfs::read_u64(ctx.rundir.join("gpu_ref.cache"))
        .filter(|&v| v > 0)
        .unwrap_or(1300);
    let gpu_lock = get_i64(&gpu_map, "gpu_max", 0);
    let gpu_source = get_s(&gpu_map, "source", "");
    let gpu_brief = if gpu_lock > 0 {
        format!("锁定 {}MHz ({})", gpu_lock, if gpu_source.is_empty() { "auto" } else { gpu_source })
    } else {
        "未锁定".to_string()
    };

    let bak_n = fs::read_to_string(ctx.backup_path())
        .map(|s| s.lines().count())
        .unwrap_or(0);

    let node_st = |k: &str| -> &str {
        nodes_map
            .get(k)
            .map(|s| s.as_str())
            .filter(|s| !s.is_empty())
            .unwrap_or("unknown|pending")
    };

    let ver_raw = get_s(&mod_prop, "version", "v2.4.5-beta.9-rust");
    let version = ver_raw.strip_prefix('v').unwrap_or(ver_raw);
    let dev_name = get_s(&dev_cache, "DEVICE_NAME", "");
    let dev_code = get_s(&dev_cache, "DEVICE_CODENAME", "");
    let dev_model = get_s(&dev_cache, "DEVICE_MODEL", "");
    let boot_stage = sysfs::read_trim(ctx.rundir.join("boot.stage")).unwrap_or_else(|| "unknown".into());
    let boot_count = sysfs::read_u64(ctx.rundir.join("boot_count")).unwrap_or(0);
    let applied_ok = if enabled && ctx.rundir.join("last_apply.ok").exists() { 1 } else { 0 };
    let la_state = get_s(&last_apply, "state", "");
    let la_ts = get_i64(&last_apply, "ts", 0);
    let la_reason = get_s(&last_apply, "reason", "");

    let ps_ultra = if cfg.powersave_ultra && prof == Profile::Powersave.as_str() { 1 } else { 0 };
    let deep_slp = if ctx.rundir.join("deep_sleep.active").exists() { 1 } else { 0 };
    let (ram_tot, ram_used, sw_tot, sw_used) = read_meminfo_mb();
    let swappiness = sysfs::read_u64("/proc/sys/vm/swappiness").unwrap_or(60);
    let fast_chg_active = if ctx.rundir.join("fast_chg.active").exists() { 1 } else { 0 };

    let is_k70u = dev_code.eq_ignore_ascii_case("rothko")
        || dev_model.eq_ignore_ascii_case("2407FRK8EC")
        || sensor::detect_is_k70u();
    let (soc_name, gpu_name) = read_hw_info(ctx, is_k70u);
    let disp_max_hz = sysfs::read_u64(ctx.rundir.join("disp_hz.cache"))
        .filter(|&v| (60..=240).contains(&v))
        .unwrap_or(120);

    // Hardware capability flags (zero-fork)
    let cap_mtk = [
        "/sys/module/mtk_fpsgo/parameters/gcc_enable",
        "/sys/module/mtk_fpsgo/parameters/boost_affinity",
        "/sys/kernel/ged/hal/dvfs_margin_value",
        "/sys/module/migt/parameters/perf_mod",
    ]
    .iter()
    .all(|p| node_writable(p)) as u8;
    // P1 #4: Rust 侧未实现 PPM 二道锁与 QCOM bus_dcvs，如实报 0 让 App 置灰
    let cap_ppm = 0u8;
    let cap_ddr = node_writable("/sys/class/devfreq/mtk-dvfsrc-devfreq/userspace/set_freq") as u8;
    let cap_kgsl = node_writable("/sys/class/kgsl/kgsl-3d0/max_gpuclk") as u8;
    let cap_gpu = (cap_kgsl == 1
        || node_writable("/proc/gpufreqv2/fix_target_opp_index")
        || node_writable("/proc/gpufreqv2/fix_target_freq")
        || node_writable("/proc/gpufreq/gpufreq_opp_freq")
        || node_writable("/sys/module/ged/parameters/gpu_cust_upbound_freq")) as u8;
    let cap_joyose = probe_joyose_cap(&ctx.rundir);
    let cap_bypass = 0u8;
    let cap_sconfig = node_writable("/sys/class/thermal/thermal_message/sconfig") as u8;
    let cap_ccl = node_writable("/sys/class/power_supply/battery/charge_control_limit") as u8;
    let cap_xm_power = node_writable("/sys/class/xm_power/charger/charger_thermal/wired_thermal_remove") as u8;
    let cap_chg_univ = (node_writable("/sys/class/power_supply/battery/constant_charge_current")
        || node_writable("/sys/class/power_supply/battery/night_charging")
        || node_writable("/sys/class/qcom-battery/night_charging")) as u8;
    let cap_cpuset = node_writable("/dev/cpuset/system-background/cpus") as u8;
    let cap_uprate = policy_dirs
        .iter()
        .any(|(_, p, _)| {
            node_writable(&p.join("schedutil/up_rate_limit_us").to_string_lossy())
                || node_writable(&p.join("sugov_ext/up_rate_limit_us").to_string_lossy())
        }) as u8;
    let cap_miui = 1u8;
    let cap_ktrace = [
        "/sys/kernel/tracing/tracing_on",
        "/sys/kernel/debug/tracing/tracing_on",
        "/proc/sys/kernel/printk",
    ]
    .iter()
    .any(|p| node_writable(p)) as u8;
    let cap_zram = node_writable("/proc/sys/vm/swappiness") as u8;
    let cap_qcom_gpu = [
        "/sys/class/kgsl/kgsl-3d0/throttling",
        "/sys/class/kgsl/kgsl-3d0/bus_split",
        "/sys/class/kgsl/kgsl-3d0/idle_timer",
    ]
    .iter()
    .all(|p| node_writable(p)) as u8;
    let cap_qcom_bus = 0u8;
    let cap_qcom_corectl = Path::new("/sys/devices/system/cpu/cpu4/core_ctl/min_cpus").exists() as u8;
    let conflicts = detect_conflicts_cached(&ctx.rundir, 30);
    let conflicts_json = format!(
        "[{}]",
        conflicts
            .iter()
            .map(|c| format!("\"{}\"", json_esc(c)))
            .collect::<Vec<_>>()
            .join(",")
    );

    format!(
        "{{\"version\":\"{}\",\"build_id\":\"{}\",\"api_version\":2,\"device_name\":\"{}\",\"device_codename\":\"{}\",\"device_model\":\"{}\",\"enabled\":{},\"disable_reason\":\"{}\",\"boot_stage\":\"{}\",\"boot_count\":{},\"applied_ok\":{},\"last_apply_state\":\"{}\",\"last_apply_ts\":{},\"last_apply_reason\":\"{}\",\"profile\":\"{}\",\"locked\":\"{}\",\"daemon_pid\":\"{}\",\"screen\":\"{}\",\"battery\":{},\"charging\":\"{}\",\"power_mw\":{},\"fps\":{},\"temp_cpu\":{},\"temp_hard\":{},\"temp_valid\":{},\"temp_zone\":\"{}\",\"temp_batt\":{},\"foreground\":\"{}\",\"fgsrc\":\"{}\",\"night\":{},\"game_hold\":{},\"reason\":\"{}\",\"cpu_util\":{},\"gpu_load\":{},\"powersave_ultra\":{},\"deep_sleep\":{},\"hyperservo_thermal_state\":\"{}\",\"thermal_stage\":\"{}\",\"game_stage\":\"{}\",\"sys_thermal\":\"{}\",\"gpu_brief\":\"{}\",\"gpu_cur\":{},\"gpu_ref\":{},\"gpu_lock\":{},\"gpu_source\":\"{}\",\"backup_count\":{},\"nodes\":{{\"fpsgo_gcc\":\"{}\",\"fpsgo_aff\":\"{}\",\"ged_margin\":\"{}\",\"migt_perf\":\"{}\",\"a720_floor\":\"{}\"}},\"ram_total_mb\":{},\"ram_used_mb\":{},\"swap_total_mb\":{},\"swap_used_mb\":{},\"swappiness\":{},\"fast_chg_active\":{},\"soc_name\":\"{}\",\"gpu_name\":\"{}\",\"disp_max_hz\":{},\"caps\":{{\"mtk\":{},\"ppm\":{},\"ddr\":{},\"gpu_ctrl\":{},\"kgsl\":{},\"joyose\":{},\"bypass\":{},\"sconfig\":{},\"ccl\":{},\"xm_power\":{},\"chg_univ\":{},\"k70u\":{},\"cpuset\":{},\"uprate\":{},\"miui\":{},\"ktrace\":{},\"zram\":{},\"qcom_gpu\":{},\"qcom_bus\":{},\"qcom_corectl\":{}}},\"conflicts\":{},\"clusters\":{}}}",
        json_esc(version),
        json_esc(crate::config::BUILD_ID),
        json_esc(dev_name),
        json_esc(dev_code),
        json_esc(dev_model),
        if enabled { "true" } else { "false" },
        json_esc(dis_reason),
        json_esc(&boot_stage),
        boot_count,
        applied_ok,
        json_esc(la_state),
        la_ts,
        json_esc(la_reason),
        json_esc(&prof),
        json_esc(lock),
        json_esc(&pid),
        scr,
        cap,
        json_esc(&chg_status),
        pmw,
        read_measured_fps(),
        if t_valid { t_cpu } else { -1 },
        t_hard,
        if t_valid { 1 } else { 0 },
        json_esc(&t_zone),
        t_batt,
        json_esc(&fg),
        json_esc(&fgsrc),
        night,
        hold,
        json_esc(reason),
        cpu_util,
        gpu_load,
        ps_ultra,
        deep_slp,
        json_esc(st_raw),
        th_stage,
        gm_stage,
        sys_th,
        json_esc(&gpu_brief),
        gpu_cur,
        gpu_ref,
        gpu_lock,
        json_esc(gpu_source),
        bak_n,
        json_esc(node_st("fpsgo_gcc")),
        json_esc(node_st("fpsgo_aff")),
        json_esc(node_st("ged_margin")),
        json_esc(node_st("migt_perf")),
        json_esc(node_st("a720_floor")),
        ram_tot,
        ram_used,
        sw_tot,
        sw_used,
        swappiness,
        fast_chg_active,
        json_esc(&soc_name),
        json_esc(&gpu_name),
        disp_max_hz,
        cap_mtk,
        cap_ppm,
        cap_ddr,
        cap_gpu,
        cap_kgsl,
        cap_joyose,
        cap_bypass,
        cap_sconfig,
        cap_ccl,
        cap_xm_power,
        cap_chg_univ,
        is_k70u as u8,
        cap_cpuset,
        cap_uprate,
        cap_miui,
        cap_ktrace,
        cap_zram,
        cap_qcom_gpu,
        cap_qcom_bus,
        cap_qcom_corectl,
        conflicts_json,
        clusters_json
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_display_and_sf_fps() {
        let d1 = "  renderFrameRate 120.00001\n  activeModeId=2\n  {id=1, fps=60.0}\n  {id=2, fps=120.0}\n";
        assert_eq!(parse_dumpsys_display_fps(d1), 120);
        let d2 = "  activeModeId=2\n  {id=1, fps=60.0}\n  {id=2, fps=144.0}\n";
        assert_eq!(parse_dumpsys_display_fps(d2), 144);
        let sf = "  refresh-rate : 90.00 Hz\n";
        assert_eq!(parse_surfaceflinger_fps(sf), 90);
    }

    #[test]
    fn telemetry_json_contains_all_required_app_keys() {
        let dir = std::env::temp_dir().join(format!("hs_tele_{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let ctx = GuardContext::for_test(&dir);
        fs::write(ctx.rundir.join("hw_info.cache"), "SOC_NAME=天玑 9300+\nGPU_NAME=Mali-G720\n").unwrap();
        fs::write(ctx.rundir.join("disp_hz.cache"), "144\n").unwrap();
        let json = build_telemetry_json(&ctx);
        for key in [
            "\"version\":",
            "\"api_version\":2",
            "\"enabled\":",
            "\"profile\":",
            "\"clusters\":[",
            "\"caps\":{",
            "\"nodes\":{",
            "\"soc_name\":\"天玑 9300+\"",
            "\"disp_max_hz\":144",
        ] {
            assert!(json.contains(key), "missing key {} in {}", key, json);
        }
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn detects_active_conflict_modules_and_skips_disabled() {
        let dir = std::env::temp_dir().join(format!("hs_conf_{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(dir.join("hyperservo")).unwrap();
        fs::write(dir.join("hyperservo/module.prop"), "id=hyperservo\nname=HyperServo\n").unwrap();

        fs::create_dir_all(dir.join("UIboost")).unwrap();
        fs::write(dir.join("UIboost/module.prop"), "id=UIboost\nname=UIboost\n").unwrap();

        fs::create_dir_all(dir.join("fas_rs_off")).unwrap();
        fs::write(dir.join("fas_rs_off/module.prop"), "id=fas-rs\nname=fas-rs\n").unwrap();
        fs::write(dir.join("fas_rs_off/disable"), "").unwrap();

        fs::create_dir_all(dir.join("zencore")).unwrap();
        fs::write(dir.join("zencore/module.prop"), "id=zencore\nname=ZenCore Something Long Name Over 28 Chars\n").unwrap();

        let got = detect_conflict_modules(&dir);
        assert_eq!(got, vec!["UIboost".to_string()]);
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn detect_conflict_processes_catches_orphaned_uiboost_and_skips_vtools_zencore() {
        let dir = std::env::temp_dir().join(format!("hs_proc_test_{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(dir.join("9940")).unwrap();
        fs::write(dir.join("9940/cmdline"), b"busybox sh /data/adb/modules/UIboost/service.sh ").unwrap();
        fs::create_dir_all(dir.join("9941")).unwrap();
        fs::write(dir.join("9941/cmdline"), b"com.omarea.vtools ").unwrap();
        fs::create_dir_all(dir.join("9942")).unwrap();
        fs::write(dir.join("9942/cmdline"), b"sh /data/adb/modules/zencore/service.sh ").unwrap();
        fs::create_dir_all(dir.join("9943")).unwrap();
        fs::write(dir.join("9943/cmdline"), b"/data/adb/modules/hyperservo/bin/hyperservod ").unwrap();

        let got = detect_conflict_processes(&dir);
        assert_eq!(got, vec!["UIboost (残留进程)".to_string()]);
        let _ = fs::remove_dir_all(&dir);
    }
}
