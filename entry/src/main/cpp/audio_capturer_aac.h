#ifndef PRISM_CAM_AUDIO_CAPTURER_AAC_H
#define PRISM_CAM_AUDIO_CAPTURER_AAC_H

#include <multimedia/player_framework/native_avbuffer.h>
#include <multimedia/player_framework/native_avcodec_audiocodec.h>
#include <multimedia/player_framework/native_avcodec_base.h>
#include <multimedia/player_framework/native_avformat.h>
#include <ohaudio/native_audiocapturer.h>
#include <ohaudio/native_audiostreambuilder.h>
#include <hilog/log.h>

#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <deque>
#include <functional>
#include <mutex>
#include <vector>

namespace prismcam {

class AudioCapturerAac {
public:
    using OnAacPacketCallback = std::function<void(const uint8_t *data, size_t size, int64_t ptsUs, bool isConfig)>;

    void SetCallback(OnAacPacketCallback cb) {
        std::lock_guard<std::mutex> lock(mtx_);
        onPacket_ = std::move(cb);
    }

    void SetGain(float gain) {
        float clamped = gain < 0.0f ? 0.0f : (gain > 2.5f ? 2.5f : gain);
        gain_.store(clamped);
    }

    float GetGain() const { return gain_.load(); }
    void SetNoiseReduction(bool enabled) {
        noiseReduction_.store(enabled);
        if (capturer_) {
            OH_AudioCapturer_SetNoiseReductionMode(capturer_,
                enabled ? AUDIO_NOISE_REDUCTION_MODE_STANDARD : AUDIO_NOISE_REDUCTION_MODE_FIDELITY);
        }
    }
    int GetLevelPercent() const { return vuLevel_.load(); }
    bool IsRunning() const { return running_.load(); }

    bool Start() {
        Stop();

        // 1. Initialize AAC-LC 48kHz Mono hardware encoder (OH_AudioCodec)
        aacEncoder_ = OH_AudioCodec_CreateByMime(OH_AVCODEC_MIMETYPE_AUDIO_AAC, true);
        if (!aacEncoder_) {
            OH_LOG_ERROR(LOG_APP, "OH_AudioCodec_CreateByMime(AAC) failed");
            return false;
        }

        OH_AVCodecCallback encCb = {
            &AudioCapturerAac::OnCodecError,
            &AudioCapturerAac::OnCodecStreamChanged,
            &AudioCapturerAac::OnCodecNeedInput,
            &AudioCapturerAac::OnCodecNewOutput
        };
        OH_AudioCodec_RegisterCallback(aacEncoder_, encCb, this);

        OH_AVFormat *fmt = OH_AVFormat_Create();
        OH_AVFormat_SetIntValue(fmt, OH_MD_KEY_AUD_CHANNEL_COUNT, 1);
        OH_AVFormat_SetIntValue(fmt, OH_MD_KEY_AUD_SAMPLE_RATE, 48000);
        OH_AVFormat_SetIntValue(fmt, OH_MD_KEY_AUDIO_SAMPLE_FORMAT, SAMPLE_S16LE);
        OH_AVFormat_SetLongValue(fmt, OH_MD_KEY_BITRATE, 96000);

        int32_t cfgRet = OH_AudioCodec_Configure(aacEncoder_, fmt);
        OH_AVFormat_Destroy(fmt);
        if (cfgRet != AV_ERR_OK || OH_AudioCodec_Prepare(aacEncoder_) != AV_ERR_OK) {
            OH_LOG_ERROR(LOG_APP, "OH_AudioCodec_Configure/Prepare failed: %{public}d", cfgRet);
            OH_AudioCodec_Destroy(aacEncoder_);
            aacEncoder_ = nullptr;
            return false;
        }

        // 2. Initialize OHAudio low-latency microphone capturer (48kHz, Mono, S16LE)
        if (OH_AudioStreamBuilder_Create(&builder_, AUDIOSTREAM_TYPE_CAPTURER) != AUDIOSTREAM_SUCCESS || !builder_) {
            OH_AudioCodec_Destroy(aacEncoder_);
            aacEncoder_ = nullptr;
            return false;
        }
        OH_AudioStreamBuilder_SetSamplingRate(builder_, 48000);
        OH_AudioStreamBuilder_SetChannelCount(builder_, 1);
        OH_AudioStreamBuilder_SetSampleFormat(builder_, AUDIOSTREAM_SAMPLE_S16LE);
        OH_AudioStreamBuilder_SetEncodingType(builder_, AUDIOSTREAM_ENCODING_TYPE_RAW);
        OH_AudioStreamBuilder_SetCapturerInfo(builder_, AUDIOSTREAM_SOURCE_TYPE_MIC);
        OH_AudioStreamBuilder_SetCapturerReadDataCallback(builder_, &AudioCapturerAac::OnReadPcmData, this);

        if (OH_AudioStreamBuilder_GenerateCapturer(builder_, &capturer_) != AUDIOSTREAM_SUCCESS || !capturer_) {
            OH_LOG_ERROR(LOG_APP, "OH_AudioStreamBuilder_GenerateCapturer failed (check MICROPHONE permission)");
            OH_AudioStreamBuilder_Destroy(builder_);
            builder_ = nullptr;
            OH_AudioCodec_Destroy(aacEncoder_);
            aacEncoder_ = nullptr;
            return false;
        }

        if (noiseReduction_.load()) {
            OH_AudioCapturer_SetNoiseReductionMode(capturer_, AUDIO_NOISE_REDUCTION_MODE_STANDARD);
        }
        pcmBytesAccum_ = 0;
        running_.store(true);

        if (OH_AudioCodec_Start(aacEncoder_) != AV_ERR_OK) {
            Stop();
            return false;
        }
        if (OH_AudioCapturer_Start(capturer_) != AUDIOSTREAM_SUCCESS) {
            OH_LOG_ERROR(LOG_APP, "OH_AudioCapturer_Start failed");
            Stop();
            return false;
        }
        OH_LOG_INFO(LOG_APP, "AudioCapturerAac started (48kHz Mono AAC 96kbps)");
        return true;
    }

