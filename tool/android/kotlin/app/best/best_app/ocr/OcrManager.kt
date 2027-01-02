package app.best.best_app.ocr

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Rect
import android.util.Log
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.Text
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions
import com.google.mlkit.vision.text.japanese.JapaneseTextRecognizerOptions
import com.google.mlkit.vision.text.korean.KoreanTextRecognizerOptions
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import java.util.concurrent.TimeUnit

/**
 * Android OCR engine using ML Kit multi-script text recognition (Latin,
 * Japanese, Korean) with image tiling and bubble color sampling.
 */
class OcrManager {

    private val latinRecognizer: TextRecognizer by lazy {
        TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
    }

    private val japaneseRecognizer: TextRecognizer by lazy {
        TextRecognition.getClient(JapaneseTextRecognizerOptions.Builder().build())
    }

    private val koreanRecognizer: TextRecognizer by lazy {
        TextRecognition.getClient(KoreanTextRecognizerOptions.Builder().build())
    }

    private val chineseRecognizer: TextRecognizer by lazy {
        TextRecognition.getClient(ChineseTextRecognizerOptions.Builder().build())
    }

    private fun resolveScript(hint: String?): String? = when (hint?.lowercase()?.trim()) {
        "ja", "jp", "japanese", "jpn" -> "ja"
        "ko", "kr", "korean", "kor" -> "ko"
        "zh", "zh-hans", "zh-hant", "zh-cn", "zh-tw", "zh-hk", "chinese", "zho" -> "zh"
        "en", "latin", "eng" -> "en"
        else -> null
    }

    private fun recognizerFor(script: String): TextRecognizer = when (script) {
        "ja" -> japaneseRecognizer
        "ko" -> koreanRecognizer
        "zh" -> chineseRecognizer
        else -> latinRecognizer
    }

    companion object {
        private const val TAG = "BestOcr"
        const val OCR_TILE_THRESHOLD_PX = 2500
        const val OCR_TILE_HEIGHT_PX = 1600
        const val OCR_TILE_OVERLAP_PX = 250

        // Recognition quality plateaus well below a raw 3–4K scan width, while
        // the bitmap copy and ML Kit inference keep getting slower. Downscale
        // only for recognition, then scale the boxes back to image space.
        const val OCR_MAX_RECOGNITION_WIDTH = 1600

        // A stuck ML Kit task must not leave a page spinning on "Translating…"
        // forever; after these bounds the page reports failure and can retry.
        const val OCR_REQUEST_TIMEOUT_MS = 8_000L
        const val OCR_TOTAL_TIMEOUT_MS = 20_000L
    }

    /** Outcome of one recognition pass. `ok` separates a silent page from a failed engine. */
    data class OcrOutcome(val ok: Boolean, val bubbles: List<Map<String, Any?>>)

    private data class ExtractionOutcome(
        val ok: Boolean,
        val bubbles: List<RawBubble>,
        val timedOut: Boolean = false
    )

    data class BubbleColors(
        val bgHex: String,
        val bgGradientEndHex: String?,
        val textHex: String
    )

    data class RawBubble(
        val text: String,
        val left: Double,
        val top: Double,
        val width: Double,
        val height: Double,
        val bgHex: String,
        val bgGradientEndHex: String?,
        val textHex: String,
        val detectedScript: String = "en"
    ) {
        val right: Double get() = left + width
        val bottom: Double get() = top + height

        fun toMap(): Map<String, Any?> = mapOf(
            "text" to text,
            "box" to mapOf(
                "left" to left,
                "top" to top,
                "width" to width,
                "height" to height
            ),
            "bgColorHex" to bgHex,
            "bgGradientEndHex" to bgGradientEndHex,
            "textColorHex" to textHex,
            "detectedScript" to detectedScript
        )
    }

