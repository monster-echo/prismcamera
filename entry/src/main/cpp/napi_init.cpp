#include "napi/native_api.h"
#include "audio_capturer_aac.h"
#include "cube_lut.h"
#include "flv_muxer.h"
#include "gpu_compositor.h"
#include "web_studio_html.h"

#include <multimedia/player_framework/native_avbuffer.h>
#include <multimedia/player_framework/native_avbuffer_info.h>
#include <multimedia/player_framework/native_avcodec_base.h>
#include <multimedia/player_framework/native_avcodec_videoencoder.h>
#include <multimedia/player_framework/native_avformat.h>
#include <native_window/external_window.h>
#include <hilog/log.h>

#include <arpa/inet.h>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <csignal>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <mutex>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <sstream>
#include <string>
#include <sys/socket.h>
#include <sys/time.h>
#include <thread>
#include <unistd.h>
#include <vector>

#ifndef MSG_NOSIGNAL
#define MSG_NOSIGNAL 0
#endif

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0x3201
#define LOG_TAG "PrismCamNative"

namespace prismcam {

struct MuxPacket {
    bool isAudio = false;
    bool isKeyFrame = false;
    uint32_t clockMs = 0;
    std::vector<uint8_t> payload; // Annex-B for video, raw/ADTS AAC for audio
};

struct StreamClient {
    int fd = -1;
    bool isFlv = true;
    bool sentVideoHeader = false;
    bool sentAudioHeader = false;
    bool waitingForKeyFrame = true;
    int64_t baseClockMs = -1;
};

struct GpuPipelineSurfaces {
    std::string videoSurfaceId;
    std::string drainSurfaceId;
};

class PrismZeroCopyEngine {
public:
    static PrismZeroCopyEngine &Instance() {
        static PrismZeroCopyEngine inst;
        return inst;
    }

    PrismZeroCopyEngine() {
        std::signal(SIGPIPE, SIG_IGN);
        streamOrigin_ = std::chrono::steady_clock::now();
        audioEngine_.SetCallback([this](const uint8_t *data, size_t size, int64_t /*ptsUs*/, bool isCfg) {
            this->HandleEncodedAudio(data, size, isCfg);
        });
    }

    uint32_t NowClockMs() const {
        auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(
            std::chrono::steady_clock::now() - streamOrigin_).count();
        return ms > 0 ? static_cast<uint32_t>(ms) : 0;
    }

    GpuPipelineSurfaces InitGpuPipeline(const std::string &previewSurfaceIdStr,
                                        int32_t sensorW,
                                        int32_t sensorH,
                                        int32_t drainW,
                                        int32_t drainH,
                                        int32_t outW,
                                        int32_t outH,
                                        int32_t fps,
                                        int64_t bitrate,
                                        int32_t sensorRotDeg,
                                        bool isFront) {
        StopVideoPipelineOnly();

        width_ = outW;
        height_ = outH;
        targetFps_ = fps;
        bitrate_ = bitrate;

        encoder_ = OH_VideoEncoder_CreateByMime(OH_AVCODEC_MIMETYPE_VIDEO_AVC);
        if (!encoder_) {
            OH_LOG_ERROR(LOG_APP, "OH_VideoEncoder_CreateByMime failed");
            return {};
        }

        OH_AVCodecCallback cb = {
            &PrismZeroCopyEngine::OnError,
            &PrismZeroCopyEngine::OnStreamChanged,
            &PrismZeroCopyEngine::OnNeedInputBuffer,
            &PrismZeroCopyEngine::OnNewOutputBuffer
        };
        if (OH_VideoEncoder_RegisterCallback(encoder_, cb, this) != AV_ERR_OK) {
            StopVideoPipelineOnly();
            return {};
        }

        if (!ConfigureWithPixelFormat(AV_PIXEL_FORMAT_RGBA) &&
            !ConfigureWithPixelFormat(AV_PIXEL_FORMAT_SURFACE_FORMAT) &&
            !ConfigureWithPixelFormat(AV_PIXEL_FORMAT_NV12)) {
            OH_LOG_ERROR(LOG_APP, "Configure failed for RGBA / SURFACE_FORMAT / NV12");
            StopVideoPipelineOnly();
            return {};
        }

        if (OH_VideoEncoder_GetSurface(encoder_, &nativeWindow_) != AV_ERR_OK || !nativeWindow_) {
            OH_LOG_ERROR(LOG_APP, "OH_VideoEncoder_GetSurface failed");
            StopVideoPipelineOnly();
            return {};
        }

        if (OH_VideoEncoder_Prepare(encoder_) != AV_ERR_OK ||
            OH_VideoEncoder_Start(encoder_) != AV_ERR_OK) {
            OH_LOG_ERROR(LOG_APP, "OH_VideoEncoder_Prepare/Start failed");
            StopVideoPipelineOnly();
            return {};
        }
        encoderRunning_.store(true);
        // Notify existing connected clients to expect fresh SPS/PPS header on resolution switch
        ResetClientsForResolutionSwitch();

        uint64_t prevSurfId = std::strtoull(previewSurfaceIdStr.c_str(), nullptr, 10);
        GpuPipelineSurfaces res;
        if (!gpuCompositor_.Start(prevSurfId, nativeWindow_, sensorW, sensorH, drainW, drainH, outW, outH,
                                  sensorRotDeg, isFront, res.videoSurfaceId, res.drainSurfaceId)) {
            OH_LOG_ERROR(LOG_APP, "gpuCompositor_.Start failed");
            StopVideoPipelineOnly();
            return {};
        }
        return res;
    }

    // Legacy direct encoder init fallback
    std::string InitEncoder(int32_t width, int32_t height, int32_t fps, int64_t bitrate) {
        StopVideoPipelineOnly();
        width_ = width;
        height_ = height;
        targetFps_ = fps;
        bitrate_ = bitrate;

        encoder_ = OH_VideoEncoder_CreateByMime(OH_AVCODEC_MIMETYPE_VIDEO_AVC);
        if (!encoder_) return "";

        OH_AVCodecCallback cb = {
            &PrismZeroCopyEngine::OnError,
            &PrismZeroCopyEngine::OnStreamChanged,
            &PrismZeroCopyEngine::OnNeedInputBuffer,
            &PrismZeroCopyEngine::OnNewOutputBuffer
        };
        if (OH_VideoEncoder_RegisterCallback(encoder_, cb, this) != AV_ERR_OK) {
            StopVideoPipelineOnly();
            return "";
        }
        if (!ConfigureWithPixelFormat(AV_PIXEL_FORMAT_SURFACE_FORMAT) &&
            !ConfigureWithPixelFormat(AV_PIXEL_FORMAT_NV12)) {
            StopVideoPipelineOnly();
            return "";
        }
        if (OH_VideoEncoder_GetSurface(encoder_, &nativeWindow_) != AV_ERR_OK || !nativeWindow_) {
            StopVideoPipelineOnly();
            return "";
        }
        uint64_t surfaceId = 0;
        if (OH_NativeWindow_GetSurfaceId(nativeWindow_, &surfaceId) != 0 || surfaceId == 0) {
            StopVideoPipelineOnly();
            return "";
        }
        if (OH_VideoEncoder_Prepare(encoder_) != AV_ERR_OK) {
            StopVideoPipelineOnly();
            return "";
        }
        return std::to_string(surfaceId);
    }

    bool Start(uint16_t port) {
        StartServerIfNeeded(port);
        if (!encoder_) {
            return serverRunning_.load();
        }
        if (!encoderRunning_.load()) {
            if (OH_VideoEncoder_Start(encoder_) != AV_ERR_OK) {
                return false;
            }
            encoderRunning_.store(true);
        }
        return true;
    }

    void UpdateStudioParams(const GpuStudioParams &p) {
        gpuCompositor_.SetParams(p);
    }

    GpuStudioParams GetStudioParams() {
        return gpuCompositor_.GetParams();
    }

    void UpdateSensorOrientation(int32_t rotDeg, bool isFront) {
        gpuCompositor_.UpdateSensorOrientation(rotDeg, isFront);
    }

    std::string LoadCustomCubeLut(const std::string &cubeText) {
        std::string title = "Custom LUT";
        if (!gpuCompositor_.LoadCustomCubeLut(cubeText, title)) {
            return "";
        }
        std::lock_guard<std::mutex> lock(lutTitleMtx_);
        customLutTitle_ = title.empty() ? "Custom .cube" : title;
        return customLutTitle_;
    }

    std::string GetCustomLutTitle() {
        std::lock_guard<std::mutex> lock(lutTitleMtx_);
        return customLutTitle_;
    }

    void SetOverlayRgba(int32_t width, int32_t height, const uint8_t *rgba, size_t byteLen) {
        gpuCompositor_.SetOverlayRgba(width, height, rgba, byteLen);
    }

