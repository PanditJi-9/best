package app.best.best_app.neural

internal data class BestLlamaConfig(
    val contextSize: Int = 1024,
    val threads: Int = 6,
    val gpuLayers: Int = 0,
    val temperature: Float = 0.0f,
    val topP: Float = 1.0f,
    val topK: Int = 1,
    val seed: Int = 42,
)

internal data class BestLlamaResult(
    val text: String,
    val tokensGenerated: Int,
    val tokensPerSecond: Float,
)

internal class BestLlamaModel(val handle: Long) {
    @Volatile
    var isLoaded: Boolean = handle != 0L
}

internal object BestLlamaNative {
    val isAvailable: Boolean by lazy {
        try {
            System.loadLibrary("best_llama")
            true
        } catch (_: UnsatisfiedLinkError) {
            false
        } catch (_: Throwable) {
            false
        }
    }

    private external fun nativeLoadModel(
        path: String,
        contextSize: Int,
        threads: Int,
        temperature: Float,
        topP: Float,
        topK: Int,
        seed: Int,
    ): Long

    private external fun nativeComplete(
        handle: Long,
        systemPrompt: String,
        userPrompt: String,
        maxTokens: Int,
    ): String

    private external fun nativeLastTokens(handle: Long): Int
    private external fun nativeLastTps(handle: Long): Double
    private external fun nativeSetThreads(handle: Long, threads: Int)
    private external fun nativeAbort(handle: Long)
    private external fun nativeReleaseModel(handle: Long)

    fun loadModel(path: String, config: BestLlamaConfig): BestLlamaModel {
        check(isAvailable) { "libbest_llama.so is unavailable on this ABI" }
        val handle = nativeLoadModel(
            path = path,
            contextSize = config.contextSize,
            threads = config.threads,
            temperature = config.temperature,
            topP = config.topP,
            topK = config.topK,
            seed = config.seed,
        )
        if (handle == 0L) {
            throw IllegalStateException("llama.cpp failed to load GGUF model: $path")
        }
        return BestLlamaModel(handle)
    }

    fun complete(
        model: BestLlamaModel,
        prompt: String,
        systemPrompt: String = "",
        maxTokens: Int = 256,
    ): BestLlamaResult {
        check(model.isLoaded && model.handle != 0L) { "Model is not loaded" }
        val text = nativeComplete(model.handle, systemPrompt, prompt, maxTokens)
        val tokens = nativeLastTokens(model.handle)
        val tps = nativeLastTps(model.handle).toFloat()
        return BestLlamaResult(text = text, tokensGenerated = tokens, tokensPerSecond = tps)
    }

    fun setThreads(model: BestLlamaModel, threads: Int) {
        if (!model.isLoaded || model.handle == 0L) return
        nativeSetThreads(model.handle, threads)
    }

    fun abort(model: BestLlamaModel) {
        if (!model.isLoaded || model.handle == 0L) return
        nativeAbort(model.handle)
    }

    fun releaseModel(model: BestLlamaModel) {
        if (!model.isLoaded || model.handle == 0L) return
        model.isLoaded = false
        nativeAbort(model.handle)
        nativeReleaseModel(model.handle)
    }
}
