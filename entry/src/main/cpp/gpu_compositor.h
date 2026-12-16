#ifndef PRISM_CAM_GPU_COMPOSITOR_H
#define PRISM_CAM_GPU_COMPOSITOR_H

#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl31.h>
#include <GLES2/gl2ext.h>
#include <native_image/native_image.h>
#include <native_window/external_window.h>
#include <hilog/log.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstdint>
#include <cstring>
#include <future>
#include <mutex>
#include <string>
#include <thread>
#include <utility>
#include <vector>

#include "cube_lut.h"
#include "face_landmark_engine.h"
#include "gpu_hair_seg.h"
#include "gpu_selfie_seg.h"

namespace prismcam {

struct GpuStudioParams {
    // Framing & Transform
    bool mirror = false;
    int32_t rotateStep = 0; // 0=0, 1=90, 2=180, 3=270
    float zoom = 1.0f;
    float panX = 0.0f;
    float panY = 0.0f;

    // Real AI Background, Outline, Spotlight & Beauty/Face Shaping
    // bgMode: 0=Off, 1=Shallow Bokeh, 2=Deep Privacy Blur, 3=Virtual Green Screen, 4=Studio Background Replace
    int32_t bgMode = 0;
    float bgOutline = 0.0f; // 0..1 (Person contour outline width when bgMode > 0)
    float outlineR = 1.0f;
    float outlineG = 1.0f;
    float outlineB = 1.0f;
    float spotlight = 0.0f; // 0..1
    float retouch = 0.0f;   // 0..1 (磨皮柔肤)
    float beautyWhiten = 0.0f; // 0..1 (自然美白)
    float beautySlim = 0.0f;   // 0..1 (自然瘦脸)
    float beautyEye = 0.0f;    // 0..1 (自然大眼)

    // Real-Time Pure-GPU AI Hair Recoloring (MediaPipe 512x512 Hair Segmenter, 0=Off)
    int32_t hairColorId = 0;
    float hairIntensity = 0.82f; // 0..1
    float hairR = 0.96f;
    float hairG = 0.77f;
    float hairB = 0.26f;
    float hairBleach = 0.78f;    // 0..1 lift strength for dark hair -> blonde/silver/pastel

    // 3D LUT & Face/Subject Effects
    int32_t lutPreset = 0;      // 0..8 built-in, -1 custom .cube
    float lutIntensity = 0.85f; // 0..1
    // effectId: 0=None, 1=Face Follow (Auto-Framing), 2=Emoji Face, 3=Big Head, 4=Mute BG (B&W BG), 5=8-Bit, 6=Sketch
    int32_t effectId = 0;

    // 10 Camo Studio Color Adjustments
    float exposureEv = 0.0f;
    float wbTemp = 0.0f;
    float wbTint = 0.0f;
    float brightness = 0.0f;
    float hueDeg = 0.0f;
    float saturation = 1.0f;
    float vibrance = 0.0f;
    float contrast = 1.0f;
    float gamma = 1.0f;
    float sharpness = 0.10f;

    // Camera Layer Transform & Canvas Background (Canvas Layer Editor)
    float camX = 0.0f;
    float camY = 0.0f;
    float camW = 1.0f;
    float camH = 1.0f;
    float camOpacity = 1.0f;
    float cornerRadiusPx = 0.0f;
    float borderWidthPx = 0.0f;
    float borderR = 1.0f;
    float borderG = 1.0f;
    float borderB = 1.0f;
    // canvasBgStyle: 0=Dark Blurred Cam, 1=Custom Color/Gradient, 2=Custom Photo, 3=Chroma Green
    int32_t canvasBgStyle = 1;
    float bgColorAR = 0.07f;
    float bgColorAG = 0.10f;
    float bgColorAB = 0.18f;
    float bgColorBR = 0.02f;
    float bgColorBG = 0.03f;
    float bgColorBB = 0.07f;
};

struct FaceBoxInput {
    bool hasFace = false;
    float cx = 0.5f;
    float cy = 0.42f;
    float rw = 0.24f;
    float rh = 0.30f;
    bool hasEyes = false;
    float eyeLX = 0.0f;
    float eyeLY = 0.0f;
    float eyeRX = 0.0f;
    float eyeRY = 0.0f;
    float eyeLW = 0.0f;
    float eyeLH = 0.0f;
    float eyeRW = 0.0f;
    float eyeRH = 0.0f;
    int64_t updatedMs = 0;
};

struct FaceLandmarkJob {
    std::vector<uint8_t> rgba;
    int width = 0;
    int height = 0;
    bool camYDown = true;
    float expectedEyeLX = 0.0f, expectedEyeLY = 0.0f;
    float expectedEyeRX = 0.0f, expectedEyeRY = 0.0f;
};

struct FaceLandmarkAnchors {
    bool valid = false;
    // Offsets from the face-box center, in units of face-box width/height,
    // with Y already oriented to the camera-UV convention.
    float eyeLX = 0.0f, eyeLY = 0.0f;
    float eyeRX = 0.0f, eyeRY = 0.0f;
    float cheekLX = 0.0f, cheekLY = 0.0f;
    float cheekRX = 0.0f, cheekRY = 0.0f;
    float chinX = 0.0f, chinY = 0.0f;
};

/**
 * Pure Hardware OpenGL ES 3.1 GPU Studio Compositor:
 * - Pass 0 (Optional AI Portrait Matting): Zero-copy 256x256 OES->Texture + GLES 3.1 Compute SelfieSeg in VRAM!
 * - Pass 1 (Quarter-Res & Eighth-Res Blur FBOs): Fast bilinear tent blur ONLY when blur/retouch/sketch/bg0 is active.
 * - Pass 2 (Composite FBO at outW x outH): Single-OES-tap studio pipeline with real AI hair mask, ISP Face FX,
 *           3D .cube LUT, 10 color adjustments, rounded-rect PiP camera layer, studio background & Canvas overlay.
 * - Pass 3 (1-Tap Blit): Presents Phone Screen FIRST (< 2ms glass-to-screen), then feeds OH_VideoEncoder.
 * - Strictly hardware GPU only (rejects software renderers, NEVER falls back to CPU or fake ellipses).
 */
class GpuCompositor {
public:
    GpuCompositor() {
        BuildPresetLut33(0, pendingLutRgba_, pendingLutSize_);
        lutDirty_.store(true);
    }

    ~GpuCompositor() {
        Stop();
    }

    bool LoadAiSegModel(const uint8_t *data, size_t len) {
        if (!data || len < 16) return false;
        std::lock_guard<std::mutex> lock(assetMtx_);
        pendingAiModel_.assign(data, data + len);
        aiModelDirty_.store(true);
        cv_.notify_one();
        return true;
    }

    bool LoadHairSegModel(const uint8_t *data, size_t len) {
        if (!data || len < 16) return false;
        std::lock_guard<std::mutex> lock(assetMtx_);
        pendingHairModel_.assign(data, data + len);
        hairModelDirty_.store(true);
        cv_.notify_one();
        return true;
    }

    bool LoadFaceLandmarkModel(const uint8_t *param, size_t paramLen, const uint8_t *bin, size_t binLen) {
        return faceLandmarker_.LoadModel(param, paramLen, bin, binLen);
    }

    bool Start(uint64_t previewXcompSurfaceId,
               OHNativeWindow *encoderWindow,
               int32_t sensorW,
               int32_t sensorH,
               int32_t drainW,
               int32_t drainH,
               int32_t outW,
               int32_t outH,
               int32_t sensorRotDeg,
               bool isFront,
               std::string &outVideoSurfaceId,
               std::string &outDrainSurfaceId) {
        Stop();

        drainSurface_ = OH_ConsumerSurface_Create();
        if (drainSurface_) {
            OHNativeWindow *drainWin = OH_NativeImage_AcquireNativeWindow(drainSurface_);
            if (drainWin) {
                int32_t dw = drainW > 0 ? drainW : sensorW;
                int32_t dh = drainH > 0 ? drainH : sensorH;
                OH_NativeWindow_NativeWindowHandleOpt(drainWin, SET_BUFFER_GEOMETRY, dw, dh);
                uint64_t drainId = 0;
                OH_NativeWindow_GetSurfaceId(drainWin, &drainId);
                outDrainSurfaceId = std::to_string(drainId);
            }
            OH_OnFrameAvailableListener drainListener{this, &GpuCompositor::OnDrainFrameAvailable};
            OH_NativeImage_SetOnFrameAvailableListener(drainSurface_, drainListener);
        }

        previewSurfaceId_ = previewXcompSurfaceId;
        encoderWin_ = encoderWindow;
        sensorW_ = sensorW > 0 ? sensorW : 1920;
        sensorH_ = sensorH > 0 ? sensorH : 1080;
        outW_ = outW > 0 ? outW : 1080;
        outH_ = outH > 0 ? outH : 1920;
        sensorRotDeg_ = sensorRotDeg;
        isFront_ = isFront;

        running_.store(true);
        pendingCount_.store(0);
        StartFaceLandmarkWorker();

        std::promise<std::string> readyPromise;
        auto readyFuture = readyPromise.get_future();

        renderThread_ = std::thread(&GpuCompositor::RenderThreadMain, this, std::move(readyPromise));
        outVideoSurfaceId = readyFuture.get();
        if (outVideoSurfaceId.empty()) {
            Stop();
            return false;
        }
        return true;
    }

    void Stop() {
        running_.store(false);
        hwGpuActive_.store(false);
        aiSegAvailable_.store(false);
        hairSegAvailable_.store(false);
        cv_.notify_all();
        if (renderThread_.joinable()) {
            renderThread_.join();
        }
        StopFaceLandmarkWorker();
        if (drainSurface_) {
            OH_NativeImage_UnsetOnFrameAvailableListener(drainSurface_);
            OH_NativeImage_Destroy(&drainSurface_);
            drainSurface_ = nullptr;
        }
    }

    void UpdateSensorOrientation(int32_t sensorRotDeg, bool isFront) {
        std::lock_guard<std::mutex> lock(stateMtx_);
        sensorRotDeg_ = sensorRotDeg;
        isFront_ = isFront;
        cv_.notify_one();
    }

    void SetFaceRect(bool hasFace, float cx, float cy, float rw, float rh) {
        auto nowMs = std::chrono::duration_cast<std::chrono::milliseconds>(
                         std::chrono::steady_clock::now().time_since_epoch())
                         .count();
        std::lock_guard<std::mutex> lock(faceMtx_);
        faceInput_.hasFace = hasFace;
        if (hasFace) {
            faceInput_.cx = std::clamp(cx, 0.05f, 0.95f);
            faceInput_.cy = std::clamp(cy, 0.05f, 0.95f);
            faceInput_.rw = std::clamp(rw, 0.05f, 0.90f);
            faceInput_.rh = std::clamp(rh, 0.05f, 0.90f);
            faceInput_.updatedMs = nowMs;
        }
    }

    void SetFaceEyes(bool hasEyes, float lx, float ly, float rx, float ry,
                     float lw, float lh, float rw, float rh) {
        std::lock_guard<std::mutex> lock(faceMtx_);
        faceInput_.hasEyes = hasEyes;
        if (hasEyes) {
            faceInput_.eyeLX = std::clamp(lx, 0.0f, 1.0f);
            faceInput_.eyeLY = std::clamp(ly, 0.0f, 1.0f);
            faceInput_.eyeRX = std::clamp(rx, 0.0f, 1.0f);
            faceInput_.eyeRY = std::clamp(ry, 0.0f, 1.0f);
            faceInput_.eyeLW = std::max(0.005f, lw);
            faceInput_.eyeLH = std::max(0.005f, lh);
            faceInput_.eyeRW = std::max(0.005f, rw);
            faceInput_.eyeRH = std::max(0.005f, rh);
        }
    }

    void SetParams(const GpuStudioParams &p) {
        int32_t newPreset = p.lutPreset;
        int32_t oldPreset = 0;
        {
            std::lock_guard<std::mutex> lock(stateMtx_);
            oldPreset = params_.lutPreset;
            params_ = p;
        }
        if (newPreset >= 0 && newPreset != oldPreset) {
            std::vector<uint8_t> lutData;
            int lutN = 33;
            BuildPresetLut33(newPreset, lutData, lutN);
            std::lock_guard<std::mutex> lock(assetMtx_);
            pendingLutRgba_.swap(lutData);
            pendingLutSize_ = lutN;
            lutDirty_.store(true);
        }
        cv_.notify_one();
    }

    GpuStudioParams GetParams() {
        std::lock_guard<std::mutex> lock(stateMtx_);
        return params_;
    }

    bool LoadCustomCubeLut(const std::string &cubeText, std::string &outTitle) {
        std::vector<uint8_t> rgba;
        int lutN = 0;
        if (!ParseCubeLutFile(cubeText, rgba, lutN, outTitle)) {
            return false;
        }
        {
            std::lock_guard<std::mutex> lock(stateMtx_);
            params_.lutPreset = -1;
        }
        {
            std::lock_guard<std::mutex> lock(assetMtx_);
            pendingLutRgba_.swap(rgba);
            pendingLutSize_ = lutN;
            lutDirty_.store(true);
        }
        cv_.notify_one();
        return true;
    }

    void SetOverlayRgba(int32_t width, int32_t height, const uint8_t *rgba, size_t byteLen) {
        std::lock_guard<std::mutex> lock(assetMtx_);
        if (!rgba || width <= 0 || height <= 0 || byteLen < static_cast<size_t>(width) * height * 4) {
            pendingOverlayRgba_.assign(4, 0);
            pendingOverlayW_ = 1;
            pendingOverlayH_ = 1;
        } else {
            pendingOverlayW_ = width;
            pendingOverlayH_ = height;
            pendingOverlayRgba_.assign(rgba, rgba + static_cast<size_t>(width) * height * 4);
        }
        overlayDirty_.store(true);
        cv_.notify_one();
    }

    void SetPreviewEnabled(bool enabled) {
        previewEnabled_.store(enabled);
    }

    void SetFaceStickerRgba(int32_t width, int32_t height, const uint8_t *rgba, size_t byteLen) {
        std::lock_guard<std::mutex> lock(assetMtx_);
        if (!rgba || width <= 0 || height <= 0 || byteLen < static_cast<size_t>(width) * height * 4) {
            pendingStickerRgba_.assign(4, 0);
            pendingStickerW_ = 1;
            pendingStickerH_ = 1;
            hasSticker_.store(false);
        } else {
            pendingStickerW_ = width;
            pendingStickerH_ = height;
            pendingStickerRgba_.assign(rgba, rgba + static_cast<size_t>(width) * height * 4);
            hasSticker_.store(true);
        }
        stickerDirty_.store(true);
        cv_.notify_one();
    }

    void SetCustomBgRgba(int32_t width, int32_t height, const uint8_t *rgba, size_t byteLen) {
        std::lock_guard<std::mutex> lock(assetMtx_);
        if (!rgba || width <= 0 || height <= 0 || byteLen < static_cast<size_t>(width) * height * 4) {
            pendingBgRgba_.assign(4, 0);
            pendingBgW_ = 1;
            pendingBgH_ = 1;
            hasCustomBg_.store(false);
        } else {
            pendingBgW_ = width;
            pendingBgH_ = height;
            pendingBgRgba_.assign(rgba, rgba + static_cast<size_t>(width) * height * 4);
            hasCustomBg_.store(true);
        }
        customBgDirty_.store(true);
        cv_.notify_one();
    }

    std::string GetGpuRendererName() {
        std::lock_guard<std::mutex> lock(stateMtx_);
        return gpuRenderer_;
    }

    bool IsHardwareGpuActive() const {
        return hwGpuActive_.load();
    }

    bool IsAiSegAvailable() const {
        return aiSegAvailable_.load();
    }

    bool IsHairSegAvailable() const {
        return hairSegAvailable_.load();
    }

private:
    static bool IsSoftwareRendererString(const char *renderer, const char *vendor) {
        auto containsCi = [](const char *hay, const char *needle) -> bool {
            if (!hay || !needle) return false;
            std::string h(hay), n(needle);
            std::transform(h.begin(), h.end(), h.begin(), ::tolower);
            std::transform(n.begin(), n.end(), n.begin(), ::tolower);
            return h.find(n) != std::string::npos;
        };
        if (!renderer || std::strlen(renderer) == 0) return true;
        if (containsCi(renderer, "llvmpipe") || containsCi(renderer, "softpipe") ||
            containsCi(renderer, "swiftshader") || containsCi(renderer, "software") ||
            containsCi(renderer, "gdi generic") || containsCi(vendor, "vmware")) {
            return true;
        }
        return false;
    }