    void SetPreviewEnabled(bool enabled) {
        gpuCompositor_.SetPreviewEnabled(enabled);
    }

    bool LoadAiSegModel(const uint8_t *data, size_t byteLen) {
        return gpuCompositor_.LoadAiSegModel(data, byteLen);
    }

    bool LoadHairSegModel(const uint8_t *data, size_t byteLen) {
        return gpuCompositor_.LoadHairSegModel(data, byteLen);
    }

    bool LoadFaceLandmarkModel(const uint8_t *param, size_t paramLen, const uint8_t *bin, size_t binLen) {
        return gpuCompositor_.LoadFaceLandmarkModel(param, paramLen, bin, binLen);
    }

    void SetFaceRect(bool hasFace, float cx, float cy, float rw, float rh) {
        gpuCompositor_.SetFaceRect(hasFace, cx, cy, rw, rh);
    }

    void SetFaceEyes(bool hasEyes, float lx, float ly, float rx, float ry,
                     float lw, float lh, float rw, float rh) {
        gpuCompositor_.SetFaceEyes(hasEyes, lx, ly, rx, ry, lw, lh, rw, rh);
    }

    void SetFaceStickerRgba(int32_t width, int32_t height, const uint8_t *rgba, size_t byteLen) {
        gpuCompositor_.SetFaceStickerRgba(width, height, rgba, byteLen);
    }

    void SetCustomBgRgba(int32_t width, int32_t height, const uint8_t *rgba, size_t byteLen) {
        gpuCompositor_.SetCustomBgRgba(width, height, rgba, byteLen);
    }

    void SetBrandLogoPng(const uint8_t *data, size_t byteLen) {
        std::lock_guard<std::mutex> lock(logoMtx_);
        if (data && byteLen > 0) {
            brandLogoPng_.assign(data, data + byteLen);
        } else {
            brandLogoPng_.clear();
        }
    }

    void SetStudioStateJson(const std::string &json) {
        std::lock_guard<std::mutex> lock(studioStateMtx_);
        studioStateJson_ = json;
    }

    std::string GetStudioStateJson() {
        std::lock_guard<std::mutex> lock(studioStateMtx_);
        return studioStateJson_;
    }

    bool IsGpuAvailable() const {
        return gpuCompositor_.IsHardwareGpuActive();
    }

    bool IsAiSegAvailable() const {
        return gpuCompositor_.IsAiSegAvailable();
    }

    bool IsHairSegAvailable() const {
        return gpuCompositor_.IsHairSegAvailable();
    }

    std::string GetGpuRenderer() {
        return gpuCompositor_.GetGpuRendererName();
    }

    bool SetAudioEnabled(bool enabled) {
        if (enabled) {
            if (audioEngine_.IsRunning()) return true;
            return audioEngine_.Start();
        } else {
            audioEngine_.Stop();
            return true;
        }
    }

    void SetAudioGain(float gain) {
        audioEngine_.SetGain(gain);
    }

    void SetAudioNoiseReduction(bool enabled) {
        audioEngine_.SetNoiseReduction(enabled);
    }

    bool IsAudioRunning() const { return audioEngine_.IsRunning(); }
    int GetAudioLevel() const { return audioEngine_.GetLevelPercent(); }
    float GetAudioGain() const { return audioEngine_.GetGain(); }

    void RequestInstantIDR() {
        std::lock_guard<std::mutex> lock(encParamMtx_);
        if (!encoder_ || !encoderRunning_.load()) return;
        OH_AVFormat *fmt = OH_AVFormat_Create();
        OH_AVFormat_SetIntValue(fmt, OH_MD_KEY_REQUEST_I_FRAME, 1);
        OH_VideoEncoder_SetParameter(encoder_, fmt);
        OH_AVFormat_Destroy(fmt);
    }

    void UpdateBitrate(int64_t bitrate) {
        std::lock_guard<std::mutex> lock(encParamMtx_);
        bitrate_ = bitrate;
        if (!encoder_ || !encoderRunning_.load()) return;
        OH_AVFormat *fmt = OH_AVFormat_Create();
        OH_AVFormat_SetLongValue(fmt, OH_MD_KEY_BITRATE, bitrate);
        OH_VideoEncoder_SetParameter(encoder_, fmt);
        OH_AVFormat_Destroy(fmt);
    }

    void SetFrozen(bool frozen) {
        frozen_.store(frozen);
        if (!frozen) {
            RequestInstantIDR();
        }
    }

    void StopAll() {
        audioEngine_.Stop();
        StopVideoPipelineOnly();
        StopServerOnly();
    }

    void StopVideoPipelineOnly() {
        gpuCompositor_.Stop();
        {
            std::lock_guard<std::mutex> lock(encParamMtx_);
            encoderRunning_.store(false);
            if (encoder_) {
                OH_VideoEncoder_Stop(encoder_);
                OH_VideoEncoder_Destroy(encoder_);
                encoder_ = nullptr;
            }
            if (nativeWindow_) {
                OH_NativeWindow_DestroyNativeWindow(nativeWindow_);
                nativeWindow_ = nullptr;
            }
        }
        {
            std::lock_guard<std::mutex> qlock(queueMtx_);
            packetQueue_.clear();
        }
        measuredFps_.store(0);
        measuredKbps_.store(0);
    }

    std::vector<std::string> DrainRemoteCommands() {
        std::lock_guard<std::mutex> lock(cmdMtx_);
        std::vector<std::string> out(pendingCommands_.begin(), pendingCommands_.end());
        pendingCommands_.clear();
        return out;
    }

    bool IsStreaming() const { return encoderRunning_.load(); }
    int32_t GetClientCount() {
        std::lock_guard<std::mutex> lock(clientsMtx_);
        return static_cast<int32_t>(clients_.size());
    }
    int32_t GetMeasuredFps() const { return measuredFps_.load(); }
    int32_t GetMeasuredKbps() const { return measuredKbps_.load(); }
    int64_t GetTotalSentBytes() const { return totalSentBytes_.load(); }

private:
    void ResetClientsForResolutionSwitch() {
        std::lock_guard<std::mutex> lock(clientsMtx_);
        for (auto &c : clients_) {
            c.sentVideoHeader = false;
            c.waitingForKeyFrame = true;
        }
    }

    bool ConfigureWithPixelFormat(int32_t pixelFmt) {
        // Attempt 1: Constrained Baseline (0 DPB reorder frames in VideoToolbox/FFmpeg!) + Low Latency + 0 B-Frames
        OH_AVFormat *format = OH_AVFormat_Create();
        OH_AVFormat_SetIntValue(format, OH_MD_KEY_WIDTH, width_);
        OH_AVFormat_SetIntValue(format, OH_MD_KEY_HEIGHT, height_);
        OH_AVFormat_SetIntValue(format, OH_MD_KEY_PIXEL_FORMAT, pixelFmt);
        OH_AVFormat_SetDoubleValue(format, OH_MD_KEY_FRAME_RATE, static_cast<double>(targetFps_));
        OH_AVFormat_SetIntValue(format, OH_MD_KEY_PROFILE, AVC_PROFILE_BASELINE);
        OH_AVFormat_SetIntValue(format, OH_MD_KEY_VIDEO_ENCODE_BITRATE_MODE, BITRATE_MODE_CBR);
        OH_AVFormat_SetLongValue(format, OH_MD_KEY_BITRATE, bitrate_);
        OH_AVFormat_SetIntValue(format, OH_MD_KEY_I_FRAME_INTERVAL, 333);
        OH_AVFormat_SetIntValue(format, OH_MD_KEY_VIDEO_ENABLE_LOW_LATENCY, 1);
        OH_AVFormat_SetIntValue(format, OH_MD_KEY_VIDEO_ENCODER_ENABLE_B_FRAME, 0);
        OH_AVFormat_SetIntValue(format, OH_MD_KEY_VIDEO_ENCODER_MAX_B_FRAMES, 0);
        OH_AVErrCode ret = OH_VideoEncoder_Configure(encoder_, format);
        OH_AVFormat_Destroy(format);
        if (ret == AV_ERR_OK) {
            OH_LOG_INFO(LOG_APP, "AVCodec configured: BASELINE + LOW_LATENCY + 0 B-frames (%{public}dx%{public}d @ %{public}lld bps)",
                        width_, height_, static_cast<long long>(bitrate_));
            return true;
        }
        // Attempt 2: Baseline without optional API20 B-frame keys
        OH_AVFormat *baseOnly = OH_AVFormat_Create();
        OH_AVFormat_SetIntValue(baseOnly, OH_MD_KEY_WIDTH, width_);
        OH_AVFormat_SetIntValue(baseOnly, OH_MD_KEY_HEIGHT, height_);
        OH_AVFormat_SetIntValue(baseOnly, OH_MD_KEY_PIXEL_FORMAT, pixelFmt);
        OH_AVFormat_SetDoubleValue(baseOnly, OH_MD_KEY_FRAME_RATE, static_cast<double>(targetFps_));
        OH_AVFormat_SetIntValue(baseOnly, OH_MD_KEY_PROFILE, AVC_PROFILE_BASELINE);
        OH_AVFormat_SetIntValue(baseOnly, OH_MD_KEY_VIDEO_ENCODE_BITRATE_MODE, BITRATE_MODE_CBR);
        OH_AVFormat_SetLongValue(baseOnly, OH_MD_KEY_BITRATE, bitrate_);
        OH_AVFormat_SetIntValue(baseOnly, OH_MD_KEY_I_FRAME_INTERVAL, 333);
        OH_AVFormat_SetIntValue(baseOnly, OH_MD_KEY_VIDEO_ENABLE_LOW_LATENCY, 1);
        ret = OH_VideoEncoder_Configure(encoder_, baseOnly);
        OH_AVFormat_Destroy(baseOnly);
        if (ret == AV_ERR_OK) {
            OH_LOG_INFO(LOG_APP, "AVCodec configured: BASELINE + LOW_LATENCY");
            return true;
        }
        // Attempt 3: Basic fallback
        OH_AVFormat *basic = OH_AVFormat_Create();
        OH_AVFormat_SetIntValue(basic, OH_MD_KEY_WIDTH, width_);
        OH_AVFormat_SetIntValue(basic, OH_MD_KEY_HEIGHT, height_);
        OH_AVFormat_SetIntValue(basic, OH_MD_KEY_PIXEL_FORMAT, pixelFmt);
        OH_AVFormat_SetDoubleValue(basic, OH_MD_KEY_FRAME_RATE, static_cast<double>(targetFps_));
        OH_AVFormat_SetIntValue(basic, OH_MD_KEY_VIDEO_ENCODE_BITRATE_MODE, BITRATE_MODE_CBR);
        OH_AVFormat_SetLongValue(basic, OH_MD_KEY_BITRATE, bitrate_);
        OH_AVFormat_SetIntValue(basic, OH_MD_KEY_I_FRAME_INTERVAL, 333);
        ret = OH_VideoEncoder_Configure(encoder_, basic);
        OH_AVFormat_Destroy(basic);
        return ret == AV_ERR_OK;
    }