    void Stop() {
        running_.store(false);
        vuLevel_.store(0);
        if (capturer_) {
            OH_AudioCapturer_Stop(capturer_);
            OH_AudioCapturer_Release(capturer_);
            capturer_ = nullptr;
        }
        if (builder_) {
            OH_AudioStreamBuilder_Destroy(builder_);
            builder_ = nullptr;
        }
        {
            std::lock_guard<std::mutex> lock(pcmMtx_);
            pcmFifo_.clear();
            freeInputBuffers_.clear();
        }
        if (aacEncoder_) {
            OH_AudioCodec_Stop(aacEncoder_);
            OH_AudioCodec_Destroy(aacEncoder_);
            aacEncoder_ = nullptr;
        }
    }

private:
    struct PendingInputSlot {
        uint32_t index;
        OH_AVBuffer *buffer;
    };

    static void OnReadPcmData(OH_AudioCapturer * /*capturer*/, void *userData, void *audioData, int32_t audioDataSize) {
        auto *self = static_cast<AudioCapturerAac *>(userData);
        if (!self || !self->running_.load() || !audioData || audioDataSize <= 0) {
            return;
        }

        const int16_t *samples = static_cast<const int16_t *>(audioData);
        int32_t sampleCount = audioDataSize / 2;
        float g = self->gain_.load();

        std::vector<int16_t> gained(static_cast<size_t>(sampleCount));
        double sumSq = 0.0;
        for (int32_t i = 0; i < sampleCount; ++i) {
            float v = static_cast<float>(samples[i]) * g;
            if (v > 32767.0f) v = 32767.0f;
            if (v < -32768.0f) v = -32768.0f;
            int16_t s = static_cast<int16_t>(v);
            gained[static_cast<size_t>(i)] = s;
            double norm = static_cast<double>(s) / 32768.0;
            sumSq += norm * norm;
        }

        double rms = sampleCount > 0 ? std::sqrt(sumSq / sampleCount) : 0.0;
        // Convert RMS to perceptual dB VU scale 0..100
        double db = 20.0 * std::log10(rms + 1e-5);
        int pct = static_cast<int>(std::round((db + 52.0) / 50.0 * 100.0));
        if (pct < 0) pct = 0;
        if (pct > 100) pct = 100;
        int prev = self->vuLevel_.load();
        self->vuLevel_.store(pct > prev ? pct : (prev * 7 + pct * 3) / 10);

        const uint8_t *rawBytes = reinterpret_cast<const uint8_t *>(gained.data());
        std::lock_guard<std::mutex> lock(self->pcmMtx_);
        if (self->pcmFifo_.size() < 48000 * 2) {
            self->pcmFifo_.insert(self->pcmFifo_.end(), rawBytes, rawBytes + sampleCount * 2);
        }
        self->PumpEncoderLocked();
    }