    static void OnDrainFrameAvailable(void *ctx) {
        auto *self = static_cast<GpuCompositor *>(ctx);
        if (!self || !self->drainSurface_) return;
        OHNativeWindowBuffer *buf = nullptr;
        int fenceFd = -1;
        if (OH_NativeImage_AcquireNativeWindowBuffer(self->drainSurface_, &buf, &fenceFd) == 0 && buf) {
            OH_NativeImage_ReleaseNativeWindowBuffer(self->drainSurface_, buf, fenceFd);
        }
    }

    static void OnCameraFrameAvailable(void *ctx) {
        auto *self = static_cast<GpuCompositor *>(ctx);
        if (!self) return;
        self->pendingCount_.fetch_add(1);
        self->cv_.notify_one();
    }

    static GLuint CompileCompute(const char *csSrc) {
        GLuint cs = CompileShader(GL_COMPUTE_SHADER, csSrc);
        if (!cs) return 0;
        GLuint p = glCreateProgram();
        glAttachShader(p, cs);
        glLinkProgram(p);
        glDeleteShader(cs);
        GLint linked = 0;
        glGetProgramiv(p, GL_LINK_STATUS, &linked);
        if (!linked) {
            char log[512] = {0};
            glGetProgramInfoLog(p, sizeof(log) - 1, nullptr, log);
            OH_LOG_ERROR(LOG_APP, "Compute link error: %{public}s", log);
            glDeleteProgram(p);
            return 0;
        }
        return p;
    }

    static GLuint CompileShader(GLenum type, const char *src) {
        GLuint s = glCreateShader(type);
        glShaderSource(s, 1, &src, nullptr);
        glCompileShader(s);
        GLint ok = 0;
        glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
        if (!ok) {
            char log[512] = {0};
            glGetShaderInfoLog(s, sizeof(log) - 1, nullptr, log);
            OH_LOG_ERROR(LOG_APP, "GL Shader compile error: %{public}s", log);
            glDeleteShader(s);
            return 0;
        }
        return s;
    }

    static GLuint LinkProgram(const char *vsSrc, const char *fsSrc) {
        GLuint vs = CompileShader(GL_VERTEX_SHADER, vsSrc);
        GLuint fs = CompileShader(GL_FRAGMENT_SHADER, fsSrc);
        if (!vs || !fs) {
            if (vs) glDeleteShader(vs);
            if (fs) glDeleteShader(fs);
            return 0;
        }
        GLuint p = glCreateProgram();
        glAttachShader(p, vs);
        glAttachShader(p, fs);
        glLinkProgram(p);
        glDeleteShader(vs);
        glDeleteShader(fs);
        GLint linked = 0;
        glGetProgramiv(p, GL_LINK_STATUS, &linked);
        if (!linked) {
            glDeleteProgram(p);
            return 0;
        }
        return p;
    }

    bool BuildPrograms() {
        static const char *kVertSrc = R"(#version 300 es
precision highp float;
const vec2 kPos[4] = vec2[4](
    vec2(-1.0, -1.0),
    vec2( 1.0, -1.0),
    vec2(-1.0,  1.0),
    vec2( 1.0,  1.0)
);
uniform int uFboTarget;
out vec2 vUv;
void main() {
    gl_Position = vec4(kPos[gl_VertexID], 0.0, 1.0);
    vec2 raw = kPos[gl_VertexID] * 0.5 + 0.5;
    vUv = (uFboTarget == 1) ? raw : vec2(raw.x, 1.0 - raw.y);
}
)";

        // Program 0: 1-Tap Upright OES -> 256x256 RGB Texture for GLES 3.1 SelfieSeg Compute
        static const char *kSegInFrag = R"(#version 300 es
#extension GL_OES_EGL_image_external_essl3 : require
precision mediump float;
in vec2 vUv;
out vec4 fragColor;
uniform samplerExternalOES uCamTex;
uniform mat4 uTexMat;
uniform int uSensorRotDeg;
uniform int uIsFront;
vec2 mapOes(vec2 uv) {
    vec2 c = clamp(uv, vec2(0.002), vec2(0.998));
    if (uIsFront == 1) c.x = 1.0 - c.x;
    vec2 s = c;
    if (uSensorRotDeg == 90) s = vec2(c.y, 1.0 - c.x);
    else if (uSensorRotDeg == 270) s = vec2(1.0 - c.y, c.x);
    else if (uSensorRotDeg == 180) s = vec2(1.0 - c.x, 1.0 - c.y);
    vec4 t = uTexMat * vec4(s.x, 1.0 - s.y, 0.0, 1.0);
    return clamp(t.xy, vec2(0.002), vec2(0.998));
}
void main() {
    fragColor = vec4(texture(uCamTex, mapOes(vUv)).rgb, 1.0);
}
)";

        // Program 0B: Upright Face Crop for 106-point ncnn landmarks.
        // The FBO result is always top-down in the requested face orientation.
        static const char *kFaceCropFrag = R"(#version 300 es
#extension GL_OES_EGL_image_external_essl3 : require
precision highp float;
in vec2 vUv;
out vec4 fragColor;
uniform samplerExternalOES uCamTex;
uniform mat4 uTexMat;
uniform int uSensorRotDeg;
uniform int uIsFront;
uniform vec4 uFaceCrop; // cx, cy, w, h in upright camera UV
uniform int uFaceCropYDown;
vec2 mapOes(vec2 uv) {
    vec2 c = clamp(uv, vec2(0.002), vec2(0.998));
    if (uIsFront == 1) c.x = 1.0 - c.x;
    vec2 s = c;
    if (uSensorRotDeg == 90) s = vec2(c.y, 1.0 - c.x);
    else if (uSensorRotDeg == 270) s = vec2(1.0 - c.y, c.x);
    else if (uSensorRotDeg == 180) s = vec2(1.0 - c.x, 1.0 - c.y);
    vec4 t = uTexMat * vec4(s.x, 1.0 - s.y, 0.0, 1.0);
    return clamp(t.xy, vec2(0.002), vec2(0.998));
}
void main() {
    vec2 d = vUv - 0.5;
    vec2 uv = uFaceCrop.xy + d * uFaceCrop.zw *
              vec2(1.0, uFaceCropYDown == 1 ? -1.0 : 1.0);
    fragColor = vec4(texture(uCamTex, mapOes(uv)).rgb, 1.0);
}
)";

        // Program 1: Fast Quarter-Res 5-Tap Tent Blur
        static const char *kBlurOesFrag = R"(#version 300 es
#extension GL_OES_EGL_image_external_essl3 : require
precision mediump float;
in vec2 vUv;
out vec4 fragColor;
uniform samplerExternalOES uCamTex;
uniform mat4 uTexMat;
uniform int uSensorRotDeg;
uniform int uIsFront;
uniform vec2 uStep;
vec2 mapOes(vec2 uv) {
    vec2 c = clamp(uv, vec2(0.002), vec2(0.998));
    if (uIsFront == 1) c.x = 1.0 - c.x;
    vec2 s = c;
    if (uSensorRotDeg == 90) s = vec2(c.y, 1.0 - c.x);
    else if (uSensorRotDeg == 270) s = vec2(1.0 - c.y, c.x);
    else if (uSensorRotDeg == 180) s = vec2(1.0 - c.x, 1.0 - c.y);
    vec4 t = uTexMat * vec4(s.x, 1.0 - s.y, 0.0, 1.0);
    return clamp(t.xy, vec2(0.002), vec2(0.998));
}
void main() {
    vec3 c  = texture(uCamTex, mapOes(vUv)).rgb * 0.28;
    c += texture(uCamTex, mapOes(vUv + vec2( uStep.x,  uStep.y))).rgb * 0.18;
    c += texture(uCamTex, mapOes(vUv + vec2(-uStep.x,  uStep.y))).rgb * 0.18;
    c += texture(uCamTex, mapOes(vUv + vec2( uStep.x, -uStep.y))).rgb * 0.18;
    c += texture(uCamTex, mapOes(vUv + vec2(-uStep.x, -uStep.y))).rgb * 0.18;
    fragColor = vec4(c, 1.0);
}
)";

        // Program 2: Second-stage Kawase 2D downsample blur
        static const char *kBlur2dFrag = R"(#version 300 es
precision mediump float;
in vec2 vUv;
out vec4 fragColor;
uniform sampler2D uSrcTex;
uniform vec2 uStep;
void main() {
    vec3 c  = texture(uSrcTex, vUv).rgb * 0.24;
    c += texture(uSrcTex, vUv + vec2( uStep.x,  uStep.y)).rgb * 0.19;
    c += texture(uSrcTex, vUv + vec2(-uStep.x,  uStep.y)).rgb * 0.19;
    c += texture(uSrcTex, vUv + vec2( uStep.x, -uStep.y)).rgb * 0.19;
    c += texture(uSrcTex, vUv + vec2(-uStep.x, -uStep.y)).rgb * 0.19;
    fragColor = vec4(c, 1.0);
}
)";

        // Program 2B-X/Y: Pure-GPU GLES 3.1 Compute 128x128 2-Pass Sub-Pixel Smooth Euclidean SDF
        // (16x fewer invocations, ~70x lower VRAM bandwidth via L1 shared memory, ZERO FBO tile switches!)
        static const char *kCsMaskSdfX = R"(#version 310 es
precision highp float;
layout(local_size_x = 128, local_size_y = 1, local_size_z = 1) in;
uniform sampler2D uMaskTex;
layout(rgba16f, binding = 0) writeonly uniform highp image2D uTempSdf;
uniform vec2 uScale; // (uW / (minDim * 128), uH / (minDim * 128))

shared vec2 sSeed[128];
shared float sInside[128];

void main() {
    int x = int(gl_LocalInvocationID.x);
    int y = int(gl_WorkGroupID.y);
    vec2 uv = (vec2(float(x) + 0.5, float(y) + 0.5)) / 128.0;

    // 3x3 hardware-bilinear Gaussian pre-smooth (~8.6px footprint in 256-space) kills hair jitter spikes
    const float dTap = 2.15 / 256.0;
    float C  = textureLod(uMaskTex, uv, 0.0).r;
    float E  = textureLod(uMaskTex, uv + vec2( dTap,  0.0), 0.0).r;
    float W  = textureLod(uMaskTex, uv + vec2(-dTap,  0.0), 0.0).r;
    float S  = textureLod(uMaskTex, uv + vec2(  0.0,  dTap), 0.0).r;
    float N  = textureLod(uMaskTex, uv + vec2(  0.0, -dTap), 0.0).r;
    float NE = textureLod(uMaskTex, uv + vec2( dTap, -dTap), 0.0).r;
    float NW = textureLod(uMaskTex, uv + vec2(-dTap, -dTap), 0.0).r;
    float SE = textureLod(uMaskTex, uv + vec2( dTap,  dTap), 0.0).r;
    float SW = textureLod(uMaskTex, uv + vec2(-dTap,  dTap), 0.0).r;

    float m = C * 0.25 + (E + W + S + N) * 0.125 + (NE + NW + SE + SW) * 0.0625;
    float gx = ((E - W) * 2.0 + (NE - NW) + (SE - SW)) / (4.0 * 2.15);
    float gy = ((S - N) * 2.0 + (SE - NE) + (SW - NW)) / (4.0 * 2.15);
    float gLen = sqrt(gx * gx + gy * gy);

    float inside = (m >= 0.50) ? 1.0 : 0.0;
    vec2 seed = vec2(-1000.0, -1000.0);
    if (m >= 0.50) {
        seed = vec2(float(x), float(y));
        if (m < 0.96 && gLen > 0.04) {
            float sh = clamp((0.50 - m) / gLen, -0.75, 0.0);
            seed += (vec2(gx, gy) / gLen) * sh;
        }
    } else if (m >= 0.22 && gLen > 0.06) {
        float sh = (0.50 - m) / gLen;
        if (sh <= 0.72) {
            seed = vec2(float(x), float(y)) + (vec2(gx, gy) / gLen) * sh;
        }
    }

    sSeed[x] = seed;
    sInside[x] = inside;
    barrier();

    int u0 = max(0, x - 12);
    int u1 = min(127, x + 12);
    float bestD2 = 1e9;
    vec2 bestSeed = vec2(-1000.0, -1000.0);
    vec2 myPos = vec2(float(x), float(y));
    for (int u = u0; u <= u1; ++u) {
        vec2 c = sSeed[u];
        if (c.x > -500.0) {
            vec2 diff = (myPos - c) * uScale;
            float d2 = dot(diff, diff);
            if (d2 < bestD2) {
                bestD2 = d2;
                bestSeed = c;
            }
        }
    }
    imageStore(uTempSdf, ivec2(x, y), vec4(bestSeed.x, bestSeed.y, inside, 0.0));
}
)";

        static const char *kCsMaskSdfY = R"(#version 310 es
precision highp float;
layout(local_size_x = 1, local_size_y = 128, local_size_z = 1) in;
layout(rgba16f, binding = 0) readonly uniform highp image2D uTempSdf;
layout(rgba8, binding = 1) readonly uniform mediump image2D uPrevSdf;
layout(rgba8, binding = 2) writeonly uniform mediump image2D uOutSdf;
uniform vec2 uScale;
uniform float uMaxDist;
uniform int uFirstSdf;

shared vec2 sSeed[128];
shared float sInside[128];

void main() {
    int x = int(gl_WorkGroupID.x);
    int y = int(gl_LocalInvocationID.y);
    vec4 t = imageLoad(uTempSdf, ivec2(x, y));
    sSeed[y] = t.xy;
    sInside[y] = t.z;
    barrier();

    float dNorm = 0.0;
    if (sInside[y] < 0.5) {
        int v0 = max(0, y - 12);
        int v1 = min(127, y + 12);
        float bestD = uMaxDist;
        vec2 myPos = vec2(float(x), float(y));
        for (int v = v0; v <= v1; ++v) {
            vec2 c = sSeed[v];
            if (c.x > -500.0) {
                vec2 diff = (myPos - c) * uScale;
                float d = length(diff);
                bestD = min(bestD, d);
            }
        }
        dNorm = clamp(bestD / max(uMaxDist, 1e-4), 0.0, 1.0);
    }

    float outD = dNorm;
    if (uFirstSdf == 0) {
        float prevD = imageLoad(uPrevSdf, ivec2(x, y)).r;
        float diff = abs(dNorm - prevD);
        // Calm steady contour when still, zero-lag snap on fast motion
        float alpha = mix(0.38, 0.85, smoothstep(0.03, 0.18, diff));
        outD = mix(prevD, dNorm, alpha);
    }
    imageStore(uOutSdf, ivec2(x, y), vec4(outD, dNorm, 0.0, 1.0));
}
)";

        // Program 3: Studio Composite FBO (Real AI Matting + Face FX + 3D LUT + Canvas Layers)
        static const char *kCompFrag = R"(#version 300 es
#extension GL_OES_EGL_image_external_essl3 : require
precision highp float;
precision mediump sampler3D;

in vec2 vUv;
out vec4 fragColor;

uniform samplerExternalOES uCamTex;
uniform sampler2D uSoftBlurTex;
uniform sampler2D uDeepBlurTex;
uniform sampler3D uLutTex;
uniform sampler2D uOverlayTex;
uniform sampler2D uAiMaskTex;
uniform sampler2D uStickerTex;
uniform sampler2D uCustomBgTex;
uniform sampler2D uSmoothMaskTex;
uniform sampler2D uHairMaskTex;

uniform mat4 uTexMat;
uniform int uSensorRotDeg;
uniform int uIsFront;
uniform vec2 uSensorRes;
uniform vec2 uOutRes;
uniform int uHasAiMask;
uniform int uHasHairMask;
uniform float uHairIntensity;
uniform vec3 uHairColor;
uniform float uHairBleach;
uniform int uHasFace;
uniform vec4 uFaceBox;     // cx, cy, rw, rh in upright camera UV
uniform int uHasEyeBoxes;
uniform vec2 uEyeL;
uniform vec2 uEyeR;
uniform vec2 uEyeLSize;
uniform vec2 uEyeRSize;
uniform int uHasLandmarks;
uniform vec2 uLmEyeL;
uniform vec2 uLmEyeR;
uniform vec2 uLmCheekL;
uniform vec2 uLmCheekR;
uniform vec2 uLmChin;
uniform int uHasSticker;
uniform int uHasCustomBg;

uniform int uMirror;
uniform int uRotateStep;
uniform float uZoom;
uniform vec2 uPan;

uniform int uBgMode;
uniform float uBgOutline;
uniform vec3 uOutlineCol;
uniform float uSpotlight;
uniform float uRetouch;
uniform float uBeautyWhiten;
uniform float uBeautySlim;
uniform float uBeautyEye;

uniform float uLutSize;
uniform float uLutIntensity;
uniform int uEffectId;
uniform float uExposureEv;
uniform vec2 uWb;
uniform float uBright;
uniform float uHueRad;
uniform float uSat;
uniform float uVibrance;
uniform float uContrast;
uniform float uGamma;
uniform float uSharpness;