    static void OnError(OH_AVCodec * /*codec*/, int32_t errorCode, void * /*userData*/) {
        OH_LOG_ERROR(LOG_APP, "AVCodec error callback: %{public}d", errorCode);
    }

    static void OnStreamChanged(OH_AVCodec * /*codec*/, OH_AVFormat * /*format*/, void * /*userData*/) {}
    static void OnNeedInputBuffer(OH_AVCodec * /*codec*/, uint32_t /*index*/, OH_AVBuffer * /*buffer*/, void * /*userData*/) {}

    static void OnNewOutputBuffer(OH_AVCodec *codec, uint32_t index, OH_AVBuffer *buffer, void *userData) {
        auto *self = static_cast<PrismZeroCopyEngine *>(userData);
        OH_AVCodecBufferAttr attr{};
        if (self && buffer && OH_AVBuffer_GetBufferAttr(buffer, &attr) == AV_ERR_OK && attr.size > 0) {
            uint8_t *addr = OH_AVBuffer_GetAddr(buffer);
            if (addr) {
                self->HandleEncodedVideo(addr + attr.offset, static_cast<size_t>(attr.size), attr.flags);
            }
        }
        OH_VideoEncoder_FreeOutputBuffer(codec, index);
    }

    void HandleEncodedVideo(const uint8_t *payload, size_t size, uint32_t flags) {
        if ((flags & AVCODEC_BUFFER_FLAGS_CODEC_DATA) || (flags & AVCODEC_BUFFER_FLAGS_SYNC_FRAME)) {
            auto nalus = SplitAnnexBNalus(payload, size);
            std::lock_guard<std::mutex> hlock(headerMtx_);
            if (flags & AVCODEC_BUFFER_FLAGS_CODEC_DATA) {
                annexBHeader_.assign(payload, payload + size);
            }
            for (const auto &n : nalus) {
                if (n.type == 7) {
                    sps_.assign(n.data, n.data + n.size);
                } else if (n.type == 8) {
                    pps_.assign(n.data, n.data + n.size);
                }
            }
        }

        if (flags & AVCODEC_BUFFER_FLAGS_CODEC_DATA) {
            return;
        }

        UpdateTelemetry(size);
        if (frozen_.load()) {
            return;
        }

        bool needIdr = false;
        {
            std::lock_guard<std::mutex> qlock(queueMtx_);
            // Ultra-tight 4-packet ring queue so network jitter never builds multi-frame latency!
            if (packetQueue_.size() >= 4) {
                packetQueue_.clear();
                needIdr = true;
            }
            MuxPacket pkt;
            pkt.isAudio = false;
            pkt.isKeyFrame = (flags & AVCODEC_BUFFER_FLAGS_SYNC_FRAME) != 0;
            pkt.clockMs = NowClockMs();
            pkt.payload.assign(payload, payload + size);
            packetQueue_.push_back(std::move(pkt));
        }
        queueCv_.notify_one();
        if (needIdr) {
            MarkAllClientsWaitingForKeyFrame();
            RequestInstantIDR();
        }
    }

    void HandleEncodedAudio(const uint8_t *payload, size_t size, bool isConfig) {
        if (isConfig) {
            std::lock_guard<std::mutex> hlock(headerMtx_);
            aacAsc_.assign(payload, payload + size);
            return;
        }
        if (frozen_.load()) {
            return;
        }
        {
            std::lock_guard<std::mutex> qlock(queueMtx_);
            if (packetQueue_.size() < 32) {
                MuxPacket pkt;
                pkt.isAudio = true;
                pkt.isKeyFrame = false;
                pkt.clockMs = NowClockMs();
                pkt.payload.assign(payload, payload + size);
                packetQueue_.push_back(std::move(pkt));
            }
        }
        queueCv_.notify_one();
    }

    void UpdateTelemetry(size_t frameBytes) {
        auto now = std::chrono::steady_clock::now();
        std::lock_guard<std::mutex> tlock(telemetryMtx_);
        if (windowStart_.time_since_epoch().count() == 0) {
            windowStart_ = now;
        }
        windowFrames_++;
        windowBytes_ += frameBytes;
        auto elapsedMs = std::chrono::duration_cast<std::chrono::milliseconds>(now - windowStart_).count();
        if (elapsedMs >= 1000) {
            measuredFps_.store(static_cast<int32_t>((windowFrames_ * 1000) / elapsedMs));
            measuredKbps_.store(static_cast<int32_t>((windowBytes_ * 8) / elapsedMs));
            windowFrames_ = 0;
            windowBytes_ = 0;
            windowStart_ = now;
        }
    }

    void MarkAllClientsWaitingForKeyFrame() {
        std::lock_guard<std::mutex> lock(clientsMtx_);
        for (auto &c : clients_) {
            c.waitingForKeyFrame = true;
        }
    }

    void StartServerIfNeeded(uint16_t port) {
        if (serverRunning_.load() && serverPort_ == port) {
            return;
        }
        StopServerOnly();

        serverFd_ = socket(AF_INET, SOCK_STREAM, 0);
        if (serverFd_ < 0) return;

        int opt = 1;
        setsockopt(serverFd_, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt));

        sockaddr_in addr{};
        addr.sin_family = AF_INET;
        addr.sin_addr.s_addr = INADDR_ANY;
        addr.sin_port = htons(port);
        if (bind(serverFd_, reinterpret_cast<sockaddr *>(&addr), sizeof(addr)) < 0) {
            close(serverFd_);
            serverFd_ = -1;
            return;
        }
        if (listen(serverFd_, 32) < 0) {
            close(serverFd_);
            serverFd_ = -1;
            return;
        }

        serverPort_ = port;
        serverRunning_.store(true);
        acceptThread_ = std::thread(&PrismZeroCopyEngine::AcceptLoop, this);
        senderThread_ = std::thread(&PrismZeroCopyEngine::SenderLoop, this);
    }

    void StopServerOnly() {
        serverRunning_.store(false);
        if (serverFd_ >= 0) {
            shutdown(serverFd_, SHUT_RDWR);
            close(serverFd_);
            serverFd_ = -1;
        }
        queueCv_.notify_all();
        if (acceptThread_.joinable()) acceptThread_.join();
        if (senderThread_.joinable()) senderThread_.join();

        std::lock_guard<std::mutex> lock(clientsMtx_);
        for (auto &c : clients_) {
            if (c.fd >= 0) {
                shutdown(c.fd, SHUT_RDWR);
                close(c.fd);
            }
        }
        clients_.clear();
    }