    suspend fun processBitmap(
        bitmap: Bitmap,
        scriptHint: String? = null
    ): OcrOutcome = withContext(Dispatchers.Default) {
        if (bitmap.isRecycled || bitmap.width <= 0 || bitmap.height <= 0) {
            Log.w(TAG, "OCR skipped: bitmap unavailable")
            return@withContext OcrOutcome(false, emptyList())
        }

        val resolved = resolveScript(scriptHint)
        // With no hint, try Latin FIRST. ML Kit's Japanese recognizer happily
        // reads English dialogue with Katakana 'エ' replacing capital 'I' and
        // 'ー' replacing '-' (e.g. "IT'S" -> "エT'S", "I-I'M" -> "エーエ'M"),
        // which destroys translation quality. Running Latin first is also ~3x
        // faster on English manga/manhua/manhwa pages.
        val candidates = if (resolved != null) {
            listOf(resolved)
        } else {
            listOf("en", "ja", "ko")
        }

        val startedAt = System.currentTimeMillis()
        var bestBubbles: List<RawBubble> = emptyList()
        var bestScore = 0
        var anySuccess = false
        var timedOut = false

        for (script in candidates) {
            if (System.currentTimeMillis() - startedAt > OCR_TOTAL_TIMEOUT_MS) {
                Log.w(TAG, "OCR total time budget reached before $script")
                timedOut = true
                break
            }
            val outcome = if (bitmap.height > OCR_TILE_THRESHOLD_PX) {
                extractBubblesTiled(bitmap, script, startedAt)
            } else {
                extractBubblesDirect(bitmap, 0, bitmap.height, script)
            }
            if (outcome.timedOut) timedOut = true
            if (outcome.ok) anySuccess = true
            if (outcome.bubbles.isEmpty()) continue

            val score = scriptScore(outcome.bubbles, script)
            val latinCount = scriptScore(outcome.bubbles, "en")
            if (resolved != null) {
                bestBubbles = outcome.bubbles
                bestScore = score
                break
            }
            if (score > bestScore) {
                bestBubbles = outcome.bubbles
                bestScore = score
            }
            val strongMatch = when (script) {
                "en" -> latinCount >= 20
                "ja" -> containsKana(outcome.bubbles) && score >= 12 && score > latinCount
                "ko" -> containsHangul(outcome.bubbles) && score >= 12 && score > latinCount
                "zh" -> score >= 12 && score > latinCount
                else -> false
            }
            if (strongMatch) {
                Log.i(TAG, "OCR script=$script accepted early (score=$score, latin=$latinCount)")
                break
            }
        }

        val deduplicated = deduplicateAndMerge(bestBubbles)
        val ok = !timedOut && (anySuccess || deduplicated.isNotEmpty())
        Log.i(
            TAG,
            "OCR done: hint=$scriptHint candidates=$candidates ok=$ok timedOut=$timedOut bubbles=${deduplicated.size} " +
                "elapsed=${System.currentTimeMillis() - startedAt}ms"
        )
        OcrOutcome(ok, deduplicated.map { it.toMap() })
    }

    private fun scriptScore(bubbles: List<RawBubble>, script: String): Int {
        val letters = bubbles.joinToString(" ") { it.text }.filter { it.isLetter() }
        if (letters.isEmpty()) return 0
        return letters.count { ch ->
            when (script) {
                "ja" -> ch.code in 0x3040..0x30FF || ch.code in 0x4E00..0x9FFF
                "ko" -> ch.code in 0xAC00..0xD7AF || ch.code in 0x1100..0x11FF ||
                    ch.code in 0x3130..0x318F || ch.code in 0x4E00..0x9FFF
                "zh" -> ch.code in 0x4E00..0x9FFF || ch.code in 0x3400..0x4DBF
                else -> ch.code in 0x0041..0x005A || ch.code in 0x0061..0x007A
            }
        }
    }

    private fun containsKana(bubbles: List<RawBubble>): Boolean =
        bubbles.any { bubble ->
            bubble.text.any { ch -> ch.code in 0x3040..0x30FF }
        }

    private fun containsHangul(bubbles: List<RawBubble>): Boolean =
        bubbles.any { bubble ->
            bubble.text.any { ch ->
                ch.code in 0xAC00..0xD7AF || ch.code in 0x1100..0x11FF || ch.code in 0x3130..0x318F
            }
        }

