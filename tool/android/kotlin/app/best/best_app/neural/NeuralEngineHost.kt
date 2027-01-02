package app.best.best_app.neural

import ai.onnxruntime.OnnxJavaType
import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import ai.onnxruntime.TensorInfo
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.nio.LongBuffer
import java.nio.ShortBuffer
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.TimeUnit
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Native ONNX Runtime Android host for on-demand comic detection, bubble segmentation,
 * and PP-OCR recognition models. Zero weights are bundled in the APK.
 */
class NeuralEngineHost(private val context: Context) : MethodChannel.MethodCallHandler {

    companion object {
        private const val CHANNEL = "app.best/neural"
        private const val PROGRESS_CHANNEL = "app.best/neural/progress"
        private const val MODELS_DIR_NAME = "neural_models"
        private const val MAX_CACHED_SESSIONS = 3
        private const val RTDETR_INPUT_SIZE = 640
        private const val RTDETR_DEFAULT_MODEL = "ogkalu-rtdetr-v4s-int8"
        private const val RTDETR_DEFAULT_FILE = "detector-v4-s_int8.onnx"
        private const val ORI_MODEL_ID = "pplcnet-textline-ori"
        private const val ORI_FILE = "PP-LCNet_x1_0_textline_ori.onnx"
        private const val ORI_WIDTH = 160
        private const val ORI_HEIGHT = 80
        private const val BUBBLE_POP_DEFAULT_MODEL = "bubble-pop-fp16"
        private const val BUBBLE_POP_DEFAULT_FILE = "model_fp16.onnx"
        private const val BUBBLE_POP_WIDTH = 768
        private const val BUBBLE_POP_HEIGHT = 1024
        private const val PPOCR_HEIGHT = 48
        private const val PPOCR_MIN_WIDTH = 48
        private const val PPOCR_MAX_WIDTH = 960
        private const val RETRY_CONF_THRESHOLD = 0.58f
        private const val NMS_IOU_THRESHOLD = 0.65f
        private val SAFE_NAME_REGEX = Regex("^[a-zA-Z0-9._-]+$")
        private val SHA256_REGEX = Regex("^[0-9a-f]{64}$")
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val modelsDir: File by lazy {
        File(context.filesDir, MODELS_DIR_NAME).apply {
            if (!exists()) mkdirs()
        }
    }

    private val httpClient: OkHttpClient by lazy {
        OkHttpClient.Builder()
            .connectTimeout(20, TimeUnit.SECONDS)
            .readTimeout(120, TimeUnit.SECONDS)
            .writeTimeout(30, TimeUnit.SECONDS)
            .followRedirects(true)
            .build()
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    @Volatile private var progressSink: EventChannel.EventSink? = null
    private val sessionLock = Any()
    private val sessions = LinkedHashMap<String, OrtSession>(4, 0.75f, true)
    private var envRef: OrtEnvironment? = null
    private val bitmapCacheLock = Any()
    private var lastBitmapKey: Long = 0L
    private var lastBitmap: Bitmap? = null

    private fun imageBytesKey(bytes: ByteArray): Long {
        var h = bytes.size.toLong() * 1125899906842597L
        val step = (bytes.size / 16).coerceAtLeast(1)
        var i = 0
        while (i < bytes.size) {
            h = h * 31L + bytes[i].toLong()
            i += step
        }
        return h
    }

    private fun decodeCachedBitmap(bytes: ByteArray): Bitmap {
        val key = imageBytesKey(bytes)
        synchronized(bitmapCacheLock) {
            val cached = lastBitmap
            if (cached != null && !cached.isRecycled && lastBitmapKey == key) {
                return cached
            }
        }
        val fresh = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
            ?: throw IOException("Failed to decode image bytes")
        synchronized(bitmapCacheLock) {
            val old = lastBitmap
            lastBitmapKey = key
            lastBitmap = fresh
            if (old != null && old !== fresh && !old.isRecycled) {
                // Keep eviction safe: rely on GC instead of recycling mid-crop.
            }
        }
        return fresh
    }

    fun attach(messenger: BinaryMessenger) {
        val channel = MethodChannel(messenger, CHANNEL)
        channel.setMethodCallHandler(this)
        EventChannel(messenger, PROGRESS_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    progressSink = events
                }

                override fun onCancel(arguments: Any?) {
                    progressSink = null
                }
            },
        )
    }

    private fun emitProgress(
        id: String,
        filename: String,
        downloadedBytes: Long,
        totalBytes: Long,
        bytesPerSec: Long,
    ) {
        val sink = progressSink ?: return
        val percent = if (totalBytes > 0L) {
            ((downloadedBytes.toDouble() / totalBytes.toDouble()) * 100.0).coerceIn(0.0, 100.0)
        } else {
            -1.0
        }
        val payload = mapOf(
            "id" to id,
            "filename" to filename,
            "downloadedBytes" to downloadedBytes,
            "totalBytes" to totalBytes,
            "percent" to percent,
            "bytesPerSec" to bytesPerSec,
        )
        mainHandler.post {
            try {
                sink.success(payload)
            } catch (_: Throwable) {
            }
        }
    }