    static bool SendAllWithTimeout(int fd, const uint8_t *data, size_t len) {
        size_t offset = 0;
        while (offset < len) {
            ssize_t n = send(fd, data + offset, len - offset, MSG_NOSIGNAL);
            if (n <= 0) {
                return false;
            }
            offset += static_cast<size_t>(n);
        }
        return true;
    }

    static size_t ParseContentLength(const std::string &hdr) {
        size_t pos = hdr.find("Content-Length:");
        if (pos == std::string::npos) pos = hdr.find("content-length:");
        if (pos == std::string::npos) return 0;
        return static_cast<size_t>(std::strtoull(hdr.c_str() + pos + 15, nullptr, 10));
    }

    void HandleHttpClient(int fd) {
        struct Guard {
            std::atomic<int> &cnt;
            ~Guard() { cnt.fetch_sub(1); }
        } guard{activeHttpHandlers_};

        int nodelay = 1;
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &nodelay, sizeof(nodelay));
        timeval tv{3, 0};
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));

        std::string req;
        char buf[8192];
        size_t hdrEnd = std::string::npos;
        while (serverRunning_.load() && req.size() < 16384) {
            ssize_t rlen = recv(fd, buf, sizeof(buf), 0);
            if (rlen <= 0) {
                close(fd);
                return;
            }
            req.append(buf, static_cast<size_t>(rlen));
            hdrEnd = req.find("\r\n\r\n");
            if (hdrEnd != std::string::npos) {
                break;
            }
        }
        if (hdrEnd == std::string::npos) {
            close(fd);
            return;
        }

        // Read full body when Content-Length is present (supports up to 3.5MB .cube 3D LUT uploads)
        size_t contentLen = ParseContentLength(req.substr(0, hdrEnd));
        if (contentLen > 0 && contentLen <= 3500000) {
            size_t totalNeeded = hdrEnd + 4 + contentLen;
            while (serverRunning_.load() && req.size() < totalNeeded) {
                ssize_t more = recv(fd, buf, sizeof(buf), 0);
                if (more <= 0) break;
                req.append(buf, static_cast<size_t>(more));
            }
        }
        RouteHttpRequest(fd, req);
    }

    void AcceptLoop() {
        while (serverRunning_.load()) {
            int fd = accept(serverFd_, nullptr, nullptr);
            if (fd < 0) break;
            if (activeHttpHandlers_.fetch_add(1) >= 32) {
                activeHttpHandlers_.fetch_sub(1);
                close(fd);
                continue;
            }
            std::thread(&PrismZeroCopyEngine::HandleHttpClient, this, fd).detach();
        }
    }

    void SendJson(int fd, const std::string &jsonBody) {
        std::ostringstream hdr;
        hdr << "HTTP/1.1 200 OK\r\n"
            << "Content-Type: application/json; charset=utf-8\r\n"
            << "Access-Control-Allow-Origin: *\r\n"
            << "Cache-Control: no-store\r\n"
            << "Content-Length: " << jsonBody.size() << "\r\n"
            << "Connection: close\r\n\r\n";
        std::string hs = hdr.str();
        SendAllWithTimeout(fd, reinterpret_cast<const uint8_t *>(hs.data()), hs.size());
        SendAllWithTimeout(fd, reinterpret_cast<const uint8_t *>(jsonBody.data()), jsonBody.size());
        close(fd);
    }

    void RouteHttpRequest(int fd, const std::string &req) {
        size_t sp1 = req.find(' ');
        size_t sp2 = (sp1 == std::string::npos) ? std::string::npos : req.find(' ', sp1 + 1);
        std::string method = (sp1 == std::string::npos) ? "GET" : req.substr(0, sp1);
        std::string path = (sp1 != std::string::npos && sp2 != std::string::npos)
                               ? req.substr(sp1 + 1, sp2 - sp1 - 1)
                               : "/";
        size_t qpos = path.find('?');
        if (qpos != std::string::npos) {
            path = path.substr(0, qpos);
        }

        if (method == "OPTIONS") {
            const char *cors = "HTTP/1.1 204 No Content\r\n"
                               "Access-Control-Allow-Origin: *\r\n"
                               "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n"
                               "Access-Control-Allow-Headers: Content-Type\r\n"
                               "Connection: close\r\n\r\n";
            SendAllWithTimeout(fd, reinterpret_cast<const uint8_t *>(cors), std::strlen(cors));
            close(fd);
            return;
        }

        if (path == "/" || path == "/studio" || path == "/index.html") {
            size_t bodyLen = std::strlen(kWebStudioHtml);
            std::ostringstream hdr;
            hdr << "HTTP/1.1 200 OK\r\n"
                << "Content-Type: text/html; charset=utf-8\r\n"
                << "Cache-Control: no-store\r\n"
                << "Content-Length: " << bodyLen << "\r\n"
                << "Connection: close\r\n\r\n";
            std::string hs = hdr.str();
            SendAllWithTimeout(fd, reinterpret_cast<const uint8_t *>(hs.data()), hs.size());
            SendAllWithTimeout(fd, reinterpret_cast<const uint8_t *>(kWebStudioHtml), bodyLen);
            close(fd);
            return;
        }

        if (path == "/live" || path == "/clean") {
            size_t bodyLen = std::strlen(kWebLiveCleanHtml);
            std::ostringstream hdr;
            hdr << "HTTP/1.1 200 OK\r\n"
                << "Content-Type: text/html; charset=utf-8\r\n"
                << "Cache-Control: no-store\r\n"
                << "Content-Length: " << bodyLen << "\r\n"
                << "Connection: close\r\n\r\n";
            std::string hs = hdr.str();
            SendAllWithTimeout(fd, reinterpret_cast<const uint8_t *>(hs.data()), hs.size());
            SendAllWithTimeout(fd, reinterpret_cast<const uint8_t *>(kWebLiveCleanHtml), bodyLen);
            close(fd);
            return;
        }

        if (path == "/logo.png" || path == "/favicon.ico") {
            std::vector<uint8_t> logoCopy;
            {
                std::lock_guard<std::mutex> lock(logoMtx_);
                logoCopy = brandLogoPng_;
            }
            if (!logoCopy.empty()) {
                std::ostringstream hdr;
                hdr << "HTTP/1.1 200 OK\r\n"
                    << "Content-Type: image/png\r\n"
                    << "Access-Control-Allow-Origin: *\r\n"
                    << "Cache-Control: public, max-age=3600\r\n"
                    << "Content-Length: " << logoCopy.size() << "\r\n"
                    << "Connection: close\r\n\r\n";
                std::string hs = hdr.str();
                SendAllWithTimeout(fd, reinterpret_cast<const uint8_t *>(hs.data()), hs.size());
                SendAllWithTimeout(fd, logoCopy.data(), logoCopy.size());
            } else {
                const char *nf = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                SendAllWithTimeout(fd, reinterpret_cast<const uint8_t *>(nf), std::strlen(nf));
            }
            close(fd);
            return;
        }

        if (path == "/api/state") {
            auto p = GetStudioParams();
            std::string studioJson = GetStudioStateJson();
            if (studioJson.empty() || studioJson[0] != '{') {
                studioJson = "{}";
            }
            std::ostringstream body;
            body << "{\"streaming\":" << (encoderRunning_.load() ? "true" : "false")
                 << ",\"gpuAvailable\":" << (IsGpuAvailable() ? "true" : "false")
                 << ",\"aiSegAvailable\":" << (IsAiSegAvailable() ? "true" : "false")
                 << ",\"hairSegAvailable\":" << (IsHairSegAvailable() ? "true" : "false")
                 << ",\"gpuRenderer\":\"" << GetGpuRenderer() << "\""
                 << ",\"frozen\":" << (frozen_.load() ? "true" : "false")
                 << ",\"width\":" << width_
                 << ",\"height\":" << height_
                 << ",\"fps\":" << measuredFps_.load()
                 << ",\"kbps\":" << measuredKbps_.load()
                 << ",\"clients\":" << GetClientCount()
                 << ",\"audio\":" << (IsAudioRunning() ? "true" : "false")
                 << ",\"audioLevel\":" << GetAudioLevel()
                 << ",\"mirror\":" << (p.mirror ? "true" : "false")
                 << ",\"rotateStep\":" << p.rotateStep
                 << ",\"bgMode\":" << p.bgMode
                 << ",\"hairColorId\":" << p.hairColorId
                 << ",\"lutPreset\":" << p.lutPreset
                 << ",\"effectId\":" << p.effectId
                 << ",\"studio\":" << studioJson
                 << "}";
            SendJson(fd, body.str());
            return;
        }

        if (path == "/api/lut" && method == "POST") {
            size_t bodyPos = req.find("\r\n\r\n");
            std::string cubeBody = (bodyPos != std::string::npos) ? req.substr(bodyPos + 4) : "";
            std::string title = LoadCustomCubeLut(cubeBody);
            if (!title.empty()) {
                std::lock_guard<std::mutex> clock(cmdMtx_);
                pendingCommands_.push_back("{\"cmd\":\"custom_lut_loaded\"}");
                SendJson(fd, std::string("{\"ok\":true,\"title\":\"") + title + "\"}");
            } else {
                SendJson(fd, "{\"ok\":false}");
            }
            return;
        }

        if (path == "/api/command" && method == "POST") {
            size_t bodyPos = req.find("\r\n\r\n");
            std::string payload = (bodyPos != std::string::npos) ? req.substr(bodyPos + 4) : "";
            if (!payload.empty() && payload.size() < 16384) {
                std::lock_guard<std::mutex> clock(cmdMtx_);
                if (pendingCommands_.size() < 48) {
                    pendingCommands_.push_back(payload);
                }
            }
            SendJson(fd, "{\"ok\":true}");
            return;
        }

        // Live Video + Audio FLV / H.264 Stream
        bool isFlv = (path.find(".h264") == std::string::npos);
        const char *mime = isFlv ? "video/x-flv" : "application/octet-stream";
        std::ostringstream hdr;
        hdr << "HTTP/1.1 200 OK\r\n"
            << "Content-Type: " << mime << "\r\n"
            << "Access-Control-Allow-Origin: *\r\n"
            << "Cache-Control: no-cache, no-store\r\n"
            << "Pragma: no-cache\r\n"
            << "Connection: close\r\n\r\n";
        std::string hs = hdr.str();
        if (!SendAllWithTimeout(fd, reinterpret_cast<const uint8_t *>(hs.data()), hs.size())) {
            close(fd);
            return;
        }

        // Reduce send timeout to 450ms for live media streaming sockets
        timeval streamTv{0, 450000};
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &streamTv, sizeof(streamTv));

        if (isFlv) {
            auto flvHdr = BuildFlvHeader(IsAudioRunning());
            if (!SendAllWithTimeout(fd, flvHdr.data(), flvHdr.size())) {
                close(fd);
                return;
            }
        }

        {
            std::lock_guard<std::mutex> lock(clientsMtx_);
            StreamClient sc;
            sc.fd = fd;
            sc.isFlv = isFlv;
            sc.sentVideoHeader = false;
            sc.sentAudioHeader = false;
            sc.waitingForKeyFrame = true;
            sc.baseClockMs = -1;
            clients_.push_back(sc);
        }

        RequestInstantIDR();
    }

    void SenderLoop() {
        while (serverRunning_.load()) {
            MuxPacket pkt;
            {
                std::unique_lock<std::mutex> qlock(queueMtx_);
                queueCv_.wait(qlock, [this]() {
                    return !serverRunning_.load() || !packetQueue_.empty();
                });
                if (!serverRunning_.load()) break;
                pkt = std::move(packetQueue_.front());
                packetQueue_.pop_front();
            }

            std::vector<uint8_t> spsCopy;
            std::vector<uint8_t> ppsCopy;
            std::vector<uint8_t> annexBHdrCopy;
            std::vector<uint8_t> aacAscCopy;
            {
                std::lock_guard<std::mutex> hlock(headerMtx_);
                spsCopy = sps_;
                ppsCopy = pps_;
                annexBHdrCopy = annexBHeader_;
                aacAscCopy = aacAsc_;
            }

            std::lock_guard<std::mutex> clock(clientsMtx_);
            for (auto it = clients_.begin(); it != clients_.end();) {
                if (it->waitingForKeyFrame) {
                    if (pkt.isAudio || !pkt.isKeyFrame) {
                        ++it;
                        continue;
                    }
                }

                bool ok = true;
                if (it->isFlv) {
                    if (!pkt.isAudio) {
                        if (!it->sentVideoHeader) {
                            auto seqTag = BuildFlvAvcSeqHeaderTag(spsCopy, ppsCopy);
                            if (seqTag.empty()) {
                                ++it;
                                continue;
                            }
                            ok = SendAllWithTimeout(it->fd, seqTag.data(), seqTag.size());
                            it->sentVideoHeader = true;
                        }
                        if (ok) {
                            if (it->baseClockMs < 0) {
                                it->baseClockMs = pkt.clockMs;
                            }
                            uint32_t ptsMs = static_cast<uint32_t>(
                                std::max<int64_t>(0, static_cast<int64_t>(pkt.clockMs) - it->baseClockMs));
                            auto videoTag = BuildFlvVideoFrameTag(
                                pkt.payload.data(), pkt.payload.size(), ptsMs, pkt.isKeyFrame);
                            if (!videoTag.empty()) {
                                ok = SendAllWithTimeout(it->fd, videoTag.data(), videoTag.size());
                                if (ok) totalSentBytes_.fetch_add(static_cast<int64_t>(videoTag.size()));
                            }
                        }
                    } else {
                        if (!it->sentAudioHeader) {
                            auto aSeq = BuildFlvAacSeqHeaderTag(
                                aacAscCopy.empty() ? nullptr : aacAscCopy.data(), aacAscCopy.size());
                            ok = SendAllWithTimeout(it->fd, aSeq.data(), aSeq.size());
                            it->sentAudioHeader = true;
                        }
                        if (ok && it->baseClockMs >= 0) {
                            uint32_t ptsMs = static_cast<uint32_t>(
                                std::max<int64_t>(0, static_cast<int64_t>(pkt.clockMs) - it->baseClockMs));
                            auto audioTag = BuildFlvAacFrameTag(pkt.payload.data(), pkt.payload.size(), ptsMs);
                            if (!audioTag.empty()) {
                                ok = SendAllWithTimeout(it->fd, audioTag.data(), audioTag.size());
                                if (ok) totalSentBytes_.fetch_add(static_cast<int64_t>(audioTag.size()));
                            }
                        }
                    }
                } else if (!pkt.isAudio) {
                    if (!it->sentVideoHeader && !annexBHdrCopy.empty()) {
                        ok = SendAllWithTimeout(it->fd, annexBHdrCopy.data(), annexBHdrCopy.size());
                        it->sentVideoHeader = true;
                    }
                    if (ok) {
                        ok = SendAllWithTimeout(it->fd, pkt.payload.data(), pkt.payload.size());
                        if (ok) totalSentBytes_.fetch_add(static_cast<int64_t>(pkt.payload.size()));
                    }
                }

                if (!ok) {
                    shutdown(it->fd, SHUT_RDWR);
                    close(it->fd);
                    it = clients_.erase(it);
                } else {
                    if (!pkt.isAudio && pkt.isKeyFrame) {
                        it->waitingForKeyFrame = false;
                    }
                    ++it;
                }
            }
        }
    }

    GpuCompositor gpuCompositor_;
    AudioCapturerAac audioEngine_;

    OH_AVCodec *encoder_ = nullptr;
    OHNativeWindow *nativeWindow_ = nullptr;
    std::mutex encParamMtx_;

    int32_t width_ = 1080;
    int32_t height_ = 1920;
    int32_t targetFps_ = 30;
    int64_t bitrate_ = 8000000;

    int serverFd_ = -1;
    uint16_t serverPort_ = 9000;
    std::atomic<bool> serverRunning_{false};
    std::atomic<int> activeHttpHandlers_{0};
    std::atomic<bool> encoderRunning_{false};
    std::atomic<bool> frozen_{false};
    std::chrono::steady_clock::time_point streamOrigin_;

    std::mutex headerMtx_;
    std::vector<uint8_t> sps_;
    std::vector<uint8_t> pps_;
    std::vector<uint8_t> annexBHeader_;
    std::vector<uint8_t> aacAsc_;

    std::mutex lutTitleMtx_;
    std::string customLutTitle_;

    std::mutex logoMtx_;
    std::vector<uint8_t> brandLogoPng_;

    std::mutex studioStateMtx_;
    std::string studioStateJson_{"{}"};

    std::mutex queueMtx_;
    std::condition_variable queueCv_;
    std::deque<MuxPacket> packetQueue_;

    std::mutex clientsMtx_;
    std::vector<StreamClient> clients_;

    std::mutex cmdMtx_;
    std::deque<std::string> pendingCommands_;

    std::mutex telemetryMtx_;
    std::chrono::steady_clock::time_point windowStart_{};
    size_t windowFrames_ = 0;
    size_t windowBytes_ = 0;
    std::atomic<int32_t> measuredFps_{0};
    std::atomic<int32_t> measuredKbps_{0};
    std::atomic<int64_t> totalSentBytes_{0};

    std::thread acceptThread_;
    std::thread senderThread_;
};

} // namespace prismcam

