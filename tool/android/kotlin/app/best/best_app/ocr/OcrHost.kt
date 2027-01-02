package app.best.best_app.ocr

import android.content.Context
import android.graphics.BitmapFactory
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Bridges Android ML Kit OCR and Translation to Flutter through MethodChannel.
 */
class OcrHost(private val context: Context) : MethodChannel.MethodCallHandler {

    companion object {
        private const val CHANNEL = "app.best/ocr"
        private const val TAG = "BestOcrHost"
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val ocrManager = OcrManager()
    private val translateManager = TranslateEngineManager()

    fun attach(messenger: BinaryMessenger) {
        val channel = MethodChannel(messenger, CHANNEL)
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "recognizeBubbles" -> {
                val bytes = call.argument<ByteArray>("bytes")
                val script = call.argument<String>("script")
                if (bytes == null || bytes.isEmpty()) {
                    result.error("INVALID_ARGS", "Missing image bytes", null)
                    return
                }

                scope.launch {
                    var decoded: android.graphics.Bitmap? = null
                    try {
                        decoded = withContext(Dispatchers.IO) {
                            BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                        }
                        val bitmap = decoded
                        if (bitmap == null) {
                            Log.w(TAG, "recognizeBubbles: decode failed (${bytes.size} bytes)")
                            result.error("DECODE_FAILED", "Failed to decode bitmap from bytes", null)
                            return@launch
                        }

                        val outcome = ocrManager.processBitmap(bitmap, script)
                        val response = mapOf(
                            "ok" to outcome.ok,
                            "width" to bitmap.width,
                            "height" to bitmap.height,
                            "bubbles" to outcome.bubbles
                        )
                        Log.i(
                            TAG,
                            "recognizeBubbles: ok=${outcome.ok} size=${bitmap.width}x${bitmap.height} bubbles=${outcome.bubbles.size} script=$script"
                        )
                        result.success(response)
                    } catch (e: Exception) {
                        Log.w(TAG, "recognizeBubbles failed: ${e.message}")
                        result.error("OCR_ERROR", e.message, null)
                    } finally {
                        val bitmap = decoded
                        if (bitmap != null && !bitmap.isRecycled) bitmap.recycle()
                    }
                }
            }

            "translateText" -> {
                val text = call.argument<String>("text") ?: ""
                val sourceLang = call.argument<String>("sourceLang") ?: "en"
                val allowOnlineFallback = call.argument<Boolean>("allowOnlineFallback") ?: false
                scope.launch {
                    try {
                        val translated = translateManager.translate(
                            text = text,
                            sourceLang = sourceLang,
                            allowOnlineFallback = allowOnlineFallback
                        )
                        result.success(translated)
                    } catch (e: Exception) {
                        result.error("TRANSLATE_ERROR", e.message, null)
                    }
                }
            }

            "isModelDownloaded" -> {
                val sourceLang = call.argument<String>("sourceLang") ?: "en"
                scope.launch {
                    val downloaded = try {
                        translateManager.isModelDownloaded(sourceLang)
                    } catch (e: Exception) {
                        Log.w(TAG, "isModelDownloaded($sourceLang) failed: ${e.message}")
                        false
                    }
                    result.success(downloaded)
                }
            }

            "downloadModel" -> {
                val sourceLang = call.argument<String>("sourceLang") ?: "en"
                scope.launch {
                    val success = try {
                        translateManager.downloadModel(
                            force = call.argument<Boolean>("force") ?: false,
                            sourceLang = sourceLang
                        )
                    } catch (e: Exception) {
                        Log.w(TAG, "downloadModel($sourceLang) failed: ${e.message}")
                        false
                    }
                    result.success(success)
                }
            }

            "shouldSliceWebtoon" -> {
                val bytes = call.argument<ByteArray>("bytes") ?: byteArrayOf()
                val should = app.best.best_app.webtoon.WebtoonDecoder.shouldSlice(bytes)
                result.success(should)
            }

            "sliceWebtoon" -> {
                val bytes = call.argument<ByteArray>("bytes")
                val pageId = call.argument<String>("pageId") ?: "page_${System.currentTimeMillis()}"
                if (bytes == null || bytes.isEmpty()) {
                    result.error("INVALID_ARGS", "Missing image bytes", null)
                    return
                }
                scope.launch {
                    try {
                        val slices = withContext(Dispatchers.IO) {
                            app.best.best_app.webtoon.WebtoonDecoder.sliceImage(bytes, context.cacheDir, pageId)
                        }
                        val mapped = slices.map {
                            mapOf(
                                "index" to it.index,
                                "top" to it.top,
                                "height" to it.height,
                                "width" to it.width,
                                "filePath" to it.filePath
                            )
                        }
                        result.success(mapped)
                    } catch (e: Exception) {
                        result.error("SLICE_ERROR", e.message, null)
                    }
                }
            }

            else -> result.notImplemented()
        }
    }
}
