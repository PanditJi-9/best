package app.best.best_app.neural

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.util.Locale
import kotlin.math.min

/**
 * 100% offline, zero-API-key local GGUF LLM host powered by llama.cpp (arm64-v8a).
 *
 * Uses `dev.ffmpegkit-maintained:llama-android:0.1.1` (MIT, ~2 MB AAR, no cloud,
 * no per-user quota). Non-arm64 ABIs gracefully report `supported = false`.
 */
class LocalLlmHost(private val context: Context) : MethodChannel.MethodCallHandler {

    companion object {
        private const val CHANNEL = "app.best/local_llm"
        private const val MODELS_DIR_NAME = "neural_models"
        private const val MIN_AVAILABLE_RAM_MB = 1100L
        private const val IDLE_UNLOAD_DELAY_MS = 180_000L
        private const val LOW_BATTERY_PREFETCH_PCT = 15
        private const val DEFAULT_CONTEXT_SIZE = 1024
        private const val MAX_CONTEXT_SIZE = 4096
        private const val MAX_BATCH_REGIONS = 8
        private val SAFE_NAME_REGEX = Regex("^[a-zA-Z0-9._-]+$")
        private val THINK_BLOCK_REGEX = Regex("<think>[\\s\\S]*?</think>", RegexOption.IGNORE_CASE)
        private val NUMBERED_LINE_REGEX = Regex("^\\s*(?:\\[?(\\d{1,3})\\]?[.):\\-]\\s*)(.+)$")
        private val FENCE_REGEX = Regex("^```[a-zA-Z]*\\s*|\\s*```$")
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val mutex = Mutex()
    private val idleUnloadRunnable = Runnable {
        unload()
    }

    private fun scheduleIdleUnload() {
        mainHandler.removeCallbacks(idleUnloadRunnable)
        mainHandler.postDelayed(idleUnloadRunnable, IDLE_UNLOAD_DELAY_MS)
    }

    private fun cancelIdleUnload() {
        mainHandler.removeCallbacks(idleUnloadRunnable)
    }

    private val modelsDir: File by lazy {
        File(context.filesDir, MODELS_DIR_NAME).apply {
            if (!exists()) mkdirs()
        }
    }

    private var loadedModel: BestLlamaModel? = null
    private var loadedModelId: String = ""
    private var loadedModelPath: String = ""
    private var loadedContextSize: Int = DEFAULT_CONTEXT_SIZE
    private var loadedThreads: Int = recommendedThreads()
    private val phraseCache = object : LinkedHashMap<String, String>(64, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, String>?): Boolean =
            size > 256
    }

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    fun unload() {
        cancelIdleUnload()
        loadedModel?.let { BestLlamaNative.abort(it) }
        scope.launch(Dispatchers.Default) {
            mutex.withLock {
                releaseLocked()
            }
        }
    }

    private fun releaseLocked() {
        val model = loadedModel ?: return
        loadedModel = null
        loadedModelId = ""
        loadedModelPath = ""
        try {
            BestLlamaNative.releaseModel(model)
        } catch (_: Throwable) {
        }
    }

    private fun isArm64(): Boolean =
        Build.SUPPORTED_ABIS.any { it.equals("arm64-v8a", ignoreCase = true) } && BestLlamaNative.isAvailable

    private fun recommendedThreads(): Int {
        val cores = Runtime.getRuntime().availableProcessors().coerceAtLeast(2)
        // Leave 1-2 cores free for UI rendering / scrolling during background translation.
        return when {
            cores >= 8 -> 6
            cores >= 6 -> 4
            cores >= 4 -> 3
            else -> 2
        }
    }

    private fun thermalAwareThreads(): Int {
        val base = recommendedThreads()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return base
        val status = try {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
            pm?.currentThermalStatus ?: PowerManager.THERMAL_STATUS_NONE
        } catch (_: Throwable) {
            PowerManager.THERMAL_STATUS_NONE
        }
        return when {
            status >= PowerManager.THERMAL_STATUS_SEVERE -> 2
            status >= PowerManager.THERMAL_STATUS_MODERATE -> min(4, base)
            else -> base
        }
    }

    private fun memorySnapshot(): Pair<Long, Long> {
        return try {
            val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
            val info = ActivityManager.MemoryInfo()
            am?.getMemoryInfo(info)
            val availMb = info.availMem / (1024L * 1024L)
            val totalMb = info.totalMem / (1024L * 1024L)
            availMb to totalMb
        } catch (_: Throwable) {
            0L to 0L
        }
    }