    private fun extractBubblesTiled(
        bitmap: Bitmap,
        script: String,
        startedAt: Long
    ): ExtractionOutcome {
        val totalHeight = bitmap.height
        val totalWidth = bitmap.width
        val bubbles = mutableListOf<RawBubble>()
        var anySuccess = false
        var timedOut = false

        var yOffset = 0
        while (yOffset < totalHeight) {
            if (System.currentTimeMillis() - startedAt > OCR_TOTAL_TIMEOUT_MS) {
                Log.w(TAG, "OCR tiled budget reached at y=$yOffset for $script")
                timedOut = true
                break
            }
            val tileHeight = min(OCR_TILE_HEIGHT_PX, totalHeight - yOffset)
            if (tileHeight <= 0) break

            val tileBitmap = try {
                Bitmap.createBitmap(bitmap, 0, yOffset, totalWidth, tileHeight)
            } catch (e: Exception) {
                Log.w(TAG, "OCR tile create failed at y=$yOffset: ${e.message}")
                null
            }

            if (tileBitmap != null) {
                try {
                    val outcome = extractBubblesDirect(tileBitmap, yOffset, totalHeight, script)
                    if (outcome.ok) anySuccess = true
                    bubbles.addAll(outcome.bubbles)
                } finally {
                    if (tileBitmap != bitmap && !tileBitmap.isRecycled) {
                        tileBitmap.recycle()
                    }
                }
            }

            if (yOffset + tileHeight >= totalHeight) break
            yOffset += (OCR_TILE_HEIGHT_PX - OCR_TILE_OVERLAP_PX)
        }

        return ExtractionOutcome(anySuccess && !timedOut, bubbles, timedOut = timedOut)
    }

    private fun extractBubblesDirect(
        bitmapTile: Bitmap,
        yOffsetGlobal: Int,
        totalImageHeight: Int,
        script: String
    ): ExtractionOutcome {
        val scale = if (bitmapTile.width > OCR_MAX_RECOGNITION_WIDTH) {
            OCR_MAX_RECOGNITION_WIDTH.toDouble() / bitmapTile.width
        } else {
            1.0
        }
        val ocrBitmap = if (scale < 0.999) {
            Bitmap.createScaledBitmap(
                bitmapTile,
                OCR_MAX_RECOGNITION_WIDTH,
                max(1, (bitmapTile.height * scale).roundToInt()),
                true
            )
        } else {
            bitmapTile
        }

        try {
            val visionText: Text = try {
                val inputImage = InputImage.fromBitmap(ocrBitmap, 0)
                Tasks.await(
                    recognizerFor(script).process(inputImage),
                    OCR_REQUEST_TIMEOUT_MS,
                    TimeUnit.MILLISECONDS
                )
            } catch (e: Exception) {
                Log.w(TAG, "OCR recognize failed for $script: ${e.javaClass.simpleName}: ${e.message}")
                return ExtractionOutcome(false, emptyList())
            }

            val list = mutableListOf<RawBubble>()
            for (block in visionText.textBlocks) {
                val text = block.text.trim()
                if (text.isEmpty()) continue

                val box = block.boundingBox ?: continue
                // Boxes are in the downscaled bitmap; return them to the page's
                // coordinate system so overlays line up at any zoom level.
                val left = box.left / scale
                val top = box.top / scale + yOffsetGlobal
                val width = box.width() / scale
                val height = box.height() / scale

                val colors = sampleBubbleColors(ocrBitmap, box)

                list.add(
                    RawBubble(
                        text = text,
                        left = left,
                        top = top,
                        width = width,
                        height = height,
                        bgHex = colors.bgHex,
                        bgGradientEndHex = colors.bgGradientEndHex,
                        textHex = colors.textHex,
                        detectedScript = script
                    )
                )
            }
            return ExtractionOutcome(true, list)
        } finally {
            if (ocrBitmap !== bitmapTile && !ocrBitmap.isRecycled) {
                ocrBitmap.recycle()
            }
        }
    }