uniform vec4 uCamRect;
uniform float uCamOpacity;
uniform float uCornerRadPx;
uniform float uBorderPx;
uniform vec3 uBorderCol;
uniform int uCanvasBgStyle;
uniform vec3 uBgColA;
uniform vec3 uBgColB;

vec2 mapToSensorUv(vec2 uv) {
    vec2 c = clamp(uv, vec2(0.001), vec2(0.999));
    if (uIsFront == 1) c.x = 1.0 - c.x;
    vec2 sUv = c;
    if (uSensorRotDeg == 90) sUv = vec2(c.y, 1.0 - c.x);
    else if (uSensorRotDeg == 270) sUv = vec2(1.0 - c.y, c.x);
    else if (uSensorRotDeg == 180) sUv = vec2(1.0 - c.x, 1.0 - c.y);
    vec4 t = uTexMat * vec4(sUv.x, 1.0 - sUv.y, 0.0, 1.0);
    return clamp(t.xy, vec2(0.001), vec2(0.999));
}

// 4-Tap Hardware-Bilinear C2 Cubic B-Spline Upsampling (Ruijters 2008)
// Turns 128x128 Euclidean SDF into silky C2 Bezier-smooth contours at any resolution!
float sampleSdfBicubic(sampler2D tex, vec2 uv) {
    const vec2 res = vec2(128.0);
    vec2 tc = uv * res - 0.5;
    vec2 i = floor(tc);
    vec2 f = tc - i;
    vec2 f2 = f * f;
    vec2 f3 = f2 * f;
    vec2 omf = 1.0 - f;

    vec2 w0 = (omf * omf * omf) * (1.0 / 6.0);
    vec2 w1 = (3.0 * f3 - 6.0 * f2 + 4.0) * (1.0 / 6.0);
    vec2 w2 = (-3.0 * f3 + 3.0 * f2 + 3.0 * f + 1.0) * (1.0 / 6.0);
    vec2 w3 = f3 * (1.0 / 6.0);

    vec2 g0 = w0 + w1;
    vec2 g1 = w2 + w3;
    vec2 uv0 = (i - 0.5 + w1 / g0) / res;
    vec2 uv1 = (i + 1.5 + w3 / g1) / res;

    float t00 = texture(tex, vec2(uv0.x, uv0.y)).r;
    float t10 = texture(tex, vec2(uv1.x, uv0.y)).r;
    float t01 = texture(tex, vec2(uv0.x, uv1.y)).r;
    float t11 = texture(tex, vec2(uv1.x, uv1.y)).r;

    return mix(mix(t11, t01, g0.x), mix(t10, t00, g0.x), g0.y);
}

vec2 computeFramedCamUv(vec2 boxUv, vec2 boxSizePx) {
    // True isotropic pixel-space rotation + cover fit (ZERO stretching at 90°/270°!)
    vec2 px = (boxUv - 0.5) * boxSizePx;
    if (uMirror == 1) px.x = -px.x;

    vec2 rp = px;
    if (uRotateStep == 1) rp = vec2(px.y, -px.x);
    else if (uRotateStep == 2) rp = vec2(-px.x, -px.y);
    else if (uRotateStep == 3) rp = vec2(-px.y, px.x);

    bool sensorSwapped = (uSensorRotDeg == 90 || uSensorRotDeg == 270);
    vec2 uprightCamSize = sensorSwapped ? vec2(uSensorRes.y, uSensorRes.x) : uSensorRes;
    vec2 rotBoxSize = (uRotateStep == 1 || uRotateStep == 3) ? boxSizePx.yx : boxSizePx;

    // Uniform scale so upright camera covers rotBoxSize with 1:1 square pixels
    float coverScale = max(rotBoxSize.x / max(1.0, uprightCamSize.x),
                           rotBoxSize.y / max(1.0, uprightCamSize.y));
    vec2 camUv = rp / (uprightCamSize * coverScale * max(1.0, uZoom)) - uPan * 0.35 + 0.5;
    return camUv;
}

vec3 evalStudioBg(vec2 uv) {
    if (uCanvasBgStyle == 0) {
        vec2 bgUv = clamp(computeFramedCamUv(uv, uOutRes), vec2(0.002), vec2(0.998));
        return texture(uDeepBlurTex, bgUv).rgb * 0.36;
    } else if (uCanvasBgStyle == 2 && uHasCustomBg == 1) {
        return texture(uCustomBgTex, uv).rgb;
    } else if (uCanvasBgStyle == 3) {
        return vec3(0.0, 0.847, 0.251);
    } else if (uCanvasBgStyle == 4) {
        return vec3(0.0);
    }
    return mix(uBgColA, uBgColB, clamp(uv.y * 0.85 + uv.x * 0.15, 0.0, 1.0));
}

vec3 applyHueRotate(vec3 c, float angle) {
    if (abs(angle) < 0.001) return c;
    const vec3 k = vec3(0.57735, 0.57735, 0.57735);
    float cosA = cos(angle);
    return c * cosA + cross(k, c) * sin(angle) + k * dot(k, c) * (1.0 - cosA);
}

vec3 gradeColor(vec3 rgb, float subjectMask) {
    rgb *= exp2(uExposureEv);
    rgb *= vec3(1.0 + uWb.x * 0.22 + uWb.y * 0.08, 1.0 - uWb.y * 0.12, 1.0 - uWb.x * 0.22 + uWb.y * 0.08);
    rgb += uBright;
    rgb = max((rgb - 0.5) * uContrast + 0.5, vec3(0.0));
    if (abs(uGamma - 1.0) > 0.005) rgb = pow(rgb, vec3(1.0 / max(0.25, uGamma)));
    rgb = applyHueRotate(rgb, uHueRad);

    float luma = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
    float curSat = max(rgb.r, max(rgb.g, rgb.b)) - min(rgb.r, min(rgb.g, rgb.b));
    float vibGain = 1.0 + uVibrance * (1.0 - clamp(curSat * 1.4, 0.0, 1.0));
    rgb = clamp(mix(vec3(luma), rgb, uSat * vibGain), 0.0, 1.0);

    if (uLutIntensity > 0.001 && uLutSize > 1.0) {
        float scale = (uLutSize - 1.0) / uLutSize;
        float offset = 0.5 / uLutSize;
        rgb = mix(rgb, texture(uLutTex, rgb * scale + offset).rgb, uLutIntensity);
    }

    // Effect 4: Mute Background (Subject full color, background monochrome using REAL AI mask!)
    if (uEffectId == 4 && uHasAiMask == 1) {
        float bgLuma = dot(rgb, vec3(0.299, 0.587, 0.114));
        rgb = mix(vec3(bgLuma * 0.88), rgb, subjectMask);
    }
    return clamp(rgb, 0.0, 1.0);
}