    private fun resolveModelFile(modelId: String, filename: String): File {
        require(SAFE_NAME_REGEX.matches(modelId) && !modelId.contains("..")) {
            "Invalid modelId"
        }
        require(SAFE_NAME_REGEX.matches(filename) && !filename.contains("..")) {
            "Invalid filename"
        }
        val base = modelsDir.canonicalFile
        val target = File(File(base, modelId), filename).canonicalFile
        val basePath = base.path.let { if (it.endsWith(File.separator)) it else "$it${File.separator}" }
        require(target.path.startsWith(basePath)) {
            "Model path escapes neural_models directory"
        }
        return target
    }

    private fun readThermalStatus(): Int {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return 0
        return try {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
            pm?.currentThermalStatus ?: 0
        } catch (_: Throwable) {
            0
        }
    }

    private fun readBatterySnapshot(): Pair<Int, Boolean> {
        return try {
            val intent = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
            val level = intent?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
            val scale = intent?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
            val status = intent?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
            val pct = if (level >= 0 && scale > 0) ((level * 100) / scale).coerceIn(0, 100) else -1
            val charging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
                status == BatteryManager.BATTERY_STATUS_FULL
            pct to charging
        } catch (_: Throwable) {
            -1 to false
        }
    }

    private fun isPowerSaveMode(): Boolean {
        return try {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
            pm?.isPowerSaveMode == true
        } catch (_: Throwable) {
            false
        }
    }

