#include <jni.h>
#include <android/log.h>

#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

#include "llama.h"

#define LOG_TAG "BestLlamaJNI"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

namespace {

struct BestLlamaHandle {
    llama_model* model = nullptr;
    llama_context* ctx = nullptr;
    float temperature = 0.0f;
    float top_p = 1.0f;
    int32_t top_k = 1;
    uint32_t seed = 42;
    int32_t last_tokens = 0;
    double last_tps = 0.0;
    std::atomic<bool> abort_flag{false};
};

bool best_abort_cb(void* data) {
    auto* flag = static_cast<std::atomic<bool>*>(data);
    return flag && flag->load(std::memory_order_relaxed);
}

std::once_flag g_backend_init;

void ensure_backend_initialized() {
    std::call_once(g_backend_init, []() {
        llama_backend_init();
        LOGI("llama.cpp backend initialized (ARMv8.2-A+dotprod+i8mm+fp16+KleidiAI)");
    });
}

std::string jstring_to_std(JNIEnv* env, jstring s) {
    if (!s) return "";
    const char* chars = env->GetStringUTFChars(s, nullptr);
    if (!chars) return "";
    std::string out(chars);
    env->ReleaseStringUTFChars(s, chars);
    return out;
}

std::string format_prompt(
    const llama_model* model,
    const std::string& system_prompt,
    const std::string& user_prompt
) {
    const char* tmpl = llama_model_chat_template(model, nullptr);
    std::vector<llama_chat_message> msgs;
    if (!system_prompt.empty()) {
        msgs.push_back({"system", system_prompt.c_str()});
    }
    msgs.push_back({"user", user_prompt.c_str()});

    if (tmpl && tmpl[0] != '\0') {
        int32_t needed = llama_chat_apply_template(
            tmpl, msgs.data(), msgs.size(), true, nullptr, 0
        );
        if (needed > 0) {
            std::string formatted(static_cast<size_t>(needed) + 1, '\0');
            int32_t written = llama_chat_apply_template(
                tmpl, msgs.data(), msgs.size(), true, formatted.data(),
                static_cast<int32_t>(formatted.size())
            );
            if (written > 0) {
                formatted.resize(static_cast<size_t>(written));
                return formatted;
            }
        }
    }

    std::string out;
    if (!system_prompt.empty()) {
        out += "<|im_start|>system\n" + system_prompt + "<|im_end|>\n";
    }
    out += "<|im_start|>user\n" + user_prompt + "<|im_end|>\n<|im_start|>assistant\n";
    return out;
}

}  // namespace

extern "C" JNIEXPORT jlong JNICALL
Java_app_best_best_1app_neural_BestLlamaNative_nativeLoadModel(
    JNIEnv* env,
    jobject /* thiz */,
    jstring j_path,
    jint context_size,
    jint threads,
    jfloat temperature,
    jfloat top_p,
    jint top_k,
    jint seed
) {
    ensure_backend_initialized();
    const std::string path = jstring_to_std(env, j_path);
    if (path.empty()) return 0;

    llama_model_params mparams = llama_model_default_params();
    mparams.n_gpu_layers = 0;

    llama_model* model = llama_model_load_from_file(path.c_str(), mparams);
    if (!model) {
        LOGE("llama_model_load_from_file failed: %s", path.c_str());
        return 0;
    }

    llama_context_params cparams = llama_context_default_params();
    cparams.n_ctx = static_cast<uint32_t>(context_size > 256 ? context_size : 1024);
    cparams.n_batch = 256;
    cparams.n_ubatch = 256;
    cparams.n_threads = threads > 0 ? threads : 4;
    cparams.n_threads_batch = threads > 0 ? threads : 4;
    cparams.type_k = GGML_TYPE_Q8_0;
    cparams.type_v = GGML_TYPE_Q8_0;
    cparams.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_AUTO;

    llama_context* ctx = llama_init_from_model(model, cparams);
    if (!ctx) {
        LOGE("llama_init_from_model failed");
        llama_model_free(model);
        return 0;
    }

    auto* handle = new BestLlamaHandle();
    handle->model = model;
    handle->ctx = ctx;
    handle->temperature = temperature;
    handle->top_p = top_p;
    handle->top_k = top_k;
    handle->seed = static_cast<uint32_t>(seed);
    llama_set_abort_callback(ctx, best_abort_cb, &handle->abort_flag);
    return reinterpret_cast<jlong>(handle);
}

