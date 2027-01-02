package com.hyperservo.app

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Outline
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.RenderEffect
import android.graphics.RenderNode
import android.graphics.RuntimeShader
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Build
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.ViewOutlineProvider
import android.view.ViewTreeObserver
import android.view.animation.DecelerateInterpolator
import android.view.animation.OvershootInterpolator
import android.widget.FrameLayout
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Native Floating Liquid Glass Bottom Dock for HyperServo.
 * - API 33+ (Android 13–17 / HyperOS): Real GPU SDF refraction + subtle RGB dispersion via AGSL RuntimeShader + RenderNode.
 * - API 31–32 (Android 12): Hardware RenderEffect frosted blur.
 * - API 26–30: Clean translucent capsule fallback.
 *
 * Compact proportions (max 298dp x 55dp), dark mode omits bright white perimeter rings.
 */
class LiquidGlassDockView(
    context: Context,
    private val backdropSource: View,
    private val onTabSelected: (String) -> Unit
) : View(context) {

    private val density = resources.displayMetrics.density.coerceAtLeast(1f)
    private fun dp(v: Float): Float = v * density

    private val tabKeys = arrayOf("home", "debug", "logs", "settings")
    private var tabLabels = arrayOf("主页", "调试", "日志", "设置")

    private var activeIndex = 0
    private var hoverIndex = 0
    private var lensPos = 0f
    private var isDragging = false
    private var downX = 0f
    private var movedBeyondSlop = false
    private var darkTheme = true
    private var dockShown = true
    private var bottomInsetPx = 0

    private var lensAnimator: ValueAnimator? = null

    // Geometry
    private val capsuleRect = RectF()
    private val lensRect = RectF()
    private val capsulePath = Path()
    private val iconPath = Path()

    // Paints
    private val fallbackBgPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val coatPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val rimPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private val lensFillPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val lensRimPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private val iconStrokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val labelPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER
        typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
    }

    // Hardware RenderNode backdrop capture (API 29+)
    private var backdropNode: RenderNode? = null
    private var agslShader: RuntimeShader? = null
    private var isCapturing = false
    private var backdropDirty = true
    private var lastCaptureMs = 0L
    private var lastWidth = 0
    private var lastHeight = 0

    private val preDrawListener = ViewTreeObserver.OnPreDrawListener {
        if (dockShown && visibility == VISIBLE && alpha > 0.02f && width > 0 && height > 0) {
            val now = android.os.SystemClock.uptimeMillis()
            if (backdropDirty || now - lastCaptureMs >= 16L) {
                backdropDirty = true
                invalidate()
            }
        }
        true
    }

    init {
        isClickable = true
        isFocusable = true
        elevation = dp(12f)
        outlineProvider = object : ViewOutlineProvider() {
            override fun getOutline(view: View, outline: Outline) {
                val r = view.height / 2f
                outline.setRoundRect(0, 0, view.width, view.height, r)
            }
        }
        clipToOutline = false

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            backdropNode = RenderNode("hs_liquid_glass_dock")
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            try {
                agslShader = RuntimeShader(AGSL_LIQUID_GLASS)
            } catch (_: Throwable) {
                agslShader = null
            }
        }

        iconStrokePaint.strokeWidth = dp(1.85f)
        labelPaint.textSize = dp(10f) // fixed dp so system font scale cannot break dock layout
        updateThemePaints()
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        try {
            backdropSource.viewTreeObserver.addOnPreDrawListener(preDrawListener)
            backdropSource.setOnScrollChangeListener { _, _, _, _, _ ->
                backdropDirty = true
                invalidate()
            }
        } catch (_: Throwable) {}
    }

    override fun onDetachedFromWindow() {
        try {
            backdropSource.viewTreeObserver.removeOnPreDrawListener(preDrawListener)
        } catch (_: Throwable) {}
        lensAnimator?.cancel()
        super.onDetachedFromWindow()
    }

    fun setBottomInsetPx(botPx: Int) {
        if (bottomInsetPx == botPx) return
        bottomInsetPx = max(0, botPx)
        val lp = layoutParams as? FrameLayout.LayoutParams ?: return
        lp.bottomMargin = dp(16f).roundToInt() + bottomInsetPx
        layoutParams = lp
        backdropDirty = true
    }

    fun setDarkTheme(dark: Boolean) {
        if (darkTheme == dark) return
        darkTheme = dark
        updateThemePaints()
        updateBackdropRenderEffect(width, height)
        backdropDirty = true
        invalidate()
    }

    fun setTabLabels(l0: String, l1: String, l2: String, l3: String) {
        tabLabels = arrayOf(
            l0.ifBlank { "主页" },
            l1.ifBlank { "调试" },
            l2.ifBlank { "日志" },
            l3.ifBlank { "设置" }
        )
        invalidate()
    }

    fun setActiveTabByKey(pg: String, animate: Boolean = true) {
        val idx = tabKeys.indexOf(pg).takeIf { it >= 0 } ?: return
        setActiveTab(idx, animate)
    }

    fun setActiveTab(idx: Int, animate: Boolean = true) {
        val clamped = idx.coerceIn(0, 3)
        activeIndex = clamped
        hoverIndex = clamped
        if (!animate) {
            lensAnimator?.cancel()
            lensPos = clamped.toFloat()
            invalidate()
            return
        }
        animateLensTo(clamped.toFloat())
    }

    fun setDockVisible(show: Boolean) {
        if (dockShown == show) return
        dockShown = show
        animate().cancel()
        if (show) {
            visibility = VISIBLE
            backdropDirty = true
            animate()
                .alpha(1f)
                .translationY(0f)
                .setDuration(200L)
                .setInterpolator(DecelerateInterpolator())
                .start()
        } else {
            animate()
                .alpha(0f)
                .translationY(dp(24f))
                .setDuration(150L)
                .setInterpolator(DecelerateInterpolator())
                .withEndAction {
                    if (!dockShown) visibility = GONE
                }
                .start()
        }
    }

    private fun animateLensTo(target: Float) {
        lensAnimator?.cancel()
        val start = lensPos
        lensAnimator = ValueAnimator.ofFloat(start, target).apply {
            duration = 320L
            interpolator = OvershootInterpolator(0.95f)
            addUpdateListener {
                lensPos = it.animatedValue as Float
                invalidate()
            }
            start()
        }
    }

    private fun triggerBulge() {
        animate().cancel()
        animate()
            .scaleX(1.028f)
            .scaleY(0.972f)
            .setDuration(110L)
            .withEndAction {
                animate()
                    .scaleX(1f)
                    .scaleY(1f)
                    .setDuration(190L)
                    .setInterpolator(OvershootInterpolator(1.2f))
                    .start()
            }
            .start()
    }

    private fun updateThemePaints() {
        if (darkTheme) {
            fallbackBgPaint.color = Color.argb(214, 18, 22, 30)
            lensFillPaint.color = Color.argb(98, 0, 0, 0)
            lensRimPaint.color = Color.argb(22, 255, 255, 255)
            lensRimPaint.strokeWidth = dp(0.8f)
            rimPaint.strokeWidth = dp(0.85f)
            labelPaint.setShadowLayer(dp(3f), 0f, dp(1f), Color.argb(95, 0, 0, 0))
        } else {
            fallbackBgPaint.color = Color.argb(224, 248, 250, 253)
            lensFillPaint.color = Color.argb(176, 255, 255, 255)
            lensRimPaint.color = Color.argb(235, 255, 255, 255)
            lensRimPaint.strokeWidth = dp(1f)
            rimPaint.strokeWidth = dp(1.1f)
            labelPaint.setShadowLayer(dp(2f), 0f, dp(0.8f), Color.argb(110, 255, 255, 255))
        }
        rebuildGradients(width, height)
    }

    private fun rebuildGradients(w: Int, h: Int) {
        if (w <= 0 || h <= 0) return
        val hf = h.toFloat()
        if (darkTheme) {
            // Dark mode: subtle smoky glass gradient with NO white perimeter ring
            coatPaint.shader = LinearGradient(
                0f, 0f, 0f, hf,
                intArrayOf(
                    Color.argb(14, 255, 255, 255),
                    Color.argb(28, 20, 25, 36),
                    Color.argb(66, 8, 11, 18)
                ),
                floatArrayOf(0f, 0.45f, 1f),
                Shader.TileMode.CLAMP
            )
            rimPaint.shader = LinearGradient(
                0f, 0f, 0f, hf,
                intArrayOf(
                    Color.argb(32, 255, 255, 255),
                    Color.argb(8, 255, 255, 255),
                    Color.argb(0, 255, 255, 255),
                    Color.argb(12, 255, 255, 255)
                ),
                floatArrayOf(0f, 0.35f, 0.72f, 1f),
                Shader.TileMode.CLAMP
            )
        } else {
            coatPaint.shader = LinearGradient(
                0f, 0f, 0f, hf,
                intArrayOf(
                    Color.argb(112, 255, 255, 255),
                    Color.argb(46, 255, 255, 255),
                    Color.argb(78, 240, 245, 255)
                ),
                floatArrayOf(0f, 0.5f, 1f),
                Shader.TileMode.CLAMP
            )
            rimPaint.shader = LinearGradient(
                0f, 0f, w.toFloat() * 0.4f, hf,
                intArrayOf(
                    Color.argb(235, 255, 255, 255),
                    Color.argb(96, 255, 255, 255),
                    Color.argb(22, 15, 23, 42)
                ),
                floatArrayOf(0f, 0.45f, 1f),
                Shader.TileMode.CLAMP
            )
        }
    }

    private fun updateBackdropRenderEffect(w: Int, h: Int) {
        if (w <= 0 || h <= 0) return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        val node = backdropNode ?: return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && agslShader != null) {
                val shader = agslShader!!
                shader.setFloatUniform("resolution", w.toFloat(), h.toFloat())
                shader.setFloatUniform("radius", h / 2f)
                shader.setFloatUniform("bezel", dp(21f))
                shader.setFloatUniform("refractPx", dp(24f))
                shader.setFloatUniform("isDark", if (darkTheme) 1f else 0f)
                val blur = RenderEffect.createBlurEffect(dp(2.3f), dp(2.3f), Shader.TileMode.CLAMP)
                val refract = RenderEffect.createRuntimeShaderEffect(shader, "content")
                node.setRenderEffect(RenderEffect.createChainEffect(refract, blur))
            } else {
                node.setRenderEffect(RenderEffect.createBlurEffect(dp(14f), dp(14f), Shader.TileMode.CLAMP))
            }
        } catch (_: Throwable) {
            try {
                node.setRenderEffect(RenderEffect.createBlurEffect(dp(12f), dp(12f), Shader.TileMode.CLAMP))
            } catch (_: Throwable) {}
        }
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val availW = MeasureSpec.getSize(widthMeasureSpec)
        val sideMargin = dp(56f).roundToInt() // 28dp each side
        val maxW = dp(298f).roundToInt()
        val desiredW = min(max(dp(240f).roundToInt(), availW - sideMargin), maxW)
        val desiredH = dp(55f).roundToInt()
        setMeasuredDimension(desiredW, desiredH)
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        lastWidth = w
        lastHeight = h
        capsuleRect.set(0f, 0f, w.toFloat(), h.toFloat())
        capsulePath.reset()
        capsulePath.addRoundRect(capsuleRect, h / 2f, h / 2f, Path.Direction.CW)
        rebuildGradients(w, h)
        updateBackdropRenderEffect(w, h)
        backdropDirty = true
    }

    private fun captureBackdropIfNeeded(w: Int, h: Int): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false
        val node = backdropNode ?: return false
        if (isCapturing || w <= 0 || h <= 0) return node.hasDisplayList()
        val now = android.os.SystemClock.uptimeMillis()
        if (!backdropDirty && node.hasDisplayList() && now - lastCaptureMs < 16L) return true
        return try {
            isCapturing = true
            node.setPosition(0, 0, w, h)
            val rec = node.beginRecording(w, h)
            rec.translate(-left.toFloat() - translationX, -top.toFloat() - translationY)
            backdropSource.draw(rec)
            node.endRecording()
            backdropDirty = false
            lastCaptureMs = now
            true
        } catch (_: Throwable) {
            false
        } finally {
            isCapturing = false
        }
    }

    override fun onDraw(canvas: Canvas) {
        val w = width
        val h = height
        if (w <= 0 || h <= 0) return
        val r = h / 2f

        // 1. Live optical backdrop (AGSL refraction on API 33+, blur on API 31–32)
        val drewLiveGlass = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && canvas.isHardwareAccelerated) {
            val ok = captureBackdropIfNeeded(w, h)
            if (ok && backdropNode != null) {
                val save = canvas.save()
                canvas.clipPath(capsulePath)
                canvas.drawRenderNode(backdropNode!!)
                canvas.restoreToCount(save)
                true
            } else false
        } else false

        if (!drewLiveGlass) {
            canvas.drawRoundRect(capsuleRect, r, r, fallbackBgPaint)
        }

        // 2. Subtle glass tint coat
        canvas.drawRoundRect(capsuleRect, r, r, coatPaint)

        // 3. Active smoky translucent pill
        val pad = dp(4f)
        val innerW = (w - pad * 2f).coerceAtLeast(1f)
        val tabW = innerW / 4f
        val extraScale = if (isDragging) dp(1.5f) else 0f
        val lx = pad + lensPos * tabW - extraScale
        lensRect.set(
            lx.coerceIn(pad * 0.5f, w - pad * 0.5f - tabW),
            pad - extraScale * 0.4f,
            (lx + tabW + extraScale * 2f).coerceIn(pad * 0.5f + tabW, w - pad * 0.5f),
            h - pad + extraScale * 0.4f
        )
        val lr = lensRect.height() / 2f
        canvas.drawRoundRect(lensRect, lr, lr, lensFillPaint)
        canvas.drawRoundRect(lensRect, lr, lr, lensRimPaint)

        // 4. Icons + labels
        val activeColor = if (darkTheme) Color.parseColor("#4DA6FF") else Color.parseColor("#1D74F5")
        val inactiveColor = if (darkTheme) Color.argb(230, 255, 255, 255) else Color.argb(210, 15, 23, 42)
        val selectedIdx = if (isDragging) hoverIndex else activeIndex

        val iconSize = dp(19f)
        val iconTopY = dp(10.5f)
        val labelY = h - dp(9.5f)

        for (i in 0 until 4) {
            val cx = pad + tabW * (i + 0.5f)
            val color = if (i == selectedIdx) activeColor else inactiveColor
            iconStrokePaint.color = color
            labelPaint.color = color
            drawTabIcon(canvas, i, cx, iconTopY + iconSize / 2f, iconSize)
            canvas.drawText(tabLabels[i], cx, labelY, labelPaint)
        }

        // 5. Hairline specular edge (invisible white ring in dark mode; crisp white rim in light mode)
        val inset = rimPaint.strokeWidth / 2f
        canvas.drawRoundRect(inset, inset, w - inset, h - inset, r - inset, r - inset, rimPaint)
    }

    private fun drawTabIcon(canvas: Canvas, index: Int, cx: Float, cy: Float, size: Float) {
        val s = size / 24f
        val save = canvas.save()
        canvas.translate(cx - 12f * s, cy - 12f * s)
        canvas.scale(s, s)
        iconPath.reset()
        when (index) {
            0 -> {
                // Home
                iconPath.moveTo(3f, 10.5f)
                iconPath.lineTo(12f, 3f)
                iconPath.lineTo(21f, 10.5f)
                iconPath.moveTo(5.5f, 9.8f)
                iconPath.lineTo(5.5f, 19.8f)
                iconPath.quadTo(5.5f, 21f, 6.7f, 21f)
                iconPath.lineTo(17.3f, 21f)
                iconPath.quadTo(18.5f, 21f, 18.5f, 19.8f)
                iconPath.lineTo(18.5f, 9.8f)
                canvas.drawPath(iconPath, iconStrokePaint)
            }
            1 -> {
                // Debug sliders
                iconPath.moveTo(5f, 21f); iconPath.lineTo(5f, 14f)
                iconPath.moveTo(5f, 10f); iconPath.lineTo(5f, 3f)
                iconPath.moveTo(12f, 21f); iconPath.lineTo(12f, 12f)
                iconPath.moveTo(12f, 8f); iconPath.lineTo(12f, 3f)
                iconPath.moveTo(19f, 21f); iconPath.lineTo(19f, 16f)
                iconPath.moveTo(19f, 12f); iconPath.lineTo(19f, 3f)
                iconPath.moveTo(2.5f, 14f); iconPath.lineTo(7.5f, 14f)
                iconPath.moveTo(9.5f, 8f); iconPath.lineTo(14.5f, 8f)
                iconPath.moveTo(16.5f, 16f); iconPath.lineTo(21.5f, 16f)
                canvas.drawPath(iconPath, iconStrokePaint)
            }
            2 -> {
                // Logs document
                iconPath.moveTo(14f, 2.5f)
                iconPath.lineTo(6.5f, 2.5f)
                iconPath.quadTo(5f, 2.5f, 5f, 4f)
                iconPath.lineTo(5f, 20f)
                iconPath.quadTo(5f, 21.5f, 6.5f, 21.5f)
                iconPath.lineTo(17.5f, 21.5f)
                iconPath.quadTo(19f, 21.5f, 19f, 20f)
                iconPath.lineTo(19f, 7.5f)
                iconPath.close()
                iconPath.moveTo(14f, 2.5f); iconPath.lineTo(14f, 7.5f); iconPath.lineTo(19f, 7.5f)
                iconPath.moveTo(8.5f, 13f); iconPath.lineTo(15.5f, 13f)
                iconPath.moveTo(8.5f, 17f); iconPath.lineTo(13.5f, 17f)
                canvas.drawPath(iconPath, iconStrokePaint)
            }
            3 -> {
                // Settings gear (clean outer ring + 6 spokes + center)
                canvas.drawCircle(12f, 12f, 3.2f, iconStrokePaint)
                canvas.drawCircle(12f, 12f, 7.4f, iconStrokePaint)
                for (deg in 0 until 360 step 60) {
                    val rad = Math.toRadians(deg.toDouble())
                    val cosA = Math.cos(rad).toFloat()
                    val sinA = Math.sin(rad).toFloat()
                    iconPath.moveTo(12f + cosA * 7.4f, 12f + sinA * 7.4f)
                    iconPath.lineTo(12f + cosA * 10.1f, 12f + sinA * 10.1f)
                }
                canvas.drawPath(iconPath, iconStrokePaint)
            }
        }
        canvas.restoreToCount(save)
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (!dockShown || visibility != VISIBLE) return false
        val pad = dp(4f)
        val innerW = (width - pad * 2f).coerceAtLeast(1f)
        val tabW = innerW / 4f
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                parent?.requestDisallowInterceptTouchEvent(true)
                downX = event.x
                movedBeyondSlop = false
                isDragging = false
                return true
            }
            MotionEvent.ACTION_MOVE -> {
                if (abs(event.x - downX) > dp(6f)) {
                    movedBeyondSlop = true
                    isDragging = true
                    lensAnimator?.cancel()
                }
                if (isDragging) {
                    val rel = ((event.x - pad - tabW * 0.5f) / tabW).coerceIn(0f, 3f)
                    lensPos = rel
                    val newHover = rel.roundToInt().coerceIn(0, 3)
                    if (newHover != hoverIndex) {
                        hoverIndex = newHover
                        performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                    }
                    invalidate()
                }
                return true
            }
            MotionEvent.ACTION_UP -> {
                val target = if (isDragging) {
                    lensPos.roundToInt().coerceIn(0, 3)
                } else {
                    ((event.x - pad) / tabW).toInt().coerceIn(0, 3)
                }
                val changed = target != activeIndex
                isDragging = false
                setActiveTab(target, true)
                triggerBulge()
                if (changed) {
                    performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                    onTabSelected(tabKeys[target])
                }
                return true
            }
            MotionEvent.ACTION_CANCEL -> {
                isDragging = false
                setActiveTab(activeIndex, true)
                return true
            }
        }
        return super.onTouchEvent(event)
    }

    companion object {
        private const val AGSL_LIQUID_GLASS = """
            uniform shader content;
            uniform float2 resolution;
            uniform float radius;
            uniform float bezel;
            uniform float refractPx;
            uniform float isDark;

            float sdRoundRect(float2 p, float2 b, float r) {
                float2 q = abs(p) - b;
                return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
            }

            half4 main(float2 fragCoord) {
                float2 halfSize = resolution * 0.5;
                float2 p = fragCoord - halfSize;
                float2 innerBox = max(halfSize - float2(radius), float2(0.0));
                float sdf = sdRoundRect(p, innerBox, radius);

                float2 q = abs(p) - innerBox;
                float2 o = max(q, 0.0);
                float sx = p.x >= 0.0 ? 1.0 : -1.0;
                float sy = p.y >= 0.0 ? 1.0 : -1.0;
                float2 n = float2(0.0, 0.0);
                float oLen = length(o);
                if (oLen > 0.001) {
                    n = float2(sx * (o.x / oLen), sy * (o.y / oLen));
                } else if (q.x > q.y) {
                    n = float2(sx, 0.0);
                } else {
                    n = float2(0.0, sy);
                }

                float distIn = max(-sdf, 0.0);
                float rimT = clamp(distIn / max(bezel, 1.0), 0.0, 1.0);
                float rimBend = pow(1.0 - rimT, 1.85);

                float2 offset = -n * (rimBend * refractPx);
                offset -= (p / max(halfSize, float2(1.0))) * (refractPx * 0.05);

                float2 minC = float2(0.5);
                float2 maxC = max(resolution - float2(0.5), minC);

                half4 cR = content.eval(clamp(fragCoord + offset * 1.08, minC, maxC));
                half4 cG = content.eval(clamp(fragCoord + offset, minC, maxC));
                half4 cB = content.eval(clamp(fragCoord + offset * 0.92, minC, maxC));
                half3 rgb = half3(cR.r, cG.g, cB.b);

                half luma = dot(rgb, half3(0.299, 0.587, 0.114));
                rgb = clamp(mix(half3(luma), rgb, half(1.20)), half3(0.0), half3(1.0));

                if (isDark > 0.5) {
                    rgb = mix(rgb, half3(0.05, 0.062, 0.088), half(0.22));
                } else {
                    rgb = mix(rgb, half3(1.0, 1.0, 1.0), half(0.30));
                }
                return half4(rgb, half(1.0));
            }
        """
    }
}