    fun unloadAll() {
        synchronized(sessionLock) {
            for (session in sessions.values) {
                try {
                    session.close()
                } catch (_: Throwable) {
                }
            }
            sessions.clear()
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "runtimeInfo" -> {
                scope.launch {
                    val info = withContext(Dispatchers.IO) { readRuntimeInfo() }
                    result.success(info)
                }
            }

            "downloadModel" -> {
                val id = call.argument<String>("id")?.trim().orEmpty()
                val url = call.argument<String>("url")?.trim().orEmpty()
                val mirrors = (call.argument<List<*>>("mirrors") ?: emptyList<Any?>())
                    .mapNotNull { it?.toString()?.trim() }
                    .filter { it.startsWith("https://") }
                val sha256 = call.argument<String>("sha256")?.trim()?.lowercase(Locale.US).orEmpty()
                val filename = call.argument<String>("filename")?.trim().orEmpty()
                if (!isSafeName(id) || !isSafeName(filename)) {
                    result.error("INVALID_ARGS", "Invalid model id or filename", null)
                    return
                }
                if (!url.startsWith("https://")) {
                    result.error("INVALID_URL", "Model downloads must use HTTPS", null)
                    return
                }
                if (!SHA256_REGEX.matches(sha256)) {
                    result.error("INVALID_SHA256", "Expected a 64-char lowercase hex SHA-256 pin", null)
                    return
                }
                val candidateUrls = ArrayList<String>(1 + mirrors.size).apply {
                    add(url)
                    for (m in mirrors) {
                        if (m != url && !contains(m)) add(m)
                    }
                }
                scope.launch {
                    try {
                        val payload = withContext(Dispatchers.IO) {
                            var lastError: Exception? = null
                            var done: Map<String, Any>? = null
                            for (candidateUrl in candidateUrls) {
                                try {
                                    done = downloadModelBlocking(id, candidateUrl, sha256, filename)
                                    break
                                } catch (e: ChecksumMismatchException) {
                                    throw e
                                } catch (e: Exception) {
                                    lastError = e
                                }
                            }
                            done ?: throw (lastError ?: IOException("All download mirrors failed"))
                        }
                        result.success(payload)
                    } catch (e: ChecksumMismatchException) {
                        result.error("CHECKSUM_MISMATCH", e.message, null)
                    } catch (e: Exception) {
                        result.error("DOWNLOAD_FAILED", e.message ?: "Model download failed", null)
                    }
                }
            }

            "verifyModel" -> {
                val id = call.argument<String>("id")?.trim().orEmpty()
                val filename = call.argument<String>("filename")?.trim().orEmpty()
                val expectedSha = call.argument<String>("sha256")?.trim()?.lowercase(Locale.US).orEmpty()
                if (!isSafeName(id) || !isSafeName(filename)) {
                    result.error("INVALID_ARGS", "Invalid model id or filename", null)
                    return
                }
                scope.launch {
                    try {
                        val payload = withContext(Dispatchers.IO) {
                            verifyModelBlocking(id, filename, expectedSha)
                        }
                        result.success(payload)
                    } catch (e: Exception) {
                        result.error("VERIFY_FAILED", e.message ?: "Verification failed", null)
                    }
                }
            }

            "deleteModel" -> {
                val id = call.argument<String>("id")?.trim().orEmpty()
                if (!isSafeName(id)) {
                    result.error("INVALID_ARGS", "Invalid model id", null)
                    return
                }
                scope.launch {
                    try {
                        withContext(Dispatchers.IO) { deleteModelBlocking(id) }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("DELETE_FAILED", e.message ?: "Delete failed", null)
                    }
                }
            }

            "listInstalledModels" -> {
                scope.launch {
                    val items = withContext(Dispatchers.IO) { listInstalledBlocking() }
                    result.success(items)
                }
            }

            "unloadAll" -> {
                unloadAll()
                result.success(true)
            }

            "detectRegions" -> {
                val bytes = call.argument<ByteArray>("bytes")
                val modelId = call.argument<String>("modelId")?.trim().orEmpty().ifEmpty { RTDETR_DEFAULT_MODEL }
                val filename = call.argument<String>("filename")?.trim().orEmpty().ifEmpty { RTDETR_DEFAULT_FILE }
                val confThreshold = (call.argument<Number>("confThreshold")?.toDouble() ?: 0.35).toFloat().coerceIn(0.05f, 0.99f)
                if (bytes == null || bytes.isEmpty() || !isSafeName(modelId) || !isSafeName(filename)) {
                    result.error("INVALID_ARGS", "Missing image bytes or invalid model parameters", null)
                    return
                }
                scope.launch {
                    try {
                        val res = withContext(Dispatchers.Default) {
                            runDetectRegions(bytes, modelId, filename, confThreshold)
                        }
                        result.success(res)
                    } catch (e: ModelMissingException) {
                        result.error("MODEL_NOT_INSTALLED", e.message, null)
                    } catch (e: Exception) {
                        result.error("DETECT_FAILED", e.message ?: "Detection failed", null)
                    }
                }
            }

            "recognizeRegion" -> {
                val bytes = call.argument<ByteArray>("bytes")
                val modelId = call.argument<String>("modelId")?.trim().orEmpty()
                val filename = call.argument<String>("filename")?.trim().orEmpty()
                val dictPath = call.argument<String>("dictPath")?.trim()
                val cropMap = call.argument<Map<*, *>>("crop")
                val splitLines = call.argument<Boolean>("splitLines") ?: true
                val scriptHint = call.argument<String>("script")?.trim()?.lowercase(Locale.US)
                val autoRotate = call.argument<Boolean>("autoRotate") ?: true
                if (bytes == null || bytes.isEmpty() || !isSafeName(modelId)) {
                    result.error("INVALID_ARGS", "Missing image bytes or invalid modelId", null)
                    return
                }
                if (filename.isNotEmpty() && !isSafeName(filename)) {
                    result.error("INVALID_ARGS", "Invalid filename", null)
                    return
                }
                scope.launch {
                    try {
                        val res = withContext(Dispatchers.Default) {
                            runRecognizeRegion(
                                bytes = bytes,
                                modelId = modelId,
                                filename = filename.ifEmpty { null },
                                dictPathArg = dictPath,
                                cropMap = cropMap,
                                splitLines = splitLines,
                                scriptHint = scriptHint,
                                autoRotate = autoRotate,
                            )
                        }
                        result.success(res)
                    } catch (e: ModelMissingException) {
                        result.error("MODEL_NOT_INSTALLED", e.message, null)
                    } catch (e: Exception) {
                        result.error("RECOGNIZE_FAILED", e.message ?: "Recognition failed", null)
                    }
                }
            }

            "segmentBubble" -> {
                val bytes = call.argument<ByteArray>("bytes")
                val modelId = call.argument<String>("modelId")?.trim().orEmpty().ifEmpty { BUBBLE_POP_DEFAULT_MODEL }
                val filename = call.argument<String>("filename")?.trim().orEmpty().ifEmpty { BUBBLE_POP_DEFAULT_FILE }
                if (bytes == null || bytes.isEmpty() || !isSafeName(modelId) || !isSafeName(filename)) {
                    result.error("INVALID_ARGS", "Missing image bytes or invalid model parameters", null)
                    return
                }
                scope.launch {
                    try {
                        val res = withContext(Dispatchers.Default) {
                            runSegmentBubble(bytes, modelId, filename)
                        }
                        result.success(res)
                    } catch (e: ModelMissingException) {
                        result.error("MODEL_NOT_INSTALLED", e.message, null)
                    } catch (e: Exception) {
                        result.error("SEGMENT_FAILED", e.message ?: "Segmentation failed", null)
                    }
                }
            }

            else -> result.notImplemented()
        }
    }

    private fun isSafeName(name: String): Boolean {
        return name.isNotEmpty() &&
            !name.contains("..") &&
            !name.contains('/') &&
            !name.contains('\\') &&
            SAFE_NAME_REGEX.matches(name)
    }

    private fun modelFolder(id: String): File {
        val dir = File(modelsDir, id)
        if (!dir.canonicalPath.startsWith(modelsDir.canonicalPath)) {
            throw SecurityException("Invalid model directory path")
        }
        return dir
    }

    private fun resolveInsideModelsDir(candidate: File): File {
        val root = modelsDir.canonicalPath + File.separator
        val resolved = candidate.canonicalPath
        if (!resolved.startsWith(root)) {
            throw SecurityException("Path escapes neural models directory")
        }
        return File(resolved)
    }

    private fun getOrCreateEnv(): OrtEnvironment {
        synchronized(sessionLock) {
            return envRef ?: OrtEnvironment.getEnvironment().also { envRef = it }
        }
    }

    private fun getOrLoadSession(modelId: String, modelFile: File): Pair<OrtEnvironment, OrtSession> {
        if (!modelFile.exists() || modelFile.length() <= 0L) {
            throw ModelMissingException("Model not installed: $modelId/${modelFile.name}")
        }
        val key = "$modelId:${modelFile.name}"
        synchronized(sessionLock) {
            val env = envRef ?: OrtEnvironment.getEnvironment().also { envRef = it }
            sessions[key]?.let { return env to it }
            while (sessions.size >= MAX_CACHED_SESSIONS) {
                val eldestKey = sessions.keys.firstOrNull() ?: break
                val evicted = sessions.remove(eldestKey)
                // Safe because every session.run(...).use {} holds sessionLock.
                try {
                    evicted?.close()
                } catch (_: Throwable) {
                }
            }
            val threads = min(4, max(1, Runtime.getRuntime().availableProcessors()))
            val options = OrtSession.SessionOptions()
            val created = options.use { opts ->
                opts.setIntraOpNumThreads(threads)
                opts.setOptimizationLevel(OrtSession.SessionOptions.OptLevel.BASIC_OPT)
                env.createSession(modelFile.absolutePath, opts)
            }
            sessions[key] = created
            return env to created
        }
    }

    private fun readRuntimeInfo(): Map<String, Any> {
        val version: String
        val available: Boolean
        try {
            version = getOrCreateEnv().version
            available = true
        } catch (_: Throwable) {
            return mapOf(
                "available" to false,
                "ortVersion" to "unavailable",
                "loadedSessions" to emptyList<String>(),
                "modelsDir" to modelsDir.absolutePath,
                "freeBytes" to readFreeBytes(),
                "installedCount" to listInstalledBlocking().size,
            )
        }
        val loaded = synchronized(sessionLock) { sessions.keys.toList() }
        return mapOf(
            "available" to available,
            "ortVersion" to version,
            "loadedSessions" to loaded,
            "modelsDir" to modelsDir.absolutePath,
            "freeBytes" to readFreeBytes(),
            "installedCount" to listInstalledBlocking().size,
        )
    }

    private fun readFreeBytes(): Long {
        return try {
            if (!modelsDir.exists()) modelsDir.mkdirs()
            StatFs(modelsDir.absolutePath).availableBytes
        } catch (_: Throwable) {
            0L
        }
    }