extern "C" JNIEXPORT jstring JNICALL
Java_app_best_best_1app_neural_BestLlamaNative_nativeComplete(
    JNIEnv* env,
    jobject /* thiz */,
    jlong j_handle,
    jstring j_system_prompt,
    jstring j_user_prompt,
    jint max_tokens
) {
    auto* handle = reinterpret_cast<BestLlamaHandle*>(j_handle);
    if (!handle || !handle->model || !handle->ctx) {
        return env->NewStringUTF("");
    }

    const std::string sys_prompt = jstring_to_std(env, j_system_prompt);
    const std::string usr_prompt = jstring_to_std(env, j_user_prompt);
    const std::string prompt = format_prompt(handle->model, sys_prompt, usr_prompt);

    const llama_vocab* vocab = llama_model_get_vocab(handle->model);
    if (!vocab) return env->NewStringUTF("");

    handle->abort_flag.store(false, std::memory_order_relaxed);
    llama_memory_clear(llama_get_memory(handle->ctx), true);

    int32_t n_prompt = -llama_tokenize(
        vocab, prompt.c_str(), static_cast<int32_t>(prompt.size()),
        nullptr, 0, true, true
    );
    if (n_prompt <= 0) return env->NewStringUTF("");

    std::vector<llama_token> tokens(static_cast<size_t>(n_prompt));
    if (llama_tokenize(
            vocab, prompt.c_str(), static_cast<int32_t>(prompt.size()),
            tokens.data(), n_prompt, true, true
        ) < 0) {
        return env->NewStringUTF("");
    }

    const uint32_t n_ctx = llama_n_ctx(handle->ctx);
    const int32_t limit = max_tokens > 0 ? max_tokens : 256;
    if (static_cast<uint32_t>(tokens.size()) + 32 >= n_ctx) {
        tokens.resize(n_ctx > 64 ? n_ctx - 64 : 32);
    }

    const size_t batch_cap = 256;
    for (size_t offset = 0; offset < tokens.size(); offset += batch_cap) {
        size_t chunk_len = tokens.size() - offset;
        if (chunk_len > batch_cap) chunk_len = batch_cap;
        llama_batch batch = llama_batch_get_one(
            tokens.data() + offset, static_cast<int32_t>(chunk_len)
        );
        if (llama_decode(handle->ctx, batch) != 0) {
            LOGE("llama_decode prefill failed at offset=%zu", offset);
            return env->NewStringUTF("");
        }
    }

    llama_sampler_chain_params sparams = llama_sampler_chain_default_params();
    llama_sampler* smpl = llama_sampler_chain_init(sparams);
    if (handle->temperature <= 0.001f || handle->top_k == 1) {
        llama_sampler_chain_add(smpl, llama_sampler_init_greedy());
    } else {
        llama_sampler_chain_add(smpl, llama_sampler_init_top_k(handle->top_k));
        llama_sampler_chain_add(smpl, llama_sampler_init_top_p(handle->top_p, 1));
        llama_sampler_chain_add(smpl, llama_sampler_init_temp(handle->temperature));
        llama_sampler_chain_add(smpl, llama_sampler_init_dist(handle->seed));
    }

    std::string output;
    output.reserve(static_cast<size_t>(limit) * 4);
    int32_t generated = 0;
    const auto gen_start = std::chrono::steady_clock::now();

    for (int32_t i = 0; i < limit; ++i) {
        if (handle->abort_flag.load(std::memory_order_relaxed)) {
            break;
        }
        const llama_token tok = llama_sampler_sample(smpl, handle->ctx, -1);
        if (llama_vocab_is_eog(vocab, tok)) {
            break;
        }
        char piece[256];
        int32_t n = llama_token_to_piece(vocab, tok, piece, sizeof(piece), 0, true);
        if (n > 0) {
            output.append(piece, static_cast<size_t>(n));
        }
        ++generated;

        llama_token next_tok = tok;
        llama_batch next_batch = llama_batch_get_one(&next_tok, 1);
        if (llama_decode(handle->ctx, next_batch) != 0) {
            LOGE("llama_decode step failed at i=%d", i);
            break;
        }
    }

    const auto gen_end = std::chrono::steady_clock::now();
    const double gen_sec = std::chrono::duration<double>(gen_end - gen_start).count();
    handle->last_tokens = generated;
    handle->last_tps = gen_sec > 0.001 ? (static_cast<double>(generated) / gen_sec) : 0.0;

    llama_sampler_free(smpl);
    return env->NewStringUTF(output.c_str());
}

extern "C" JNIEXPORT jint JNICALL
Java_app_best_best_1app_neural_BestLlamaNative_nativeLastTokens(
    JNIEnv* /* env */,
    jobject /* thiz */,
    jlong j_handle
) {
    auto* handle = reinterpret_cast<BestLlamaHandle*>(j_handle);
    return handle ? handle->last_tokens : 0;
}

extern "C" JNIEXPORT jdouble JNICALL
Java_app_best_best_1app_neural_BestLlamaNative_nativeLastTps(
    JNIEnv* /* env */,
    jobject /* thiz */,
    jlong j_handle
) {
    auto* handle = reinterpret_cast<BestLlamaHandle*>(j_handle);
    return handle ? handle->last_tps : 0.0;
}

extern "C" JNIEXPORT void JNICALL
Java_app_best_best_1app_neural_BestLlamaNative_nativeReleaseModel(
    JNIEnv* /* env */,
    jobject /* thiz */,
    jlong j_handle
) {
    auto* handle = reinterpret_cast<BestLlamaHandle*>(j_handle);
    if (!handle) return;
    if (handle->ctx) llama_free(handle->ctx);
    if (handle->model) llama_model_free(handle->model);
    delete handle;
}

extern "C" JNIEXPORT void JNICALL
Java_app_best_best_1app_neural_BestLlamaNative_nativeSetThreads(
    JNIEnv* /* env */,
    jobject /* thiz */,
    jlong j_handle,
    jint threads
) {
    auto* handle = reinterpret_cast<BestLlamaHandle*>(j_handle);
    if (!handle || !handle->ctx) return;
    const int32_t t = threads > 0 ? threads : 4;
    llama_set_n_threads(handle->ctx, t, t);
}

extern "C" JNIEXPORT void JNICALL
Java_app_best_best_1app_neural_BestLlamaNative_nativeAbort(
    JNIEnv* /* env */,
    jobject /* thiz */,
    jlong j_handle
) {
    auto* handle = reinterpret_cast<BestLlamaHandle*>(j_handle);
    if (!handle) return;
    handle->abort_flag.store(true, std::memory_order_relaxed);
}