// ================= NAPI Helpers & Bindings =================

static double GetPropDouble(napi_env env, napi_value obj, const char *key, double defVal) {
    bool has = false;
    if (napi_has_named_property(env, obj, key, &has) != napi_ok || !has) return defVal;
    napi_value val = nullptr;
    if (napi_get_named_property(env, obj, key, &val) != napi_ok || !val) return defVal;
    double out = defVal;
    if (napi_get_value_double(env, val, &out) != napi_ok) return defVal;
    return out;
}

static bool GetPropBool(napi_env env, napi_value obj, const char *key, bool defVal) {
    bool has = false;
    if (napi_has_named_property(env, obj, key, &has) != napi_ok || !has) return defVal;
    napi_value val = nullptr;
    if (napi_get_named_property(env, obj, key, &val) != napi_ok || !val) return defVal;
    bool out = defVal;
    if (napi_get_value_bool(env, val, &out) != napi_ok) return defVal;
    return out;
}

static std::string GetNapiString(napi_env env, napi_value val) {
    size_t len = 0;
    if (napi_get_value_string_utf8(env, val, nullptr, 0, &len) != napi_ok || len == 0) return "";
    std::string out(len, '\0');
    size_t written = 0;
    napi_get_value_string_utf8(env, val, &out[0], len + 1, &written);
    return out;
}