    private fun downloadModelBlocking(
        id: String,
        url: String,
        expectedSha256: String,
        filename: String,
    ): Map<String, Any> {
        val folder = modelFolder(id)
        if (!folder.exists() && !folder.mkdirs()) {
            throw IOException("Failed to create model folder")
        }
        val destFile = resolveInsideModelsDir(File(folder, filename))
        val partFile = resolveInsideModelsDir(File(folder, "$filename.part"))

        val existingBytes = if (partFile.exists()) partFile.length() else 0L
        val reqBuilder = Request.Builder().url(url).get()
        if (existingBytes > 0L) {
            reqBuilder.header("Range", "bytes=$existingBytes-")
        }

        httpClient.newCall(reqBuilder.build()).execute().use { response ->
            val code = response.code
            if (code == 416 && partFile.exists()) {
                val actual = sha256File(partFile)
                if (actual != expectedSha256) {
                    partFile.delete()
                    destFile.delete()
                    throw ChecksumMismatchException("SHA-256 mismatch for $id/$filename (expected $expectedSha256, got $actual)")
                }
            } else {
                if (code != 200 && code != 206) {
                    throw IOException("HTTP $code downloading $id/$filename")
                }
                val append = (code == 206 && existingBytes > 0L)
                val body = response.body ?: throw IOException("Empty response body for $id/$filename")
                val contentLength = body.contentLength()
                val totalBytes = if (contentLength > 0L) {
                    if (append) existingBytes + contentLength else contentLength
                } else {
                    0L
                }
                var downloaded = if (append) existingBytes else 0L
                val startedNs = System.nanoTime()
                var lastEmitMs = 0L
                emitProgress(id, filename, downloaded, totalBytes, 0L)
                body.byteStream().use { input ->
                    FileOutputStream(partFile, append).use { output ->
                        val buffer = ByteArray(64 * 1024)
                        while (true) {
                            val read = input.read(buffer)
                            if (read < 0) break
                            if (read > 0) {
                                output.write(buffer, 0, read)
                                downloaded += read
                                val nowMs = System.currentTimeMillis()
                                if (nowMs - lastEmitMs >= 120L) {
                                    lastEmitMs = nowMs
                                    val elapsedSec = ((System.nanoTime() - startedNs) / 1e9).coerceAtLeast(0.05)
                                    val deltaBytes = if (append) downloaded - existingBytes else downloaded
                                    emitProgress(id, filename, downloaded, totalBytes, (deltaBytes / elapsedSec).toLong())
                                }
                            }
                        }
                        output.flush()
                    }
                }
                val finalElapsedSec = ((System.nanoTime() - startedNs) / 1e9).coerceAtLeast(0.05)
                val finalDelta = if (append) downloaded - existingBytes else downloaded
                emitProgress(id, filename, downloaded, max(totalBytes, downloaded), (finalDelta / finalElapsedSec).toLong())
            }
        }

        val actualSha = sha256File(partFile)
        if (actualSha != expectedSha256) {
            partFile.delete()
            if (destFile.exists()) destFile.delete()
            throw ChecksumMismatchException("SHA-256 mismatch for $id/$filename (expected $expectedSha256, got $actualSha)")
        }

        if (destFile.exists()) destFile.delete()
        if (!partFile.renameTo(destFile)) {
            try {
                partFile.copyTo(destFile, overwrite = true)
            } finally {
                partFile.delete()
            }
        }

        return mapOf(
            "id" to id,
            "filename" to filename,
            "path" to destFile.absolutePath,
            "byteSize" to destFile.length(),
            "sha256" to actualSha,
            "verified" to true,
        )
    }

    private fun verifyModelBlocking(id: String, filename: String, expectedSha: String): Map<String, Any> {
        val file = resolveInsideModelsDir(File(modelFolder(id), filename))
        if (!file.exists()) {
            return mapOf(
                "exists" to false,
                "valid" to false,
                "sha256" to "",
                "byteSize" to 0L,
                "path" to file.absolutePath,
            )
        }
        val actual = sha256File(file)
        val valid = if (SHA256_REGEX.matches(expectedSha)) actual == expectedSha else true
        return mapOf(
            "exists" to true,
            "valid" to valid,
            "sha256" to actual,
            "byteSize" to file.length(),
            "path" to file.absolutePath,
        )
    }

    private fun deleteModelBlocking(id: String) {
        synchronized(sessionLock) {
            val prefix = "$id:"
            val toRemove = sessions.keys.filter { it == id || it.startsWith(prefix) }
            for (k in toRemove) {
                try {
                    sessions.remove(k)?.close()
                } catch (_: Throwable) {
                }
            }
        }
        val folder = modelFolder(id)
        if (folder.exists()) {
            folder.deleteRecursively()
        }
    }

    private fun listInstalledBlocking(): List<Map<String, Any>> {
        if (!modelsDir.exists()) return emptyList()
        val results = mutableListOf<Map<String, Any>>()
        val subdirs = modelsDir.listFiles() ?: return emptyList()
        for (dir in subdirs) {
            if (!dir.isDirectory) continue
            val files = dir.listFiles() ?: continue
            for (file in files) {
                if (!file.isFile || file.name.endsWith(".part")) continue
                results.add(
                    mapOf(
                        "id" to dir.name,
                        "filename" to file.name,
                        "path" to file.absolutePath,
                        "byteSize" to file.length(),
                    )
                )
            }
        }
        return results
    }