    /**
     * Samples pixels around the perimeter of the bounding box to identify speech bubble background
     * color and text contrast color. Ported from HikariManga OcrBubbleUtilsKt.
     */
    private fun sampleBubbleColors(bitmap: Bitmap, box: Rect): BubbleColors {
        val bWidth = bitmap.width
        val bHeight = bitmap.height
        val left = box.left.coerceIn(0, bWidth - 1)
        val top = box.top.coerceIn(0, bHeight - 1)
        val right = box.right.coerceIn(0, bWidth - 1)
        val bottom = box.bottom.coerceIn(0, bHeight - 1)

        val w = right - left
        val h = bottom - top
        if (w <= 0 || h <= 0) {
            return BubbleColors("#FFFFFF", null, "#000000")
        }

        val padX = (w * 0.08).toInt().coerceIn(3, 14)
        val padY = (h * 0.08).toInt().coerceIn(3, 14)

        val topSamples = mutableListOf<Int>()
        val bottomSamples = mutableListOf<Int>()
        val sideSamples = mutableListOf<Int>()

        val topY = (top - padY).coerceIn(0, bHeight - 1)
        val bottomY = (bottom + padY).coerceIn(0, bHeight - 1)

        for (i in 1..6) {
            val x = (left + (w * i / 7)).coerceIn(0, bWidth - 1)
            topSamples.add(bitmap.getPixel(x, topY))
            bottomSamples.add(bitmap.getPixel(x, bottomY))
        }

        val leftX = (left - padX).coerceIn(0, bWidth - 1)
        val rightX = (right + padX).coerceIn(0, bWidth - 1)

        for (i in 1..6) {
            val y = (top + (h * i / 7)).coerceIn(0, bHeight - 1)
            sideSamples.add(bitmap.getPixel(leftX, y))
            sideSamples.add(bitmap.getPixel(rightX, y))
        }

        val allBorder = topSamples + bottomSamples + sideSamples
        val dominantBg = getDominantColor(allBorder)

        // Calculate luminance: 0.299 R + 0.587 G + 0.114 B
        val lum = (Color.red(dominantBg) * 0.299 +
                Color.green(dominantBg) * 0.587 +
                Color.blue(dominantBg) * 0.114) / 255.0

        val textHex = if (lum > 0.5) "#000000" else "#FFFFFF"
        val bgHex = String.format("#%06X", (0xFFFFFF and dominantBg))

        val topDominant = getDominantColor(topSamples)
        val bottomDominant = getDominantColor(bottomSamples)
        val gradientEnd = if (topDominant != bottomDominant && topDominant != dominantBg) {
            String.format("#%06X", (0xFFFFFF and bottomDominant))
        } else null

        return BubbleColors(bgHex, gradientEnd, textHex)
    }

    private fun getDominantColor(pixels: List<Int>): Int {
        if (pixels.isEmpty()) return Color.WHITE
        var r = 0L
        var g = 0L
        var b = 0L
        for (c in pixels) {
            r += Color.red(c)
            g += Color.green(c)
            b += Color.blue(c)
        }
        val count = pixels.size
        return Color.rgb((r / count).toInt(), (g / count).toInt(), (b / count).toInt())
    }