static napi_value InitGpuPipelineNapi(napi_env env, napi_callback_info info) {
    size_t argc = 11;
    napi_value args[11];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    std::string prevId = argc >= 1 ? GetNapiString(env, args[0]) : "";
    int32_t sensorW = 1920, sensorH = 1080, drainW = 1920, drainH = 1080;
    int32_t outW = 1080, outH = 1920, fps = 30, rotDeg = 90;
    int64_t bitrate = 8000000;
    bool isFront = false;

    if (argc >= 2) napi_get_value_int32(env, args[1], &sensorW);
    if (argc >= 3) napi_get_value_int32(env, args[2], &sensorH);
    if (argc >= 4) napi_get_value_int32(env, args[3], &drainW);
    if (argc >= 5) napi_get_value_int32(env, args[4], &drainH);
    if (argc >= 6) napi_get_value_int32(env, args[5], &outW);
    if (argc >= 7) napi_get_value_int32(env, args[6], &outH);
    if (argc >= 8) napi_get_value_int32(env, args[7], &fps);
    if (argc >= 9) napi_get_value_int64(env, args[8], &bitrate);
    if (argc >= 10) napi_get_value_int32(env, args[9], &rotDeg);
    if (argc >= 11) napi_get_value_bool(env, args[10], &isFront);

    auto res = prismcam::PrismZeroCopyEngine::Instance().InitGpuPipeline(
        prevId, sensorW, sensorH, drainW, drainH, outW, outH, fps, bitrate, rotDeg, isFront);

    napi_value obj = nullptr;
    napi_create_object(env, &obj);
    napi_value vVid = nullptr, vDrain = nullptr;
    napi_create_string_utf8(env, res.videoSurfaceId.c_str(), res.videoSurfaceId.size(), &vVid);
    napi_create_string_utf8(env, res.drainSurfaceId.c_str(), res.drainSurfaceId.size(), &vDrain);
    napi_set_named_property(env, obj, "videoSurfaceId", vVid);
    napi_set_named_property(env, obj, "drainSurfaceId", vDrain);
    return obj;
}

static napi_value InitEncoderNapi(napi_env env, napi_callback_info info) {
    size_t argc = 4;
    napi_value args[4];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t w = 1920, h = 1080, fps = 30;
    int64_t bitrate = 8000000;
    if (argc >= 1) napi_get_value_int32(env, args[0], &w);
    if (argc >= 2) napi_get_value_int32(env, args[1], &h);
    if (argc >= 3) napi_get_value_int32(env, args[2], &fps);
    if (argc >= 4) napi_get_value_int64(env, args[3], &bitrate);

    std::string surfaceId = prismcam::PrismZeroCopyEngine::Instance().InitEncoder(w, h, fps, bitrate);
    napi_value result = nullptr;
    napi_create_string_utf8(env, surfaceId.c_str(), surfaceId.size(), &result);
    return result;
}

static napi_value UpdateStudioParamsNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 1) return nullptr;

    auto p = prismcam::PrismZeroCopyEngine::Instance().GetStudioParams();
    napi_value o = args[0];

    p.mirror = GetPropBool(env, o, "mirror", p.mirror);
    p.rotateStep = static_cast<int32_t>(GetPropDouble(env, o, "rotateStep", p.rotateStep));
    p.zoom = static_cast<float>(GetPropDouble(env, o, "zoom", p.zoom));
    p.panX = static_cast<float>(GetPropDouble(env, o, "panX", p.panX));
    p.panY = static_cast<float>(GetPropDouble(env, o, "panY", p.panY));

    p.bgMode = static_cast<int32_t>(GetPropDouble(env, o, "bgMode", p.bgMode));
    p.bgOutline = static_cast<float>(GetPropDouble(env, o, "bgOutline", p.bgOutline));
    p.outlineR = static_cast<float>(GetPropDouble(env, o, "outlineR", p.outlineR));
    p.outlineG = static_cast<float>(GetPropDouble(env, o, "outlineG", p.outlineG));
    p.outlineB = static_cast<float>(GetPropDouble(env, o, "outlineB", p.outlineB));
    p.spotlight = static_cast<float>(GetPropDouble(env, o, "spotlight", p.spotlight));
    p.retouch = static_cast<float>(GetPropDouble(env, o, "retouch", p.retouch));
    p.beautyWhiten = static_cast<float>(GetPropDouble(env, o, "beautyWhiten", p.beautyWhiten));
    p.beautySlim = static_cast<float>(GetPropDouble(env, o, "beautySlim", p.beautySlim));
    p.beautyEye = static_cast<float>(GetPropDouble(env, o, "beautyEye", p.beautyEye));

    p.hairColorId = static_cast<int32_t>(GetPropDouble(env, o, "hairColorId", p.hairColorId));
    p.hairIntensity = static_cast<float>(GetPropDouble(env, o, "hairIntensity", p.hairIntensity));
    p.hairR = static_cast<float>(GetPropDouble(env, o, "hairR", p.hairR));
    p.hairG = static_cast<float>(GetPropDouble(env, o, "hairG", p.hairG));
    p.hairB = static_cast<float>(GetPropDouble(env, o, "hairB", p.hairB));
    p.hairBleach = static_cast<float>(GetPropDouble(env, o, "hairBleach", p.hairBleach));

    p.lutPreset = static_cast<int32_t>(GetPropDouble(env, o, "lutPreset", p.lutPreset));
    p.lutIntensity = static_cast<float>(GetPropDouble(env, o, "lutIntensity", p.lutIntensity));
    p.effectId = static_cast<int32_t>(GetPropDouble(env, o, "effectId", p.effectId));

    p.exposureEv = static_cast<float>(GetPropDouble(env, o, "exposureEv", p.exposureEv));
    p.wbTemp = static_cast<float>(GetPropDouble(env, o, "wbTemp", p.wbTemp));
    p.wbTint = static_cast<float>(GetPropDouble(env, o, "wbTint", p.wbTint));
    p.brightness = static_cast<float>(GetPropDouble(env, o, "brightness", p.brightness));
    p.hueDeg = static_cast<float>(GetPropDouble(env, o, "hueDeg", p.hueDeg));
    p.saturation = static_cast<float>(GetPropDouble(env, o, "saturation", p.saturation));
    p.vibrance = static_cast<float>(GetPropDouble(env, o, "vibrance", p.vibrance));
    p.contrast = static_cast<float>(GetPropDouble(env, o, "contrast", p.contrast));
    p.gamma = static_cast<float>(GetPropDouble(env, o, "gamma", p.gamma));
    p.sharpness = static_cast<float>(GetPropDouble(env, o, "sharpness", p.sharpness));

    p.camX = static_cast<float>(GetPropDouble(env, o, "camX", p.camX));
    p.camY = static_cast<float>(GetPropDouble(env, o, "camY", p.camY));
    p.camW = static_cast<float>(GetPropDouble(env, o, "camW", p.camW));
    p.camH = static_cast<float>(GetPropDouble(env, o, "camH", p.camH));
    p.camOpacity = static_cast<float>(GetPropDouble(env, o, "camOpacity", p.camOpacity));
    p.cornerRadiusPx = static_cast<float>(GetPropDouble(env, o, "cornerRadiusPx", p.cornerRadiusPx));
    p.borderWidthPx = static_cast<float>(GetPropDouble(env, o, "borderWidthPx", p.borderWidthPx));
    p.borderR = static_cast<float>(GetPropDouble(env, o, "borderR", p.borderR));
    p.borderG = static_cast<float>(GetPropDouble(env, o, "borderG", p.borderG));
    p.borderB = static_cast<float>(GetPropDouble(env, o, "borderB", p.borderB));
    p.canvasBgStyle = static_cast<int32_t>(GetPropDouble(env, o, "canvasBgStyle", p.canvasBgStyle));
    p.bgColorAR = static_cast<float>(GetPropDouble(env, o, "bgColorAR", p.bgColorAR));
    p.bgColorAG = static_cast<float>(GetPropDouble(env, o, "bgColorAG", p.bgColorAG));
    p.bgColorAB = static_cast<float>(GetPropDouble(env, o, "bgColorAB", p.bgColorAB));
    p.bgColorBR = static_cast<float>(GetPropDouble(env, o, "bgColorBR", p.bgColorBR));
    p.bgColorBG = static_cast<float>(GetPropDouble(env, o, "bgColorBG", p.bgColorBG));
    p.bgColorBB = static_cast<float>(GetPropDouble(env, o, "bgColorBB", p.bgColorBB));

    prismcam::PrismZeroCopyEngine::Instance().UpdateStudioParams(p);
    return nullptr;
}