    private fun safeSystemInfo(): String {
        if (!isArm64()) return "unsupported-abi"
        return try {
            "llama.cpp v1.2.0 (ARMv8.2-A+dotprod+i8mm+fp16+KleidiAI, Q8_0 KV)"
        } catch (t: Throwable) {
            "unavailable: ${t.message ?: t::class.java.simpleName}"
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isSupported" -> {
                val (availMb, totalMb) = memorySnapshot()
                result.success(isArm64() && (totalMb == 0L || totalMb >= 3072L))
            }

            "runtimeInfo" -> {
                scope.launch {
                    val payload = withContext(Dispatchers.IO) {
                        val (availMb, totalMb) = memorySnapshot()
                        val thermal = readThermalStatus()
                        val (batteryPct, charging) = readBatterySnapshot()
                        val powerSave = isPowerSaveMode()
                        // Disable N+1 background prefetch when device is warm (MODERATE+),
                        // in power-save mode, or below 15% battery on discharge.
                        val thermalThrottled = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                            thermal >= PowerManager.THERMAL_STATUS_MODERATE
                        val lowBattery = !charging && batteryPct in 0 until LOW_BATTERY_PREFETCH_PCT
                        val canPrefetch = isArm64() && !thermalThrottled && !powerSave && !lowBattery
                        mapOf(
                            "supported" to isArm64(),
                            "loaded" to (loadedModel?.isLoaded == true),
                            "modelId" to loadedModelId,
                            "modelPath" to loadedModelPath,
                            "contextSize" to loadedContextSize,
                            "threads" to loadedThreads,
                            "availRamMb" to availMb,
                            "totalRamMb" to totalMb,
                            "minRamMb" to MIN_AVAILABLE_RAM_MB,
                            "thermalStatus" to thermal,
                            "thermalThrottled" to thermalThrottled,
                            "batteryPct" to batteryPct,
                            "charging" to charging,
                            "powerSave" to powerSave,
                            "canPrefetch" to canPrefetch,
                            "systemInfo" to safeSystemInfo(),
                        )
                    }
                    result.success(payload)
                }
            }

            "loadModel" -> {
                if (!isArm64()) {
                    result.error("UNSUPPORTED_ABI", "Local llama.cpp requires arm64-v8a", null)
                    return
                }
                val modelId = call.argument<String>("modelId")?.trim().orEmpty()
                val filename = call.argument<String>("filename")?.trim().orEmpty()
                val reqContext = (call.argument<Number>("contextSize")?.toInt() ?: DEFAULT_CONTEXT_SIZE)
                    .coerceIn(512, MAX_CONTEXT_SIZE)
                val reqThreads = (call.argument<Number>("threads")?.toInt() ?: recommendedThreads())
                    .coerceIn(1, 8)
                if (modelId.isEmpty() || filename.isEmpty()) {
                    result.error("INVALID_ARGS", "modelId and filename are required", null)
                    return
                }
                scope.launch {
                    try {
                        val payload = withContext(Dispatchers.Default) {
                            mutex.withLock {
                                ensureLoadedLocked(modelId, filename, reqContext, reqThreads)
                            }
                        }
                        result.success(payload)
                    } catch (e: LowMemoryException) {
                        result.error("LOW_MEMORY", e.message, null)
                    } catch (e: IllegalArgumentException) {
                        result.error("INVALID_ARGS", e.message, null)
                    } catch (e: Throwable) {
                        result.error("LOAD_FAILED", e.message ?: "Failed to load GGUF model", null)
                    }
                }
            }

            "unload" -> {
                scope.launch {
                    withContext(Dispatchers.Default) {
                        mutex.withLock { releaseLocked() }
                    }
                    result.success(true)
                }
            }

            "translateBatch" -> {
                if (!isArm64()) {
                    result.error("UNSUPPORTED_ABI", "Local llama.cpp requires arm64-v8a", null)
                    return
                }
                val modelId = call.argument<String>("modelId")?.trim().orEmpty()
                val filename = call.argument<String>("filename")?.trim().orEmpty()
                val sourceLang = call.argument<String>("sourceLang")?.trim().orEmpty().ifEmpty { "auto" }
                val targetLang = call.argument<String>("targetLang")?.trim().orEmpty().ifEmpty { "ar" }
                val style = call.argument<String>("style")?.trim().orEmpty().ifEmpty { "simplified_arabic" }
                val storyContext = call.argument<String>("storyContext")?.trim().orEmpty()
                @Suppress("UNCHECKED_CAST")
                val glossaryRaw = call.argument<Map<*, *>>("glossary")
                val glossary = LinkedHashMap<String, String>()
                glossaryRaw?.forEach { (k, v) ->
                    val key = k?.toString()?.trim().orEmpty()
                    val value = v?.toString()?.trim().orEmpty()
                    if (key.isNotEmpty() && value.isNotEmpty()) {
                        glossary[key] = value
                    }
                }
                val regionsRaw = call.argument<List<*>>("regions").orEmpty()
                val regions = ArrayList<Pair<String, String>>(regionsRaw.size)
                for (item in regionsRaw) {
                    val map = item as? Map<*, *> ?: continue
                    val id = map["region_id"]?.toString()?.trim().orEmpty()
                    val text = map["text"]?.toString()?.trim().orEmpty()
                    if (id.isNotEmpty() && text.isNotEmpty()) {
                        regions.add(id to text)
                    }
                }
                if (modelId.isEmpty() || filename.isEmpty()) {
                    result.error("INVALID_ARGS", "modelId and filename are required", null)
                    return
                }
                if (regions.isEmpty()) {
                    result.success(
                        mapOf(
                            "translations" to emptyMap<String, String>(),
                            "modelId" to modelId,
                            "timeMs" to 0L,
                            "tokensGenerated" to 0,
                            "tokensPerSecond" to 0.0,
                        ),
                    )
                    return
                }
                scope.launch {
                    try {
                        val payload = withContext(Dispatchers.Default) {
                            mutex.withLock {
                                translateBatchLocked(
                                    modelId = modelId,
                                    filename = filename,
                                    regions = regions,
                                    sourceLang = sourceLang,
                                    targetLang = targetLang,
                                    glossary = glossary,
                                    storyContext = storyContext,
                                    style = style,
                                )
                            }
                        }
                        result.success(payload)
                    } catch (e: LowMemoryException) {
                        result.error("LOW_MEMORY", e.message, null)
                    } catch (e: Throwable) {
                        result.error("TRANSLATE_FAILED", e.message ?: "Local translation failed", null)
                    }
                }
            }

            else -> result.notImplemented()
        }
    }

    private suspend fun ensureLoadedLocked(
        modelId: String,
        filename: String,
        contextSize: Int,
        threads: Int,
    ): Map<String, Any> {
        val file = resolveModelFile(modelId, filename)
        if (!file.exists() || !file.isFile) {
            throw IllegalStateException("GGUF model not installed: $modelId/$filename")
        }
        val current = loadedModel
        if (current != null && current.isLoaded && loadedModelId == modelId && loadedModelPath == file.absolutePath) {
            return mapOf(
                "loaded" to true,
                "modelId" to loadedModelId,
                "contextSize" to loadedContextSize,
                "threads" to loadedThreads,
                "reused" to true,
            )
        }
        releaseLocked()

        val (availMb, _) = memorySnapshot()
        if (availMb in 1 until MIN_AVAILABLE_RAM_MB) {
            throw LowMemoryException(
                "Insufficient free RAM (${availMb} MB free, need >= ${MIN_AVAILABLE_RAM_MB} MB).",
            )
        }

        val isHyMt = isHyMtModel(modelId)
        val isIndexTranslate = isIndexTranslateModel(modelId)
        val config = if (isHyMt) {
            // Tencent Hy-MT2 / Hy-MT3 sampling parameters.
            BestLlamaConfig(
                contextSize = contextSize,
                threads = threads,
                gpuLayers = 0,
                temperature = 0.3f,
                topP = 0.6f,
                topK = 20,
                seed = 42,
            )
        } else if (isIndexTranslate) {
            // Index-Translate-2B: greedy deterministic output for strict JSON + glossary adherence.
            BestLlamaConfig(
                contextSize = contextSize,
                threads = threads,
                gpuLayers = 0,
                temperature = 0.0f,
                topP = 1.0f,
                topK = 1,
                seed = 42,
            )
        } else {
            // Deterministic comic-dialogue translation for Qwen3 / Qwen3.5.
            BestLlamaConfig(
                contextSize = contextSize,
                threads = threads,
                gpuLayers = 0,
                temperature = 0.15f,
                topP = 0.85f,
                topK = 20,
                seed = 42,
            )
        }

        val loadStart = System.currentTimeMillis()
        Log.i("BestLocalLlm", "Loading $modelId (${file.name}, ${file.length() / 1024 / 1024} MB, ctx=$contextSize, threads=$threads)")
        val model = try {
            BestLlamaNative.loadModel(file.absolutePath, config)
        } catch (t: Throwable) {
            Log.e("BestLocalLlm", "Load failed for $modelId: ${t.message}", t)
            throw t
        }
        Log.i("BestLocalLlm", "Loaded $modelId in ${System.currentTimeMillis() - loadStart} ms")
        loadedModel = model
        loadedModelId = modelId
        loadedModelPath = file.absolutePath
        loadedContextSize = contextSize
        loadedThreads = threads
        scheduleIdleUnload()
        return mapOf(
            "loaded" to true,
            "modelId" to modelId,
            "contextSize" to contextSize,
            "threads" to threads,
            "reused" to false,
        )
    }

    private fun isHyMtModel(modelId: String): Boolean =
        modelId.lowercase(Locale.US).contains("hy-mt")

    private fun isIndexTranslateModel(modelId: String): Boolean =
        modelId.lowercase(Locale.US).contains("index-translate")

    private fun languageDisplayName(code: String): String = when (code.lowercase(Locale.US)) {
        "ar" -> "Arabic"
        "ja" -> "Japanese"
        "ko" -> "Korean"
        "zh", "zh-hans", "zh-cn" -> "Simplified Chinese"
        "zh-hant", "zh-tw" -> "Traditional Chinese"
        "en" -> "English"
        else -> code.ifEmpty { "Arabic" }
    }

    private fun cleanGeneratedText(raw: String): String {
        var text = raw.replace(THINK_BLOCK_REGEX, "").trim()
        text = text.replace(FENCE_REGEX, "").trim()
        // Drop stray trailing chat stop markers emitted by some GGUF templates.
        for (marker in listOf("<|im_end|>", "<|eot_id|>", "<|end|>", "</s>")) {
            val idx = text.indexOf(marker)
            if (idx >= 0) text = text.substring(0, idx).trim()
        }
        return text
    }

    private suspend fun translateBatchLocked(
        modelId: String,
        filename: String,
        regions: List<Pair<String, String>>,
        sourceLang: String,
        targetLang: String,
        glossary: Map<String, String>,
        storyContext: String,
        style: String,
    ): Map<String, Any> {
        val startMs = System.currentTimeMillis()
        val activeThreads = thermalAwareThreads()
        ensureLoadedLocked(modelId, filename, DEFAULT_CONTEXT_SIZE, activeThreads)
        val model = loadedModel ?: throw IllegalStateException("Model failed to remain loaded")
        if (loadedThreads != activeThreads) {
            BestLlamaNative.setThreads(model, activeThreads)
            loadedThreads = activeThreads
        }

        val hyMt = isHyMtModel(modelId)
        val targetName = languageDisplayName(targetLang)
        val out = LinkedHashMap<String, String>(regions.size)
        val uncached = ArrayList<Pair<String, String>>(regions.size)
        for ((id, src) in regions) {
            val key = "$modelId|$sourceLang|$targetLang|${src.trim()}"
            val hit = phraseCache[key]
            if (hit != null && hit.isNotEmpty()) {
                out[id] = hit
            } else {
                uncached.add(id to src)
            }
        }
        var totalTokens = 0
        var lastTps = 0.0

        val chunks = uncached.chunked(if (hyMt) 6 else MAX_BATCH_REGIONS)
        for (chunk in chunks) {
            if (chunk.size == 1) {
                val (id, src) = chunk[0]
                val (translated, tokens, tps) = translateSingleLocked(
                    model = model,
                    hyMt = hyMt,
                    text = src,
                    sourceLang = sourceLang,
                    targetName = targetName,
                    glossary = glossary,
                    storyContext = storyContext,
                    style = style,
                )
                if (translated.isNotEmpty()) out[id] = translated
                totalTokens += tokens
                lastTps = tps
                continue
            }

            val (systemPrompt, userPrompt) = buildBatchPrompt(
                hyMt = hyMt,
                chunk = chunk,
                sourceLang = sourceLang,
                targetName = targetName,
                glossary = glossary,
                storyContext = storyContext,
                style = style,
            )
            val maxTokens = min(384, 32 + chunk.sumOf { ((it.second.length * 3) / 2).coerceIn(16, 80) })
            val res = BestLlamaNative.complete(
                model = model,
                prompt = userPrompt,
                systemPrompt = systemPrompt,
                maxTokens = maxTokens,
            )
            totalTokens += res.tokensGenerated
            lastTps = res.tokensPerSecond.toDouble()

            val parsed = parseBatchOutput(cleanGeneratedText(res.text), chunk)
            var singleRetries = 0
            for ((id, src) in chunk) {
                val candidate = parsed[id]?.trim().orEmpty()
                if (candidate.isNotEmpty()) {
                    out[id] = candidate
                } else if (singleRetries < 1 && (System.currentTimeMillis() - startMs) < 10_000L) {
                    // Bound fallback retries so a format mismatch never stalls the reader for minutes.
                    singleRetries++
                    val (single, sTokens, sTps) = translateSingleLocked(
                        model = model,
                        hyMt = hyMt,
                        text = src,
                        sourceLang = sourceLang,
                        targetName = targetName,
                        glossary = glossary,
                        storyContext = storyContext,
                        style = style,
                    )
                    if (single.isNotEmpty()) out[id] = single
                    totalTokens += sTokens
                    lastTps = sTps
                }
            }
        }

        for ((id, src) in uncached) {
            val translated = out[id]?.trim().orEmpty()
            val cleanSrc = src.trim()
            if (translated.isNotEmpty() && cleanSrc.length <= 120) {
                phraseCache["$modelId|$sourceLang|$targetLang|$cleanSrc"] = translated
            }
        }
        val elapsedMs = System.currentTimeMillis() - startMs
        Log.i("BestLocalLlm", "Translated ${out.size}/${regions.size} regions (cacheHits=${regions.size - uncached.size}, threads=$activeThreads) with $modelId in ${elapsedMs} ms (${totalTokens} tok, ${"%.1f".format(lastTps)} tok/s)")
        scheduleIdleUnload()
        return mapOf(
            "translations" to out,
            "modelId" to modelId,
            "timeMs" to elapsedMs,
            "tokensGenerated" to totalTokens,
            "tokensPerSecond" to lastTps,
        )
    }

    private suspend fun translateSingleLocked(
        model: BestLlamaModel,
        hyMt: Boolean,
        text: String,
        sourceLang: String,
        targetName: String,
        glossary: Map<String, String>,
        storyContext: String,
        style: String,
    ): Triple<String, Int, Double> {
        val (systemPrompt, userPrompt) = if (hyMt) {
            // Official HY-MT1.5 prompt structure with optional terminology/context intervention.
            val sb = StringBuilder()
            if (glossary.isNotEmpty()) {
                sb.append("Reference the following glossary (keep terms exact):\n")
                for ((src, dst) in glossary.entries.take(20)) {
                    sb.append(src).append(" translated into ").append(dst).append('\n')
                }
                sb.append('\n')
            }
            if (storyContext.isNotEmpty()) {
                sb.append("Context: ").append(storyContext.take(400)).append("\n\n")
            }
            sb.append("Translate the following segment into ")
                .append(targetName)
                .append(", without additional explanation.\n\n")
                .append(text)
            "" to sb.toString()
        } else {
            val sys = buildString {
                append("You are an expert manga/manhwa translator. Translate natural comic dialogue into ")
                append(targetName)
                append(" (style: ").append(style).append("). ")
                append("Output ONLY the translated dialogue line with no notes, no quotes, and no explanation.")
            }
            val usr = buildString {
                if (glossary.isNotEmpty()) {
                    append("Glossary:\n")
                    for ((src, dst) in glossary.entries.take(20)) {
                        append("- ").append(src).append(" => ").append(dst).append('\n')
                    }
                    append('\n')
                }
                if (storyContext.isNotEmpty()) {
                    append("Scene context: ").append(storyContext.take(400)).append("\n\n")
                }
                append("Source (").append(sourceLang).append("): ").append(text)
            }
            sys to usr
        }

        val maxTokens = min(256, maxOf(48, text.length * 3))
        val res = BestLlamaNative.complete(
            model = model,
            prompt = userPrompt,
            systemPrompt = systemPrompt,
            maxTokens = maxTokens,
        )
        return Triple(cleanGeneratedText(res.text), res.tokensGenerated, res.tokensPerSecond.toDouble())
    }

    private fun buildBatchPrompt(
        hyMt: Boolean,
        chunk: List<Pair<String, String>>,
        sourceLang: String,
        targetName: String,
        glossary: Map<String, String>,
        storyContext: String,
        style: String,
    ): Pair<String, String> {
        if (hyMt) {
            val sb = StringBuilder()
            if (glossary.isNotEmpty()) {
                sb.append("Reference the following glossary:\n")
                for ((src, dst) in glossary.entries.take(20)) {
                    sb.append(src).append(" translated into ").append(dst).append('\n')
                }
                sb.append('\n')
            }
            if (storyContext.isNotEmpty()) {
                sb.append("Context: ").append(storyContext.take(450)).append("\n\n")
            }
            sb.append("Translate each numbered segment into ")
                .append(targetName)
                .append(", keeping the exact [N] prefix on every line, without additional explanation.\n\n")
            chunk.forEachIndexed { idx, (_, text) ->
                sb.append('[').append(idx + 1).append("] ").append(text.replace('\n', ' ')).append('\n')
            }
            return "" to sb.toString().trimEnd()
        }

        val sys = "Translate manga bubbles to natural $targetName. Reply ONLY with JSON mapping each key to its translation." 
        val inputJson = JSONObject()
        for ((id, text) in chunk) {
            inputJson.put(id, text)
        }
        val usr = buildString {
            if (glossary.isNotEmpty()) {
                append("Glossary (use exact translations):\n")
                for ((src, dst) in glossary.entries.take(24)) {
                    append("- ").append(src).append(" => ").append(dst).append('\n')
                }
                append('\n')
            }
            if (storyContext.isNotEmpty()) {
                append("Scene context: ").append(storyContext.take(500)).append("\n\n")
            }
            append("Source language: ").append(sourceLang).append('\n')
            append("Input JSON:\n").append(inputJson.toString())
        }
        return sys to usr
    }

    private fun parseBatchOutput(
        cleaned: String,
        chunk: List<Pair<String, String>>,
    ): Map<String, String> {
        val result = LinkedHashMap<String, String>()
        // 1. Try JSON object first (Qwen path).
        val firstBrace = cleaned.indexOf('{')
        val lastBrace = cleaned.lastIndexOf('}')
        if (firstBrace >= 0 && lastBrace > firstBrace) {
            try {
                val json = JSONObject(cleaned.substring(firstBrace, lastBrace + 1))
                for ((id, _) in chunk) {
                    val v = json.optString(id, "").trim()
                    if (v.isNotEmpty()) result[id] = v
                }
                if (result.isNotEmpty()) return result
            } catch (_: Throwable) {
            }
        }
        // 2. Parse numbered [1] / 1. lines (HY-MT1.5 path).
        for (line in cleaned.lines()) {
            val match = NUMBERED_LINE_REGEX.matchEntire(line) ?: continue
            val idx = match.groupValues[1].toIntOrNull()?.minus(1) ?: continue
            val text = match.groupValues[2].trim()
            if (idx in chunk.indices && text.isNotEmpty()) {
                result[chunk[idx].first] = text
            }
        }
        // 3. Single-item fallback: accept cleaned plain text directly.
        if (result.isEmpty() && chunk.size == 1 && cleaned.isNotBlank()) {
            result[chunk[0].first] = cleaned
        }
        return result
    }

    private class LowMemoryException(message: String) : Exception(message)
}
