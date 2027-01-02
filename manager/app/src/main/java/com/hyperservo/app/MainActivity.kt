package com.hyperservo.app

import android.annotation.SuppressLint
import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import android.webkit.JavascriptInterface
import android.webkit.WebSettings
import android.content.ContentValues
import android.os.Environment
import android.provider.MediaStore
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import java.io.File
import android.webkit.WebView
import android.webkit.WebViewClient
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ScrollView
import java.util.concurrent.atomic.AtomicBoolean
import android.widget.TextView
import android.widget.Toast
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.BufferedWriter
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class MainActivity : Activity() {
    private var webView: WebView? = null
    private var nativeDock: LiquidGlassDockView? = null
    private var splashOverlay: View? = null
    private val splashDismissed = AtomicBoolean(false)
    @Volatile private var curBgColor: Int = Color.parseColor("#F4F6FA")
    private val executor = Executors.newFixedThreadPool(3)
    private val suLock = Any() // 持久 su shell 非线程安全，串行化命令执行
    private val netExecutor = Executors.newSingleThreadExecutor()
    private val watchdog = Executors.newSingleThreadScheduledExecutor()

    @Volatile private var suProc: Process? = null
    @Volatile private var suIn: BufferedWriter? = null
    @Volatile private var suOut: BufferedReader? = null
    @Volatile private var isActivityDestroyed: Boolean = false

    private var pendingAppsCallback: String? = null
    private var filePathCallback: ValueCallback<Array<Uri>>? = null
    private var pendingIncludeSys: Boolean = false
    private var lastInsetTopDp: Int = 0
    private var lastInsetBotDp: Int = 0
    private val prefs by lazy { getSharedPreferences("hyperservo_prefs", MODE_PRIVATE) }
    private data class AppRow(val name: String, val pkg: String, val sys: Boolean, val game: Boolean)
    @Volatile private var isTrustedPage: Boolean = false
    private val auditLock = Any()
    private val auditRing = ArrayDeque<String>()

    companion object {
        private const val REQ_GET_APPS = 7001
        private const val REQ_PICK_FILE = 7002
        private val SAFE_FILENAME_REGEX = Regex("^[A-Za-z0-9\\u4E00-\\u9FFF._-]{1,96}$")
        private const val PERM_GET_INSTALLED_APPS = "com.android.permission.GET_INSTALLED_APPS"
        private const val TRUSTED_URL = "file:///android_asset/index.html"
        private const val CTL_PREFIX = "sh /data/adb/modules/hyperservo/bin/ctl.sh "
        private val CALLBACK_REGEX = Regex("^[A-Za-z_][A-Za-z0-9_]{0,63}$")
        private val CTL_SAFE_ARGS_REGEX = Regex("^[A-Za-z0-9_.,:/=+-]+(?: [A-Za-z0-9_.,:/=+-]+)*$")
        private val READONLY_PROBE_SHA256 = setOf(
            "8b78a775a199f2c2fcd3d66f301dffb784b6e890f886bb78c999f4b4f80c4fee", // startup environment + hardware probe (v3.1.0-app-beta1)
            "5a8c5fb0dc64bd3af4fd5079a023f1f90596776a744fdb17a4b334288b6063cc"  // read-only hardware telemetry fallback (v3.1.0-app-beta1 valid JSON)
        )
        private const val AUDIT_MAX_ENTRIES = 120
    }

    private fun isValidCallback(name: String?): Boolean {
        return name != null && CALLBACK_REGEX.matches(name)
    }

    private fun isHttpUrl(url: String?): Boolean {
        if (url.isNullOrBlank()) return false
        return try {
            val uri = Uri.parse(url.trim())
            val scheme = uri.scheme?.lowercase(Locale.US) ?: return false
            (scheme == "http" || scheme == "https") && !uri.host.isNullOrBlank()
        } catch (_: Throwable) {
            false
        }
    }

    private fun recordAudit(action: String, detail: String) {
        try {
            val ts = SimpleDateFormat("HH:mm:ss", Locale.US).format(Date())
            val safe = detail.replace("\n", " ").replace("\r", " ").take(160)
            synchronized(auditLock) {
                if (auditRing.size >= AUDIT_MAX_ENTRIES) auditRing.removeFirst()
                auditRing.addLast("$ts [$action] $safe")
            }
        } catch (_: Throwable) {}
    }

    private fun isAllowedRootCommand(rawCmd: String): Boolean {
        val cmd = rawCmd.trim()
        if (cmd.isEmpty() || cmd.length > 4096) return false
        if (cmd.contains('\n') || cmd.contains('\r') || cmd.contains('\u0000')) return false

        // 1. Single or &&-chained ctl.sh commands with strict safe argument characters
        if (cmd.startsWith(CTL_PREFIX)) {
            val parts = cmd.split(" && ")
            return parts.isNotEmpty() && parts.all { seg ->
                val t = seg.trim()
                t.startsWith(CTL_PREFIX) && CTL_SAFE_ARGS_REGEX.matches(t.substring(CTL_PREFIX.length).trim())
            }
        }

        // 2a. beta.2: exact read-only last_apply status file (async save confirmation)
        if (cmd == "cat /data/adb/hyperservo/last_apply 2>/dev/null") {
            return true
        }

        // 2. Exact read-only package listing fallbacks
        if (cmd == "pm list packages -3 2>/dev/null | sed \"s/^package://\"" ||
            cmd == "pm list packages 2>/dev/null | sed \"s/^package://\""
        ) {
            return true
        }

        // 3. Exact SHA-256 whitelist for built-in read-only probe & fallback telemetry commands
        if (sha256Hex(cmd) in READONLY_PROBE_SHA256) {
            return true
        }

        return false
    }

    private fun sha256Hex(s: String): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(s.toByteArray(Charsets.UTF_8))
        val sb = StringBuilder(digest.size * 2)
        for (b in digest) {
            sb.append(String.format(Locale.US, "%02x", b))
        }
        return sb.toString()
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val sysNight = (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        val savedTheme = try { prefs.getString("hs_theme", "auto") ?: "auto" } catch (_: Throwable) { "auto" }
        val nightNow = when (savedTheme) {
            "dark" -> true
            "light" -> false
            else -> sysNight
        }

        try {
            setupEdgeToEdge()
            val bgColor = Color.parseColor(if (nightNow) "#0B0D12" else "#F4F6FA")
            curBgColor = bgColor
            // 并行预热持久 su 进程，避免首屏加载完才启动 su 导致 1-2 秒「读取中」
            executor.execute { synchronized(suLock) { ensureShell() } }
            val splashRes = if (nightNow) R.drawable.bg_splash_dark else R.drawable.bg_splash_light
            window.setBackgroundDrawableResource(splashRes)
            // 原生启动遮罩 + WebView 首帧上屏后再揭幕，消除 0.6s 纯白空屏（勿删）
            val root = FrameLayout(this)
            val wv = WebView(this).apply {
                alpha = 1f
                setBackgroundColor(bgColor)
                isVerticalScrollBarEnabled = false
                isHorizontalScrollBarEnabled = false
                overScrollMode = View.OVER_SCROLL_NEVER
            }
            val overlay = View(this).apply {
                setBackgroundResource(splashRes)
                isClickable = true
                isFocusable = true
            }
            val dockView = LiquidGlassDockView(this, wv) { pg ->
                wv.post {
                    wv.evaluateJavascript("if(typeof switchTab==='function')switchTab(${JSONObject.quote(pg)});", null)
                }
            }.apply {
                setDarkTheme(nightNow)
            }
            val dockLp = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
            ).apply {
                bottomMargin = Math.round(16f * resources.displayMetrics.density)
            }
            root.addView(wv, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
            root.addView(dockView, dockLp)
            root.addView(overlay, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
            webView = wv
            nativeDock = dockView
            splashOverlay = overlay
            setContentView(root)
            overlay.postDelayed({ dismissSplashOverlay() }, 1500L)

            wv.setOnApplyWindowInsetsListener { _, insets ->
                val density = resources.displayMetrics.density.coerceAtLeast(1f)
                val (topPx, botPx) = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    val sys = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout())
                    Pair(sys.top, sys.bottom)
                } else {
                    @Suppress("DEPRECATION")
                    Pair(insets.systemWindowInsetTop, insets.systemWindowInsetBottom)
                }
                lastInsetTopDp = Math.round(topPx / density)
                lastInsetBotDp = Math.round(botPx / density)
                nativeDock?.setBottomInsetPx(botPx)
                pushInsetsToWeb()
                insets
            }

            wv.settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = true
                textZoom = 100
                cacheMode = WebSettings.LOAD_DEFAULT
                allowFileAccess = true
                allowContentAccess = false
                @Suppress("DEPRECATION")
                allowFileAccessFromFileURLs = false
                @Suppress("DEPRECATION")
                allowUniversalAccessFromFileURLs = false
            }
            wv.webViewClient = object : WebViewClient() {
                private fun isTrustedUrl(url: String?): Boolean {
                    return url == TRUSTED_URL || (url != null && url.startsWith("$TRUSTED_URL#"))
                }

                override fun shouldOverrideUrlLoading(view: WebView?, url: String?): Boolean {
                    if (isTrustedUrl(url)) return false
                    if (isHttpUrl(url)) {
                        openBrowser(url!!)
                        return true
                    }
                    recordAudit("NAV_DENY", url ?: "null")
                    return true
                }

                override fun onPageStarted(view: WebView?, url: String?, favicon: android.graphics.Bitmap?) {
                    super.onPageStarted(view, url, favicon)
                    isTrustedPage = isTrustedUrl(url)
                }

                override fun onPageFinished(view: WebView?, url: String?) {
                    super.onPageFinished(view, url)
                    isTrustedPage = isTrustedUrl(url)
                    pushInsetsToWeb()
                    pushSystemThemeToWeb(isNightConfig(resources.configuration))
                    pushDeviceInfoToWeb()
                    if (view != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        view.postVisualStateCallback(1001L, object : WebView.VisualStateCallback() {
                            override fun onComplete(requestId: Long) {
                                view.postDelayed({ dismissSplashOverlay() }, 260L)
                            }
                        })
                    } else {
                        view?.postDelayed({ dismissSplashOverlay() }, 260L)
                    }
                }
            }
            wv.webChromeClient = object : WebChromeClient() {
                override fun onShowFileChooser(
                    webView: WebView?,
                    filePathCallback: ValueCallback<Array<Uri>>?,
                    fileChooserParams: FileChooserParams?
                ): Boolean {
                    this@MainActivity.filePathCallback?.onReceiveValue(null)
                    this@MainActivity.filePathCallback = filePathCallback
                    return try {
                        val accepts = fileChooserParams?.acceptTypes
                            ?.flatMap { it.split(",") }
                            ?.map { it.trim().lowercase() }
                            ?.filter { it.isNotEmpty() }
                            ?: emptyList()
                        val allowMulti = fileChooserParams?.mode == FileChooserParams.MODE_OPEN_MULTIPLE
                        val wantsZip = accepts.any { it.contains("zip") || it == "*/*" }
                        val wantsImageOnly = accepts.isNotEmpty() && !wantsZip && accepts.all { it.startsWith("image/") }
                        val wantsJson = !wantsZip && !wantsImageOnly && accepts.any { it.contains("json") || it.contains("text") }

                        val launched = when {
                            wantsImageOnly -> {
                                // 优先拉起 HyperOS 原生相册选择器，避免进入老旧的 AOSP DocumentsUI
                                val galleryIntent = Intent(Intent.ACTION_PICK).apply {
                                    setDataAndType(android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI, "image/*")
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }
                                try {
                                    @Suppress("DEPRECATION")
                                    startActivityForResult(galleryIntent, REQ_PICK_FILE)
                                    true
                                } catch (_: Throwable) {
                                    false
                                }
                            }
                            else -> {
                                // 优先拉起小米原生「文件管理」(com.android.fileexplorer)，体验更贴近 HyperOS
                                val miFileIntent = Intent(Intent.ACTION_GET_CONTENT).apply {
                                    setPackage("com.android.fileexplorer")
                                    addCategory(Intent.CATEGORY_OPENABLE)
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                    type = "*/*"
                                    if (allowMulti) putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                                    if (wantsJson) {
                                        putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "text/plain", "application/octet-stream"))
                                    }
                                }
                                try {
                                    @Suppress("DEPRECATION")
                                    startActivityForResult(miFileIntent, REQ_PICK_FILE)
                                    true
                                } catch (_: Throwable) {
                                    false
                                }
                            }
                        }

                        if (!launched) {
                            val fallback = Intent(Intent.ACTION_GET_CONTENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                if (allowMulti) putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                                when {
                                    wantsImageOnly -> type = "image/*"
                                    wantsJson -> {
                                        type = "*/*"
                                        putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "text/plain", "application/octet-stream"))
                                    }
                                    else -> type = "*/*"
                                }
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(fallback, REQ_PICK_FILE)
                        }
                        true
                    } catch (_: Throwable) {
                        this@MainActivity.filePathCallback?.onReceiveValue(null)
                        this@MainActivity.filePathCallback = null
                        false
                    }
                }
            }
            wv.addJavascriptInterface(KsuBridge(), "ksu")
            wv.post {
                applySystemBars(nightNow)
                wv.requestApplyInsets()
            }
            isTrustedPage = true
            wv.loadUrl(TRUSTED_URL)
        } catch (t: Throwable) {
            val tv = TextView(this).apply {
                setPadding(48, 96, 48, 48)
                textSize = 13f
                text = "启动失败，请将以下报错截图反馈：\n\n" + android.util.Log.getStackTraceString(t)
            }
            setContentView(ScrollView(this).apply { addView(tv) })
        }
    }

    private fun setupEdgeToEdge() {
        try {
            window.addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS)
            window.statusBarColor = Color.TRANSPARENT
            window.navigationBarColor = Color.TRANSPARENT
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                window.attributes.layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                window.isNavigationBarContrastEnforced = false
                window.isStatusBarContrastEnforced = false
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                window.setDecorFitsSystemWindows(false)
            } else {
                @Suppress("DEPRECATION")
                window.decorView.systemUiVisibility =
                    View.SYSTEM_UI_FLAG_LAYOUT_STABLE or
                    View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or
                    View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
            }
        } catch (_: Throwable) {}
    }

    private fun pushInsetsToWeb() {
        val js = "if(window.__hsInsets)window.__hsInsets($lastInsetTopDp,$lastInsetBotDp);" +
            "else{document.documentElement.style.setProperty('--sat','${lastInsetTopDp}px');" +
            "document.documentElement.style.setProperty('--sab','${lastInsetBotDp}px');}"
        webView?.post { webView?.evaluateJavascript(js, null) }
    }

    private fun isNightConfig(cfg: Configuration): Boolean {
        return (cfg.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
    }

    private fun pushSystemThemeToWeb(dark: Boolean) {
        val js = "if(window.__hsSystemTheme)window.__hsSystemTheme($dark);"
        webView?.post { webView?.evaluateJavascript(js, null) }
    }

    private fun readSystemProp(key: String): String {
        return try {
            val cls = Class.forName("android.os.SystemProperties")
            val m = cls.getMethod("get", String::class.java, String::class.java)
            (m.invoke(null, key, "") as? String)?.trim().orEmpty()
        } catch (_: Throwable) {
            ""
        }
    }

    private fun pushDeviceInfoToWeb() {
        val market = listOf(
            "ro.product.marketname",
            "ro.product.odm.marketname",
            "ro.product.vendor.marketname",
            "ro.product.system.marketname"
        ).firstNotNullOfOrNull { k -> readSystemProp(k).takeIf { it.isNotEmpty() } } ?: ""
        val code = (Build.DEVICE ?: "").trim()
        val model = (Build.MODEL ?: "").trim()
        val qName = org.json.JSONObject.quote(market)
        val qCode = org.json.JSONObject.quote(code)
        val qModel = org.json.JSONObject.quote(model)
        val js = "if(window.__hsDevice)window.__hsDevice($qName,$qCode,$qModel);"
        webView?.post { webView?.evaluateJavascript(js, null) }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        pushSystemThemeToWeb(isNightConfig(newConfig))
    }

    override fun onResume() {
        super.onResume()
        webView?.post { webView?.evaluateJavascript("window.__hsVisible&&window.__hsVisible(true);", null) }
    }

    override fun onPause() {
        webView?.post { webView?.evaluateJavascript("window.__hsVisible&&window.__hsVisible(false);", null) }
        super.onPause()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_GET_APPS) {
            val cb = pendingAppsCallback
            val incSys = pendingIncludeSys
            pendingAppsCallback = null
            if (cb != null) {
                val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
                loadInstalledAppsAsync(incSys, !granted, cb)
            }
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_PICK_FILE) {
            val cb = filePathCallback
            filePathCallback = null
            if (cb != null) {
                val uris: Array<Uri>? = if (resultCode == RESULT_OK && data != null) {
                    val clip = data.clipData
                    when {
                        clip != null && clip.itemCount > 0 -> {
                            Array(clip.itemCount) { i -> clip.getItemAt(i).uri }
                        }
                        data.data != null -> arrayOf(data.data!!)
                        else -> null
                    }
                } else null
                cb.onReceiveValue(uris)
            }
        }
    }

    private fun hasHyperOsAppListPerm(): Boolean {
        return try {
            packageManager.getPermissionInfo(PERM_GET_INSTALLED_APPS, 0)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun loadInstalledAppsAsync(includeSystem: Boolean, permDenied: Boolean, callbackName: String) {
        executor.execute {
            val result = JSONObject()
            val arr = JSONArray()
            try {
                val pm = packageManager
                val list = pm.getInstalledApplications(0)
                val items = ArrayList<AppRow>()
                for (ai in list) {
                    val isSys = (ai.flags and ApplicationInfo.FLAG_SYSTEM) != 0
                    if (!includeSystem && isSys) continue
                    val label = try {
                        pm.getApplicationLabel(ai)?.toString()?.trim().orEmpty()
                    } catch (_: Throwable) {
                        ""
                    }
                    @Suppress("DEPRECATION")
                    val isLegacyGame = (ai.flags and ApplicationInfo.FLAG_IS_GAME) != 0
                    val isGame = (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && ai.category == ApplicationInfo.CATEGORY_GAME) || isLegacyGame
                    items.add(AppRow(if (label.isNotEmpty()) label else ai.packageName, ai.packageName, isSys, isGame))
                }
                items.sortWith(compareBy<AppRow>({ it.sys }, { it.name.lowercase() }))
                for (it in items) {
                    val obj = JSONObject()
                    obj.put("name", it.name)
                    obj.put("pkg", it.pkg)
                    obj.put("sys", it.sys)
                    obj.put("game", it.game)
                    arr.put(obj)
                }
                result.put("ok", true)
                result.put("denied", permDenied && arr.length() <= 2)
                result.put("apps", arr)
            } catch (e: Throwable) {
                result.put("ok", false)
                result.put("denied", permDenied)
                result.put("error", e.message ?: "query failed")
                result.put("apps", arr)
            }
            val js = "if(window['$callbackName'])window['$callbackName'](${JSONObject.quote(result.toString())});"
            webView?.post { webView?.evaluateJavascript(js, null) }
        }
    }

    private fun ensureShell(): Boolean {
        val p = suProc
        if (p != null && p.isAlive && suIn != null && suOut != null) return true
        closeShell()
        val candidates = listOf("su", "/system/bin/su", "/sbin/su", "/data/adb/ksu/bin/su", "/data/adb/ap/bin/su", "/su/bin/su")
        for (bin in candidates) {
            try {
                val pb = ProcessBuilder(bin).redirectErrorStream(true)
                pb.environment()["TMPDIR"] = "/data/local/tmp"
                val proc = pb.start()
                suProc = proc
                suIn = BufferedWriter(OutputStreamWriter(proc.outputStream))
                suOut = BufferedReader(InputStreamReader(proc.inputStream))
                return true
            } catch (_: Throwable) {
                closeShell()
            }
        }
        return false
    }

    private fun closeShell(targetProc: Process? = null, targetIn: BufferedWriter? = null, targetOut: BufferedReader? = null) {
        val p = targetProc ?: suProc
        val i = targetIn ?: suIn
        val o = targetOut ?: suOut
        try { i?.close() } catch (_: Throwable) {}
        try { o?.close() } catch (_: Throwable) {}
        try { p?.destroy() } catch (_: Throwable) {}
        try { if (p != null && p.isAlive) p.destroyForcibly() } catch (_: Throwable) {}
        if (targetProc == null || suProc === targetProc) {
            suIn = null
            suOut = null
            suProc = null
        }
    }

    private fun runPersistentSu(cmd: String, timeoutMs: Long = 10000L): Pair<Int, String> =
        synchronized(suLock) { runPersistentSuLocked(cmd, timeoutMs) }

    private fun runPersistentSuLocked(cmd: String, timeoutMs: Long = 10000L): Pair<Int, String> {
        if (!ensureShell()) return Pair(-1, "su unavailable")
        val token = UUID.randomUUID().toString().replace("-", "")
        val marker = "__HS_END_${token}__:"
        val p = suProc ?: return Pair(-1, "su unavailable")
        val w = suIn ?: return Pair(-1, "su unavailable")
        val r = suOut ?: return Pair(-1, "su unavailable")
        val timedOut = java.util.concurrent.atomic.AtomicBoolean(false)
        val guard = if (timeoutMs > 0) {
            watchdog.schedule({
                timedOut.set(true)
                closeShell(p, w, r)
            }, timeoutMs, TimeUnit.MILLISECONDS)
        } else null
        return try {
            w.write(cmd)
            w.newLine()
            w.write("""printf '\n${marker}%d\n' "${'$'}?"""")
            w.newLine()
            w.flush()
            val sb = StringBuilder()
            var code = 0
            while (true) {
                val line = r.readLine() ?: run {
                    closeShell()
                    return if (timedOut.get()) Pair(-1, "command timeout (${timeoutMs}ms)") else Pair(-1, sb.toString())
                }
                if (line.startsWith(marker)) {
                    code = line.substring(marker.length).trim().toIntOrNull() ?: -1
                    break
                }
                if (sb.isNotEmpty()) sb.append('\n')
                sb.append(line)
            }
            Pair(code, sb.toString())
        } catch (e: Throwable) {
            closeShell()
            if (timedOut.get()) Pair(-1, "command timeout (${timeoutMs}ms)")
            else Pair(-1, e.message ?: "su execution failed")
        } finally {
            guard?.cancel(false)
        }
    }

    private fun dismissSplashOverlay() {
        if (!splashDismissed.compareAndSet(false, true)) return
        val ov = splashOverlay ?: run {
            window.decorView.setBackgroundColor(curBgColor)
            return
        }
        ov.animate()
            .alpha(0f)
            .setDuration(80L)
            .withEndAction {
                (ov.parent as? ViewGroup)?.removeView(ov)
                splashOverlay = null
                window.decorView.setBackgroundColor(curBgColor)
            }
            .start()
    }

    private fun applySystemBars(dark: Boolean) {
        try {
            val bg = Color.parseColor(if (dark) "#0B0D12" else "#F4F6FA")
            curBgColor = bg
            if (splashDismissed.get()) {
                window.decorView.setBackgroundColor(bg)
            }
            webView?.setBackgroundColor(bg)
            nativeDock?.setDarkTheme(dark)
            window.statusBarColor = Color.TRANSPARENT
            window.navigationBarColor = Color.TRANSPARENT
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val mask = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS or WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS
                window.insetsController?.setSystemBarsAppearance(if (dark) 0 else mask, mask)
            } else {
                @Suppress("DEPRECATION")
                var flags = window.decorView.systemUiVisibility or
                    View.SYSTEM_UI_FLAG_LAYOUT_STABLE or
                    View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or
                    View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                @Suppress("DEPRECATION")
                flags = if (dark) {
                    flags and View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR.inv()
                } else {
                    flags or View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR
                }
                @Suppress("DEPRECATION")
                window.decorView.systemUiVisibility = flags
            }
        } catch (_: Throwable) {}
    }

    private fun openBrowser(url: String) {
        if (!isHttpUrl(url)) {
            recordAudit("URL_DENY", url)
            return
        }
        try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url.trim())))
        } catch (_: Throwable) {}
    }

    @Suppress("DEPRECATION")
    override fun onBackPressed() {
        val wv = webView
        if (wv == null) {
            super.onBackPressed()
            return
        }
        wv.evaluateJavascript("(function(){return !!(window.__hsBack&&window.__hsBack());})()") { res ->
            if (res != "true") {
                runOnUiThread {
                    if (isActivityDestroyed || isFinishing || isDestroyed) return@runOnUiThread
                    if (wv.canGoBack()) wv.goBack() else super.onBackPressed()
                }
            }
        }
    }

    override fun onDestroy() {
        isActivityDestroyed = true
        closeShell()
        executor.shutdownNow()
        netExecutor.shutdownNow()
        watchdog.shutdownNow()
        webView?.let { w ->
            try { w.stopLoading() } catch (_: Throwable) {}
            try { w.removeJavascriptInterface("ksu") } catch (_: Throwable) {}
            try { (w.parent as? ViewGroup)?.removeView(w) } catch (_: Throwable) {}
            try { w.destroy() } catch (_: Throwable) {}
        }
        webView = null
        nativeDock = null
        splashOverlay = null
        super.onDestroy()
    }

    inner class KsuBridge {
        @JavascriptInterface
        fun exec(cmd: String, options: String, callbackName: String) {
            if (!isValidCallback(callbackName)) {
                recordAudit("CB_DENY", callbackName)
                return
            }
            if (!isTrustedPage) {
                recordAudit("ORIGIN_DENY", cmd)
                val js = "if(window['$callbackName'])window['$callbackName'](-403,${JSONObject.quote("Untrusted WebView origin")},'');"
                webView?.post { webView?.evaluateJavascript(js, null) }
                return
            }
            if (!isAllowedRootCommand(cmd)) {
                recordAudit("CMD_DENY", cmd)
                val js = "if(window['$callbackName'])window['$callbackName'](-403,${JSONObject.quote("Blocked by HyperServo Root Bridge whitelist")},'');"
                webView?.post { webView?.evaluateJavascript(js, null) }
                return
            }
            val timeoutMs = try {
                val obj = JSONObject(if (options.isBlank()) "{}" else options)
                obj.optLong("timeout", 10000L).coerceIn(1000L, 60000L)
            } catch (_: Throwable) {
                10000L
            }
            // Queue grading lives in JS bridge.js (single-flight priority queue:
            // save/profile high, telemetry low/cancellable; JS timeout starts at
            // dispatch). Native stays a single serialized su channel (suLock).
            executor.execute {
                val (exitCode, stdout) = runPersistentSu(cmd, timeoutMs)
                recordAudit("EXEC:$exitCode", cmd)
                val js = "if(window['$callbackName'])window['$callbackName']($exitCode,${JSONObject.quote(stdout)},'');"
                webView?.post { webView?.evaluateJavascript(js, null) }
            }
        }

        @JavascriptInterface
        fun getAuditLog(): String {
            if (!isTrustedPage) return ""
            return synchronized(auditLock) { auditRing.joinToString("\n") }
        }

        @JavascriptInterface
        fun resolveAppLabels(pkgsJson: String, callbackName: String) {
            if (!isTrustedPage || !isValidCallback(callbackName)) return
            executor.execute {
                val map = JSONObject()
                try {
                    val arr = JSONArray(pkgsJson)
                    val pm = packageManager
                    val limit = minOf(arr.length(), 200)
                    for (i in 0 until limit) {
                        val pkg = arr.optString(i, "").trim()
                        if (pkg.isEmpty() || pkg.length > 160) continue
                        try {
                            val ai = pm.getApplicationInfo(pkg, 0)
                            val lbl = pm.getApplicationLabel(ai)?.toString()?.trim().orEmpty()
                            if (lbl.isNotEmpty() && lbl != pkg) {
                                map.put(pkg, lbl)
                            }
                        } catch (_: Throwable) {
                            // Package not installed or inaccessible; skip
                        }
                    }
                } catch (_: Throwable) {
                }
                val js = "if(window['$callbackName'])window['$callbackName'](${JSONObject.quote(map.toString())});"
                webView?.post { webView?.evaluateJavascript(js, null) }
            }
        }

        @JavascriptInterface
        fun listApps(includeSystem: Boolean, callbackName: String) {
            if (!isTrustedPage || !isValidCallback(callbackName)) return
            webView?.post {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                    hasHyperOsAppListPerm() &&
                    checkSelfPermission(PERM_GET_INSTALLED_APPS) != PackageManager.PERMISSION_GRANTED
                ) {
                    pendingAppsCallback = callbackName
                    pendingIncludeSys = includeSystem
                    requestPermissions(arrayOf(PERM_GET_INSTALLED_APPS), REQ_GET_APPS)
                } else {
                    loadInstalledAppsAsync(includeSystem, false, callbackName)
                }
            }
        }

        @JavascriptInterface
        fun toast(msg: String) {
            if (!isTrustedPage) return
            webView?.post { Toast.makeText(this@MainActivity, msg, Toast.LENGTH_SHORT).show() }
        }

        @JavascriptInterface
        fun openUrl(url: String) {
            if (!isTrustedPage || !isHttpUrl(url)) {
                recordAudit("URL_DENY", url)
                return
            }
            webView?.post { openBrowser(url) }
        }

        @JavascriptInterface
        fun openRootManager(): String {
            if (!isTrustedPage) return ""
            val candidates = listOf(
                "me.weishu.kernelsu" to "KernelSU",
                "com.rifsxd.ksunext" to "KernelSU Next",
                "com.sukisu.ultra" to "SukiSU Ultra",
                "me.bmax.apatch" to "APatch",
                "com.topjohnwu.magisk" to "Magisk",
                "io.github.vvb2060.magisk" to "Magisk Alpha",
                "io.github.huskydg.magisk" to "Kitsune Mask"
            )
            for ((pkg, label) in candidates) {
                try {
                    val launch = packageManager.getLaunchIntentForPackage(pkg)
                    if (launch != null) {
                        launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(launch)
                        recordAudit("OPEN_ROOT_MGR", pkg)
                        return label
                    }
                } catch (_: Throwable) {}
            }
            return ""
        }

        @JavascriptInterface
        fun setThemeBar(dark: Boolean) {
            if (!isTrustedPage) return
            webView?.post { applySystemBars(dark) }
        }

        @JavascriptInterface
        fun hasNativeDock(): Boolean {
            return isTrustedPage && nativeDock != null
        }

        @JavascriptInterface
        fun setNativeDockTab(pg: String) {
            if (!isTrustedPage) return
            runOnUiThread { nativeDock?.setActiveTabByKey(pg, true) }
        }

        @JavascriptInterface
        fun setNativeDockVisible(visible: Boolean) {
            if (!isTrustedPage) return
            runOnUiThread { nativeDock?.setDockVisible(visible) }
        }

        @JavascriptInterface
        fun setNativeDockLabels(l0: String, l1: String, l2: String, l3: String) {
            if (!isTrustedPage) return
            runOnUiThread { nativeDock?.setTabLabels(l0, l1, l2, l3) }
        }

        @JavascriptInterface
        fun onFirstPaint() {
            if (!isTrustedPage) return
            runOnUiThread { dismissSplashOverlay() }
        }

        @JavascriptInterface
        fun getPref(key: String, defVal: String): String {
            if (!isTrustedPage) return defVal
            return try { prefs.getString(key, defVal) ?: defVal } catch (_: Throwable) { defVal }
        }

        @JavascriptInterface
        fun setPref(key: String, value: String) {
            if (!isTrustedPage) return
            try { prefs.edit().putString(key, value).apply() } catch (_: Throwable) {}
        }

        @JavascriptInterface
        fun haptic(kind: String) {
            if (!isTrustedPage) return
            webView?.post {
                val code = if (kind == "medium") {
                    HapticFeedbackConstants.CONTEXT_CLICK
                } else {
                    HapticFeedbackConstants.CLOCK_TICK
                }
                webView?.performHapticFeedback(code)
            }
        }

        @JavascriptInterface
        fun copyText(text: String): Boolean {
            if (!isTrustedPage) return false
            return try {
                val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return false
                cm.setPrimaryClip(ClipData.newPlainText("HyperServo", text))
                true
            } catch (_: Throwable) {
                false
            }
        }

        @JavascriptInterface
        fun readClipboard(): String {
            if (!isTrustedPage) return ""
            return try {
                val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return ""
                val clip = cm.primaryClip ?: return ""
                if (clip.itemCount > 0) clip.getItemAt(0).coerceToText(this@MainActivity)?.toString().orEmpty() else ""
            } catch (_: Throwable) {
                ""
            }
        }

        @JavascriptInterface
        fun saveBackupJson(filename: String, content: String): String {
            val res = JSONObject()
            if (!isTrustedPage) {
                res.put("ok", false)
                res.put("error", "Untrusted origin")
                return res.toString()
            }
            val safeName = if (SAFE_FILENAME_REGEX.matches(filename) && !filename.contains("..") && filename.endsWith(".json")) {
                filename
            } else {
                "HyperServo-配置.json"
            }
            return try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val values = ContentValues().apply {
                        put(MediaStore.Downloads.DISPLAY_NAME, safeName)
                        put(MediaStore.Downloads.MIME_TYPE, "application/json")
                        put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                    }
                    val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                        ?: throw IllegalStateException("无法创建下载文件")
                    try {
                        contentResolver.openOutputStream(uri)?.use { it.write(content.toByteArray(Charsets.UTF_8)) }
                            ?: throw IllegalStateException("无法写入文件流")
                    } catch (writeErr: Throwable) {
                        try { contentResolver.delete(uri, null, null) } catch (_: Throwable) {}
                        throw writeErr
                    }
                    res.put("ok", true)
                    res.put("path", "Download/$safeName")
                } else {
                    // Android 8/9 备份回退，勿删
                    @Suppress("DEPRECATION")
                    val dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
                    try {
                        dir.mkdirs()
                        val outFile = File(dir, safeName)
                        outFile.writeText(content, Charsets.UTF_8)
                        res.put("ok", true)
                        res.put("path", outFile.absolutePath)
                    } catch (e: Throwable) {
                        // Android 8/9 未授予存储权限时，回退到应用专属外部目录（无需权限）
                        val fallbackDir = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: throw e
                        fallbackDir.mkdirs()
                        val fallbackFile = File(fallbackDir, safeName)
                        fallbackFile.writeText(content, Charsets.UTF_8)
                        res.put("ok", true)
                        res.put("path", fallbackFile.absolutePath)
                        res.put("fallback", true)
                    }
                }
                recordAudit("EXPORT_JSON", safeName)
                res.toString()
            } catch (e: Throwable) {
                res.put("ok", false)
                res.put("error", e.message ?: "保存失败")
                res.toString()
            }
        }

        private fun appVersionName(): String = try {
            packageManager.getPackageInfo(packageName, 0).versionName ?: "3.0.3"
        } catch (_: Throwable) {
            "3.0.3"
        }

        @JavascriptInterface
        fun getAppVersion(): String {
            if (!isTrustedPage) return ""
            return appVersionName()
        }

        @JavascriptInterface
        fun checkUpdate(callbackName: String) {
            if (!isTrustedPage || !isValidCallback(callbackName)) return
            netExecutor.execute {
                val res = JSONObject()
                try {
                    fun httpGet(urlStr: String): Pair<Int, String> {
                        val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                            requestMethod = "GET"
                            connectTimeout = 8000
                            readTimeout = 8000
                            setRequestProperty("Accept", "application/vnd.github+json")
                            setRequestProperty("User-Agent", "HyperServo/${appVersionName()}")
                        }
                        val code = conn.responseCode
                        val stream = if (code in 200..299) conn.inputStream else conn.errorStream
                        val body = stream?.bufferedReader()?.use { it.readText() }.orEmpty()
                        conn.disconnect()
                        return Pair(code, body)
                    }
                    var (code, body) = httpGet("https://api.github.com/repos/leaves-body/HyperServo/releases/latest")
                    var relObj: JSONObject? = null
                    if (code in 200..299 && body.trim().startsWith("{")) {
                        relObj = JSONObject(body)
                    } else {
                        val (c2, b2) = httpGet("https://api.github.com/repos/leaves-body/HyperServo/releases?per_page=3")
                        if (c2 in 200..299 && b2.trim().startsWith("[")) {
                            val list = JSONArray(b2)
                            if (list.length() > 0) relObj = list.getJSONObject(0)
                        }
                    }
                    if (relObj != null) {
                        res.put("ok", true)
                        res.put("tag", relObj.optString("tag_name", ""))
                        res.put("name", relObj.optString("name", ""))
                        res.put("body", relObj.optString("body", ""))
                        res.put("url", relObj.optString("html_url", "https://github.com/leaves-body/HyperServo/releases"))
                        res.put("published", relObj.optString("published_at", ""))
                        val assets = relObj.optJSONArray("assets")
                        val outAssets = JSONArray()
                        if (assets != null) {
                            for (i in 0 until assets.length()) {
                                val a = assets.optJSONObject(i) ?: continue
                                val ao = JSONObject()
                                ao.put("name", a.optString("name", ""))
                                ao.put("url", a.optString("browser_download_url", ""))
                                outAssets.put(ao)
                            }
                        }
                        res.put("assets", outAssets)
                    } else {
                        res.put("ok", false)
                        res.put("error", "GitHub 暂无可读取的 Release（HTTP $code）")
                    }
                } catch (e: Throwable) {
                    res.put("ok", false)
                    res.put("error", e.message ?: "网络连接失败，请检查代理或网络")
                }
                val js = "if(window['$callbackName'])window['$callbackName'](${JSONObject.quote(res.toString())});"
                webView?.post { webView?.evaluateJavascript(js, null) }
            }
        }
    }
}