static napi_value UpdateSensorOrientationNapi(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t rot = 90;
    bool isFront = false;
    if (argc >= 1) napi_get_value_int32(env, args[0], &rot);
    if (argc >= 2) napi_get_value_bool(env, args[1], &isFront);
    prismcam::PrismZeroCopyEngine::Instance().UpdateSensorOrientation(rot, isFront);
    return nullptr;
}

static napi_value LoadCubeLutNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    std::string cube = argc >= 1 ? GetNapiString(env, args[0]) : "";
    std::string title = prismcam::PrismZeroCopyEngine::Instance().LoadCustomCubeLut(cube);
    napi_value res = nullptr;
    napi_create_string_utf8(env, title.c_str(), title.size(), &res);
    return res;
}

static napi_value SetOverlayRgbaNapi(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t w = 0, h = 0;
    if (argc >= 1) napi_get_value_int32(env, args[0], &w);
    if (argc >= 2) napi_get_value_int32(env, args[1], &h);
    if (argc < 3 || w <= 0 || h <= 0) {
        prismcam::PrismZeroCopyEngine::Instance().SetOverlayRgba(0, 0, nullptr, 0);
        return nullptr;
    }
    void *data = nullptr;
    size_t byteLen = 0;
    bool isTyped = false;
    napi_is_typedarray(env, args[2], &isTyped);
    if (isTyped) {
        napi_typedarray_type ttype;
        napi_value ab = nullptr;
        size_t byteOff = 0;
        napi_get_typedarray_info(env, args[2], &ttype, &byteLen, &data, &ab, &byteOff);
    } else {
        napi_get_arraybuffer_info(env, args[2], &data, &byteLen);
    }
    prismcam::PrismZeroCopyEngine::Instance().SetOverlayRgba(
        w, h, static_cast<const uint8_t *>(data), byteLen);
    return nullptr;
}

static void ExtractBytesArg(napi_env env, napi_value val, void *&data, size_t &byteLen) {
    bool isTyped = false;
    napi_is_typedarray(env, val, &isTyped);
    if (isTyped) {
        napi_typedarray_type ttype;
        napi_value ab = nullptr;
        size_t byteOff = 0;
        napi_get_typedarray_info(env, val, &ttype, &byteLen, &data, &ab, &byteOff);
    } else {
        napi_get_arraybuffer_info(env, val, &data, &byteLen);
    }
}

static napi_value LoadAiSegModelNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool ok = false;
    if (argc >= 1) {
        void *data = nullptr;
        size_t byteLen = 0;
        ExtractBytesArg(env, args[0], data, byteLen);
        ok = prismcam::PrismZeroCopyEngine::Instance().LoadAiSegModel(
            static_cast<const uint8_t *>(data), byteLen);
    }
    napi_value res = nullptr;
    napi_get_boolean(env, ok, &res);
    return res;
}

static napi_value LoadHairSegModelNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool ok = false;
    if (argc >= 1) {
        void *data = nullptr;
        size_t byteLen = 0;
        ExtractBytesArg(env, args[0], data, byteLen);
        ok = prismcam::PrismZeroCopyEngine::Instance().LoadHairSegModel(
            static_cast<const uint8_t *>(data), byteLen);
    }
    napi_value res = nullptr;
    napi_get_boolean(env, ok, &res);
    return res;
}

static napi_value LoadFaceLandmarkModelNapi(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool ok = false;
    if (argc >= 2) {
        void *paramData = nullptr;
        void *binData = nullptr;
        size_t paramLen = 0;
        size_t binLen = 0;
        ExtractBytesArg(env, args[0], paramData, paramLen);
        ExtractBytesArg(env, args[1], binData, binLen);
        ok = prismcam::PrismZeroCopyEngine::Instance().LoadFaceLandmarkModel(
            static_cast<const uint8_t *>(paramData), paramLen,
            static_cast<const uint8_t *>(binData), binLen);
        OH_LOG_INFO(LOG_APP, "face landmark model load: %{public}s", ok ? "ok" : "failed");
    }
    napi_value res = nullptr;
    napi_get_boolean(env, ok, &res);
    return res;
}

static napi_value SetFaceRectNapi(napi_env env, napi_callback_info info) {
    size_t argc = 5;
    napi_value args[5];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool hasFace = false;
    double cx = 0.5, cy = 0.42, rw = 0.24, rh = 0.30;
    if (argc >= 1) napi_get_value_bool(env, args[0], &hasFace);
    if (argc >= 2) napi_get_value_double(env, args[1], &cx);
    if (argc >= 3) napi_get_value_double(env, args[2], &cy);
    if (argc >= 4) napi_get_value_double(env, args[3], &rw);
    if (argc >= 5) napi_get_value_double(env, args[4], &rh);
    prismcam::PrismZeroCopyEngine::Instance().SetFaceRect(
        hasFace, static_cast<float>(cx), static_cast<float>(cy),
        static_cast<float>(rw), static_cast<float>(rh));
    return nullptr;
}

static napi_value SetFaceEyesNapi(napi_env env, napi_callback_info info) {
    size_t argc = 9;
    napi_value args[9];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool hasEyes = false;
    double lx = 0.0, ly = 0.0, rx = 0.0, ry = 0.0;
    double lw = 0.0, lh = 0.0, rw = 0.0, rh = 0.0;
    if (argc >= 1) napi_get_value_bool(env, args[0], &hasEyes);
    if (argc >= 2) napi_get_value_double(env, args[1], &lx);
    if (argc >= 3) napi_get_value_double(env, args[2], &ly);
    if (argc >= 4) napi_get_value_double(env, args[3], &rx);
    if (argc >= 5) napi_get_value_double(env, args[4], &ry);
    if (argc >= 6) napi_get_value_double(env, args[5], &lw);
    if (argc >= 7) napi_get_value_double(env, args[6], &lh);
    if (argc >= 8) napi_get_value_double(env, args[7], &rw);
    if (argc >= 9) napi_get_value_double(env, args[8], &rh);
    prismcam::PrismZeroCopyEngine::Instance().SetFaceEyes(
        hasEyes, static_cast<float>(lx), static_cast<float>(ly),
        static_cast<float>(rx), static_cast<float>(ry),
        static_cast<float>(lw), static_cast<float>(lh),
        static_cast<float>(rw), static_cast<float>(rh));
    return nullptr;
}

static napi_value SetPreviewEnabledNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool enabled = true;
    if (argc >= 1) {
        napi_valuetype type = napi_undefined;
        if (napi_typeof(env, args[0], &type) == napi_ok && type == napi_boolean) {
            napi_get_value_bool(env, args[0], &enabled);
        }
    }
    prismcam::PrismZeroCopyEngine::Instance().SetPreviewEnabled(enabled);
    return nullptr;
}

static napi_value SetFaceStickerRgbaNapi(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t w = 0, h = 0;
    if (argc >= 1) napi_get_value_int32(env, args[0], &w);
    if (argc >= 2) napi_get_value_int32(env, args[1], &h);
    if (argc < 3 || w <= 0 || h <= 0) {
        prismcam::PrismZeroCopyEngine::Instance().SetFaceStickerRgba(0, 0, nullptr, 0);
        return nullptr;
    }
    void *data = nullptr;
    size_t byteLen = 0;
    ExtractBytesArg(env, args[2], data, byteLen);
    prismcam::PrismZeroCopyEngine::Instance().SetFaceStickerRgba(
        w, h, static_cast<const uint8_t *>(data), byteLen);
    return nullptr;
}