    /**
     * Tile overlap produces the same block twice, and ML Kit can split one
     * balloon into a short line inside a larger one. Merge only when the words
     * are the same or one box is almost entirely inside the other; nearby but
     * distinct balloons must stay separate or two speakers become one.
     */
    private fun deduplicateAndMerge(bubbles: List<RawBubble>): List<RawBubble> {
        if (bubbles.size <= 1) return bubbles
        val sorted = bubbles.sortedWith(compareBy({ it.top }, { it.left }))
        val result = mutableListOf<RawBubble>()

        for (curr in sorted) {
            var merged = false
            for (i in result.indices.reversed()) {
                val previous = result[i]
                if (curr.top - previous.top > max(previous.height, curr.height) * 1.25 + 8) {
                    break
                }

                val overlapX = max(0.0, min(previous.right, curr.right) - max(previous.left, curr.left))
                val overlapY = max(0.0, min(previous.bottom, curr.bottom) - max(previous.top, curr.top))
                val intersection = overlapX * overlapY
                if (intersection <= 0.0) continue

                val previousArea = previous.width * previous.height
                val currentArea = curr.width * curr.height
                val smallerArea = min(previousArea, currentArea)
                val unionArea = previousArea + currentArea - intersection
                val overlapOfSmaller = if (smallerArea > 0) intersection / smallerArea else 0.0
                val iou = if (unionArea > 0) intersection / unionArea else 0.0
                val sameText = normalizeText(previous.text) == normalizeText(curr.text)

                if (!(sameText && iou >= 0.18) && overlapOfSmaller < 0.72) continue

                val mergedText = if (sameText) previous.text else "${previous.text} ${curr.text}"
                val newLeft = min(previous.left, curr.left)
                val newTop = min(previous.top, curr.top)
                val newRight = max(previous.right, curr.right)
                val newBottom = max(previous.bottom, curr.bottom)
                result[i] = previous.copy(
                    text = mergedText,
                    left = newLeft,
                    top = newTop,
                    width = newRight - newLeft,
                    height = newBottom - newTop
                )
                merged = true
                break
            }
            if (!merged) result.add(curr)
        }
        return mergeVerticalSameBubbleBlocks(result)
    }

    /**
     * ML Kit frequently splits a tall speech balloon with generous line spacing
     * into 2-4 stacked TextBlocks. Merge vertically adjacent blocks that share
     * horizontal alignment and background luminance so each balloon translates
     * as one fluent sentence.
     */
    private fun mergeVerticalSameBubbleBlocks(bubbles: List<RawBubble>): List<RawBubble> {
        if (bubbles.size <= 1) return bubbles
        val sorted = bubbles.sortedWith(compareBy({ it.top }, { it.left }))
        val merged = mutableListOf<RawBubble>()

        for (curr in sorted) {
            var didMerge = false
            for (i in merged.indices.reversed()) {
                val prev = merged[i]
                val gap = curr.top - prev.bottom
                if (gap > 64.0) continue

                val prevLines = max(1, prev.text.count { it == '\n' } + 1)
                val avgLineH = (prev.height / prevLines).coerceIn(14.0, 52.0)
                val maxGap = max(18.0, min(48.0, avgLineH * 0.95))
                if (gap < -6.0 || gap > maxGap) continue

                val overlapX = max(0.0, min(prev.right, curr.right) - max(prev.left, curr.left))
                val minWidth = max(1.0, min(prev.width, curr.width))
                val maxWidth = max(1.0, max(prev.width, curr.width))
                val prevCenterX = prev.left + prev.width / 2.0
                val currCenterX = curr.left + curr.width / 2.0
                val alignedX = (overlapX / minWidth) >= 0.45 ||
                    abs(prevCenterX - currCenterX) <= maxWidth * 0.35
                if (!alignedX) continue

                if (abs(hexLuminance(prev.bgHex) - hexLuminance(curr.bgHex)) >= 48.0) continue

                val newLeft = min(prev.left, curr.left)
                val newTop = min(prev.top, curr.top)
                val newRight = max(prev.right, curr.right)
                val newBottom = max(prev.bottom, curr.bottom)
                val combinedHeight = newBottom - newTop
                if (combinedHeight > max(prev.height, curr.height) * 4.5) continue

                merged[i] = prev.copy(
                    text = "${prev.text}\n${curr.text}",
                    left = newLeft,
                    top = newTop,
                    width = newRight - newLeft,
                    height = combinedHeight
                )
                didMerge = true
                break
            }
            if (!didMerge) merged.add(curr)
        }
        return merged
    }

    private fun hexLuminance(hex: String): Double {
        return try {
            val clean = hex.removePrefix("#")
            val rgb = clean.takeLast(6).toInt(16)
            val r = (rgb shr 16) and 0xFF
            val g = (rgb shr 8) and 0xFF
            val b = rgb and 0xFF
            r * 0.299 + g * 0.587 + b * 0.114
        } catch (_: Exception) {
            255.0
        }
    }

    private fun normalizeText(text: String): String =
        text.lowercase().replace(Regex("[^\\p{L}\\p{N}]+"), "").ifEmpty { text.lowercase() }
}
