package app.best.best_app

import android.graphics.BitmapFactory
import android.os.Handler
import android.os.Looper
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.japanese.JapaneseTextRecognizerOptions
import com.google.mlkit.vision.text.korean.KoreanTextRecognizerOptions
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val ocrExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.best/ocr"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "recognizePage" -> {
                    val filePath = call.argument<String>("filePath")
                    val script = call.argument<String>("script") ?: "latin"
                    if (filePath.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "filePath is required", null)
                        return@setMethodCallHandler
                    }
                    recognizePage(filePath, script, result)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun recognizePage(
        filePath: String,
        script: String,
        result: MethodChannel.Result
    ) {
        ocrExecutor.execute {
            val file = File(filePath)
            if (!file.exists()) {
                mainHandler.post {
                    result.error("FILE_NOT_FOUND", "Image file does not exist: $filePath", null)
                }
                return@execute
            }

            val bitmap = BitmapFactory.decodeFile(filePath)
            if (bitmap == null) {
                mainHandler.post {
                    result.error("DECODE_FAILED", "Could not decode image: $filePath", null)
                }
                return@execute
            }

            val imageWidth = bitmap.width
            val imageHeight = bitmap.height
            val inputImage = InputImage.fromBitmap(bitmap, 0)
            val recognizer = when (script.lowercase()) {
                "ja", "jp", "japanese" -> TextRecognition.getClient(
                    JapaneseTextRecognizerOptions.Builder().build()
                )
                "ko", "kr", "korean" -> TextRecognition.getClient(
                    KoreanTextRecognizerOptions.Builder().build()
                )
                else -> TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
            }

            recognizer.process(inputImage)
                .addOnSuccessListener { visionText ->
                    val blocks = ArrayList<Map<String, Any>>()
                    for (block in visionText.textBlocks) {
                        val box = block.boundingBox ?: continue
                        val text = block.text.trim()
                        if (text.isEmpty()) continue
                        blocks.add(
                            mapOf(
                                "text" to text,
                                "left" to box.left,
                                "top" to box.top,
                                "right" to box.right,
                                "bottom" to box.bottom,
                                "imageWidth" to imageWidth,
                                "imageHeight" to imageHeight
                            )
                        )
                    }
                    recognizer.close()
                    bitmap.recycle()
                    mainHandler.post { result.success(blocks) }
                }
                .addOnFailureListener { error ->
                    recognizer.close()
                    bitmap.recycle()
                    mainHandler.post {
                        result.error("OCR_FAILED", error.message ?: "ML Kit OCR failed", null)
                    }
                }
        }
    }

    override fun onDestroy() {
        ocrExecutor.shutdown()
        super.onDestroy()
    }
}