    void PumpEncoderLocked() {
        // 1024 PCM samples * 2 bytes = 2048 bytes per AAC-LC frame
        constexpr size_t kAacFrameBytes = 2048;
        while (!freeInputBuffers_.empty() && pcmFifo_.size() >= kAacFrameBytes && aacEncoder_) {
            PendingInputSlot slot = freeInputBuffers_.front();
            freeInputBuffers_.pop_front();

            uint8_t *dst = OH_AVBuffer_GetAddr(slot.buffer);
            int32_t cap = OH_AVBuffer_GetCapacity(slot.buffer);
            if (!dst || cap < static_cast<int32_t>(kAacFrameBytes)) {
                continue;
            }
            for (size_t i = 0; i < kAacFrameBytes; ++i) {
                dst[i] = pcmFifo_[i];
            }
            pcmFifo_.erase(pcmFifo_.begin(), pcmFifo_.begin() + kAacFrameBytes);

            int64_t ptsUs = (pcmBytesAccum_ * 1000000LL) / (48000LL * 2LL);
            pcmBytesAccum_ += kAacFrameBytes;

            OH_AVCodecBufferAttr attr{};
            attr.pts = ptsUs;
            attr.size = static_cast<int32_t>(kAacFrameBytes);
            attr.offset = 0;
            attr.flags = AVCODEC_BUFFER_FLAGS_NONE;
            OH_AVBuffer_SetBufferAttr(slot.buffer, &attr);
            OH_AudioCodec_PushInputBuffer(aacEncoder_, slot.index);
        }
    }

    static void OnCodecError(OH_AVCodec * /*codec*/, int32_t err, void * /*userData*/) {
        OH_LOG_ERROR(LOG_APP, "AAC codec error: %{public}d", err);
    }

    static void OnCodecStreamChanged(OH_AVCodec * /*codec*/, OH_AVFormat * /*format*/, void * /*userData*/) {}

    static void OnCodecNeedInput(OH_AVCodec * /*codec*/, uint32_t index, OH_AVBuffer *buffer, void *userData) {
        auto *self = static_cast<AudioCapturerAac *>(userData);
        if (!self || !self->running_.load() || !buffer) return;
        std::lock_guard<std::mutex> lock(self->pcmMtx_);
        self->freeInputBuffers_.push_back({index, buffer});
        self->PumpEncoderLocked();
    }

    static void OnCodecNewOutput(OH_AVCodec *codec, uint32_t index, OH_AVBuffer *buffer, void *userData) {
        auto *self = static_cast<AudioCapturerAac *>(userData);
        if (self && self->running_.load() && buffer) {
            OH_AVCodecBufferAttr attr{};
            if (OH_AVBuffer_GetBufferAttr(buffer, &attr) == AV_ERR_OK && attr.size > 0) {
                uint8_t *addr = OH_AVBuffer_GetAddr(buffer);
                if (addr) {
                    bool isCfg = (attr.flags & AVCODEC_BUFFER_FLAGS_CODEC_DATA) != 0;
                    OnAacPacketCallback cb;
                    {
                        std::lock_guard<std::mutex> lock(self->mtx_);
                        cb = self->onPacket_;
                    }
                    if (cb) {
                        cb(addr + attr.offset, static_cast<size_t>(attr.size), attr.pts, isCfg);
                    }
                }
            }
        }
        OH_AudioCodec_FreeOutputBuffer(codec, index);
    }

    OH_AudioStreamBuilder *builder_ = nullptr;
    OH_AudioCapturer *capturer_ = nullptr;
    OH_AVCodec *aacEncoder_ = nullptr;

    std::atomic<bool> running_{false};
    std::atomic<float> gain_{1.0f};
    std::atomic<int> vuLevel_{0};
    std::atomic<bool> noiseReduction_{false};

    std::mutex pcmMtx_;
    std::deque<uint8_t> pcmFifo_;
    std::deque<PendingInputSlot> freeInputBuffers_;
    int64_t pcmBytesAccum_ = 0;

    std::mutex mtx_;
    OnAacPacketCallback onPacket_;
};

} // namespace prismcam

#endif // PRISM_CAM_AUDIO_CAPTURER_AAC_H