float sdRoundedBox(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + r;
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

void main() {
    bool isFullBleed = (uCamRect.x <= 0.001 && uCamRect.y <= 0.001 &&
                        uCamRect.z >= 0.999 && uCamRect.w >= 0.999 &&
                        uCornerRadPx < 0.5 && uBorderPx < 0.5);

    vec3 canvasCol = isFullBleed ? vec3(0.04, 0.05, 0.08) : evalStudioBg(vUv);

    vec2 boxMinPx = uCamRect.xy * uOutRes;
    vec2 boxSizePx = max(vec2(4.0), uCamRect.zw * uOutRes);
    vec2 fragPx = vUv * uOutRes;
    float dist = isFullBleed ? -100.0 : sdRoundedBox(fragPx - (boxMinPx + boxSizePx * 0.5),
                                                     boxSizePx * 0.5,
                                                     min(uCornerRadPx, min(boxSizePx.x, boxSizePx.y) * 0.5));

    vec3 outRgb = canvasCol;
    if (dist <= uBorderPx + 1.5) {
        vec2 boxUv = isFullBleed ? vUv : ((fragPx - boxMinPx) / boxSizePx);

        // Effect 5: 8-Bit Pixel
        if (uEffectId == 5) {
            vec2 grid = vec2(76.0, 76.0 * (boxSizePx.y / boxSizePx.x));
            boxUv = (floor(boxUv * grid) + 0.5) / grid;
        }

        vec2 camUv = clamp(computeFramedCamUv(boxUv, boxSizePx), vec2(0.001), vec2(0.999));

        bool sensorSwapped = (uSensorRotDeg == 90 || uSensorRotDeg == 270);
        vec2 uprightCamSize = sensorSwapped ? vec2(uSensorRes.y, uSensorRes.x) : uSensorRes;
        float camAspect = uprightCamSize.x / max(1.0, uprightCamSize.y);

        vec2 sampleCamUv = camUv;

        // GPU Real-Time Face Reshaping: Natural Face Slimming (瘦脸) + Subtle Big Eyes (大眼)
        if (uHasFace == 1 && (uBeautySlim > 0.01 || uBeautyEye > 0.01)) {
            vec2 faceCenter = uFaceBox.xy;
            float fw = max(0.08, uFaceBox.z);
            float fh = max(0.10, uFaceBox.w);

            // 1. Dual-cheek jawline inward liquify warp (moves left/right cheeks smoothly toward chin center)
            if (uBeautySlim > 0.01) {
                vec2 chinTarget = faceCenter + vec2(0.0, fh * 0.36);
                vec2 leftCheek = faceCenter + vec2(-fw * 0.44, fh * 0.16);
                vec2 rightCheek = faceCenter + vec2(fw * 0.44, fh * 0.16);
                if (uHasLandmarks == 1) {
                    vec2 lmSize = vec2(fw, fh);
                    chinTarget = faceCenter + uLmChin * lmSize;
                    leftCheek = faceCenter + uLmCheekL * lmSize;
                    rightCheek = faceCenter + uLmCheekR * lmSize;
                }
                float cheekRad = max(fw * 0.58 * camAspect, fh * 0.48);

                vec2 dl = (sampleCamUv - leftCheek) * vec2(camAspect, 1.0);
                float distL = length(dl);
                if (distL < cheekRad) {
                    float t = 1.0 - (distL / cheekRad);
                    float w = t * t * (uBeautySlim * 0.13);
                    sampleCamUv -= (chinTarget - leftCheek) * w;
                }
                vec2 dr = (sampleCamUv - rightCheek) * vec2(camAspect, 1.0);
                float distR = length(dr);
                if (distR < cheekRad) {
                    float t = 1.0 - (distR / cheekRad);
                    float w = t * t * (uBeautySlim * 0.13);
                    sampleCamUv -= (chinTarget - rightCheek) * w;
                }
            }

            // 2. Subtle natural eye enlargement anchored at upper face eye centers
            if (uBeautyEye > 0.01) {
                vec2 eyeL = faceCenter + vec2(-fw * 0.21, -fh * 0.08);
                vec2 eyeR = faceCenter + vec2( fw * 0.21, -fh * 0.08);
                float eyeRadL = max(fw * 0.22 * camAspect, fh * 0.14);
                float eyeRadR = eyeRadL;
                if (uHasLandmarks == 1) {
                    vec2 lmSize = vec2(fw, fh);
                    eyeL = faceCenter + uLmEyeL * lmSize;
                    eyeR = faceCenter + uLmEyeR * lmSize;
                }
                if (uHasEyeBoxes == 1) {
                    if (uHasLandmarks == 0) {
                        eyeL = uEyeL;
                        eyeR = uEyeR;
                    }
                    eyeRadL = max(0.012, max(uEyeLSize.x * camAspect, uEyeLSize.y) * 1.45);
                    eyeRadR = max(0.012, max(uEyeRSize.x * camAspect, uEyeRSize.y) * 1.45);
                }

                vec2 el = (sampleCamUv - eyeL) * vec2(camAspect, 1.0);
                float dlE = length(el);
                if (dlE < eyeRadL && dlE > 0.0001) {
                    float f = 1.0 - (1.0 - (dlE / eyeRadL) * (dlE / eyeRadL)) * (uBeautyEye * 0.24);
                    sampleCamUv = eyeL + (sampleCamUv - eyeL) * f;
                }
                vec2 er = (sampleCamUv - eyeR) * vec2(camAspect, 1.0);
                float drE = length(er);
                if (drE < eyeRadR && drE > 0.0001) {
                    float f = 1.0 - (1.0 - (drE / eyeRadR) * (drE / eyeRadR)) * (uBeautyEye * 0.24);
                    sampleCamUv = eyeR + (sampleCamUv - eyeR) * f;
                }
            }
            sampleCamUv = clamp(sampleCamUv, vec2(0.001), vec2(0.999));
        }

        // Effect 3: Big Head (Aspect-corrected circular radial bulge centered on REAL ISP Face Box!)
        if (uEffectId == 3 && uHasFace == 1) {
            vec2 dAspect = (sampleCamUv - uFaceBox.xy) * vec2(camAspect, 1.0);
            float rad = max(0.11, max(uFaceBox.z * camAspect, uFaceBox.w) * 0.92);
            float r = length(dAspect) / rad;
            if (r < 1.0 && r > 0.0001) {
                float factor = pow(r, 0.56) / r;
                sampleCamUv = clamp(uFaceBox.xy + (dAspect * factor) / vec2(camAspect, 1.0), vec2(0.001), vec2(0.999));
            }
        }

        vec3 camRgb = texture(uCamTex, mapToSensorUv(sampleCamUv)).rgb;
        vec3 softRgb = (uRetouch > 0.02 || uSharpness > 0.02 || uBgMode > 0 || uEffectId == 6)
            ? texture(uSoftBlurTex, sampleCamUv).rgb
            : camRgb;

        // REAL GPU Neural Selfie Segmentation Mask (NEVER fake ellipse!)
        float subjectMask = 1.0;
        float rawAiMask = 1.0;
        if (uHasAiMask == 1) {
            rawAiMask = texture(uAiMaskTex, sampleCamUv).r;
            float lumaDiff = abs(dot(camRgb - softRgb, vec3(0.299, 0.587, 0.114)));
            float edgeSharpen = mix(0.28, 0.42, clamp(lumaDiff * 4.0, 0.0, 1.0));
            subjectMask = smoothstep(edgeSharpen, 1.0 - edgeSharpen * 0.72, rawAiMask);
        }

        // Skin-aware & Subject-aware Beauty: 磨皮柔肤 + 自然美白
        if (uRetouch > 0.02 || uBeautyWhiten > 0.02) {
            float skin = smoothstep(0.02, 0.14, camRgb.r - camRgb.b) * smoothstep(0.0, 0.10, camRgb.r - camRgb.g);
            float retouchMask = (uHasAiMask == 1) ? subjectMask : 1.0;
            if (uRetouch > 0.02) {
                float edgeKeep = 1.0 - smoothstep(0.035, 0.16, length(camRgb - softRgb));
                camRgb = mix(camRgb, softRgb, uRetouch * (0.48 + 0.36 * skin) * edgeKeep * retouchMask);
            }
            if (uBeautyWhiten > 0.02) {
                vec3 lifted = pow(max(camRgb, vec3(0.0001)), vec3(1.0 - uBeautyWhiten * 0.24));
                lifted = mix(lifted, lifted * vec3(1.03, 1.00, 1.01), uBeautyWhiten * 0.35);
                camRgb = mix(camRgb, clamp(lifted, 0.0, 1.0), (0.35 + 0.65 * skin) * retouchMask);
            }
        }
        if (uSharpness > 0.02) {
            camRgb = clamp(camRgb + (camRgb - softRgb) * (uSharpness * 1.25), 0.0, 1.0);
        }

        // Pure-GPU AI Real-Time Hair Recoloring (320x320 Neural Prior + 1080p Closed-Form Color-Line Hair Matting!)
        if (uHasHairMask == 1 && uHairIntensity > 0.01) {
            vec2 invCam = vec2(1.0) / max(vec2(360.0), uprightCamSize);
            vec2 r1Uv = invCam * 9.0;
            vec2 r2Uv = invCam * 18.0;

            float hm = texture(uHairMaskTex, sampleCamUv).r;
            // Fast 5-tap early exit: 92% of pixels far from hair exit immediately!
            float mR = texture(uHairMaskTex, sampleCamUv + vec2( r2Uv.x, 0.0)).r;
            float mL = texture(uHairMaskTex, sampleCamUv - vec2( r2Uv.x, 0.0)).r;
            float mD = texture(uHairMaskTex, sampleCamUv + vec2(0.0,  r2Uv.y)).r;
            float mU = texture(uHairMaskTex, sampleCamUv - vec2(0.0,  r2Uv.y)).r;
            float mxCard = max(hm, max(max(mR, mL), max(mD, mU)));

            if (mxCard >= 0.06) {
                float mNE = texture(uHairMaskTex, sampleCamUv + vec2( r2Uv.x, -r2Uv.y) * 0.7071).r;
                float mNW = texture(uHairMaskTex, sampleCamUv + vec2(-r2Uv.x, -r2Uv.y) * 0.7071).r;
                float mSE = texture(uHairMaskTex, sampleCamUv + vec2( r2Uv.x,  r2Uv.y) * 0.7071).r;
                float mSW = texture(uHairMaskTex, sampleCamUv + vec2(-r2Uv.x,  r2Uv.y) * 0.7071).r;

                float mx2 = max(mxCard, max(max(mNE, mNW), max(mSE, mSW)));
                float mn2 = min(hm, min(min(min(mR, mL), min(mD, mU)), min(min(mNE, mNW), min(mSE, mSW))));

                float lum = dot(camRgb, vec3(0.2126, 0.7152, 0.0722));
                float dyeLum = lum;
                float hairAlpha = 0.0;
                float mn1 = mn2;

                if (mn2 > 0.88) {
                    // Deep solid hair interior -> zero matting overhead
                    hairAlpha = 1.0;
                    mn1 = 1.0;
                } else {
                    float iR = texture(uHairMaskTex, sampleCamUv + vec2( r1Uv.x, 0.0)).r;
                    float iL = texture(uHairMaskTex, sampleCamUv - vec2( r1Uv.x, 0.0)).r;
                    float iD = texture(uHairMaskTex, sampleCamUv + vec2(0.0,  r1Uv.y)).r;
                    float iU = texture(uHairMaskTex, sampleCamUv - vec2(0.0,  r1Uv.y)).r;
                    float mx1 = max(hm, max(max(iR, iL), max(iD, iU)));
                    mn1 = min(hm, min(min(iR, iL), min(iD, iU)));

                    // Inward gradient pointing toward solid hair core
                    vec2 grad = vec2((iR - iL) + 0.6 * ((mR - mL) + 0.7071 * (mNE + mSE - mNW - mSW)),
                                     (iD - iU) + 0.6 * ((mD - mU) + 0.7071 * (mSE + mSW - mNE - mNW)));
                    float gLen = length(grad);
                    if (gLen > 0.02) {
                        vec2 nDir = grad / gLen;
                        // Sample solid hair color inward (+nDir) and clean wall/skin color outward (-nDir)
                        vec3 h1 = texture(uCamTex, mapToSensorUv(sampleCamUv + nDir * invCam * 15.0)).rgb;
                        vec3 h2 = texture(uCamTex, mapToSensorUv(sampleCamUv + nDir * invCam * 26.0)).rgb;
                        float lh1 = dot(h1, vec3(0.2126, 0.7152, 0.0722));
                        float lh2 = dot(h2, vec3(0.2126, 0.7152, 0.0722));
                        vec3 hairRef = (lh1 < lh2) ? h1 : h2;
                        float hairRefLum = min(lh1, lh2);

                        vec3 b1 = texture(uCamTex, mapToSensorUv(sampleCamUv - nDir * invCam * 20.0)).rgb;
                        vec3 b2 = texture(uCamTex, mapToSensorUv(sampleCamUv - nDir * invCam * 34.0)).rgb;
                        vec3 db1 = b1 - hairRef;
                        vec3 db2 = b2 - hairRef;
                        vec3 bgRef = (dot(db1, db1) > dot(db2, db2)) ? b1 : b2;

                        vec3 dv = hairRef - bgRef;
                        float dist2 = dot(dv, dv);
                        if (dist2 > 0.014) {
                            float proj = dot(camRgb - bgRef, dv) / dist2;
                            vec3 onLine = bgRef + clamp(proj, 0.0, 1.0) * dv;
                            vec3 perp = camRgb - onLine;
                            float lineOk = 1.0 - smoothstep(0.004, 0.022, dot(perp, perp));

                            // Protect eyebrows from outer-ring expansion when face box is active
                            float browGuard = 1.0;
                            if (uHasFace == 1) {
                                float eyeMidY = (uHasEyeBoxes == 1)
                                    ? ((uEyeL.y + uEyeR.y) * 0.5)
                                    : (uFaceBox.y - uFaceBox.w * 0.08);
                                // Face-downward direction check: protect pixels below/at eyebrow zone from outer reach
                                bool yDown = (eyeMidY < uFaceBox.y);
                                float browDist = yDown ? (eyeMidY - sampleCamUv.y) : (sampleCamUv.y - eyeMidY);
                                float browBand = max(0.02, uFaceBox.w * 0.14);
                                // Only restrict pixels inside horizontal face width & at/below eyebrows
                                float inFaceX = 1.0 - smoothstep(uFaceBox.z * 0.42, uFaceBox.z * 0.58, abs(sampleCamUv.x - uFaceBox.x));
                                float belowBrow = 1.0 - smoothstep(browBand * 0.45, browBand * 1.15, browDist);
                                browGuard = 1.0 - inFaceX * belowBrow * 0.85;
                            }

                            // Inner 9px ring captures wispy bangs & fine hairline; outer 18px ring captures stray dark spikes!
                            float innerReach = smoothstep(0.16, 0.60, mx1);
                            float outerReach = smoothstep(0.42, 0.82, mx2) * (1.0 - smoothstep(0.24, 0.40, lum)) * browGuard;
                            float reach = max(innerReach, outerReach);

                            float colorA = smoothstep(0.09, 0.66, proj);
                            float guidedA = colorA * reach * lineOk;
                            float coreA = smoothstep(0.65, 0.92, hm);
                            hairAlpha = max(guidedA, coreA);
                            if (hm < 0.86) {
                                // Clean any bright wall/skin halo inside the neural rim
                                hairAlpha = min(hairAlpha, max(guidedA, smoothstep(0.58, 0.88, hm) * smoothstep(0.06, 0.45, proj)));
                            }
                            // Decontaminate wispy tip luminance so thin strands over bright wall keep true salon tone
                            dyeLum = mix(lum, hairRefLum, (1.0 - smoothstep(0.35, 0.85, hm)) * 0.72);
                        } else {
                            hairAlpha = smoothstep(0.16, 0.64, hm);
                        }
                    } else {
                        hairAlpha = smoothstep(0.16, 0.64, hm);
                    }
                }

                float effA = hairAlpha * uHairIntensity;
                if (effA > 0.002) {
                    // Micro-strand contrast STRICTLY gated inside solid hair (zero dark halo outline against wall!)
                    float interiorW = smoothstep(0.55, 0.92, hm) * smoothstep(0.35, 0.85, mn1);
                    float micro = 0.0;
                    if (interiorW > 0.01) {
                        vec2 stepUv = invCam * 2.0;
                        float lNb = (
                            dot(texture(uCamTex, mapToSensorUv(sampleCamUv + vec2( stepUv.x, 0.0))).rgb, vec3(0.2126, 0.7152, 0.0722)) +
                            dot(texture(uCamTex, mapToSensorUv(sampleCamUv - vec2( stepUv.x, 0.0))).rgb, vec3(0.2126, 0.7152, 0.0722)) +
                            dot(texture(uCamTex, mapToSensorUv(sampleCamUv + vec2(0.0,  stepUv.y))).rgb, vec3(0.2126, 0.7152, 0.0722)) +
                            dot(texture(uCamTex, mapToSensorUv(sampleCamUv - vec2(0.0,  stepUv.y))).rgb, vec3(0.2126, 0.7152, 0.0722))
                        ) * 0.25;
                        micro = clamp((lum - lNb) * (2.6 + 1.2 * uHairBleach), -0.14, 0.16) * interiorW;
                    }

                    // 3-stop salon color ramp (warm shadow prevents olive-green blonde; bright midtone + sunlit sheen)
                    vec3 colShadow = clamp(vec3(uHairColor.r * 0.30 + 0.04 * uHairColor.r, uHairColor.g * 0.23, uHairColor.b * 0.21), 0.0, 1.0);
                    vec3 colMid = clamp(vec3(uHairColor.r * 0.86 + 0.05 * uHairBleach, uHairColor.g * 0.82 + 0.04 * uHairBleach, uHairColor.b * 0.80 + 0.10 * uHairBleach), 0.0, 1.0);
                    vec3 colHi = clamp(vec3(uHairColor.r * 0.68 + 0.32, uHairColor.g * 0.68 + 0.32, uHairColor.b * 0.66 + 0.34), 0.0, 1.0);

                    float tRaw = clamp((dyeLum - 0.045) / 0.245, 0.001, 1.0);
                    float t = clamp(pow(tRaw, 0.94 - 0.32 * uHairBleach) + micro, 0.0, 1.0);
                    vec3 dyed = (t < 0.52)
                        ? mix(colShadow, colMid, t / 0.52)
                        : mix(colMid, colHi, (t - 0.52) / 0.48);

                    camRgb = mix(camRgb, dyed, effA);
                }
            }
        }

        // REAL AI Background Modes + Optional Person Contour Outline (人物边缘描边!)
        if (uHasAiMask == 1 && uBgMode > 0) {
            vec3 bgRgb = camRgb;
            if (uBgMode == 1) {
                bgRgb = mix(softRgb, texture(uDeepBlurTex, sampleCamUv).rgb, 0.65);
            } else if (uBgMode == 2) {
                bgRgb = texture(uDeepBlurTex, sampleCamUv).rgb;
            } else if (uBgMode == 3) {
                bgRgb = vec3(0.0, 0.847, 0.251);
            } else if (uBgMode == 4) {
                bgRgb = (uHasCustomBg == 1 && uCanvasBgStyle == 2)
                    ? texture(uCustomBgTex, boxUv).rgb
                    : mix(uBgColA, uBgColB, clamp(boxUv.y * 0.85 + boxUv.x * 0.15, 0.0, 1.0));
            }

            float fgAlpha = (uBgMode == 3) ? smoothstep(0.18, 0.85, subjectMask) : subjectMask;
            if (uBgOutline > 0.01) {
                // C2 Cubic B-Spline upsampled Euclidean SDF + exact screen-space fwidth() analytical vector AA!
                float d = sampleSdfBicubic(uSmoothMaskTex, sampleCamUv);
                float targetR = mix(0.08, 0.86, uBgOutline);
                float fw = max(fwidth(d), 0.008);
                float outerEdge = 1.0 - smoothstep(targetR - fw * 0.9, targetR + fw * 0.9, d);
                // Place solid smooth outline backing underneath crisp foreground -> zero inner gap or seam!
                bgRgb = mix(bgRgb, uOutlineCol, outerEdge * 0.96);
            }
            camRgb = mix(bgRgb, camRgb, fgAlpha);
        }

        // Effect 6: Ink Sketch / Effect 5: 8-Bit palette
        if (uEffectId == 6) {
            float e = length(camRgb - softRgb) * 4.5;
            camRgb = vec3(0.96, 0.95, 0.92) * (1.0 - smoothstep(0.06, 0.24, e));
        } else if (uEffectId == 5) {
            camRgb = floor(camRgb * 6.0 + 0.5) / 6.0;
        }

        camRgb = gradeColor(camRgb, subjectMask);

        // Real AI Spotlight: lift person slightly, dim background smoothly
        if (uSpotlight > 0.01 && uHasAiMask == 1) {
            float gain = mix(0.32, 1.08, subjectMask);
            camRgb = clamp(camRgb * mix(1.0, gain, uSpotlight), 0.0, 1.0);
        }

        // Effect 2: Emoji Face Sticker locked with 1:1 circular aspect ratio directly onto REAL ISP Face Box!
        if (uEffectId == 2 && uHasFace == 1 && uHasSticker == 1) {
            float sideY = max(uFaceBox.z * camAspect, uFaceBox.w) * 1.42;
            vec2 halfSpan = vec2(sideY / max(0.5, camAspect), sideY) * 0.5;
            vec2 stUv = (camUv - (uFaceBox.xy - halfSpan)) / max(vec2(0.02), halfSpan * 2.0);
            if (stUv.x >= 0.0 && stUv.x <= 1.0 && stUv.y >= 0.0 && stUv.y <= 1.0) {
                if (uMirror == 1) stUv.x = 1.0 - stUv.x;
                vec4 st = texture(uStickerTex, stUv);
                camRgb = mix(camRgb, st.rgb, st.a);
            }
        }

        if (isFullBleed) {
            outRgb = camRgb;
        } else {
            float innerAlpha = 1.0 - smoothstep(-0.8, 0.8, dist);
            vec3 layeredCam = mix(canvasCol, camRgb, innerAlpha * uCamOpacity);
            if (uBorderPx > 0.5) {
                float borderMask = (1.0 - smoothstep(uBorderPx - 0.8, uBorderPx + 0.8, dist)) *
                                   smoothstep(-0.8, 0.8, dist);
                layeredCam = mix(layeredCam, uBorderCol, borderMask);
            }
            outRgb = layeredCam;
        }
    }

    vec4 ov = texture(uOverlayTex, vUv);
    outRgb = mix(outRgb, ov.rgb, ov.a);
    fragColor = vec4(outRgb, 1.0);
}
)";

        static const char *kBlitFrag = R"(#version 300 es
