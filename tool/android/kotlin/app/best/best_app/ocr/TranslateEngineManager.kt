package app.best.best_app.ocr

import com.google.android.gms.tasks.Tasks
import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.TranslateRemoteModel
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.Translator
import com.google.mlkit.nl.translate.TranslatorOptions
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONArray
import java.net.URLEncoder
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

/**
 * Multi-source (EN / JA / KO) -> Arabic translation with a local-first policy.
 *
 * ML Kit language models are optional one-time downloads. An online reader can
 * use the HTTP fallback immediately while the models download in the
 * background; once those models are present, every page works with no
 * connection. Requests are bounded so a page with ten bubbles does not create
 * ten competing engines, and a failed network attempt opens a short circuit
 * instead of making every bubble wait for the same timeout.
 */
class TranslateEngineManager {

    companion object {
        private const val LOCAL_TIMEOUT_MS = 4_000L
        private const val MODEL_DOWNLOAD_TIMEOUT_MS = 60_000L
        private const val HTTP_COOLDOWN_MS = 30_000L
        private const val MODEL_RETRY_MS = 5 * 60_000L
        private const val MAX_CONCURRENT_TRANSLATIONS = 3
    }

    private val translators = ConcurrentHashMap<String, Translator>()
    private val modelManager = RemoteModelManager.getInstance()
    private val arabicModel =
        TranslateRemoteModel.Builder(TranslateLanguage.ARABIC).build()

    private val modelLock = Mutex()
    private val translationSlots = Semaphore(MAX_CONCURRENT_TRANSLATIONS)

    private val modelReady = ConcurrentHashMap<String, Boolean>()
    private val modelChecked = ConcurrentHashMap<String, Boolean>()
    private val lastDownloadAttemptMs = ConcurrentHashMap<String, Long>()
    @Volatile private var httpBlockedUntilMs = 0L

    private fun normalizeLang(sourceLang: String?): String = when (sourceLang?.lowercase()?.trim()) {
        "ja", "jp", "japanese", "jpn" -> "ja"
        "ko", "kr", "korean", "kor" -> "ko"
        else -> "en"
    }

    private fun mlKitLang(code: String): String = when (code) {
        "ja" -> TranslateLanguage.JAPANESE
        "ko" -> TranslateLanguage.KOREAN
        else -> TranslateLanguage.ENGLISH
    }

    private fun translatorFor(code: String): Translator =
        translators.computeIfAbsent(code) { key ->
            val options = TranslatorOptions.Builder()
                .setSourceLanguage(mlKitLang(key))
                .setTargetLanguage(TranslateLanguage.ARABIC)
                .build()
            Translation.getClient(options)
        }

    private val httpClient = OkHttpClient.Builder()
        .connectTimeout(4, TimeUnit.SECONDS)
        .readTimeout(6, TimeUnit.SECONDS)
        .callTimeout(9, TimeUnit.SECONDS)
        .retryOnConnectionFailure(true)
        .build()

    /** True only when both the source and target models are on the device. */
    suspend fun isModelDownloaded(sourceLang: String = "en"): Boolean =
        withContext(Dispatchers.IO) {
            val code = normalizeLang(sourceLang)
            val installed = modelsInstalled(code)
            if (installed) modelReady[code] = true
            modelChecked[code] = true
            installed
        }

    /**
     * Downloads both source and Arabic models. Callers should not block a page
     * on this; it is the background preparation that turns online translation
     * into offline translation after the first run.
     */
    suspend fun downloadModel(
        force: Boolean = false,
        sourceLang: String = "en"
    ): Boolean = withContext(Dispatchers.IO) {
        val code = normalizeLang(sourceLang)
        if (modelReady[code] == true) return@withContext true
        val now = System.currentTimeMillis()
        val last = lastDownloadAttemptMs[code] ?: 0L
        if (!force && now - last < MODEL_RETRY_MS) {
            return@withContext false
        }
        lastDownloadAttemptMs[code] = now
        modelLock.withLock {
            if (modelReady[code] == true) return@withLock true
            val installed = withTimeoutOrNull(MODEL_DOWNLOAD_TIMEOUT_MS) {
                try {
                    Tasks.await(
                        translatorFor(code).downloadModelIfNeeded(
                            DownloadConditions.Builder().build()
                        )
                    )
                    true
                } catch (_: Exception) {
                    false
                }
            } ?: false
            modelReady[code] = installed
            modelChecked[code] = true
            installed
        }
    }

    suspend fun translate(text: String, sourceLang: String = "en"): String =
        translationSlots.withPermit {
            withContext(Dispatchers.IO) { translateInternal(text, normalizeLang(sourceLang)) }
        }

    private suspend fun translateInternal(text: String, code: String): String {
        val trimmed = text.trim()
        if (trimmed.isEmpty()) return ""

        // A reader who already downloaded the models gets the local engine even
        // after a process restart. Checking once per language avoids a
        // model-manager query on every bubble.
        if (modelReady[code] != true && modelChecked[code] != true) {
            modelReady[code] = modelsInstalled(code)
            modelChecked[code] = true
        }

        if (modelReady[code] == true) {
            val local = withTimeoutOrNull(LOCAL_TIMEOUT_MS) {
                try {
                    Tasks.await(translatorFor(code).translate(trimmed))
                } catch (_: Exception) {
                    null
                }
            }
            if (!local.isNullOrBlank()) return local
        }

        return translateViaHttp(trimmed, code)
    }

    private suspend fun modelsInstalled(code: String): Boolean = try {
        val sourceModel = TranslateRemoteModel.Builder(mlKitLang(code)).build()
        Tasks.await(modelManager.isModelDownloaded(sourceModel)) &&
            Tasks.await(modelManager.isModelDownloaded(arabicModel))
    } catch (_: Exception) {
        false
    }

    /**
     * The Google web endpoint is the emergency path when the offline model is
     * absent or broken. A short circuit prevents an offline phone from paying
     * a timeout for every bubble in a page.
     */
    private fun translateViaHttp(text: String, sourceLang: String): String {
        if (System.currentTimeMillis() < httpBlockedUntilMs) return ""

        val encoded = URLEncoder.encode(text, "UTF-8")
        val url =
            "https://translate.googleapis.com/translate_a/single?client=gtx&sl=$sourceLang&tl=ar&dt=t&q=$encoded"
        val request = Request.Builder()
            .url(url)
            .header("Accept", "application/json")
            // The public endpoint is picky about non-browser agents.
            .header("User-Agent", "Mozilla/5.0")
            .build()

        return try {
            httpClient.newCall(request).execute().use { response ->
                if (!response.isSuccessful) {
                    httpBlockedUntilMs =
                        System.currentTimeMillis() + HTTP_COOLDOWN_MS
                    return ""
                }
                val body = response.body?.string() ?: return ""
                val json = JSONArray(body)
                val sentences = json.optJSONArray(0) ?: return ""
                val result = StringBuilder()
                for (i in 0 until sentences.length()) {
                    val sentence = sentences.optJSONArray(i)
                    if (sentence != null) result.append(sentence.optString(0))
                }
                val translated = result.toString().trim()
                if (translated.isNotEmpty()) httpBlockedUntilMs = 0L
                translated
            }
        } catch (_: Exception) {
            httpBlockedUntilMs = System.currentTimeMillis() + HTTP_COOLDOWN_MS
            ""
        }
    }

    fun close() {
        translators.values.forEach { it.close() }
        translators.clear()
    }
}