    private fun sha256File(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(64 * 1024)
        FileInputStream(file).use { input ->
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                if (read > 0) digest.update(buffer, 0, read)
            }
        }
        val bytes = digest.digest()
        val sb = StringBuilder(bytes.size * 2)
        for (b in bytes) {
            val v = b.toInt() and 0xFF
            sb.append(Character.forDigit(v ushr 4, 16))
            sb.append(Character.forDigit(v and 0x0F, 16))
        }
        return sb.toString()
    }

    private data class CandidateDetection(
        val labelId: Long,
        val category: String,
        val score: Float,
        val x1: Float,
        val y1: Float,
        val x2: Float,
        val y2: Float,
    ) {
        val width: Float get() = max(0f, x2 - x1)
        val height: Float get() = max(0f, y2 - y1)
    }

    private fun runDetectRegions(
        bytes: ByteArray,
        modelId: String,
        filename: String,
        confThreshold: Float,
    ): Map<String, Any> {
        val startMs = System.currentTimeMillis()
        val modelFile = resolveInsideModelsDir(File(modelFolder(modelId), filename))
        val (env, session) = getOrLoadSession(modelId, modelFile)

        val origBitmap = decodeCachedBitmap(bytes)
        var scaled: Bitmap? = null
        try {
            val origW = origBitmap.width
            val origH = origBitmap.height
            if (origW <= 0 || origH <= 0) {
                throw IOException("Decoded image has empty dimensions")
            }

            val candidates = mutableListOf<CandidateDetection>()
            val hw = RTDETR_INPUT_SIZE * RTDETR_INPUT_SIZE
            val pixels = IntArray(hw)
            val imgBuf = ByteBuffer.allocateDirect(3 * hw * 4)
                .order(ByteOrder.nativeOrder())
                .asFloatBuffer()
            val sizeBuf = ByteBuffer.allocateDirect(2 * 8)
                .order(ByteOrder.nativeOrder())
                .asLongBuffer()

            // Sliding-window tiles for tall webtoon strips so small speech bubbles
            // aren't crushed vertically when resized to 640x640.
            val tiles = ArrayList<Pair<Int, Int>>()
            if (origH > origW * 2) {
                val baseTileH = (origW * 1.5f).toInt().coerceAtLeast(origW)
                val maxTiles = 6
                val minTileH = (origH / maxTiles).coerceAtLeast(baseTileH)
                val tileH = min(origH, minTileH)
                val stride = ((tileH * 0.85f).toInt()).coerceAtLeast(1)
                var y = 0
                while (y < origH && tiles.size < maxTiles) {
                    val h = min(tileH, origH - y)
                    tiles.add(y to h)
                    if (y + h >= origH) break
                    y += stride
                }
            } else {
                tiles.add(0 to origH)
            }

            for ((tileTop, tileH) in tiles) {
                val tileBmp = if (tileTop == 0 && tileH == origH) {
                    origBitmap
                } else {
                    Bitmap.createBitmap(origBitmap, 0, tileTop, origW, tileH)
                }
                try {
                    val tileScaled = Bitmap.createScaledBitmap(tileBmp, RTDETR_INPUT_SIZE, RTDETR_INPUT_SIZE, true)
                    scaled = tileScaled
                    tileScaled.getPixels(pixels, 0, RTDETR_INPUT_SIZE, 0, 0, RTDETR_INPUT_SIZE, RTDETR_INPUT_SIZE)
                    imgBuf.rewind()
                    for (i in 0 until hw) {
                        val p = pixels[i]
                        imgBuf.put(i, ((p shr 16) and 0xFF) / 255.0f)
                        imgBuf.put(hw + i, ((p shr 8) and 0xFF) / 255.0f)
                        imgBuf.put(2 * hw + i, (p and 0xFF) / 255.0f)
                    }
                    imgBuf.rewind()

                    // Verified live on detector-v4-s_int8.onnx: orig_target_sizes order is [origW, tileH].
                    sizeBuf.put(0, origW.toLong())
                    sizeBuf.put(1, tileH.toLong())
                    sizeBuf.rewind()

                    OnnxTensor.createTensor(env, imgBuf, longArrayOf(1, 3, RTDETR_INPUT_SIZE.toLong(), RTDETR_INPUT_SIZE.toLong())).use { imgTensor ->
                        OnnxTensor.createTensor(env, sizeBuf, longArrayOf(1, 2)).use { sizeTensor ->
                            val inputs = mapOf("images" to imgTensor, "orig_target_sizes" to sizeTensor)
                            synchronized(sessionLock) {
                                session.run(inputs).use { result ->
                                    var labelsTensor: OnnxTensor? = null
                                    var boxesTensor: OnnxTensor? = null
                                    var scoresTensor: OnnxTensor? = null
                                    for (entry in result) {
                                        when (entry.key) {
                                            "labels" -> labelsTensor = entry.value as? OnnxTensor
                                            "boxes" -> boxesTensor = entry.value as? OnnxTensor
                                            "scores" -> scoresTensor = entry.value as? OnnxTensor
                                        }
                                    }
                                    val labelsBuf: LongBuffer = labelsTensor?.longBuffer
                                        ?: throw IOException("Missing int64 'labels' output tensor")
                                    val boxesBuf: FloatBuffer = boxesTensor?.floatBuffer
                                        ?: throw IOException("Missing float32 'boxes' output tensor")
                                    val scoresBuf: FloatBuffer = scoresTensor?.floatBuffer
                                        ?: throw IOException("Missing float32 'scores' output tensor")
                                    labelsBuf.rewind()
                                    boxesBuf.rewind()
                                    scoresBuf.rewind()

                                    val count = min(scoresBuf.remaining(), min(labelsBuf.remaining(), boxesBuf.remaining() / 4))
                                    for (i in 0 until count) {
                                        val score = scoresBuf.get(i)
                                        if (score < confThreshold) continue
                                        val labelId = labelsBuf.get(i)
                                        val category = when (labelId) {
                                            0L -> "bubble"
                                            1L -> "text_inside_bubble"
                                            2L -> "text_outside_bubble"
                                            else -> continue
                                        }
                                        val base = i * 4
                                        val rawX1 = boxesBuf.get(base)
                                        val rawY1 = boxesBuf.get(base + 1) + tileTop.toFloat()
                                        val rawX2 = boxesBuf.get(base + 2)
                                        val rawY2 = boxesBuf.get(base + 3) + tileTop.toFloat()
                                        val x1 = min(rawX1, rawX2).coerceIn(0f, origW.toFloat())
                                        val y1 = min(rawY1, rawY2).coerceIn(0f, origH.toFloat())
                                        val x2 = max(rawX1, rawX2).coerceIn(0f, origW.toFloat())
                                        val y2 = max(rawY1, rawY2).coerceIn(0f, origH.toFloat())
                                        if (x2 - x1 <= 1f || y2 - y1 <= 1f) continue
                                        candidates.add(CandidateDetection(labelId, category, score, x1, y1, x2, y2))
                                    }
                                }
                            }
                        }
                    }
                    if (tileScaled !== tileBmp && !tileScaled.isRecycled) {
                        tileScaled.recycle()
                    }
                    scaled = null
                } finally {
                    if (tileBmp !== origBitmap && !tileBmp.isRecycled) {
                        tileBmp.recycle()
                    }
                }
            }

            val kept = applyClassAwareNms(candidates, NMS_IOU_THRESHOLD)
            val regions = kept.mapIndexed { idx, det ->
                val rect = Rect(
                    det.x1.toInt().coerceIn(0, max(0, origW - 1)),
                    det.y1.toInt().coerceIn(0, max(0, origH - 1)),
                    det.x2.toInt().coerceIn(1, origW),
                    det.y2.toInt().coerceIn(1, origH),
                )
                val (bgHex, textHex) = samplePerimeterColors(origBitmap, rect)
                mapOf(
                    "regionId" to "r$idx",
                    "text" to "",
                    "category" to det.category,
                    "confidence" to det.score.toDouble(),
                    "bgColorHex" to bgHex,
                    "textColorHex" to textHex,
                    "box" to mapOf(
                        "left" to det.x1.toDouble(),
                        "top" to det.y1.toDouble(),
                        "width" to det.width.toDouble(),
                        "height" to det.height.toDouble(),
                    ),
                )
            }
            val elapsedMs = System.currentTimeMillis() - startMs
            return mapOf(
                "width" to origW,
                "height" to origH,
                "timeMs" to elapsedMs,
                "regions" to regions,
            )
        } finally {
            if (scaled != null && scaled !== origBitmap && !scaled.isRecycled) {
                scaled.recycle()
            }
        }
    }

    private fun applyClassAwareNms(
        candidates: List<CandidateDetection>,
        iouThreshold: Float,
    ): List<CandidateDetection> {
        val sorted = candidates.sortedByDescending { it.score }
        val kept = mutableListOf<CandidateDetection>()
        for (cand in sorted) {
            var suppressed = false
            for (prev in kept) {
                if (prev.labelId == cand.labelId && computeIoU(prev, cand) >= iouThreshold) {
                    suppressed = true
                    break
                }
            }
            if (!suppressed) kept.add(cand)
        }
        return kept
    }

    private fun computeIoU(a: CandidateDetection, b: CandidateDetection): Float {
        val ix1 = max(a.x1, b.x1)
        val iy1 = max(a.y1, b.y1)
        val ix2 = min(a.x2, b.x2)
        val iy2 = min(a.y2, b.y2)
        val iw = max(0f, ix2 - ix1)
        val ih = max(0f, iy2 - iy1)
        val inter = iw * ih
        val union = (a.width * a.height) + (b.width * b.height) - inter
        return if (union <= 1e-6f) 0f else inter / union
    }

    private fun samplePerimeterColors(bitmap: Bitmap, box: Rect): Pair<String, String> {
        val bW = bitmap.width
        val bH = bitmap.height
        val left = box.left.coerceIn(0, max(0, bW - 1))
        val top = box.top.coerceIn(0, max(0, bH - 1))
        val right = box.right.coerceIn(0, max(0, bW - 1))
        val bottom = box.bottom.coerceIn(0, max(0, bH - 1))
        val w = right - left
        val h = bottom - top
        if (w <= 0 || h <= 0) return "#FFFFFF" to "#000000"

        val padX = (w * 0.08f).toInt().coerceIn(2, 12)
        val padY = (h * 0.08f).toInt().coerceIn(2, 12)
        val topY = (top - padY).coerceIn(0, bH - 1)
        val bottomY = (bottom + padY).coerceIn(0, bH - 1)
        val leftX = (left - padX).coerceIn(0, bW - 1)
        val rightX = (right + padX).coerceIn(0, bW - 1)

        var rSum = 0L
        var gSum = 0L
        var bSum = 0L
        var count = 0

        for (i in 1..6) {
            val x = (left + (w * i / 7)).coerceIn(0, bW - 1)
            val c1 = bitmap.getPixel(x, topY)
            val c2 = bitmap.getPixel(x, bottomY)
            rSum += Color.red(c1) + Color.red(c2)
            gSum += Color.green(c1) + Color.green(c2)
            bSum += Color.blue(c1) + Color.blue(c2)
            count += 2
        }
        for (i in 1..6) {
            val y = (top + (h * i / 7)).coerceIn(0, bH - 1)
            val c1 = bitmap.getPixel(leftX, y)
            val c2 = bitmap.getPixel(rightX, y)
            rSum += Color.red(c1) + Color.red(c2)
            gSum += Color.green(c1) + Color.green(c2)
            bSum += Color.blue(c1) + Color.blue(c2)
            count += 2
        }
        if (count == 0) return "#FFFFFF" to "#000000"
        val r = (rSum / count).toInt()
        val g = (gSum / count).toInt()
        val b = (bSum / count).toInt()
        val lum = (r * 0.299 + g * 0.587 + b * 0.114) / 255.0
        val bgHex = String.format(Locale.US, "#%02X%02X%02X", r, g, b)
        val textHex = if (lum > 0.5) "#000000" else "#FFFFFF"
        return bgHex to textHex
    }

    private fun runRecognizeRegion(
        bytes: ByteArray,
        modelId: String,
        filename: String?,
        dictPathArg: String?,
        cropMap: Map<*, *>?,
        splitLines: Boolean,
        scriptHint: String?,
        autoRotate: Boolean,
    ): Map<String, Any> {
        val startMs = System.currentTimeMillis()
        val folder = modelFolder(modelId)
        val modelFile = if (filename != null) {
            resolveInsideModelsDir(File(folder, filename))
        } else {
            val firstOnnx = folder.listFiles()?.firstOrNull { it.isFile && it.name.endsWith(".onnx") }
                ?: throw ModelMissingException("No ONNX recognizer installed for $modelId")
            resolveInsideModelsDir(firstOnnx)
        }
        val dictFile = resolveDictFile(folder, dictPathArg)
        val vocab = loadCtcVocab(dictFile)
        val (env, session) = getOrLoadSession(modelId, modelFile)
        val isArabicModel = modelId.contains("ar-rec") || modelId.contains("arabic")
        val isCjk = scriptHint == "ja" || scriptHint == "zh" || modelId.contains("manga")

        val decoded = decodeCachedBitmap(bytes)
        var cropBitmap: Bitmap? = null
        try {
            cropBitmap = if (cropMap != null) {
                val rawLeft = ((cropMap["left"] as? Number)?.toInt() ?: 0).coerceIn(0, max(0, decoded.width - 1))
                val rawTop = ((cropMap["top"] as? Number)?.toInt() ?: 0).coerceIn(0, max(0, decoded.height - 1))
                val reqW = ((cropMap["width"] as? Number)?.toInt() ?: decoded.width).coerceAtLeast(1)
                val reqH = ((cropMap["height"] as? Number)?.toInt() ?: decoded.height).coerceAtLeast(1)
                val padX = (reqW * 0.06f).toInt().coerceIn(2, 16)
                val padY = (reqH * 0.06f).toInt().coerceIn(2, 16)
                val left = (rawLeft - padX).coerceIn(0, max(0, decoded.width - 1))
                val top = (rawTop - padY).coerceIn(0, max(0, decoded.height - 1))
                val right = (rawLeft + reqW + padX).coerceIn(left + 1, decoded.width)
                val bottom = (rawTop + reqH + padY).coerceIn(top + 1, decoded.height)
                Bitmap.createBitmap(decoded, left, top, right - left, bottom - top)
            } else {
                decoded
            }

            // Full-bubble baseline OR split multi-line dialogue into individual lines
            // so PP-OCR never drops lines 2..N of speech bubbles.
            var lineCount = 1
            var retriedEnhanced = false
            val verticalBubble = isCjk && cropBitmap.height > (cropBitmap.width * 1.15f)
            val likelyMultiLine = splitLines && (
                (!verticalBubble && cropBitmap.height > (cropBitmap.width * 0.40f) && cropBitmap.height >= 40) ||
                    (verticalBubble && cropBitmap.width > 42 && cropBitmap.width > (cropBitmap.height * 0.30f))
                )

            val bestResult: Pair<String, Float> = if (likelyMultiLine) {
                val strips = if (verticalBubble) {
                    splitVerticalColumnsRtl(cropBitmap)
                } else {
                    splitHorizontalLines(cropBitmap)
                }
                if (strips.size > 1) {
                    lineCount = strips.size
                    val lineTexts = ArrayList<String>(strips.size)
                    var confSum = 0.0
                    var confN = 0
                    var anyRetry = false
                    for (strip in strips) {
                        val (rawLine, rawConf, didRetry) = recognizeBitmapWithRetry(
                            bitmap = strip,
                            env = env,
                            session = session,
                            vocab = vocab,
                            isArabicModel = isArabicModel,
                            autoRotate = autoRotate && !verticalBubble,
                        )
                        if (didRetry) anyRetry = true
                        if (rawLine.isNotBlank()) {
                            lineTexts.add(rawLine.trim())
                            confSum += rawConf.toDouble()
                            confN++
                        }
                        if (strip !== cropBitmap && !strip.isRecycled) strip.recycle()
                    }
                    retriedEnhanced = anyRetry
                    val joined = if (isCjk) lineTexts.joinToString("") else lineTexts.joinToString("\n")
                    val avgConf = if (confN > 0) (confSum / confN).toFloat() else 0f
                    if (joined.isNotBlank()) {
                        joined to avgConf
                    } else {
                        val (fbText, fbConf, fbRetry) = recognizeBitmapWithRetry(
                            bitmap = cropBitmap,
                            env = env,
                            session = session,
                            vocab = vocab,
                            isArabicModel = isArabicModel,
                            autoRotate = autoRotate && !verticalBubble,
                        )
                        retriedEnhanced = fbRetry
                        fbText to fbConf
                    }
                } else {
                    strips.forEach { if (it !== cropBitmap && !it.isRecycled) it.recycle() }
                    val (t, c, r) = recognizeBitmapWithRetry(
                        bitmap = cropBitmap,
                        env = env,
                        session = session,
                        vocab = vocab,
                        isArabicModel = isArabicModel,
                        autoRotate = autoRotate && !verticalBubble,
                    )
                    retriedEnhanced = r
                    t to c
                }
            } else {
                val (t, c, r) = recognizeBitmapWithRetry(
                    bitmap = cropBitmap,
                    env = env,
                    session = session,
                    vocab = vocab,
                    isArabicModel = isArabicModel,
                    autoRotate = autoRotate && !verticalBubble,
                )
                retriedEnhanced = r
                t to c
            }

            val elapsedMs = System.currentTimeMillis() - startMs
            return mapOf(
                "text" to bestResult.first,
                "confidence" to bestResult.second.toDouble(),
                "timeMs" to elapsedMs,
                "modelId" to modelId,
                "lineCount" to lineCount,
                "retriedEnhanced" to retriedEnhanced,
            )
        } finally {
            if (cropBitmap != null && cropBitmap !== decoded && !cropBitmap.isRecycled) {
                cropBitmap.recycle()
            }
        }
    }

    private fun recognizeBitmapWithRetry(
        bitmap: Bitmap,
        env: OrtEnvironment,
        session: OrtSession,
        vocab: List<String>,
        isArabicModel: Boolean,
        autoRotate: Boolean,
    ): Triple<String, Float, Boolean> {
        var oriented = bitmap
        var createdOriented = false
        if (autoRotate && bitmap.width >= 32 && bitmap.height >= 12) {
            val shouldFlip = checkUpsideDownIfInstalled(bitmap)
            if (shouldFlip) {
                val matrix = Matrix().apply { postRotate(180f) }
                oriented = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
                createdOriented = true
            }
        }
        try {
            val (rawText, rawConf) = runCtcSingleLine(oriented, env, session, vocab, isArabicModel)
            if (rawText.isNotBlank() && rawConf >= RETRY_CONF_THRESHOLD) {
                return Triple(rawText, rawConf, false)
            }
            // Retry with polarity-normalized, contrast-stretched bitmap for white-on-dark
            // or screentone-overlay dialogue bubbles.
            val enhanced = buildEnhancedOcrBitmap(oriented)
            return try {
                val (enhText, enhConf) = runCtcSingleLine(enhanced, env, session, vocab, isArabicModel)
                if (enhText.isNotBlank() && (rawText.isBlank() || enhConf > rawConf)) {
                    Triple(enhText, enhConf, true)
                } else {
                    Triple(rawText, rawConf, true)
                }
            } finally {
                if (!enhanced.isRecycled) enhanced.recycle()
            }
        } finally {
            if (createdOriented && !oriented.isRecycled) oriented.recycle()
        }
    }

    private fun runCtcSingleLine(
        bitmap: Bitmap,
        env: OrtEnvironment,
        session: OrtSession,
        vocab: List<String>,
        isArabicModel: Boolean,
    ): Pair<String, Float> {
        val aspect = bitmap.width.toDouble() / max(1, bitmap.height).toDouble()
        val targetW = (PPOCR_HEIGHT * aspect).roundToInt().coerceIn(PPOCR_MIN_WIDTH, PPOCR_MAX_WIDTH)
        val resized = Bitmap.createScaledBitmap(bitmap, targetW, PPOCR_HEIGHT, true)
        try {
            val hw = PPOCR_HEIGHT * targetW
            val pixels = IntArray(hw)
            resized.getPixels(pixels, 0, targetW, 0, 0, targetW, PPOCR_HEIGHT)

            val inputEntry = session.inputInfo.entries.firstOrNull()
                ?: throw IOException("Recognizer model exposes no inputs")
            val inputName = inputEntry.key
            val inputInfo = inputEntry.value.info as? TensorInfo
            val useFp16 = inputInfo?.type == OnnxJavaType.FLOAT16
            val inputShape = longArrayOf(1, 3, PPOCR_HEIGHT.toLong(), targetW.toLong())

            val inputTensor = if (useFp16) {
                val shortBuf = ByteBuffer.allocateDirect(3 * hw * 2)
                    .order(ByteOrder.nativeOrder())
                    .asShortBuffer()
                for (i in 0 until hw) {
                    val p = pixels[i]
                    val r = (((p shr 16) and 0xFF) / 255.0f - 0.5f) / 0.5f
                    val g = (((p shr 8) and 0xFF) / 255.0f - 0.5f) / 0.5f
                    val b = ((p and 0xFF) / 255.0f - 0.5f) / 0.5f
                    shortBuf.put(i, floatToHalf(r))
                    shortBuf.put(hw + i, floatToHalf(g))
                    shortBuf.put(2 * hw + i, floatToHalf(b))
                }
                shortBuf.rewind()
                OnnxTensor.createTensor(env, shortBuf, inputShape, OnnxJavaType.FLOAT16)
            } else {
                val floatBuf = ByteBuffer.allocateDirect(3 * hw * 4)
                    .order(ByteOrder.nativeOrder())
                    .asFloatBuffer()
                for (i in 0 until hw) {
                    val p = pixels[i]
                    val r = (((p shr 16) and 0xFF) / 255.0f - 0.5f) / 0.5f
                    val g = (((p shr 8) and 0xFF) / 255.0f - 0.5f) / 0.5f
                    val b = ((p and 0xFF) / 255.0f - 0.5f) / 0.5f
                    floatBuf.put(i, r)
                    floatBuf.put(hw + i, g)
                    floatBuf.put(2 * hw + i, b)
                }
                floatBuf.rewind()
                OnnxTensor.createTensor(env, floatBuf, inputShape)
            }

            val (decodedText, conf) = inputTensor.use { tensor ->
                synchronized(sessionLock) {
                    session.run(mapOf(inputName to tensor)).use { result ->
                        var outTensor: OnnxTensor? = null
                        for (entry in result) {
                            if (entry.key == "fetch_name_0" || outTensor == null) {
                                outTensor = entry.value as? OnnxTensor
                                if (entry.key == "fetch_name_0") break
                            }
                        }
                        val ot = outTensor ?: throw IOException("Missing recognizer output tensor")
                        val outInfo = ot.info
                        val shape = outInfo.shape
                        if (shape.size < 3) {
                            throw IOException("Unexpected PP-OCR output rank: ${shape.size}")
                        }
                        decodeCtcOutput(
                            ot,
                            outInfo.type == OnnxJavaType.FLOAT16,
                            shape[1].toInt(),
                            shape[2].toInt(),
                            vocab,
                        )
                    }
                }
            }
            // Verified on ARM64 ORT 1.32.0: ppocr-v5-ar-rec emits visually LTR Arabic.
            val logicalText = if (isArabicModel && decodedText.isNotEmpty()) {
                decodedText.reversed()
            } else {
                decodedText
            }
            return logicalText to conf
        } finally {
            if (resized !== bitmap && !resized.isRecycled) resized.recycle()
        }
    }

    /** Optional 0°/180° textline flip detector via PP-LCNet_x1_0_textline_ori.onnx. */
    private fun checkUpsideDownIfInstalled(bitmap: Bitmap): Boolean {
        return try {
            val oriFile = File(modelFolder(ORI_MODEL_ID), ORI_FILE)
            if (!oriFile.exists() || !oriFile.isFile) return false
            val (env, session) = getOrLoadSession(ORI_MODEL_ID, resolveInsideModelsDir(oriFile))
            val resized = Bitmap.createScaledBitmap(bitmap, ORI_WIDTH, ORI_HEIGHT, true)
            try {
                val hw = ORI_WIDTH * ORI_HEIGHT
                val pixels = IntArray(hw)
                resized.getPixels(pixels, 0, ORI_WIDTH, 0, 0, ORI_WIDTH, ORI_HEIGHT)
                val floatBuf = ByteBuffer.allocateDirect(3 * hw * 4)
                    .order(ByteOrder.nativeOrder())
                    .asFloatBuffer()
                for (i in 0 until hw) {
                    val p = pixels[i]
                    val r = (((p shr 16) and 0xFF) / 255.0f - 0.485f) / 0.229f
                    val g = (((p shr 8) and 0xFF) / 255.0f - 0.456f) / 0.224f
                    val b = ((p and 0xFF) / 255.0f - 0.406f) / 0.225f
                    floatBuf.put(i, r)
                    floatBuf.put(hw + i, g)
                    floatBuf.put(2 * hw + i, b)
                }
                floatBuf.rewind()
                val inputName = session.inputInfo.keys.firstOrNull() ?: return false
                OnnxTensor.createTensor(
                    env,
                    floatBuf,
                    longArrayOf(1, 3, ORI_HEIGHT.toLong(), ORI_WIDTH.toLong()),
                ).use { tensor ->
                    synchronized(sessionLock) {
                        session.run(mapOf(inputName to tensor)).use { result ->
                            val ot = result.firstOrNull()?.value as? OnnxTensor ?: return false
                            val fb = ot.floatBuffer ?: return false
                            fb.rewind()
                            if (fb.remaining() < 2) return false
                            val p0 = fb.get(0)
                            val p180 = fb.get(1)
                            p180 > p0 && p180 >= 0.70f
                        }
                    }
                }
            } finally {
                if (resized !== bitmap && !resized.isRecycled) resized.recycle()
            }
        } catch (_: Throwable) {
            false
        }
    }

    /** Estimates background polarity from border pixels and builds a high-contrast dark-on-white retry bitmap. */
    private fun buildEnhancedOcrBitmap(src: Bitmap): Bitmap {
        val w = src.width
        val h = src.height
        val pixels = IntArray(w * h)
        src.getPixels(pixels, 0, w, 0, 0, w, h)

        var borderSum = 0.0
        var borderCount = 0
        for (x in 0 until w) {
            borderSum += pixelLum(pixels[x])
            borderSum += pixelLum(pixels[(h - 1) * w + x])
            borderCount += 2
        }
        val bgIsDark = (borderSum / max(1, borderCount)) < 120.0

        var minL = 255f
        var maxL = 0f
        val lums = FloatArray(pixels.size)
        for (i in pixels.indices) {
            val l = pixelLum(pixels[i])
            val norm = if (bgIsDark) 255f - l else l
            lums[i] = norm
            if (norm < minL) minL = norm
            if (norm > maxL) maxL = norm
        }
        val span = (maxL - minL).coerceAtLeast(1f)
        for (i in pixels.indices) {
            val stretched = (((lums[i] - minL) / span) * 255f).roundToInt().coerceIn(0, 255)
            // Soft S-curve around midtone keeps anti-aliased strokes crisp while suppressing screentone noise.
            val g = if (stretched > 205) 255 else if (stretched < 65) 0 else stretched
            pixels[i] = Color.rgb(g, g, g)
        }
        return Bitmap.createBitmap(pixels, w, h, Bitmap.Config.ARGB_8888)
    }

    private fun pixelLum(p: Int): Float {
        val r = (p shr 16) and 0xFF
        val g = (p shr 8) and 0xFF
        val b = p and 0xFF
        return r * 0.299f + g * 0.587f + b * 0.114f
    }

    /** Splits a multi-line horizontal speech bubble crop into individual line bitmaps (top → bottom). */
    private fun splitHorizontalLines(src: Bitmap): List<Bitmap> {
        val w = src.width
        val h = src.height
        if (w < 20 || h < 36) return emptyList()
        val pixels = IntArray(w * h)
        src.getPixels(pixels, 0, w, 0, 0, w, h)

        // Border mean luminance tells us whether glyphs are dark-on-light or light-on-dark.
        var borderSum = 0.0
        var borderN = 0
        for (x in 0 until w step max(1, w / 32)) {
            borderSum += pixelLum(pixels[x])
            borderSum += pixelLum(pixels[(h - 1) * w + x])
            borderN += 2
        }
        val bgLum = (borderSum / max(1, borderN)).toFloat()
        val inkDelta = 42f

        val rowInk = IntArray(h)
        for (y in 0 until h) {
            var count = 0
            val rowOff = y * w
            for (x in 0 until w) {
                if (kotlin.math.abs(pixelLum(pixels[rowOff + x]) - bgLum) >= inkDelta) count++
            }
            rowInk[y] = count
        }

        val minInkPerRow = max(2, (w * 0.02f).roundToInt())
        val rawBands = ArrayList<IntRange>()
        var inBand = false
        var bandStart = 0
        for (y in 0 until h) {
            val active = rowInk[y] >= minInkPerRow
            if (active && !inBand) {
                inBand = true
                bandStart = y
            } else if (!active && inBand) {
                inBand = false
                if (y - bandStart >= 5) rawBands.add(bandStart until y)
            }
        }
        if (inBand && h - bandStart >= 5) rawBands.add(bandStart until h)
        if (rawBands.size <= 1) return emptyList()

        // Merge tiny vertical gaps (diacritics / broken strokes) shorter than 4 px.
        val merged = ArrayList<IntRange>()
        for (band in rawBands) {
            if (merged.isEmpty()) {
                merged.add(band)
            } else {
                val prev = merged.last()
                if (band.first - prev.last <= 4) {
                    merged[merged.size - 1] = prev.first..band.last
                } else {
                    merged.add(band)
                }
            }
        }
        if (merged.size <= 1 || merged.size > 14) return emptyList()

        val pad = 4
        return merged.map { range ->
            val top = (range.first - pad).coerceAtLeast(0)
            val bottom = (range.last + 1 + pad).coerceAtMost(h)
            Bitmap.createBitmap(src, 0, top, w, max(1, bottom - top))
        }
    }

    /** Splits a vertical CJK manga bubble into column strips ordered right-to-left. */
    private fun splitVerticalColumnsRtl(src: Bitmap): List<Bitmap> {
        val w = src.width
        val h = src.height
        if (w < 36 || h < 20) return emptyList()
        val pixels = IntArray(w * h)
        src.getPixels(pixels, 0, w, 0, 0, w, h)

        var borderSum = 0.0
        var borderN = 0
        for (y in 0 until h step max(1, h / 32)) {
            borderSum += pixelLum(pixels[y * w])
            borderSum += pixelLum(pixels[y * w + w - 1])
            borderN += 2
        }
        val bgLum = (borderSum / max(1, borderN)).toFloat()
        val inkDelta = 42f

        val colInk = IntArray(w)
        for (x in 0 until w) {
            var count = 0
            for (y in 0 until h) {
                if (kotlin.math.abs(pixelLum(pixels[y * w + x]) - bgLum) >= inkDelta) count++
            }
            colInk[x] = count
        }

        val minInkPerCol = max(2, (h * 0.025f).roundToInt())
        val rawBands = ArrayList<IntRange>()
        var inBand = false
        var start = 0
        for (x in 0 until w) {
            val active = colInk[x] >= minInkPerCol
            if (active && !inBand) {
                inBand = true
                start = x
            } else if (!active && inBand) {
                inBand = false
                if (x - start >= 6) rawBands.add(start until x)
            }
        }
        if (inBand && w - start >= 6) rawBands.add(start until w)
        if (rawBands.size <= 1 || rawBands.size > 10) return emptyList()

        val pad = 4
        return rawBands.asReversed().map { range ->
            val left = (range.first - pad).coerceAtLeast(0)
            val right = (range.last + 1 + pad).coerceAtMost(w)
            val col = Bitmap.createBitmap(src, left, 0, max(1, right - left), h)
            // Rotate vertical column 90° CCW so horizontal PP-OCR reads top-to-bottom.
            val matrix = Matrix().apply { postRotate(-90f) }
            val rotated = Bitmap.createBitmap(col, 0, 0, col.width, col.height, matrix, true)
            if (rotated !== col && !col.isRecycled) col.recycle()
            rotated
        }
    }

    private fun resolveDictFile(folder: File, dictPathArg: String?): File {
        if (!dictPathArg.isNullOrEmpty()) {
            val candidate = File(dictPathArg)
            val resolved = if (candidate.isAbsolute) {
                resolveInsideModelsDir(candidate)
            } else {
                resolveInsideModelsDir(File(folder, dictPathArg))
            }
            if (!resolved.exists()) {
                throw ModelMissingException("Dictionary file not found: ${resolved.name}")
            }
            return resolved
        }
        val candidates = listOf("dict.txt", "ppocrv6_dict.txt", "inference.yml")
        for (name in candidates) {
            val f = File(folder, name)
            if (f.exists()) return resolveInsideModelsDir(f)
        }
        val anyTxt = folder.listFiles()?.firstOrNull {
            it.isFile && (it.name.endsWith(".txt") || it.name.endsWith(".yml"))
        } ?: throw ModelMissingException("No CTC dictionary found in ${folder.name}")
        return resolveInsideModelsDir(anyTxt)
    }

    /** Exact PaddleOCR CTC vocabulary: ["blank"] + dictLines + [" "].
     * Supports both plain `dict.txt` and PaddleOCR v6 `inference.yml` (`character_dict:`).
     */
    private fun loadCtcVocab(dictFile: File): List<String> {
        val lines = dictFile.readLines(Charsets.UTF_8)
        if (dictFile.name.endsWith(".yml", ignoreCase = true) ||
            dictFile.name.endsWith(".yaml", ignoreCase = true)
        ) {
            val vocab = ArrayList<String>(lines.size + 2)
            vocab.add("") // index 0 = CTC blank
            var inDict = false
            for (rawLine in lines) {
                val trimmed = rawLine.trimEnd('\r')
                if (!inDict) {
                    if (trimmed.trim() == "character_dict:") {
                        inDict = true
                    }
                    continue
                }
                val item = trimmed.trimStart()
                if (!item.startsWith("- ")) {
                    if (item.isNotEmpty() && !item.startsWith("#")) break
                    continue
                }
                val scalar = item.substring(2)
                vocab.add(unquoteYamlScalar(scalar))
            }
            vocab.add(" ")
            return vocab
        }
        val vocab = ArrayList<String>(lines.size + 2)
        vocab.add("") // index 0 = CTC blank
        for (line in lines) {
            vocab.add(line.trimEnd('\r'))
        }
        vocab.add(" ")
        return vocab
    }

    private fun unquoteYamlScalar(raw: String): String {
        val s = raw.trimEnd()
        if (s.length >= 2 && s.startsWith("'") && s.endsWith("'")) {
            return s.substring(1, s.length - 1).replace("''", "'")
        }
        if (s.length >= 2 && s.startsWith("\"") && s.endsWith("\"")) {
            return s.substring(1, s.length - 1)
                .replace("\\\"", "\"")
                .replace("\\\\", "\\")
        }
        return s
    }

    private fun decodeCtcOutput(
        output: OnnxTensor,
        isFp16: Boolean,
        timeSteps: Int,
        vocabSize: Int,
        vocab: List<String>,
    ): Pair<String, Float> {
        val sb = StringBuilder()
        var prevIdx = -1
        var confSum = 0.0
        var confCount = 0

        val shortBuf: ShortBuffer? = if (isFp16) output.shortBuffer else null
        val floatBuf: FloatBuffer? = if (!isFp16) output.floatBuffer else null
        shortBuf?.rewind()
        floatBuf?.rewind()

        fun readVal(offset: Int): Float {
            return if (isFp16) {
                halfToFloat(shortBuf!!.get(offset))
            } else {
                floatBuf!!.get(offset)
            }
        }

        for (t in 0 until timeSteps) {
            val rowOffset = t * vocabSize
            var bestIdx = 0
            var bestVal = Float.NEGATIVE_INFINITY
            var minVal = Float.POSITIVE_INFINITY
            var sumRaw = 0.0
            for (v in 0 until vocabSize) {
                val valF = readVal(rowOffset + v)
                if (valF > bestVal) {
                    bestVal = valF
                    bestIdx = v
                }
                if (valF < minVal) minVal = valF
                sumRaw += valF.toDouble()
            }

            if (bestIdx != 0 && bestIdx != prevIdx && bestIdx < vocab.size) {
                sb.append(vocab[bestIdx])
                val prob = if (minVal >= -0.01f && bestVal <= 1.01f && sumRaw in 0.90..1.10) {
                    bestVal.coerceIn(0f, 1f)
                } else {
                    var sumExp = 0.0
                    for (v in 0 until vocabSize) {
                        sumExp += exp((readVal(rowOffset + v) - bestVal).toDouble())
                    }
                    if (sumExp > 0.0) (1.0 / sumExp).toFloat().coerceIn(0f, 1f) else 0f
                }
                confSum += prob.toDouble()
                confCount++
            }
            prevIdx = bestIdx
        }

        val meanConf = if (confCount > 0) (confSum / confCount).toFloat() else 0f
        return sb.toString() to meanConf
    }

    private fun runSegmentBubble(
        bytes: ByteArray,
        modelId: String,
        filename: String,
    ): Map<String, Any> {
        val startMs = System.currentTimeMillis()
        val modelFile = resolveInsideModelsDir(File(modelFolder(modelId), filename))
        val (env, session) = getOrLoadSession(modelId, modelFile)

        val origBitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
            ?: throw IOException("Failed to decode image bytes")
        var letterboxed: Bitmap? = null
        var scaled: Bitmap? = null
        try {
            val origW = origBitmap.width
            val origH = origBitmap.height
            if (origW <= 0 || origH <= 0) throw IOException("Empty image dimensions")

            val scale = min(
                BUBBLE_POP_WIDTH.toFloat() / origW.toFloat(),
                BUBBLE_POP_HEIGHT.toFloat() / origH.toFloat(),
            )
            val drawW = max(1, (origW * scale).roundToInt())
            val drawH = max(1, (origH * scale).roundToInt())
            val padX = (BUBBLE_POP_WIDTH - drawW) / 2f
            val padY = (BUBBLE_POP_HEIGHT - drawH) / 2f

            scaled = Bitmap.createScaledBitmap(origBitmap, drawW, drawH, true)
            letterboxed = Bitmap.createBitmap(BUBBLE_POP_WIDTH, BUBBLE_POP_HEIGHT, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(letterboxed)
            canvas.drawColor(Color.WHITE)
            canvas.drawBitmap(scaled, padX, padY, Paint(Paint.FILTER_BITMAP_FLAG))

            val hw = BUBBLE_POP_HEIGHT * BUBBLE_POP_WIDTH
            val pixels = IntArray(hw)
            letterboxed.getPixels(pixels, 0, BUBBLE_POP_WIDTH, 0, 0, BUBBLE_POP_WIDTH, BUBBLE_POP_HEIGHT)

            val inputEntry = session.inputInfo.entries.firstOrNull()
                ?: throw IOException("BubblePop model exposes no inputs")
            val inputName = inputEntry.key
            val inputInfo = inputEntry.value.info as? TensorInfo
            val useFp16 = inputInfo?.type == OnnxJavaType.FLOAT16
            val shape = longArrayOf(1, BUBBLE_POP_HEIGHT.toLong(), BUBBLE_POP_WIDTH.toLong(), 1)

            val inputTensor = if (useFp16) {
                val shortBuf = ByteBuffer.allocateDirect(hw * 2)
                    .order(ByteOrder.nativeOrder())
                    .asShortBuffer()
                for (i in 0 until hw) {
                    val p = pixels[i]
                    val gray = 0.299f * ((p shr 16) and 0xFF) +
                        0.587f * ((p shr 8) and 0xFF) +
                        0.114f * (p and 0xFF)
                    val norm = (gray / 255.0f - 0.449f) / 0.226f
                    shortBuf.put(i, floatToHalf(norm))
                }
                shortBuf.rewind()
                OnnxTensor.createTensor(env, shortBuf, shape, OnnxJavaType.FLOAT16)
            } else {
                val floatBuf = ByteBuffer.allocateDirect(hw * 4)
                    .order(ByteOrder.nativeOrder())
                    .asFloatBuffer()
                for (i in 0 until hw) {
                    val p = pixels[i]
                    val gray = 0.299f * ((p shr 16) and 0xFF) +
                        0.587f * ((p shr 8) and 0xFF) +
                        0.114f * (p and 0xFF)
                    val norm = (gray / 255.0f - 0.449f) / 0.226f
                    floatBuf.put(i, norm)
                }
                floatBuf.rewind()
                OnnxTensor.createTensor(env, floatBuf, shape)
            }

            var positivePixels = 0
            var confSumPositive = 0.0
            var confSumAll = 0.0

            inputTensor.use { tensor ->
                synchronized(sessionLock) {
                    session.run(mapOf(inputName to tensor)).use { result ->
                        var logitsTensor: OnnxTensor? = null
                        for (entry in result) {
                            if (entry.key == "logits" || logitsTensor == null) {
                                logitsTensor = entry.value as? OnnxTensor
                                if (entry.key == "logits") break
                            }
                        }
                        val ot = logitsTensor ?: throw IOException("Missing BubblePop 'logits' output tensor")
                        val isOutFp16 = ot.info.type == OnnxJavaType.FLOAT16
                        val outShorts = if (isOutFp16) ot.shortBuffer else null
                        val outFloats = if (!isOutFp16) ot.floatBuffer else null
                        outShorts?.rewind()
                        outFloats?.rewind()

                        for (i in 0 until hw) {
                            val base = i * 3
                            val maskLogit = if (isOutFp16) halfToFloat(outShorts!!.get(base)) else outFloats!!.get(base)
                            val confLogit = if (isOutFp16) halfToFloat(outShorts!!.get(base + 2)) else outFloats!!.get(base + 2)
                            val maskProb = sigmoid(maskLogit)
                            val confProb = sigmoid(confLogit)
                            confSumAll += confProb.toDouble()
                            if (maskProb > 0.5f) {
                                positivePixels++
                                confSumPositive += confProb.toDouble()
                            }
                        }
                    }
                }
            }

            val coverageRatio = if (hw > 0) positivePixels.toDouble() / hw.toDouble() else 0.0
            val confidence = if (positivePixels > 0) {
                confSumPositive / positivePixels.toDouble()
            } else if (hw > 0) {
                confSumAll / hw.toDouble()
            } else {
                0.0
            }
            val elapsedMs = System.currentTimeMillis() - startMs

            return mapOf(
                "width" to origW,
                "height" to origH,
                "maskWidth" to BUBBLE_POP_WIDTH,
                "maskHeight" to BUBBLE_POP_HEIGHT,
                "confidence" to confidence,
                "coverageRatio" to coverageRatio,
                "timeMs" to elapsedMs,
            )
        } finally {
            if (scaled != null && scaled !== origBitmap && !scaled.isRecycled) {
                scaled.recycle()
            }
            if (letterboxed != null && !letterboxed.isRecycled) {
                letterboxed.recycle()
            }
            if (!origBitmap.isRecycled) {
                origBitmap.recycle()
            }
        }
    }

    private fun sigmoid(x: Float): Float {
        val clamped = x.coerceIn(-40f, 40f)
        return (1.0 / (1.0 + exp(-clamped.toDouble()))).toFloat()
    }

    /**
     * Converts IEEE 754 binary32 float to binary16 half-precision bit pattern stored in a Short.
     */
    private fun floatToHalf(value: Float): Short {
        val fBits = java.lang.Float.floatToIntBits(value)
        val sign = (fBits ushr 16) and 0x8000
        val valAbs = fBits and 0x7FFFFFFF
        if (valAbs >= 0x47800000) { // Inf / NaN / overflow
            return if (valAbs > 0x7F800000) {
                (sign or 0x7E00).toShort() // quiet NaN
            } else {
                (sign or 0x7C00).toShort() // Inf
            }
        }
        if (valAbs >= 0x38800000) { // normalized half
            val rounded = valAbs + 0x00000FFF + ((valAbs ushr 13) and 1)
            if (rounded >= 0x47800000) {
                return (sign or 0x7C00).toShort()
            }
            return (sign or ((rounded - 0x38000000) ushr 13)).toShort()
        }
        if (valAbs < 0x33000000) { // underflow to signed zero
            return sign.toShort()
        }
        // subnormal half (round-to-nearest-even)
        val expShift = 126 - (valAbs ushr 23)
        val mant = (valAbs and 0x007FFFFF) or 0x00800000
        val mask = (1 shl expShift) - 1
        val halfBit = 1 shl (expShift - 1)
        val rem = mant and mask
        var shifted = mant ushr expShift
        if (rem > halfBit || (rem == halfBit && (shifted and 1) == 1)) {
            shifted++
        }
        return (sign or shifted).toShort()
    }

    /**
     * Converts IEEE 754 binary16 half-precision bit pattern stored in a Short to binary32 float.
     */
    private fun halfToFloat(bits: Short): Float {
        val hBits = bits.toInt() and 0xFFFF
        val sign = (hBits and 0x8000) shl 16
        val exp = (hBits ushr 10) and 0x1F
        var mant = hBits and 0x03FF
        return when (exp) {
            0 -> {
                if (mant == 0) {
                    java.lang.Float.intBitsToFloat(sign)
                } else {
                    var e = -14
                    while ((mant and 0x0400) == 0) {
                        mant = mant shl 1
                        e--
                    }
                    mant = mant and 0x03FF
                    java.lang.Float.intBitsToFloat(sign or ((e + 127) shl 23) or (mant shl 13))
                }
            }
            31 -> {
                val mantBits = if (mant != 0) 0x00400000 or (mant shl 13) else 0
                java.lang.Float.intBitsToFloat(sign or 0x7F800000 or mantBits)
            }
            else -> {
                java.lang.Float.intBitsToFloat(sign or ((exp + 112) shl 23) or (mant shl 13))
            }
        }
    }

    private class ModelMissingException(message: String) : Exception(message)
    private class ChecksumMismatchException(message: String) : Exception(message)
}