precision mediump float;
in vec2 vUv;
out vec4 fragColor;
uniform sampler2D uTex;
void main() {
    fragColor = texture(uTex, vUv);
}
)";

        progSegIn_ = LinkProgram(kVertSrc, kSegInFrag);
        progFaceCrop_ = LinkProgram(kVertSrc, kFaceCropFrag);
        progBlurOes_ = LinkProgram(kVertSrc, kBlurOesFrag);
        progBlur2d_ = LinkProgram(kVertSrc, kBlur2dFrag);
        progComp_ = LinkProgram(kVertSrc, kCompFrag);
        progBlit_ = LinkProgram(kVertSrc, kBlitFrag);
        if (!progSegIn_ || !progBlurOes_ || !progBlur2d_ || !progComp_ || !progBlit_) {
            return false;
        }

        // Compile 128x128 GLES 3.1 Compute SDF shaders when GLES >= 3.1 (same gate as AI Seg)
        GLint glMaj = 0, glMin = 0;
        glGetIntegerv(GL_MAJOR_VERSION, &glMaj);
        glGetIntegerv(GL_MINOR_VERSION, &glMin);
        if (glMaj > 3 || (glMaj == 3 && glMin >= 1)) {
            progSdfX_ = CompileCompute(kCsMaskSdfX);
            progSdfY_ = CompileCompute(kCsMaskSdfY);
            if (progSdfX_ && progSdfY_) {
                uSdfXMaskTex_ = glGetUniformLocation(progSdfX_, "uMaskTex");
                uSdfXScale_ = glGetUniformLocation(progSdfX_, "uScale");
                uSdfYScale_ = glGetUniformLocation(progSdfY_, "uScale");
                uSdfYMaxDist_ = glGetUniformLocation(progSdfY_, "uMaxDist");
                uSdfYFirst_ = glGetUniformLocation(progSdfY_, "uFirstSdf");
            }
        }

        // Cache ALL uniform locations once -> ZERO per-frame string lookups on hot render loop!
        uSegInFbo_ = glGetUniformLocation(progSegIn_, "uFboTarget");
        uSegInCam_ = glGetUniformLocation(progSegIn_, "uCamTex");
        uSegInMat_ = glGetUniformLocation(progSegIn_, "uTexMat");
        uSegInRot_ = glGetUniformLocation(progSegIn_, "uSensorRotDeg");
        uSegInFront_ = glGetUniformLocation(progSegIn_, "uIsFront");

        uFaceCropFbo_ = glGetUniformLocation(progFaceCrop_, "uFboTarget");
        uFaceCropCam_ = glGetUniformLocation(progFaceCrop_, "uCamTex");
        uFaceCropMat_ = glGetUniformLocation(progFaceCrop_, "uTexMat");
        uFaceCropRot_ = glGetUniformLocation(progFaceCrop_, "uSensorRotDeg");
        uFaceCropFront_ = glGetUniformLocation(progFaceCrop_, "uIsFront");
        uFaceCropBox_ = glGetUniformLocation(progFaceCrop_, "uFaceCrop");
        uFaceCropYDown_ = glGetUniformLocation(progFaceCrop_, "uFaceCropYDown");

        uBlurOesFbo_ = glGetUniformLocation(progBlurOes_, "uFboTarget");
        uBlurOesCam_ = glGetUniformLocation(progBlurOes_, "uCamTex");
        uBlurOesMat_ = glGetUniformLocation(progBlurOes_, "uTexMat");
        uBlurOesRot_ = glGetUniformLocation(progBlurOes_, "uSensorRotDeg");
        uBlurOesFront_ = glGetUniformLocation(progBlurOes_, "uIsFront");
        uBlurOesStep_ = glGetUniformLocation(progBlurOes_, "uStep");

        uBlur2dFbo_ = glGetUniformLocation(progBlur2d_, "uFboTarget");
        uBlur2dSrc_ = glGetUniformLocation(progBlur2d_, "uSrcTex");
        uBlur2dStep_ = glGetUniformLocation(progBlur2d_, "uStep");

        uBlitFbo_ = glGetUniformLocation(progBlit_, "uFboTarget");
        uBlitTex_ = glGetUniformLocation(progBlit_, "uTex");

        uCompFbo_ = glGetUniformLocation(progComp_, "uFboTarget");
        uCompCam_ = glGetUniformLocation(progComp_, "uCamTex");
        uCompSoftBlur_ = glGetUniformLocation(progComp_, "uSoftBlurTex");
        uCompDeepBlur_ = glGetUniformLocation(progComp_, "uDeepBlurTex");
        uCompLut_ = glGetUniformLocation(progComp_, "uLutTex");
        uCompOverlay_ = glGetUniformLocation(progComp_, "uOverlayTex");
        uCompAiMask_ = glGetUniformLocation(progComp_, "uAiMaskTex");
        uCompSticker_ = glGetUniformLocation(progComp_, "uStickerTex");
        uCompCustomBg_ = glGetUniformLocation(progComp_, "uCustomBgTex");
        uCompSmoothMask_ = glGetUniformLocation(progComp_, "uSmoothMaskTex");
        uCompHairMask_ = glGetUniformLocation(progComp_, "uHairMaskTex");
        uCompTexMat_ = glGetUniformLocation(progComp_, "uTexMat");
        uCompSensorRot_ = glGetUniformLocation(progComp_, "uSensorRotDeg");
        uCompIsFront_ = glGetUniformLocation(progComp_, "uIsFront");
        uCompSensorRes_ = glGetUniformLocation(progComp_, "uSensorRes");
        uCompOutRes_ = glGetUniformLocation(progComp_, "uOutRes");
        uCompHasAiMask_ = glGetUniformLocation(progComp_, "uHasAiMask");
        uCompHasHairMask_ = glGetUniformLocation(progComp_, "uHasHairMask");
        uCompHairIntensity_ = glGetUniformLocation(progComp_, "uHairIntensity");
        uCompHairColor_ = glGetUniformLocation(progComp_, "uHairColor");
        uCompHairBleach_ = glGetUniformLocation(progComp_, "uHairBleach");
        uCompHasFace_ = glGetUniformLocation(progComp_, "uHasFace");
        uCompFaceBox_ = glGetUniformLocation(progComp_, "uFaceBox");
        uCompHasEyeBoxes_ = glGetUniformLocation(progComp_, "uHasEyeBoxes");
        uCompEyeL_ = glGetUniformLocation(progComp_, "uEyeL");
        uCompEyeR_ = glGetUniformLocation(progComp_, "uEyeR");
        uCompEyeLSize_ = glGetUniformLocation(progComp_, "uEyeLSize");
        uCompEyeRSize_ = glGetUniformLocation(progComp_, "uEyeRSize");
        uCompHasLandmarks_ = glGetUniformLocation(progComp_, "uHasLandmarks");
        uCompLmEyeL_ = glGetUniformLocation(progComp_, "uLmEyeL");
        uCompLmEyeR_ = glGetUniformLocation(progComp_, "uLmEyeR");
        uCompLmCheekL_ = glGetUniformLocation(progComp_, "uLmCheekL");
        uCompLmCheekR_ = glGetUniformLocation(progComp_, "uLmCheekR");
        uCompLmChin_ = glGetUniformLocation(progComp_, "uLmChin");
        uCompHasSticker_ = glGetUniformLocation(progComp_, "uHasSticker");
        uCompHasCustomBg_ = glGetUniformLocation(progComp_, "uHasCustomBg");
        uCompMirror_ = glGetUniformLocation(progComp_, "uMirror");
        uCompRotateStep_ = glGetUniformLocation(progComp_, "uRotateStep");
        uCompZoom_ = glGetUniformLocation(progComp_, "uZoom");
        uCompPan_ = glGetUniformLocation(progComp_, "uPan");
        uCompBgMode_ = glGetUniformLocation(progComp_, "uBgMode");
        uCompBgOutline_ = glGetUniformLocation(progComp_, "uBgOutline");
        uCompOutlineCol_ = glGetUniformLocation(progComp_, "uOutlineCol");
        uCompSpotlight_ = glGetUniformLocation(progComp_, "uSpotlight");
        uCompRetouch_ = glGetUniformLocation(progComp_, "uRetouch");
        uCompBeautyWhiten_ = glGetUniformLocation(progComp_, "uBeautyWhiten");
        uCompBeautySlim_ = glGetUniformLocation(progComp_, "uBeautySlim");
        uCompBeautyEye_ = glGetUniformLocation(progComp_, "uBeautyEye");
        uCompLutSize_ = glGetUniformLocation(progComp_, "uLutSize");
        uCompLutIntensity_ = glGetUniformLocation(progComp_, "uLutIntensity");
        uCompEffectId_ = glGetUniformLocation(progComp_, "uEffectId");
        uCompExposureEv_ = glGetUniformLocation(progComp_, "uExposureEv");
        uCompWb_ = glGetUniformLocation(progComp_, "uWb");
        uCompBright_ = glGetUniformLocation(progComp_, "uBright");
        uCompHueRad_ = glGetUniformLocation(progComp_, "uHueRad");
        uCompSat_ = glGetUniformLocation(progComp_, "uSat");
        uCompVibrance_ = glGetUniformLocation(progComp_, "uVibrance");
        uCompContrast_ = glGetUniformLocation(progComp_, "uContrast");
        uCompGamma_ = glGetUniformLocation(progComp_, "uGamma");
        uCompSharpness_ = glGetUniformLocation(progComp_, "uSharpness");
        uCompCamRect_ = glGetUniformLocation(progComp_, "uCamRect");
        uCompCamOpacity_ = glGetUniformLocation(progComp_, "uCamOpacity");
        uCompCornerRadPx_ = glGetUniformLocation(progComp_, "uCornerRadPx");
        uCompBorderPx_ = glGetUniformLocation(progComp_, "uBorderPx");
        uCompBorderCol_ = glGetUniformLocation(progComp_, "uBorderCol");
        uCompCanvasBgStyle_ = glGetUniformLocation(progComp_, "uCanvasBgStyle");
        uCompBgColA_ = glGetUniformLocation(progComp_, "uBgColA");
        uCompBgColB_ = glGetUniformLocation(progComp_, "uBgColB");

        // Bind static texture unit indices once
        glUseProgram(progSegIn_); glUniform1i(uSegInCam_, 0);
        glUseProgram(progBlurOes_); glUniform1i(uBlurOesCam_, 0);
        glUseProgram(progBlur2d_); glUniform1i(uBlur2dSrc_, 0);
        glUseProgram(progBlit_); glUniform1i(uBlitTex_, 0);
        if (progSdfX_) {
            glUseProgram(progSdfX_); glUniform1i(uSdfXMaskTex_, 0);
        }
        glUseProgram(progComp_);
        glUniform1i(uCompCam_, 0);
        glUniform1i(uCompSoftBlur_, 1);
        glUniform1i(uCompDeepBlur_, 2);
        glUniform1i(uCompLut_, 3);
        glUniform1i(uCompOverlay_, 4);
        glUniform1i(uCompAiMask_, 5);
        glUniform1i(uCompSticker_, 6);
        glUniform1i(uCompCustomBg_, 7);
        glUniform1i(uCompSmoothMask_, 8);
        glUniform1i(uCompHairMask_, 9);
        glUseProgram(0);
        return true;
    }

    static void InitColorFbo(int32_t w, int32_t h, GLuint &fbo, GLuint &tex) {
        glGenTextures(1, &tex);
        glBindTexture(GL_TEXTURE_2D, tex);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);

        glGenFramebuffers(1, &fbo);
        glBindFramebuffer(GL_FRAMEBUFFER, fbo);
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex, 0);
        glBindFramebuffer(GL_FRAMEBUFFER, 0);
    }

    static void UploadRgba2d(GLuint tex, int32_t w, int32_t h, const std::vector<uint8_t> &rgba) {
        if (!tex || rgba.empty() || w <= 0 || h <= 0) return;
        glBindTexture(GL_TEXTURE_2D, tex);
        glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, rgba.data());
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    }

    void UploadPendingAssets() {
        if (aiModelDirty_.exchange(false)) {
            std::vector<uint8_t> modelBytes;
            {
                std::lock_guard<std::mutex> lock(assetMtx_);
                modelBytes = pendingAiModel_;
            }
            if (!modelBytes.empty() && segEngine_.ParseModelBuffer(modelBytes.data(), modelBytes.size())) {
                bool ok = segEngine_.InitGl();
                aiSegAvailable_.store(ok);
            }
        }

        if (hairModelDirty_.exchange(false)) {
            std::vector<uint8_t> modelBytes;
            {
                std::lock_guard<std::mutex> lock(assetMtx_);
                modelBytes = pendingHairModel_;
            }
            if (!modelBytes.empty() && hairSegEngine_.ParseModelBuffer(modelBytes.data(), modelBytes.size())) {
                hairSegAvailable_.store(hairSegEngine_.InitGl());
            } else {
                hairSegAvailable_.store(false);
            }
        }

        if (lutDirty_.exchange(false)) {
            std::vector<uint8_t> rgba;
            int lutN = 33;
            {
                std::lock_guard<std::mutex> lock(assetMtx_);
                rgba = pendingLutRgba_;
                lutN = pendingLutSize_;
            }
            if (!rgba.empty() && lutN > 1) {
                activeLutSize_ = lutN;
                glBindTexture(GL_TEXTURE_3D, lutTex_);
                glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
                glTexImage3D(GL_TEXTURE_3D, 0, GL_RGBA8, lutN, lutN, lutN, 0, GL_RGBA, GL_UNSIGNED_BYTE, rgba.data());
                glTexParameteri(GL_TEXTURE_3D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
                glTexParameteri(GL_TEXTURE_3D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
                glTexParameteri(GL_TEXTURE_3D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
                glTexParameteri(GL_TEXTURE_3D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
                glTexParameteri(GL_TEXTURE_3D, GL_TEXTURE_WRAP_R, GL_CLAMP_TO_EDGE);
            }
        }

        if (overlayDirty_.exchange(false)) {
            std::vector<uint8_t> rgba;
            int w = 1, h = 1;
            {
                std::lock_guard<std::mutex> lock(assetMtx_);
                rgba = pendingOverlayRgba_;
                w = pendingOverlayW_;
                h = pendingOverlayH_;
            }
            UploadRgba2d(overlayTex_, w, h, rgba);
        }

        if (stickerDirty_.exchange(false)) {
            std::vector<uint8_t> rgba;
            int w = 1, h = 1;
            {
                std::lock_guard<std::mutex> lock(assetMtx_);
                rgba = pendingStickerRgba_;
                w = pendingStickerW_;
                h = pendingStickerH_;
            }
            UploadRgba2d(stickerTex_, w, h, rgba);
        }

        if (customBgDirty_.exchange(false)) {
            std::vector<uint8_t> rgba;
            int w = 1, h = 1;
            {
                std::lock_guard<std::mutex> lock(assetMtx_);
                rgba = pendingBgRgba_;
                w = pendingBgW_;
                h = pendingBgH_;
            }
            UploadRgba2d(customBgTex_, w, h, rgba);
        }
    }

    void BlitTexture(GLuint srcTex, int32_t vpX, int32_t vpY, int32_t vpW, int32_t vpH, int fboTarget) {
        glViewport(vpX, vpY, vpW, vpH);
        glUseProgram(progBlit_);
        glUniform1i(uBlitFbo_, fboTarget);
        glActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_2D, srcTex);
        glBindVertexArray(vao_);
        glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
    }

    void StartFaceLandmarkWorker() {
        if (faceLandmarkWorkerRunning_.exchange(true)) {
            return;
        }
        faceLandmarkWorker_ = std::thread(&GpuCompositor::FaceLandmarkWorkerMain, this);
    }

    void StopFaceLandmarkWorker() {
        faceLandmarkWorkerRunning_.store(false);
        faceLandmarkJobCv_.notify_all();
        if (faceLandmarkWorker_.joinable()) {
            faceLandmarkWorker_.join();
        }
    }

    void FaceLandmarkWorkerMain() {
        FaceLandmarkAnchors smoothed;
        bool hasSmoothed = false;
        int64_t lastResultMs = 0;
        bool loggedInference = false;
        bool loggedFailure = false;
        bool loggedMismatch = false;
        bool loggedAccepted = false;
        while (faceLandmarkWorkerRunning_.load()) {
            FaceLandmarkJob job;
            {
                std::unique_lock<std::mutex> lock(faceLandmarkJobMtx_);
                faceLandmarkJobCv_.wait(lock, [this]() {
                    return !faceLandmarkWorkerRunning_.load() || faceLandmarkJobPending_;
                });
                if (!faceLandmarkWorkerRunning_.load()) {
                    break;
                }
                if (!faceLandmarkJobPending_) {
                    continue;
                }
                job = std::move(faceLandmarkJob_);
                faceLandmarkJobPending_ = false;
            }
            if (job.rgba.empty() || job.width <= 1 || job.height <= 1 ||
                job.rgba.size() < static_cast<size_t>(job.width) * job.height * 4 ||
                !faceLandmarker_.IsReady()) {
                continue;
            }

            std::vector<float> points;
            auto inferStart = std::chrono::steady_clock::now();
            bool inferred = faceLandmarker_.Detect(job.rgba.data(), job.width, job.height, points) &&
                            points.size() >= 212;
            if (!inferred) {
                if (!loggedFailure) {
                    OH_LOG_Print(LOG_APP, LOG_INFO, 0x3201, "PrismCamNative",
                                 "face landmark inference failed");
                    loggedFailure = true;
                }
                continue;
            }
            if (!loggedInference) {
                auto inferMs = std::chrono::duration_cast<std::chrono::milliseconds>(
                                   std::chrono::steady_clock::now() - inferStart).count();
                OH_LOG_Print(LOG_APP, LOG_INFO, 0x3201, "PrismCamNative",
                             "face landmark inference ok: %{public}lld ms",
                             static_cast<long long>(inferMs));
                loggedInference = true;
            }
            auto relativePoint = [&points, &job](int index) -> std::pair<float, float> {
                float x = points[static_cast<size_t>(index) * 2] - 0.5f;
                float y = points[static_cast<size_t>(index) * 2 + 1];
                float ry = job.camYDown ? (y - 0.5f) : (0.5f - y);
                return {x, ry};
            };
            auto averageGroup = [&points, &job](int first, int last) -> std::pair<float, float> {
                float sx = 0.0f;
                float sy = 0.0f;
                int count = 0;
                for (int i = first; i <= last; ++i) {
                    sx += points[static_cast<size_t>(i) * 2];
                    sy += points[static_cast<size_t>(i) * 2 + 1];
                    ++count;
                }
                if (count <= 0) {
                    return {0.5f, 0.5f};
                }
                float x = sx / count - 0.5f;
                float y = sy / count;
                return {x, job.camYDown ? (y - 0.5f) : (0.5f - y)};
            };

            FaceLandmarkAnchors next;
            const auto eyeL = relativePoint(104);
            const auto eyeR = relativePoint(105);
            const auto cheekL = averageGroup(7, 11);
            const auto cheekR = averageGroup(21, 25);
            const auto chin = relativePoint(16);
            next.eyeLX = std::clamp(eyeL.first, -0.45f, 0.45f);
            next.eyeLY = std::clamp(eyeL.second, -0.45f, 0.45f);
            next.eyeRX = std::clamp(eyeR.first, -0.45f, 0.45f);
            next.eyeRY = std::clamp(eyeR.second, -0.45f, 0.45f);
            next.cheekLX = std::clamp(cheekL.first, -0.60f, 0.60f);
            next.cheekLY = std::clamp(cheekL.second, -0.60f, 0.60f);
            next.cheekRX = std::clamp(cheekR.first, -0.60f, 0.60f);
            next.cheekRY = std::clamp(cheekR.second, -0.60f, 0.60f);
            next.chinX = std::clamp(chin.first, -0.45f, 0.45f);
            next.chinY = std::clamp(chin.second, -0.65f, 0.65f);

            bool coherent = std::isfinite(next.eyeLX) && std::isfinite(next.eyeLY) &&
                            std::isfinite(next.eyeRX) && std::isfinite(next.eyeRY) &&
                            std::isfinite(next.cheekLX) && std::isfinite(next.cheekLY) &&
                            std::isfinite(next.cheekRX) && std::isfinite(next.cheekRY) &&
                            std::isfinite(next.chinX) && std::isfinite(next.chinY);
            if (coherent) {
                float eyeMidY = (next.eyeLY + next.eyeRY) * 0.5f;
                coherent = job.camYDown ? (next.chinY > eyeMidY + 0.08f)
                                        : (next.chinY < eyeMidY - 0.08f);
            }
            if (coherent) {
                float eyeErrL = std::hypot(next.eyeLX - job.expectedEyeLX,
                                           next.eyeLY - job.expectedEyeLY);
                float eyeErrR = std::hypot(next.eyeRX - job.expectedEyeRX,
                                           next.eyeRY - job.expectedEyeRY);
                if (std::max(eyeErrL, eyeErrR) > 0.22f) {
                    coherent = false;
                    if (!loggedMismatch) {
                        OH_LOG_Print(LOG_APP, LOG_INFO, 0x3201, "PrismCamNative",
                                     "face landmark eye mismatch: L=%{public}f R=%{public}f",
                                     eyeErrL, eyeErrR);
                        loggedMismatch = true;
                    }
                }
            }
            if (!coherent) {
                continue;
            }
            if (!loggedAccepted) {
                OH_LOG_Print(LOG_APP, LOG_INFO, 0x3201, "PrismCamNative",
                             "face landmark accepted: yDown=%{public}d",
                             job.camYDown ? 1 : 0);
                loggedAccepted = true;
            }

            auto nowMs = std::chrono::duration_cast<std::chrono::milliseconds>(
                             std::chrono::steady_clock::now().time_since_epoch())
                             .count();
            if (hasSmoothed && nowMs - lastResultMs < 500) {
                auto mix = [](float oldValue, float newValue) {
                    return oldValue + (newValue - oldValue) * 0.38f;
                };
                next.eyeLX = mix(smoothed.eyeLX, next.eyeLX);
                next.eyeLY = mix(smoothed.eyeLY, next.eyeLY);
                next.eyeRX = mix(smoothed.eyeRX, next.eyeRX);
                next.eyeRY = mix(smoothed.eyeRY, next.eyeRY);
                next.cheekLX = mix(smoothed.cheekLX, next.cheekLX);
                next.cheekLY = mix(smoothed.cheekLY, next.cheekLY);
                next.cheekRX = mix(smoothed.cheekRX, next.cheekRX);
                next.cheekRY = mix(smoothed.cheekRY, next.cheekRY);
                next.chinX = mix(smoothed.chinX, next.chinX);
                next.chinY = mix(smoothed.chinY, next.chinY);
            }
            next.valid = true;
            smoothed = next;
            hasSmoothed = true;
            lastResultMs = nowMs;
            {
                std::lock_guard<std::mutex> lock(faceLandmarkResultMtx_);
                faceLandmarkAnchors_ = next;
                faceLandmarkAnchorsMs_ = nowMs;
            }
        }
    }

    void RenderThreadMain(std::promise<std::string> readyPromise) {
        EGLDisplay dpy = eglGetDisplay(EGL_DEFAULT_DISPLAY);
        if (dpy == EGL_NO_DISPLAY || !eglInitialize(dpy, nullptr, nullptr)) {
            readyPromise.set_value("");
            return;
        }
        eglBindAPI(EGL_OPENGL_ES_API);

        const EGLint cfgAttribs[] = {
            EGL_SURFACE_TYPE, EGL_WINDOW_BIT | EGL_PBUFFER_BIT,
            EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT,
            EGL_RED_SIZE, 8,
            EGL_GREEN_SIZE, 8,
            EGL_BLUE_SIZE, 8,
            EGL_ALPHA_SIZE, 8,
            EGL_NONE
        };
        EGLConfig cfg = nullptr;
        EGLint numCfg = 0;
        if (!eglChooseConfig(dpy, cfgAttribs, &cfg, 1, &numCfg) || numCfg < 1) {
            eglTerminate(dpy);
            readyPromise.set_value("");
            return;
        }

        const EGLint ctxAttribs31[] = {
            EGL_CONTEXT_MAJOR_VERSION_KHR, 3,
            EGL_CONTEXT_MINOR_VERSION_KHR, 1,
            EGL_NONE
        };
        const EGLint ctxAttribs30[] = {EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE};
        EGLContext ctx = eglCreateContext(dpy, cfg, EGL_NO_CONTEXT, ctxAttribs31);
        if (ctx == EGL_NO_CONTEXT) {
            ctx = eglCreateContext(dpy, cfg, EGL_NO_CONTEXT, ctxAttribs30);
        }
        const EGLint pbufAttribs[] = {EGL_WIDTH, 16, EGL_HEIGHT, 16, EGL_NONE};
        EGLSurface pbuf = eglCreatePbufferSurface(dpy, cfg, pbufAttribs);
        if (ctx == EGL_NO_CONTEXT || pbuf == EGL_NO_SURFACE || !eglMakeCurrent(dpy, pbuf, pbuf, ctx)) {
            eglTerminate(dpy);
            readyPromise.set_value("");
            return;
        }

        const char *glRenderer = reinterpret_cast<const char *>(glGetString(GL_RENDERER));
        const char *glVendor = reinterpret_cast<const char *>(glGetString(GL_VENDOR));
        const char *glVer = reinterpret_cast<const char *>(glGetString(GL_VERSION));
        if (IsSoftwareRendererString(glRenderer, glVendor)) {
            OH_LOG_ERROR(LOG_APP, "Hardware GPU unavailable (renderer=%{public}s); refusing CPU fallback!",
                         glRenderer ? glRenderer : "null");
            hwGpuActive_.store(false);
            aiSegAvailable_.store(false);
            hairSegAvailable_.store(false);
            eglMakeCurrent(dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
            eglDestroySurface(dpy, pbuf);
            eglDestroyContext(dpy, ctx);
            eglTerminate(dpy);
            readyPromise.set_value("");
            return;
        }
        {
            std::lock_guard<std::mutex> lock(stateMtx_);
            gpuRenderer_ = glRenderer ? glRenderer : "Hardware GPU";
        }
        OH_LOG_INFO(LOG_APP, "Verified Hardware GPU: %{public}s | %{public}s",
                    glRenderer ? glRenderer : "", glVer ? glVer : "");

        EGLSurface encSurf = EGL_NO_SURFACE;
        if (encoderWin_) {
            OH_NativeWindow_NativeWindowHandleOpt(encoderWin_, SET_BUFFER_GEOMETRY, outW_, outH_);
            encSurf = eglCreateWindowSurface(dpy, cfg, reinterpret_cast<EGLNativeWindowType>(encoderWin_), nullptr);
            if (encSurf != EGL_NO_SURFACE && eglMakeCurrent(dpy, encSurf, encSurf, ctx)) {
                eglSwapInterval(dpy, 0);
            }
        }

        OHNativeWindow *previewWin = nullptr;
        EGLSurface prevSurf = EGL_NO_SURFACE;
        if (previewSurfaceId_ != 0) {
            if (OH_NativeWindow_CreateNativeWindowFromSurfaceId(previewSurfaceId_, &previewWin) == 0 && previewWin) {
                prevSurf = eglCreateWindowSurface(dpy, cfg, reinterpret_cast<EGLNativeWindowType>(previewWin), nullptr);
                if (prevSurf != EGL_NO_SURFACE && eglMakeCurrent(dpy, prevSurf, prevSurf, ctx)) {
                    eglSwapInterval(dpy, 0);
                }
            }
        }

        EGLSurface primarySurf = (encSurf != EGL_NO_SURFACE) ? encSurf : pbuf;
        eglMakeCurrent(dpy, primarySurf, primarySurf, ctx);

        if (!BuildPrograms()) {
            readyPromise.set_value("");
            return;
        }

        glGenVertexArrays(1, &vao_);
        glGenTextures(1, &camTex_);
        glBindTexture(GL_TEXTURE_EXTERNAL_OES, camTex_);
        glTexParameteri(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);

        glGenTextures(1, &lutTex_);
        glGenTextures(1, &overlayTex_);
        glGenTextures(1, &stickerTex_);
        glGenTextures(1, &customBgTex_);
        glGenTextures(1, &fallbackMaskTex_);
        const uint8_t zeroPx[4] = {0, 0, 0, 0};
        const uint8_t whitePx[4] = {255, 255, 255, 255};
        std::vector<uint8_t> zVec(zeroPx, zeroPx + 4);
        std::vector<uint8_t> wVec(whitePx, whitePx + 4);
        UploadRgba2d(overlayTex_, 1, 1, zVec);
        UploadRgba2d(stickerTex_, 1, 1, zVec);
        UploadRgba2d(customBgTex_, 1, 1, zVec);
        UploadRgba2d(fallbackMaskTex_, 1, 1, wVec);

        // If AI model bytes were pre-loaded before Start(), initialize GLES 3.1 engine now
        {
            std::lock_guard<std::mutex> lock(assetMtx_);
            if (!pendingAiModel_.empty()) {
                aiModelDirty_.store(true);
            }
            if (!pendingHairModel_.empty()) {
                hairModelDirty_.store(true);
            }
            if (!pendingOverlayRgba_.empty() && pendingOverlayW_ > 1) {
                overlayDirty_.store(true);
            }
            if (!pendingStickerRgba_.empty() && pendingStickerW_ > 1) {
                stickerDirty_.store(true);
            }
            if (!pendingBgRgba_.empty() && pendingBgW_ > 1) {
                customBgDirty_.store(true);
            }
        }
        lutDirty_.store(true);

        int32_t softW = std::max(120, outW_ / 4);
        int32_t softH = std::max(120, outH_ / 4);
        int32_t deepW = std::max(64, outW_ / 8);
        int32_t deepH = std::max(64, outH_ / 8);
        InitColorFbo(256, 256, segInFbo_, segInTex_);
        InitColorFbo(GpuHairSegEngine::kInputSize, GpuHairSegEngine::kInputSize, hairInFbo_, hairInTex_);
        InitColorFbo(112, 112, faceCropFbo_, faceCropTex_);
        if (progSdfX_ && progSdfY_) {
            glGenTextures(1, &sdfTempTex_);
            glBindTexture(GL_TEXTURE_2D, sdfTempTex_);
            glTexStorage2D(GL_TEXTURE_2D, 1, GL_RGBA16F, 128, 128);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);

            glGenTextures(2, sdfOutTex_);
            for (int i = 0; i < 2; ++i) {
                glBindTexture(GL_TEXTURE_2D, sdfOutTex_[i]);
                glTexStorage2D(GL_TEXTURE_2D, 1, GL_RGBA8, 128, 128);
                glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
                glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
                glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
                glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
            }
            glBindTexture(GL_TEXTURE_2D, 0);
        }
        InitColorFbo(softW, softH, softBlurFbo_, softBlurTex_);
        InitColorFbo(deepW, deepH, deepBlurFbo_, deepBlurTex_);
        InitColorFbo(outW_, outH_, compFbo_, compTex_);

        UploadPendingAssets();

        OH_NativeImage *camImg = OH_NativeImage_Create(camTex_, GL_TEXTURE_EXTERNAL_OES);
        if (!camImg) {
            hwGpuActive_.store(false);
            readyPromise.set_value("");
            return;
        }
        OHNativeWindow *camWin = OH_NativeImage_AcquireNativeWindow(camImg);
        uint64_t camSurfId = 0;
        if (camWin) {
            OH_NativeWindow_NativeWindowHandleOpt(camWin, SET_BUFFER_GEOMETRY, sensorW_, sensorH_);
            OH_NativeWindow_GetSurfaceId(camWin, &camSurfId);
        }
        OH_OnFrameAvailableListener camListener{this, &GpuCompositor::OnCameraFrameAvailable};
        OH_NativeImage_SetOnFrameAvailableListener(camImg, camListener);

        hwGpuActive_.store(camSurfId > 0);
        readyPromise.set_value(camSurfId > 0 ? std::to_string(camSurfId) : "");

        float texMat[16] = {1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1};
        uint64_t frameIdx = 0;
        int64_t lastFaceLandmarkJobMs = 0;
        bool prevNeedAi = false;
        bool prevNeedHair = false;
        int32_t prevHairRot = -1;
        bool prevHairFront = false;
        int sdfPing = 0;
        bool sdfHasFrame = false;
        int32_t prevSdfRot = -1;
        bool prevSdfFront = false;

        // Smoothed face tracking state (damped spring)
        float smFaceX = 0.5f, smFaceY = 0.42f, smFaceW = 0.24f, smFaceH = 0.30f;
        bool smHasFace = false;
        bool smHasEyes = false;
        bool smEyesInit = false;
        float smEyeLX = 0.0f, smEyeLY = 0.0f, smEyeRX = 0.0f, smEyeRY = 0.0f;
        float smEyeLW = 0.0f, smEyeLH = 0.0f, smEyeRW = 0.0f, smEyeRH = 0.0f;
        float autoZoom = 1.0f, autoPanX = 0.0f, autoPanY = 0.0f;

        while (running_.load()) {
            {
                std::unique_lock<std::mutex> lock(waitMtx_);
                cv_.wait_for(lock, std::chrono::milliseconds(40), [&]() {
                    return !running_.load() || pendingCount_.load() > 0;
                });
            }
            if (!running_.load()) break;

            eglMakeCurrent(dpy, primarySurf, primarySurf, ctx);

            int avail = pendingCount_.exchange(0);
            if (avail <= 0) {
                continue;
            }
            int toDrain = std::min(avail, 8);
            bool gotFrame = false;
            for (int d = 0; d < toDrain; ++d) {
                if (OH_NativeImage_UpdateSurfaceImage(camImg) == 0) {
                    OH_NativeImage_GetTransformMatrixV2(camImg, texMat);
                    gotFrame = true;
                } else {
                    break;
                }
            }
            if (!gotFrame) {
                continue;
            }
            ++frameIdx;

            UploadPendingAssets();

            GpuStudioParams p;
            int32_t sensorRot = 90;
            bool isFront = false;
            {
                std::lock_guard<std::mutex> lock(stateMtx_);
                p = params_;
                sensorRot = sensorRotDeg_;
                isFront = isFront_;
            }

            // Smooth hardware ISP face box (holds for 650ms across brief blinks/occlusion)
            {
                FaceBoxInput fi;
                {
                    std::lock_guard<std::mutex> flock(faceMtx_);
                    fi = faceInput_;
                }
                auto nowMs = std::chrono::duration_cast<std::chrono::milliseconds>(
                                 std::chrono::steady_clock::now().time_since_epoch())
                                 .count();
                bool fresh = fi.hasFace && (nowMs - fi.updatedMs < 650);
                if (fresh) {
                    if (!smHasFace) {
                        smFaceX = fi.cx; smFaceY = fi.cy; smFaceW = fi.rw; smFaceH = fi.rh;
                    } else {
                        smFaceX += (fi.cx - smFaceX) * 0.22f;
                        smFaceY += (fi.cy - smFaceY) * 0.22f;
                        smFaceW += (fi.rw - smFaceW) * 0.18f;
                        smFaceH += (fi.rh - smFaceH) * 0.18f;
                    }
                    smHasFace = true;
                } else {
                    smHasFace = false;
                }

                if (fresh && fi.hasEyes) {
                    if (!smEyesInit) {
                        smEyeLX = fi.eyeLX;
                        smEyeLY = fi.eyeLY;
                        smEyeRX = fi.eyeRX;
                        smEyeRY = fi.eyeRY;
                        smEyeLW = fi.eyeLW;
                        smEyeLH = fi.eyeLH;
                        smEyeRW = fi.eyeRW;
                        smEyeRH = fi.eyeRH;
                        smEyesInit = true;
                    } else {
                        smEyeLX += (fi.eyeLX - smEyeLX) * 0.35f;
                        smEyeLY += (fi.eyeLY - smEyeLY) * 0.35f;
                        smEyeRX += (fi.eyeRX - smEyeRX) * 0.35f;
                        smEyeRY += (fi.eyeRY - smEyeRY) * 0.35f;
                        smEyeLW += (fi.eyeLW - smEyeLW) * 0.30f;
                        smEyeLH += (fi.eyeLH - smEyeLH) * 0.30f;
                        smEyeRW += (fi.eyeRW - smEyeRW) * 0.30f;
                        smEyeRH += (fi.eyeRH - smEyeRH) * 0.30f;
                    }
                    smHasEyes = true;
                } else {
                    smHasEyes = false;
                    smEyesInit = false;
                }
            }

            // Open-source 106-point landmark feed. A 112x112 face crop is rendered from the
            // full-resolution camera texture, read back at 15Hz and inferred on a worker thread.
            FaceLandmarkAnchors frameLandmarks;
            bool frameLandmarksValid = false;
            bool faceLandmarksWanted = faceLandmarker_.IsReady() && progFaceCrop_ != 0 &&
                                       faceCropFbo_ != 0 && faceCropTex_ != 0 &&
                                       smHasFace && smHasEyes &&
                                       (p.beautySlim > 0.01f || p.beautyEye > 0.01f);
            float eyeMidY = (smEyeLY + smEyeRY) * 0.5f;
            bool landmarkOrientationKnown = smHasFace && smHasEyes &&
                                            std::fabs(eyeMidY - smFaceY) > 0.015f;
            bool landmarkCamYDown = eyeMidY < smFaceY;
            if (!landmarkOrientationKnown) {
                faceLandmarksWanted = false;
            }

            auto landmarkNowMs = std::chrono::duration_cast<std::chrono::milliseconds>(
                                     std::chrono::steady_clock::now().time_since_epoch())
                                     .count();
            if (faceLandmarksWanted && landmarkNowMs - lastFaceLandmarkJobMs >= 100) {
                lastFaceLandmarkJobMs = landmarkNowMs;
                glBindFramebuffer(GL_FRAMEBUFFER, faceCropFbo_);
                glViewport(0, 0, 112, 112);
                glUseProgram(progFaceCrop_);
                glUniform1i(uFaceCropFbo_, 1);
                glActiveTexture(GL_TEXTURE0);
                glBindTexture(GL_TEXTURE_EXTERNAL_OES, camTex_);
                glUniformMatrix4fv(uFaceCropMat_, 1, GL_FALSE, texMat);
                glUniform1i(uFaceCropRot_, sensorRot);
                glUniform1i(uFaceCropFront_, isFront ? 1 : 0);
                glUniform4f(uFaceCropBox_, smFaceX, smFaceY, smFaceW, smFaceH);
                glUniform1i(uFaceCropYDown_, landmarkCamYDown ? 1 : 0);
                glBindVertexArray(vao_);
                glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);

                std::vector<uint8_t> crop(static_cast<size_t>(112) * 112 * 4);
                glPixelStorei(GL_PACK_ALIGNMENT, 1);
                glReadPixels(0, 0, 112, 112, GL_RGBA, GL_UNSIGNED_BYTE, crop.data());
                glPixelStorei(GL_PACK_ALIGNMENT, 4);
                glBindFramebuffer(GL_FRAMEBUFFER, 0);
                // glReadPixels rows are bottom-up; ncnn expects a top-left-origin RGBA crop.
                for (int y = 0; y < 56; ++y) {
                    uint8_t *top = crop.data() + static_cast<size_t>(y) * 112 * 4;
                    uint8_t *bottom = crop.data() + static_cast<size_t>(111 - y) * 112 * 4;
                    for (int i = 0; i < 112 * 4; ++i) {
                        std::swap(top[i], bottom[i]);
                    }
                }
                {
                    std::lock_guard<std::mutex> lock(faceLandmarkJobMtx_);
                    faceLandmarkJob_.rgba = std::move(crop);
                    faceLandmarkJob_.width = 112;
                    faceLandmarkJob_.height = 112;
                    faceLandmarkJob_.camYDown = landmarkCamYDown;
                    float invFaceW = 1.0f / std::max(0.02f, smFaceW);
                    float invFaceH = 1.0f / std::max(0.02f, smFaceH);
                    faceLandmarkJob_.expectedEyeLX = (smEyeLX - smFaceX) * invFaceW;
                    faceLandmarkJob_.expectedEyeLY = (smEyeLY - smFaceY) * invFaceH;
                    faceLandmarkJob_.expectedEyeRX = (smEyeRX - smFaceX) * invFaceW;
                    faceLandmarkJob_.expectedEyeRY = (smEyeRY - smFaceY) * invFaceH;
                    faceLandmarkJobPending_ = true;
                }
                faceLandmarkJobCv_.notify_one();
            }

            if (faceLandmarksWanted) {
                std::lock_guard<std::mutex> lock(faceLandmarkResultMtx_);
                auto nowMs = std::chrono::duration_cast<std::chrono::milliseconds>(
                                 std::chrono::steady_clock::now().time_since_epoch())
                                 .count();
                if (faceLandmarkAnchors_.valid && nowMs - faceLandmarkAnchorsMs_ < 600) {
                    frameLandmarks = faceLandmarkAnchors_;
                    frameLandmarksValid = true;
                }
            } else {
                std::lock_guard<std::mutex> lock(faceLandmarkResultMtx_);
                faceLandmarkAnchors_.valid = false;
            }

            // Effect 1: Smooth Camo-style Face Follow (Auto-Framing)
            float effZoom = p.zoom;
            float effPanX = p.panX;
            float effPanY = p.panY;
            if (p.effectId == 1 && smHasFace) {
                float targetZoom = std::clamp(0.36f / std::max(0.14f, smFaceW), 1.18f, 1.85f);
                // Remember computeFramedCamUv: (p*scale)/zoom - pan*0.35 + 0.5 -> to center face at (0.5, 0.42):
                float targetPanX = std::clamp(-(smFaceX - 0.5f) / 0.35f, -0.85f, 0.85f);
                float targetPanY = std::clamp(-(smFaceY - 0.42f) / 0.35f, -0.85f, 0.85f);
                autoZoom += (targetZoom - autoZoom) * 0.08f;
                autoPanX += (targetPanX - autoPanX) * 0.10f;
                autoPanY += (targetPanY - autoPanY) * 0.10f;
                effZoom = std::max(effZoom, autoZoom);
                effPanX = std::clamp(effPanX + autoPanX, -1.0f, 1.0f);
                effPanY = std::clamp(effPanY + autoPanY, -1.0f, 1.0f);
            } else {
                autoZoom += (1.0f - autoZoom) * 0.12f;
                autoPanX *= 0.88f;
                autoPanY *= 0.88f;
            }

            bool isFullBleed = (p.camX <= 0.001f && p.camY <= 0.001f &&
                                p.camW >= 0.999f && p.camH >= 0.999f &&
                                p.cornerRadiusPx < 0.5f && p.borderWidthPx < 0.5f);
            bool needAiMask = segEngine_.IsReady() &&
                              (p.bgMode > 0 || p.spotlight > 0.01f || p.effectId == 4 ||
                               p.retouch > 0.02f || p.beautyWhiten > 0.02f);
            if (needAiMask && !prevNeedAi) {
                segEngine_.ResetTemporalState();
            }
            prevNeedAi = needAiMask;

            // PASS 0: Zero-Copy Pure-GPU GLES 3.1 Neural Portrait Segmentation (30Hz cadence keeps 60fps locked!)
            bool segUpdated = false;
            if (needAiMask && (!segEngine_.HasValidMask() || (frameIdx % 2 == 1))) {
                glBindFramebuffer(GL_FRAMEBUFFER, segInFbo_);
                glViewport(0, 0, 256, 256);
                glUseProgram(progSegIn_);
                glUniform1i(uSegInFbo_, 1);
                glActiveTexture(GL_TEXTURE0);
                glBindTexture(GL_TEXTURE_EXTERNAL_OES, camTex_);
                glUniformMatrix4fv(uSegInMat_, 1, GL_FALSE, texMat);
                glUniform1i(uSegInRot_, sensorRot);
                glUniform1i(uSegInFront_, isFront ? 1 : 0);
                glBindVertexArray(vao_);
                glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
                glBindFramebuffer(GL_FRAMEBUFFER, 0);

                segEngine_.RunOnTexture(segInTex_);
                segUpdated = true;
            }

            // PASS 0B: Pure-GPU Compute 128x128 Sub-Pixel Smooth Euclidean SDF (< 0.02ms, 0 FBO switches!)
            // Runs ONLY when the AI mask actually updated — zero redundant work on even frames or slider drags!
            bool validMaskNow = needAiMask && segEngine_.HasValidMask();
            bool needOutlineSdf = validMaskNow && p.bgMode > 0 && p.bgOutline > 0.01f && progSdfX_ && progSdfY_;
            if (!needOutlineSdf) {
                sdfHasFrame = false;
            } else {
                bool sensorChanged = (sensorRot != prevSdfRot || isFront != prevSdfFront);
                if (sensorChanged) {
                    sdfHasFrame = false;
                    prevSdfRot = sensorRot;
                    prevSdfFront = isFront;
                }
                if (segUpdated || !sdfHasFrame) {
                    bool sensorSwapped = (sensorRot == 90 || sensorRot == 270);
                    float uW = static_cast<float>(sensorSwapped ? sensorH_ : sensorW_);
                    float uH = static_cast<float>(sensorSwapped ? sensorW_ : sensorH_);
                    float minDim = std::max(1.0f, std::min(uW, uH));
                    float scaleX = uW / (minDim * 128.0f);
                    float scaleY = uH / (minDim * 128.0f);
                    constexpr float kMaxSdfDist = 0.060f;

                    // Compute Pass 1: 3x3 Bilinear Pre-Smooth + Sub-Pixel Contour Seed + L1 Shared-Memory X Sweep
                    glUseProgram(progSdfX_);
                    glActiveTexture(GL_TEXTURE0);
                    glBindTexture(GL_TEXTURE_2D, segEngine_.CurrentMaskTexture());
                    glBindImageTexture(0, sdfTempTex_, 0, GL_FALSE, 0, GL_WRITE_ONLY, GL_RGBA16F);
                    glUniform2f(uSdfXScale_, scaleX, scaleY);
                    glDispatchCompute(1, 128, 1);
                    glMemoryBarrier(GL_SHADER_IMAGE_ACCESS_BARRIER_BIT);

                    // Compute Pass 2: L1 Shared-Memory Y Euclidean Sweep + Adaptive Temporal EMA
                    int nextSdf = 1 - sdfPing;
                    glUseProgram(progSdfY_);
                    glBindImageTexture(0, sdfTempTex_, 0, GL_FALSE, 0, GL_READ_ONLY, GL_RGBA16F);
                    glBindImageTexture(1, sdfOutTex_[sdfPing], 0, GL_FALSE, 0, GL_READ_ONLY, GL_RGBA8);
                    glBindImageTexture(2, sdfOutTex_[nextSdf], 0, GL_FALSE, 0, GL_WRITE_ONLY, GL_RGBA8);
                    glUniform2f(uSdfYScale_, scaleX, scaleY);
                    glUniform1f(uSdfYMaxDist_, kMaxSdfDist);
                    glUniform1i(uSdfYFirst_, sdfHasFrame ? 0 : 1);
                    glDispatchCompute(128, 1, 1);
                    glMemoryBarrier(GL_TEXTURE_FETCH_BARRIER_BIT | GL_SHADER_IMAGE_ACCESS_BARRIER_BIT);

                    sdfPing = nextSdf;
                    sdfHasFrame = true;
                }
            }

            // PASS 0C: Zero-Copy Pure-GPU GLES 3.1 Neural Hair Segmentation (320x320 FP16, staggered opposite SelfieSeg -> 30+ FPS!)
            bool needHairMask = hairSegEngine_.IsReady() && p.hairColorId > 0 && p.hairIntensity > 0.01f;
            if (needHairMask && (!prevNeedHair || sensorRot != prevHairRot || isFront != prevHairFront)) {
                hairSegEngine_.ResetTemporalState();
                prevHairRot = sensorRot;
                prevHairFront = isFront;
            }
            prevNeedHair = needHairMask;

            if (needHairMask && (!hairSegEngine_.HasValidMask() || (frameIdx % 2 == 0))) {
                glBindFramebuffer(GL_FRAMEBUFFER, hairInFbo_);
                glViewport(0, 0, GpuHairSegEngine::kInputSize, GpuHairSegEngine::kInputSize);
                glUseProgram(progSegIn_);
                glUniform1i(uSegInFbo_, 1);
                glActiveTexture(GL_TEXTURE0);
                glBindTexture(GL_TEXTURE_EXTERNAL_OES, camTex_);
                glUniformMatrix4fv(uSegInMat_, 1, GL_FALSE, texMat);
                glUniform1i(uSegInRot_, sensorRot);
                glUniform1i(uSegInFront_, isFront ? 1 : 0);
                glBindVertexArray(vao_);
                glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
                glBindFramebuffer(GL_FRAMEBUFFER, 0);

                hairSegEngine_.RunOnTexture(hairInTex_);
            }
            bool validHairMask = needHairMask && hairSegEngine_.HasValidMask();

            bool needSoftBlur = (p.retouch > 0.02f || p.sharpness > 0.02f || p.bgMode > 0 || p.effectId == 6 ||
                                 (!isFullBleed && p.canvasBgStyle == 0));
            bool needDeepBlur = (p.bgMode == 1 || p.bgMode == 2 || (!isFullBleed && p.canvasBgStyle == 0));

            // PASS 1: Fast Quarter-Res & Eighth-Res Blur FBOs
            if (needSoftBlur) {
                glBindFramebuffer(GL_FRAMEBUFFER, softBlurFbo_);
                glViewport(0, 0, softW, softH);
                glUseProgram(progBlurOes_);
                glUniform1i(uBlurOesFbo_, 1);
                glActiveTexture(GL_TEXTURE0);
                glBindTexture(GL_TEXTURE_EXTERNAL_OES, camTex_);
                glUniformMatrix4fv(uBlurOesMat_, 1, GL_FALSE, texMat);
                glUniform1i(uBlurOesRot_, sensorRot);
                glUniform1i(uBlurOesFront_, isFront ? 1 : 0);
                glUniform2f(uBlurOesStep_, 1.5f / softW, 1.5f / softH);
                glBindVertexArray(vao_);
                glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);

                if (needDeepBlur) {
                    glBindFramebuffer(GL_FRAMEBUFFER, deepBlurFbo_);
                    glViewport(0, 0, deepW, deepH);
                    glUseProgram(progBlur2d_);
                    glUniform1i(uBlur2dFbo_, 1);
                    glActiveTexture(GL_TEXTURE0);
                    glBindTexture(GL_TEXTURE_2D, softBlurTex_);
                    glUniform2f(uBlur2dStep_, 2.4f / deepW, 2.4f / deepH);
                    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
                }
            }

            // PASS 2: Single Studio Composite FBO
            glBindFramebuffer(GL_FRAMEBUFFER, compFbo_);
            glViewport(0, 0, outW_, outH_);
            glUseProgram(progComp_);
            glUniform1i(uCompFbo_, 1);

            glActiveTexture(GL_TEXTURE0);
            glBindTexture(GL_TEXTURE_EXTERNAL_OES, camTex_);

            glActiveTexture(GL_TEXTURE1);
            glBindTexture(GL_TEXTURE_2D, softBlurTex_);

            glActiveTexture(GL_TEXTURE2);
            glBindTexture(GL_TEXTURE_2D, deepBlurTex_);

            glActiveTexture(GL_TEXTURE3);
            glBindTexture(GL_TEXTURE_3D, lutTex_);

            glActiveTexture(GL_TEXTURE4);
            glBindTexture(GL_TEXTURE_2D, overlayTex_);

            bool validMask = needAiMask && segEngine_.HasValidMask();
            glActiveTexture(GL_TEXTURE5);
            glBindTexture(GL_TEXTURE_2D, validMask ? segEngine_.CurrentMaskTexture() : fallbackMaskTex_);

            glActiveTexture(GL_TEXTURE6);
            glBindTexture(GL_TEXTURE_2D, stickerTex_);

            glActiveTexture(GL_TEXTURE7);
            glBindTexture(GL_TEXTURE_2D, customBgTex_);

            glActiveTexture(GL_TEXTURE8);
            glBindTexture(GL_TEXTURE_2D, (needOutlineSdf && sdfHasFrame) ? sdfOutTex_[sdfPing] : fallbackMaskTex_);

            glActiveTexture(GL_TEXTURE9);
            glBindTexture(GL_TEXTURE_2D, validHairMask ? hairSegEngine_.CurrentMaskTexture() : fallbackMaskTex_);

            glUniformMatrix4fv(uCompTexMat_, 1, GL_FALSE, texMat);
            glUniform1i(uCompSensorRot_, sensorRot);
            glUniform1i(uCompIsFront_, isFront ? 1 : 0);
            glUniform2f(uCompSensorRes_, static_cast<float>(sensorW_), static_cast<float>(sensorH_));
            glUniform2f(uCompOutRes_, static_cast<float>(outW_), static_cast<float>(outH_));
            glUniform1i(uCompHasAiMask_, validMask ? 1 : 0);
            glUniform1i(uCompHasHairMask_, validHairMask ? 1 : 0);
            glUniform1f(uCompHairIntensity_, p.hairIntensity);
            glUniform3f(uCompHairColor_, p.hairR, p.hairG, p.hairB);
            glUniform1f(uCompHairBleach_, p.hairBleach);
            glUniform1i(uCompHasFace_, smHasFace ? 1 : 0);
            glUniform4f(uCompFaceBox_, smFaceX, smFaceY, smFaceW, smFaceH);
            glUniform1i(uCompHasEyeBoxes_, (smHasFace && smHasEyes) ? 1 : 0);
            glUniform2f(uCompEyeL_, smEyeLX, smEyeLY);
            glUniform2f(uCompEyeR_, smEyeRX, smEyeRY);
            glUniform2f(uCompEyeLSize_, smEyeLW, smEyeLH);
            glUniform2f(uCompEyeRSize_, smEyeRW, smEyeRH);
            glUniform1i(uCompHasLandmarks_, frameLandmarksValid ? 1 : 0);
            glUniform2f(uCompLmEyeL_, frameLandmarks.eyeLX, frameLandmarks.eyeLY);
            glUniform2f(uCompLmEyeR_, frameLandmarks.eyeRX, frameLandmarks.eyeRY);
            glUniform2f(uCompLmCheekL_, frameLandmarks.cheekLX, frameLandmarks.cheekLY);
            glUniform2f(uCompLmCheekR_, frameLandmarks.cheekRX, frameLandmarks.cheekRY);
            glUniform2f(uCompLmChin_, frameLandmarks.chinX, frameLandmarks.chinY);
            glUniform1i(uCompHasSticker_, hasSticker_.load() ? 1 : 0);
            glUniform1i(uCompHasCustomBg_, hasCustomBg_.load() ? 1 : 0);

            glUniform1i(uCompMirror_, p.mirror ? 1 : 0);
            glUniform1i(uCompRotateStep_, ((p.rotateStep % 4) + 4) % 4);
            glUniform1f(uCompZoom_, effZoom);
            glUniform2f(uCompPan_, effPanX, effPanY);

            glUniform1i(uCompBgMode_, p.bgMode);
            glUniform1f(uCompBgOutline_, p.bgOutline);
            glUniform3f(uCompOutlineCol_, p.outlineR, p.outlineG, p.outlineB);
            glUniform1f(uCompSpotlight_, p.spotlight);
            glUniform1f(uCompRetouch_, p.retouch);
            glUniform1f(uCompBeautyWhiten_, p.beautyWhiten);
            glUniform1f(uCompBeautySlim_, p.beautySlim);
            glUniform1f(uCompBeautyEye_, p.beautyEye);

            glUniform1f(uCompLutSize_, static_cast<float>(activeLutSize_));
            glUniform1f(uCompLutIntensity_, (p.lutPreset == 0) ? 0.0f : p.lutIntensity);
            glUniform1i(uCompEffectId_, p.effectId);
            glUniform1f(uCompExposureEv_, p.exposureEv);
            glUniform2f(uCompWb_, p.wbTemp, p.wbTint);
            glUniform1f(uCompBright_, p.brightness);
            glUniform1f(uCompHueRad_, p.hueDeg * 3.14159265f / 180.0f);
            glUniform1f(uCompSat_, p.saturation);
            glUniform1f(uCompVibrance_, p.vibrance);
            glUniform1f(uCompContrast_, p.contrast);
            glUniform1f(uCompGamma_, p.gamma);
            glUniform1f(uCompSharpness_, p.sharpness);

            glUniform4f(uCompCamRect_, p.camX, p.camY, p.camW, p.camH);
            glUniform1f(uCompCamOpacity_, p.camOpacity);
            glUniform1f(uCompCornerRadPx_, p.cornerRadiusPx);
            glUniform1f(uCompBorderPx_, p.borderWidthPx);
            glUniform3f(uCompBorderCol_, p.borderR, p.borderG, p.borderB);
            glUniform1i(uCompCanvasBgStyle_, p.canvasBgStyle);
            glUniform3f(uCompBgColA_, p.bgColorAR, p.bgColorAG, p.bgColorAB);
            glUniform3f(uCompBgColB_, p.bgColorBR, p.bgColorBG, p.bgColorBB);

            glBindVertexArray(vao_);
            glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);

            // PASS 3A: Feed Hardware H.264 Encoder FIRST so OBS receives frames with minimum glass-to-stream latency!
            if (encSurf != EGL_NO_SURFACE && eglMakeCurrent(dpy, encSurf, encSurf, ctx)) {
                glBindFramebuffer(GL_FRAMEBUFFER, 0);
                uint64_t nowNs = static_cast<uint64_t>(
                    std::chrono::duration_cast<std::chrono::nanoseconds>(
                        std::chrono::steady_clock::now().time_since_epoch()).count());
                OH_NativeWindow_NativeWindowHandleOpt(encoderWin_, SET_UI_TIMESTAMP, nowNs);
                BlitTexture(compTex_, 0, 0, outW_, outH_, 0);
                eglSwapBuffers(dpy, encSurf);
            }

            // PASS 3B: Present Phone Screen XComponent in parallel while AVCodec encodes
            if (previewEnabled_.load() && prevSurf != EGL_NO_SURFACE && eglMakeCurrent(dpy, prevSurf, prevSurf, ctx)) {
                EGLint pw = 0, ph = 0;
                eglQuerySurface(dpy, prevSurf, EGL_WIDTH, &pw);
                eglQuerySurface(dpy, prevSurf, EGL_HEIGHT, &ph);
                if (pw > 0 && ph > 0) {
                    glBindFramebuffer(GL_FRAMEBUFFER, 0);
                    glClearColor(0.0f, 0.0f, 0.0f, 1.0f);
                    glClear(GL_COLOR_BUFFER_BIT);
                    float outAspect = static_cast<float>(outW_) / static_cast<float>(outH_);
                    float winAspect = static_cast<float>(pw) / static_cast<float>(ph);
                    int32_t vx = 0, vy = 0, vw = pw, vh = ph;
                    if (winAspect > outAspect) {
                        vw = static_cast<int32_t>(std::round(ph * outAspect));
                        vx = (pw - vw) / 2;
                    } else {
                        vh = static_cast<int32_t>(std::round(pw / outAspect));
                        vy = (ph - vh) / 2;
                    }
                    BlitTexture(compTex_, vx, vy, vw, vh, 0);
                    eglSwapBuffers(dpy, prevSurf);
                }
            }
        }

        // Cleanup
        eglMakeCurrent(dpy, primarySurf, primarySurf, ctx);
        segEngine_.ReleaseGl();
        hairSegEngine_.ReleaseGl();
        OH_NativeImage_UnsetOnFrameAvailableListener(camImg);
        OH_NativeImage_Destroy(&camImg);
        if (segInFbo_) { glDeleteFramebuffers(1, &segInFbo_); segInFbo_ = 0; }
        if (hairInFbo_) { glDeleteFramebuffers(1, &hairInFbo_); hairInFbo_ = 0; }
        if (faceCropFbo_) { glDeleteFramebuffers(1, &faceCropFbo_); faceCropFbo_ = 0; }
        if (softBlurFbo_) { glDeleteFramebuffers(1, &softBlurFbo_); softBlurFbo_ = 0; }
        if (deepBlurFbo_) { glDeleteFramebuffers(1, &deepBlurFbo_); deepBlurFbo_ = 0; }
        if (compFbo_) { glDeleteFramebuffers(1, &compFbo_); compFbo_ = 0; }
        if (segInTex_) { glDeleteTextures(1, &segInTex_); segInTex_ = 0; }
        if (hairInTex_) { glDeleteTextures(1, &hairInTex_); hairInTex_ = 0; }
        if (faceCropTex_) { glDeleteTextures(1, &faceCropTex_); faceCropTex_ = 0; }
        if (sdfTempTex_) { glDeleteTextures(1, &sdfTempTex_); sdfTempTex_ = 0; }
        if (sdfOutTex_[0] || sdfOutTex_[1]) {
            glDeleteTextures(2, sdfOutTex_);
            sdfOutTex_[0] = sdfOutTex_[1] = 0;
        }
        if (softBlurTex_) { glDeleteTextures(1, &softBlurTex_); softBlurTex_ = 0; }
        if (deepBlurTex_) { glDeleteTextures(1, &deepBlurTex_); deepBlurTex_ = 0; }
        if (compTex_) { glDeleteTextures(1, &compTex_); compTex_ = 0; }
        if (fallbackMaskTex_) { glDeleteTextures(1, &fallbackMaskTex_); fallbackMaskTex_ = 0; }
        if (stickerTex_) { glDeleteTextures(1, &stickerTex_); stickerTex_ = 0; }
        if (customBgTex_) { glDeleteTextures(1, &customBgTex_); customBgTex_ = 0; }
        if (camTex_) { glDeleteTextures(1, &camTex_); camTex_ = 0; }
        if (lutTex_) { glDeleteTextures(1, &lutTex_); lutTex_ = 0; }
        if (overlayTex_) { glDeleteTextures(1, &overlayTex_); overlayTex_ = 0; }
        if (vao_) { glDeleteVertexArrays(1, &vao_); vao_ = 0; }
        if (progSegIn_) { glDeleteProgram(progSegIn_); progSegIn_ = 0; }
        if (progFaceCrop_) { glDeleteProgram(progFaceCrop_); progFaceCrop_ = 0; }
        if (progBlurOes_) { glDeleteProgram(progBlurOes_); progBlurOes_ = 0; }
        if (progBlur2d_) { glDeleteProgram(progBlur2d_); progBlur2d_ = 0; }
        if (progSdfX_) { glDeleteProgram(progSdfX_); progSdfX_ = 0; }
        if (progSdfY_) { glDeleteProgram(progSdfY_); progSdfY_ = 0; }
        if (progComp_) { glDeleteProgram(progComp_); progComp_ = 0; }
        if (progBlit_) { glDeleteProgram(progBlit_); progBlit_ = 0; }

        eglMakeCurrent(dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        if (encSurf != EGL_NO_SURFACE) eglDestroySurface(dpy, encSurf);
        if (prevSurf != EGL_NO_SURFACE) eglDestroySurface(dpy, prevSurf);
        if (previewWin) OH_NativeWindow_DestroyNativeWindow(previewWin);
        if (pbuf != EGL_NO_SURFACE) eglDestroySurface(dpy, pbuf);
        if (ctx != EGL_NO_CONTEXT) eglDestroyContext(dpy, ctx);
        eglTerminate(dpy);
    }

    GpuSelfieSegEngine segEngine_;
    GpuHairSegEngine hairSegEngine_;
    FaceLandmarkEngine faceLandmarker_;

    uint64_t previewSurfaceId_ = 0;
    std::atomic<bool> previewEnabled_{true};
    OHNativeWindow *encoderWin_ = nullptr;
    OH_NativeImage *drainSurface_ = nullptr;
    int32_t sensorW_ = 1920;
    int32_t sensorH_ = 1080;
    int32_t outW_ = 1080;
    int32_t outH_ = 1920;
    int32_t sensorRotDeg_ = 90;
    bool isFront_ = false;

    GLuint progSegIn_ = 0;
    GLuint progFaceCrop_ = 0;
    GLuint progBlurOes_ = 0;
    GLuint progBlur2d_ = 0;
    GLuint progSdfX_ = 0;
    GLuint progSdfY_ = 0;
    GLuint progComp_ = 0;
    GLuint progBlit_ = 0;
    GLuint vao_ = 0;
    GLuint camTex_ = 0;
    GLuint lutTex_ = 0;
    GLuint overlayTex_ = 0;
    GLuint stickerTex_ = 0;
    GLuint customBgTex_ = 0;
    GLuint fallbackMaskTex_ = 0;

    GLuint segInFbo_ = 0, segInTex_ = 0;
    GLuint hairInFbo_ = 0, hairInTex_ = 0;
    GLuint faceCropFbo_ = 0, faceCropTex_ = 0;
    GLuint sdfTempTex_ = 0;
    GLuint sdfOutTex_[2] = {0, 0};
    GLuint softBlurFbo_ = 0, softBlurTex_ = 0;
    GLuint deepBlurFbo_ = 0, deepBlurTex_ = 0;
    GLuint compFbo_ = 0, compTex_ = 0;
    int activeLutSize_ = 33;

    // Cached GL uniform locations (populated once in BuildPrograms -> zero per-frame string lookups)
    GLint uSegInFbo_ = -1, uSegInCam_ = -1, uSegInMat_ = -1, uSegInRot_ = -1, uSegInFront_ = -1;
    GLint uFaceCropFbo_ = -1, uFaceCropCam_ = -1, uFaceCropMat_ = -1, uFaceCropRot_ = -1, uFaceCropFront_ = -1;
    GLint uFaceCropBox_ = -1, uFaceCropYDown_ = -1;
    GLint uBlurOesFbo_ = -1, uBlurOesCam_ = -1, uBlurOesMat_ = -1, uBlurOesRot_ = -1, uBlurOesFront_ = -1, uBlurOesStep_ = -1;
    GLint uBlur2dFbo_ = -1, uBlur2dSrc_ = -1, uBlur2dStep_ = -1;
    GLint uBlitFbo_ = -1, uBlitTex_ = -1;
    GLint uSdfXMaskTex_ = -1, uSdfXScale_ = -1;
    GLint uSdfYScale_ = -1, uSdfYMaxDist_ = -1, uSdfYFirst_ = -1;
    GLint uCompFbo_ = -1, uCompCam_ = -1, uCompSoftBlur_ = -1, uCompDeepBlur_ = -1, uCompLut_ = -1;
    GLint uCompOverlay_ = -1, uCompAiMask_ = -1, uCompSticker_ = -1, uCompCustomBg_ = -1, uCompSmoothMask_ = -1;
    GLint uCompHairMask_ = -1, uCompHasHairMask_ = -1, uCompHairIntensity_ = -1, uCompHairColor_ = -1, uCompHairBleach_ = -1;
    GLint uCompTexMat_ = -1, uCompSensorRot_ = -1, uCompIsFront_ = -1, uCompSensorRes_ = -1, uCompOutRes_ = -1;
    GLint uCompHasAiMask_ = -1, uCompHasFace_ = -1, uCompFaceBox_ = -1, uCompHasSticker_ = -1, uCompHasCustomBg_ = -1;
    GLint uCompHasEyeBoxes_ = -1, uCompEyeL_ = -1, uCompEyeR_ = -1, uCompEyeLSize_ = -1, uCompEyeRSize_ = -1;
    GLint uCompHasLandmarks_ = -1, uCompLmEyeL_ = -1, uCompLmEyeR_ = -1;
    GLint uCompLmCheekL_ = -1, uCompLmCheekR_ = -1, uCompLmChin_ = -1;
    GLint uCompMirror_ = -1, uCompRotateStep_ = -1, uCompZoom_ = -1, uCompPan_ = -1;
    GLint uCompBgMode_ = -1, uCompBgOutline_ = -1, uCompOutlineCol_ = -1, uCompSpotlight_ = -1;
    GLint uCompRetouch_ = -1, uCompBeautyWhiten_ = -1, uCompBeautySlim_ = -1, uCompBeautyEye_ = -1;
    GLint uCompLutSize_ = -1, uCompLutIntensity_ = -1, uCompEffectId_ = -1, uCompExposureEv_ = -1;
    GLint uCompWb_ = -1, uCompBright_ = -1, uCompHueRad_ = -1, uCompSat_ = -1, uCompVibrance_ = -1;
    GLint uCompContrast_ = -1, uCompGamma_ = -1, uCompSharpness_ = -1;
    GLint uCompCamRect_ = -1, uCompCamOpacity_ = -1, uCompCornerRadPx_ = -1, uCompBorderPx_ = -1;
    GLint uCompBorderCol_ = -1, uCompCanvasBgStyle_ = -1, uCompBgColA_ = -1, uCompBgColB_ = -1;

    std::atomic<bool> hwGpuActive_{false};
    std::atomic<bool> aiSegAvailable_{false};
    std::atomic<bool> hairSegAvailable_{false};
    std::atomic<bool> hasSticker_{false};
    std::atomic<bool> hasCustomBg_{false};
    std::string gpuRenderer_;

    std::atomic<bool> running_{false};
    std::atomic<int> pendingCount_{0};
    std::thread renderThread_;
    std::mutex waitMtx_;
    std::condition_variable cv_;

    std::mutex stateMtx_;
    GpuStudioParams params_;

    std::mutex faceMtx_;
    FaceBoxInput faceInput_;

    std::thread faceLandmarkWorker_;
    std::atomic<bool> faceLandmarkWorkerRunning_{false};
    std::mutex faceLandmarkJobMtx_;
    std::condition_variable faceLandmarkJobCv_;
    FaceLandmarkJob faceLandmarkJob_;
    bool faceLandmarkJobPending_ = false;
    std::mutex faceLandmarkResultMtx_;
    FaceLandmarkAnchors faceLandmarkAnchors_;
    int64_t faceLandmarkAnchorsMs_ = 0;

    std::mutex assetMtx_;
    std::vector<uint8_t> pendingAiModel_;
    std::atomic<bool> aiModelDirty_{false};
    std::vector<uint8_t> pendingHairModel_;
    std::atomic<bool> hairModelDirty_{false};
    std::vector<uint8_t> pendingLutRgba_;
    int pendingLutSize_ = 33;
    std::atomic<bool> lutDirty_{false};
    std::vector<uint8_t> pendingOverlayRgba_;
    int pendingOverlayW_ = 1;
    int pendingOverlayH_ = 1;
    std::atomic<bool> overlayDirty_{false};
    std::vector<uint8_t> pendingStickerRgba_;
    int pendingStickerW_ = 1;
    int pendingStickerH_ = 1;
    std::atomic<bool> stickerDirty_{false};
    std::vector<uint8_t> pendingBgRgba_;
    int pendingBgW_ = 1;
    int pendingBgH_ = 1;
    std::atomic<bool> customBgDirty_{false};
};

} // namespace prismcam

#endif // PRISM_CAM_GPU_COMPOSITOR_H
