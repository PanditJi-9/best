package app.best.best_app.webtoon

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapRegionDecoder
import android.graphics.Rect
import android.os.Build
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import kotlin.math.min

/**
 * Intelligent Webtoon image slicer for handling extremely long vertical strips.
 * Prevents OpenGL texture limit crashes and OutOfMemory errors by splitting strips
 * into 2048px vertical tiles using [BitmapRegionDecoder].
 * Ported from HikariManga 1.4.2.
 */
object WebtoonDecoder {
    const val SLICE_HEIGHT = 2048
    const val TRIGGER_THRESHOLD = 3000
    private const val MAX_CACHED_PAGES = 40

    data class SliceInfo(
        val index: Int,
        val top: Int,
        val height: Int,
        val width: Int,
        val filePath: String
    )

    private fun readCachedSlices(
        cacheDir: File,
        pageIdentifier: String,
        expectedWidth: Int,
        expectedHeight: Int
    ): List<SliceInfo>? {
        val manifest = File(cacheDir, "slice_${pageIdentifier}_manifest.txt")
        if (!manifest.isFile) return null
        return try {
            val lines = manifest.readLines().filter { it.isNotBlank() }
            if (lines.size < 2) return null
            val header = lines[0].split(",")
            if (header.size != 2) return null
            if (header[0].toIntOrNull() != expectedWidth || header[1].toIntOrNull() != expectedHeight) {
                return null
            }
            val slices = ArrayList<SliceInfo>(lines.size - 1)
            for (i in 1 until lines.size) {
                val parts = lines[i].split(",")
                if (parts.size != 4) return null
                val idx = parts[0].toIntOrNull() ?: return null
                val top = parts[1].toIntOrNull() ?: return null
                val h = parts[2].toIntOrNull() ?: return null
                val file = File(cacheDir, parts[3])
                if (!file.isFile || file.length() <= 0L) return null
                slices.add(
                    SliceInfo(
                        index = idx,
                        top = top,
                        height = h,
                        width = expectedWidth,
                        filePath = file.absolutePath
                    )
                )
            }
            manifest.setLastModified(System.currentTimeMillis())
            slices
        } catch (_: Throwable) {
            null
        }
    }

    private fun pruneOldSliceCaches(cacheDir: File) {
        val manifests = cacheDir.listFiles { f ->
            f.isFile && f.name.startsWith("slice_") && f.name.endsWith("_manifest.txt")
        } ?: return
        if (manifests.size <= MAX_CACHED_PAGES) return
        manifests.sortBy { it.lastModified() }
        val toEvict = manifests.size - MAX_CACHED_PAGES
        for (i in 0 until toEvict) {
            val manifest = manifests[i]
            val prefix = manifest.name.removeSuffix("manifest.txt")
            manifest.delete()
            cacheDir.listFiles { f ->
                f.isFile && f.name.startsWith(prefix)
            }?.forEach { it.delete() }
        }
    }

    /**
     * Checks if image needs slicing.
     */
    fun shouldSlice(bytes: ByteArray): Boolean {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
        return options.outHeight > TRIGGER_THRESHOLD ||
                (options.outWidth.toLong() * options.outHeight.toLong() * 4 > 80_000_000L)
    }

    /**
     * Slices a long webtoon image into cached ARGB_8888 JPEG tiles, reusing
     * existing on-disk tiles when the same page is scrolled back into view.
     */
    fun sliceImage(bytes: ByteArray, cacheDir: File, pageIdentifier: String): List<SliceInfo> {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        val probedW = bounds.outWidth
        val probedH = bounds.outHeight
        if (probedW > 0 && probedH > 0) {
            readCachedSlices(cacheDir, pageIdentifier, probedW, probedH)?.let { return it }
        }

        val decoder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            BitmapRegionDecoder.newInstance(bytes, 0, bytes.size)
        } else {
            @Suppress("DEPRECATION")
            BitmapRegionDecoder.newInstance(bytes, 0, bytes.size, false)
        } ?: return emptyList()

        val width = decoder.width
        val height = decoder.height

        // Downsample if image is outrageously large
        var sampleSize = 1
        while ((width.toLong() * height.toLong() * 4) / (sampleSize * sampleSize) > 80_000_000L) {
            sampleSize *= 2
        }

        val options = BitmapFactory.Options().apply {
            inPreferredConfig = Bitmap.Config.ARGB_8888
            inSampleSize = sampleSize
        }

        // Remove stale generation files before rewriting this page's tiles.
        val prefix = "slice_${pageIdentifier}_"
        cacheDir.listFiles()
            ?.filter { it.isFile && it.name.startsWith(prefix) }
            ?.forEach { it.delete() }

        val sliceTargetHeight = SLICE_HEIGHT * sampleSize
        val slices = mutableListOf<SliceInfo>()
        val manifestLines = mutableListOf("$width,$height")

        var y = 0
        var sliceIdx = 0
        while (y < height) {
            val chunkH = min(sliceTargetHeight, height - y)
            val rect = Rect(0, y, width, y + chunkH)

            val bitmapChunk = try {
                decoder.decodeRegion(rect, options)
            } catch (e: Throwable) {
                null
            }

            if (bitmapChunk != null) {
                val fileName = "slice_${pageIdentifier}_$sliceIdx.jpg"
                val sliceFile = File(cacheDir, fileName)
                try {
                    FileOutputStream(sliceFile).use { out ->
                        bitmapChunk.compress(Bitmap.CompressFormat.JPEG, 92, out)
                    }
                    slices.add(
                        SliceInfo(
                            index = sliceIdx,
                            top = y,
                            height = chunkH,
                            width = width,
                            filePath = sliceFile.absolutePath
                        )
                    )
                    manifestLines.add("$sliceIdx,$y,$chunkH,$fileName")
                } finally {
                    bitmapChunk.recycle()
                }
            }

            y += chunkH
            sliceIdx++
        }

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            @Suppress("DEPRECATION")
            decoder.recycle()
        }

        if (slices.isNotEmpty()) {
            try {
                File(cacheDir, "slice_${pageIdentifier}_manifest.txt")
                    .writeText(manifestLines.joinToString("\n"))
                pruneOldSliceCaches(cacheDir)
            } catch (_: Throwable) {
            }
        }

        return slices
    }
}