static napi_value SetCustomBgRgbaNapi(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t w = 0, h = 0;
    if (argc >= 1) napi_get_value_int32(env, args[0], &w);
    if (argc >= 2) napi_get_value_int32(env, args[1], &h);
    if (argc < 3 || w <= 0 || h <= 0) {
        prismcam::PrismZeroCopyEngine::Instance().SetCustomBgRgba(0, 0, nullptr, 0);
        return nullptr;
    }
    void *data = nullptr;
    size_t byteLen = 0;
    ExtractBytesArg(env, args[2], data, byteLen);
    prismcam::PrismZeroCopyEngine::Instance().SetCustomBgRgba(
        w, h, static_cast<const uint8_t *>(data), byteLen);
    return nullptr;
}

static napi_value SetBrandLogoPngNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 1) {
        prismcam::PrismZeroCopyEngine::Instance().SetBrandLogoPng(nullptr, 0);
        return nullptr;
    }
    void *data = nullptr;
    size_t byteLen = 0;
    ExtractBytesArg(env, args[0], data, byteLen);
    prismcam::PrismZeroCopyEngine::Instance().SetBrandLogoPng(
        static_cast<const uint8_t *>(data), byteLen);
    return nullptr;
}

static napi_value SetStudioStateJsonNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    std::string json = argc >= 1 ? GetNapiString(env, args[0]) : "{}";
    prismcam::PrismZeroCopyEngine::Instance().SetStudioStateJson(json);
    return nullptr;
}

static napi_value SetAudioEnabledNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool en = false;
    if (argc >= 1) napi_get_value_bool(env, args[0], &en);
    bool ok = prismcam::PrismZeroCopyEngine::Instance().SetAudioEnabled(en);
    napi_value res = nullptr;
    napi_get_boolean(env, ok, &res);
    return res;
}

static napi_value SetAudioGainNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    double gain = 1.0;
    if (argc >= 1) napi_get_value_double(env, args[0], &gain);
    prismcam::PrismZeroCopyEngine::Instance().SetAudioGain(static_cast<float>(gain));
    return nullptr;
}

static napi_value SetAudioNoiseReductionNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool en = false;
    if (argc >= 1) napi_get_value_bool(env, args[0], &en);
    prismcam::PrismZeroCopyEngine::Instance().SetAudioNoiseReduction(en);
    return nullptr;
}

static napi_value StartStreamNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t port = 9000;
    if (argc >= 1) napi_get_value_int32(env, args[0], &port);

    bool ok = prismcam::PrismZeroCopyEngine::Instance().Start(static_cast<uint16_t>(port));
    napi_value res = nullptr;
    napi_get_boolean(env, ok, &res);
    return res;
}

static napi_value StopEncoderNapi(napi_env env, napi_callback_info info) {
    (void)env;
    (void)info;
    prismcam::PrismZeroCopyEngine::Instance().StopVideoPipelineOnly();
    return nullptr;
}

static napi_value StopStreamNapi(napi_env env, napi_callback_info info) {
    (void)env;
    (void)info;
    prismcam::PrismZeroCopyEngine::Instance().StopAll();
    return nullptr;
}

static napi_value RequestIdrNapi(napi_env env, napi_callback_info info) {
    (void)env;
    (void)info;
    prismcam::PrismZeroCopyEngine::Instance().RequestInstantIDR();
    return nullptr;
}

static napi_value SetFreezeFrameNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool frozen = false;
    if (argc >= 1) napi_get_value_bool(env, args[0], &frozen);
    prismcam::PrismZeroCopyEngine::Instance().SetFrozen(frozen);
    return nullptr;
}

static napi_value UpdateBitrateNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int64_t bitrate = 8000000;
    if (argc >= 1) napi_get_value_int64(env, args[0], &bitrate);
    prismcam::PrismZeroCopyEngine::Instance().UpdateBitrate(bitrate);
    return nullptr;
}

static napi_value GetStreamStatsNapi(napi_env env, napi_callback_info info) {
    (void)info;
    auto &eng = prismcam::PrismZeroCopyEngine::Instance();
    napi_value obj = nullptr;
    napi_create_object(env, &obj);

    napi_value vStreaming = nullptr, vClients = nullptr, vFps = nullptr, vKbps = nullptr, vSent = nullptr;
    napi_value vAudio = nullptr, vLevel = nullptr, vLutTitle = nullptr, vGpu = nullptr, vGpuName = nullptr, vAiSeg = nullptr, vHairSeg = nullptr;

    napi_get_boolean(env, eng.IsStreaming(), &vStreaming);
    napi_create_int32(env, eng.GetClientCount(), &vClients);
    napi_create_int32(env, eng.GetMeasuredFps(), &vFps);
    napi_create_int32(env, eng.GetMeasuredKbps(), &vKbps);
    napi_create_int64(env, eng.GetTotalSentBytes(), &vSent);
    napi_get_boolean(env, eng.IsAudioRunning(), &vAudio);
    napi_create_int32(env, eng.GetAudioLevel(), &vLevel);
    std::string lutTitle = eng.GetCustomLutTitle();
    napi_create_string_utf8(env, lutTitle.c_str(), lutTitle.size(), &vLutTitle);
    napi_get_boolean(env, eng.IsGpuAvailable(), &vGpu);
    std::string gpuName = eng.GetGpuRenderer();
    napi_create_string_utf8(env, gpuName.c_str(), gpuName.size(), &vGpuName);
    napi_get_boolean(env, eng.IsAiSegAvailable(), &vAiSeg);
    napi_get_boolean(env, eng.IsHairSegAvailable(), &vHairSeg);

    napi_set_named_property(env, obj, "streaming", vStreaming);
    napi_set_named_property(env, obj, "clients", vClients);
    napi_set_named_property(env, obj, "fps", vFps);
    napi_set_named_property(env, obj, "kbps", vKbps);
    napi_set_named_property(env, obj, "sentBytes", vSent);
    napi_set_named_property(env, obj, "audioRunning", vAudio);
    napi_set_named_property(env, obj, "audioLevel", vLevel);
    napi_set_named_property(env, obj, "customLutTitle", vLutTitle);
    napi_set_named_property(env, obj, "gpuAvailable", vGpu);
    napi_set_named_property(env, obj, "gpuRenderer", vGpuName);
    napi_set_named_property(env, obj, "aiSegAvailable", vAiSeg);
    napi_set_named_property(env, obj, "hairSegAvailable", vHairSeg);
    return obj;
}

static napi_value DrainRemoteCommandsNapi(napi_env env, napi_callback_info info) {
    (void)info;
    auto cmds = prismcam::PrismZeroCopyEngine::Instance().DrainRemoteCommands();
    napi_value arr = nullptr;
    napi_create_array_with_length(env, cmds.size(), &arr);
    for (size_t i = 0; i < cmds.size(); ++i) {
        napi_value s = nullptr;
        napi_create_string_utf8(env, cmds[i].c_str(), cmds[i].size(), &s);
        napi_set_element(env, arr, static_cast<uint32_t>(i), s);
    }
    return arr;
}

EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor desc[] = {
        {"initGpuPipeline", nullptr, InitGpuPipelineNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"initEncoder", nullptr, InitEncoderNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"updateStudioParams", nullptr, UpdateStudioParamsNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"updateSensorOrientation", nullptr, UpdateSensorOrientationNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"loadCubeLut", nullptr, LoadCubeLutNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setOverlayRgba", nullptr, SetOverlayRgbaNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"loadAiSegModel", nullptr, LoadAiSegModelNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"loadHairSegModel", nullptr, LoadHairSegModelNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"loadFaceLandmarkModel", nullptr, LoadFaceLandmarkModelNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setFaceRect", nullptr, SetFaceRectNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setFaceEyes", nullptr, SetFaceEyesNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setPreviewEnabled", nullptr, SetPreviewEnabledNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setFaceStickerRgba", nullptr, SetFaceStickerRgbaNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setCustomBgRgba", nullptr, SetCustomBgRgbaNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setBrandLogoPng", nullptr, SetBrandLogoPngNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setStudioStateJson", nullptr, SetStudioStateJsonNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setAudioEnabled", nullptr, SetAudioEnabledNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setAudioGain", nullptr, SetAudioGainNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setAudioNoiseReduction", nullptr, SetAudioNoiseReductionNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"startStream", nullptr, StartStreamNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"stopEncoder", nullptr, StopEncoderNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"stopStream", nullptr, StopStreamNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"requestIdr", nullptr, RequestIdrNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setFreezeFrame", nullptr, SetFreezeFrameNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"updateBitrate", nullptr, UpdateBitrateNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"getStreamStats", nullptr, GetStreamStatsNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"drainRemoteCommands", nullptr, DrainRemoteCommandsNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}
EXTERN_C_END

static napi_module prismCamModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "prismcam",
    .nm_priv = nullptr,
    .reserved = {0},
};

extern "C" __attribute__((constructor)) void RegisterPrismCamModule(void) {
    napi_module_register(&prismCamModule);
}
