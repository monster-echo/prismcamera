#ifndef PRISM_CAM_GPU_SELFIE_SEG_H
#define PRISM_CAM_GPU_SELFIE_SEG_H

#include <GLES3/gl31.h>
#include <hilog/log.h>

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <vector>

namespace prismcam {

struct PnnOpRecord {
    int32_t opType;   // 0=CONV2D, 1=DWCONV2D, 2=AVGPOOL, 3=ADD, 4=MUL_CH, 5=RESIZE_2X, 6=DECONV2X2_OUT, 7=ACT
    int32_t act;      // 0=NONE, 1=RELU, 2=HSWISH, 3=SIGMOID
    int32_t inA;
    int32_t inB;
    int32_t outSlot;
    int32_t inH;
    int32_t inW;
    int32_t inC4;
    int32_t outH;
    int32_t outW;
    int32_t outC4;
    int32_t kH;
    int32_t kW;
    int32_t stride;
    int32_t wOff;
    int32_t bOff;
};

/**
 * Pure OpenGL ES 3.1 Compute Shader Neural Portrait Segmentation Engine.
 * Runs Google MediaPipe Selfie Segmentation (256x256, 94 fused ops, 219 KB FP16 weights)
 * 100% inside hardware GPU VRAM with ZERO CPU readback and ZERO CPU fallback.
 */
class GpuSelfieSegEngine {
public:
    ~GpuSelfieSegEngine() {
        ReleaseGl();
    }

    bool ParseModelBuffer(const uint8_t *data, size_t len) {
        if (!data || len < 16 || std::memcmp(data, "PNN1", 4) != 0) {
            return false;
        }
        uint32_t nSlots = 0, nOps = 0, nWVec4 = 0;
        std::memcpy(&nSlots, data + 4, 4);
        std::memcpy(&nOps, data + 8, 4);
        std::memcpy(&nWVec4, data + 12, 4);
        if (nSlots == 0 || nSlots > 32 || nOps == 0 || nOps > 512 || nWVec4 == 0) {
            return false;
        }
        size_t need = 16 + static_cast<size_t>(nSlots) * 4 +
                      static_cast<size_t>(nOps) * sizeof(PnnOpRecord) +
                      static_cast<size_t>(nWVec4) * 8;
        if (len < need) {
            return false;
        }

        const uint8_t *p = data + 16;
        slotSizes_.resize(nSlots);
        std::memcpy(slotSizes_.data(), p, nSlots * 4);
        p += nSlots * 4;

        ops_.resize(nOps);
        std::memcpy(ops_.data(), p, nOps * sizeof(PnnOpRecord));
        p += nOps * sizeof(PnnOpRecord);

        // Each vec4 weight is 4 x fp16 = 8 bytes = uvec2
        weightData_.resize(static_cast<size_t>(nWVec4) * 2);
        std::memcpy(weightData_.data(), p, static_cast<size_t>(nWVec4) * 8);
        modelParsed_ = true;
        return true;
    }

    bool InitGl() {
        ReleaseGl();
        if (!modelParsed_) {
            return false;
        }

        GLint major = 0, minor = 0;
        glGetIntegerv(GL_MAJOR_VERSION, &major);
        glGetIntegerv(GL_MINOR_VERSION, &minor);
        if (major < 3 || (major == 3 && minor < 1)) {
            OH_LOG_WARN(LOG_APP, "GLES %{public}d.%{public}d < 3.1; disabling GPU AI segmentation", major, minor);
            return false;
        }

        if (!BuildComputePrograms()) {
            ReleaseGl();
            return false;
        }

        // Upload static FP16 weight SSBO once
        glGenBuffers(1, &weightSsbo_);
        glBindBuffer(GL_SHADER_STORAGE_BUFFER, weightSsbo_);
        glBufferData(GL_SHADER_STORAGE_BUFFER,
                     static_cast<GLsizeiptr>(weightData_.size() * sizeof(uint32_t)),
                     weightData_.data(),
                     GL_STATIC_DRAW);

        // Allocate 7 reusable activation SSBOs (total ~4.1 MB GPU VRAM)
        slotSsbos_.resize(slotSizes_.size(), 0);
        glGenBuffers(static_cast<GLsizei>(slotSsbos_.size()), slotSsbos_.data());
        for (size_t i = 0; i < slotSizes_.size(); ++i) {
            glBindBuffer(GL_SHADER_STORAGE_BUFFER, slotSsbos_[i]);
            glBufferData(GL_SHADER_STORAGE_BUFFER,
                         static_cast<GLsizeiptr>(slotSizes_[i]) * 16,
                         nullptr,
                         GL_DYNAMIC_COPY);
        }
        glBindBuffer(GL_SHADER_STORAGE_BUFFER, 0);

        // Ping-pong immutable RGBA8 256x256 textures for GLES 3.1 imageStore + temporal EMA smoothing
        glGenTextures(2, maskTex_);
        for (int i = 0; i < 2; ++i) {
            glBindTexture(GL_TEXTURE_2D, maskTex_[i]);
            glTexStorage2D(GL_TEXTURE_2D, 1, GL_RGBA8, 256, 256);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        }
        glBindTexture(GL_TEXTURE_2D, 0);

        maskPing_ = 0;
        hasMaskFrame_ = false;
        glReady_ = true;
        OH_LOG_INFO(LOG_APP, "GPU SelfieSeg GLES %{public}d.%{public}d initialized (%{public}zu ops, %{public}zu slots)",
                    major, minor, ops_.size(), slotSsbos_.size());
        return true;
    }

    void ReleaseGl() {
        glReady_ = false;
        hasMaskFrame_ = false;
        if (progInput_) { glDeleteProgram(progInput_); progInput_ = 0; }
        if (progConv_) { glDeleteProgram(progConv_); progConv_ = 0; }
        if (progDwConv_) { glDeleteProgram(progDwConv_); progDwConv_ = 0; }
        if (progAvgPool_) { glDeleteProgram(progAvgPool_); progAvgPool_ = 0; }
        if (progElem_) { glDeleteProgram(progElem_); progElem_ = 0; }
        if (progResize_) { glDeleteProgram(progResize_); progResize_ = 0; }
        if (progDeconvOut_) { glDeleteProgram(progDeconvOut_); progDeconvOut_ = 0; }
        if (weightSsbo_) { glDeleteBuffers(1, &weightSsbo_); weightSsbo_ = 0; }
        if (!slotSsbos_.empty()) {
            glDeleteBuffers(static_cast<GLsizei>(slotSsbos_.size()), slotSsbos_.data());
            slotSsbos_.clear();
        }
        if (maskTex_[0] || maskTex_[1]) {
            glDeleteTextures(2, maskTex_);
            maskTex_[0] = maskTex_[1] = 0;
        }
    }

    bool IsReady() const {
        return glReady_;
    }

    bool HasValidMask() const {
        return glReady_ && hasMaskFrame_;
    }

    void ResetTemporalState() {
        hasMaskFrame_ = false;
    }

    GLuint CurrentMaskTexture() const {
        return maskTex_[maskPing_];
    }

    // Run full neural portrait segmentation purely inside GPU VRAM from a 256x256 upright RGB texture
    bool RunOnTexture(GLuint inputRgbTex256) {
        if (!glReady_ || !inputRgbTex256) {
            return false;
        }

        // Step 0: Copy 256x256 GPU texture into Slot 0 SSBO ([0..1] RGB)
        glUseProgram(progInput_);
        glActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_2D, inputRgbTex256);
        glUniform1i(uInputTex_, 0);
        glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 0, slotSsbos_[0]);
        glDispatchCompute(16, 16, 1);
        glMemoryBarrier(GL_SHADER_STORAGE_BARRIER_BIT);

        glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 3, weightSsbo_);

        int nextPing = 1 - maskPing_;

        for (size_t i = 0; i < ops_.size(); ++i) {
            const PnnOpRecord &op = ops_[i];
            glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 0, slotSsbos_[op.inA]);
            if (op.inB >= 0) {
                glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 1, slotSsbos_[op.inB]);
            }
            glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 2, slotSsbos_[op.outSlot]);

            switch (op.opType) {
                case 0: { // CONV2D (1x1 or 3x3)
                    int padH = (op.kH > 1) ? ((op.outH - 1) * op.stride + op.kH - op.inH) / 2 : 0;
                    int padW = (op.kW > 1) ? ((op.outW - 1) * op.stride + op.kW - op.inW) / 2 : 0;
                    glUseProgram(progConv_);
                    glUniform4i(uConvIn_, op.inH, op.inW, op.inC4, op.stride);
                    glUniform4i(uConvOut_, op.outH, op.outW, op.outC4, op.act);
                    glUniform4i(uConvKernel_, op.kH, op.kW, padH, padW);
                    glUniform2i(uConvOff_, op.wOff, op.bOff);
                    glDispatchCompute((op.outW + 7) / 8, (op.outH + 7) / 8, op.outC4);
                    break;
                }
                case 1: { // DWCONV2D (3x3 or 5x5)
                    int padH = ((op.outH - 1) * op.stride + op.kH - op.inH) / 2;
                    int padW = ((op.outW - 1) * op.stride + op.kW - op.inW) / 2;
                    glUseProgram(progDwConv_);
                    glUniform4i(uDwIn_, op.inH, op.inW, op.inC4, op.stride);
                    glUniform4i(uDwOut_, op.outH, op.outW, op.outC4, op.act);
                    glUniform4i(uDwKernel_, op.kH, op.kW, padH, padW);
                    glUniform2i(uDwOff_, op.wOff, op.bOff);
                    glDispatchCompute((op.outW + 7) / 8, (op.outH + 7) / 8, op.outC4);
                    break;
                }
                case 2: { // GLOBAL AVGPOOL
                    glUseProgram(progAvgPool_);
                    glUniform3i(uPoolDims_, op.inH, op.inW, op.inC4);
                    glDispatchCompute(op.outC4, 1, 1);
                    break;
                }
                case 3: // ADD
                case 4: // MUL_CH
                case 7: { // Standalone ACT
                    int totalVec4 = op.outH * op.outW * op.outC4;
                    int mode = (op.opType == 3) ? 0 : (op.opType == 4 ? 1 : 2);
                    glUseProgram(progElem_);
                    glUniform4i(uElemCfg_, totalVec4, op.outC4, mode, op.act);
                    glDispatchCompute((totalVec4 + 63) / 64, 1, 1);
                    break;
                }
                case 5: { // RESIZE_BILINEAR 2X (half_pixel_centers verified!)
                    glUseProgram(progResize_);
                    glUniform4i(uResizeDims_, op.inH, op.inW, op.outH, op.outW);
                    glUniform1i(uResizeC4_, op.outC4);
                    glDispatchCompute((op.outW + 7) / 8, (op.outH + 7) / 8, op.outC4);
                    break;
                }
                case 6: { // DECONV 2x2 stride 2 + Sigmoid + Temporal EMA -> image2D maskTex_[nextPing]
                    glUseProgram(progDeconvOut_);
                    glUniform4i(uDeconvCfg_, op.inH, op.inW, op.inC4, op.act);
                    glUniform3i(uDeconvOff_, op.wOff, op.bOff, hasMaskFrame_ ? 0 : 1);
                    glBindImageTexture(0, maskTex_[maskPing_], 0, GL_FALSE, 0, GL_READ_ONLY, GL_RGBA8);
                    glBindImageTexture(1, maskTex_[nextPing], 0, GL_FALSE, 0, GL_WRITE_ONLY, GL_RGBA8);
                    glDispatchCompute(16, 16, 1);
                    break;
                }
                default:
                    break;
            }
            glMemoryBarrier(op.opType == 6
                                ? (GL_SHADER_IMAGE_ACCESS_BARRIER_BIT | GL_TEXTURE_FETCH_BARRIER_BIT)
                                : GL_SHADER_STORAGE_BARRIER_BIT);
        }

        maskPing_ = nextPing;
        hasMaskFrame_ = true;
        return true;
    }

private:
    static GLuint CompileCompute(const char *src) {
        GLuint cs = glCreateShader(GL_COMPUTE_SHADER);
        if (!cs) return 0;
        glShaderSource(cs, 1, &src, nullptr);
        glCompileShader(cs);
        GLint ok = 0;
        glGetShaderiv(cs, GL_COMPILE_STATUS, &ok);
        if (!ok) {
            char log[512] = {0};
            glGetShaderInfoLog(cs, sizeof(log) - 1, nullptr, log);
            OH_LOG_ERROR(LOG_APP, "ComputeShader compile err: %{public}s", log);
            glDeleteShader(cs);
            return 0;
        }
        GLuint p = glCreateProgram();
        glAttachShader(p, cs);
        glLinkProgram(p);
        glDeleteShader(cs);
        GLint linked = 0;
        glGetProgramiv(p, GL_LINK_STATUS, &linked);
        if (!linked) {
            char log[512] = {0};
            glGetProgramInfoLog(p, sizeof(log) - 1, nullptr, log);
            OH_LOG_ERROR(LOG_APP, "ComputeShader link err: %{public}s", log);
            glDeleteProgram(p);
            return 0;
        }
        return p;
    }

    bool BuildComputePrograms() {
        static const char *kCsInput = R"(#version 310 es
precision highp float;
precision mediump sampler2D;
layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;
uniform sampler2D uInTex;
layout(std430, binding = 0) writeonly buffer OutBuf { vec4 outData[]; };
void main() {
    ivec2 p = ivec2(gl_GlobalInvocationID.xy);
    if (p.x >= 256 || p.y >= 256) return;
    vec3 rgb = texelFetch(uInTex, p, 0).rgb;
    outData[p.y * 256 + p.x] = vec4(rgb, 0.0);
}
)";

        static const char *kCsConv = R"(#version 310 es
precision highp int;
precision mediump float;
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(std430, binding = 0) readonly buffer InA { vec4 inData[]; };
layout(std430, binding = 2) writeonly buffer OutBuf { vec4 outData[]; };
layout(std430, binding = 3) readonly buffer WeightBuf { uvec2 wData[]; };
uniform ivec4 uIn;     // inH, inW, inC4, stride
uniform ivec4 uOut;    // outH, outW, outC4, act
uniform ivec4 uKernel; // kH, kW, padH, padW
uniform ivec2 uOff;    // wOff, bOff

vec4 loadW(int idx) {
    uvec2 p = wData[idx];
    return vec4(unpackHalf2x16(p.x), unpackHalf2x16(p.y));
}

vec4 applyAct(vec4 v, int act) {
    if (act == 1) return max(v, vec4(0.0));
    if (act == 2) return v * clamp(v + 3.0, vec4(0.0), vec4(6.0)) * (1.0 / 6.0);
    if (act == 3) return 1.0 / (1.0 + exp(-v));
    return v;
}

void main() {
    int ox = int(gl_GlobalInvocationID.x);
    int oy = int(gl_GlobalInvocationID.y);
    int oc4 = int(gl_GlobalInvocationID.z);
    if (ox >= uOut.y || oy >= uOut.x || oc4 >= uOut.z) return;

    vec4 acc = loadW(uOff.y + oc4);
    int inH = uIn.x, inW = uIn.y, inC4 = uIn.z, st = uIn.w;
    int kH = uKernel.x, kW = uKernel.y, padH = uKernel.z, padW = uKernel.w;

    for (int ky = 0; ky < kH; ++ky) {
        int iy = oy * st + ky - padH;
        if (iy < 0 || iy >= inH) continue;
        for (int kx = 0; kx < kW; ++kx) {
            int ix = ox * st + kx - padW;
            if (ix < 0 || ix >= inW) continue;
            int inBase = (iy * inW + ix) * inC4;
            int wBase = uOff.x + (((oc4 * kH + ky) * kW + kx) * inC4) * 4;
            for (int ic4 = 0; ic4 < inC4; ++ic4) {
                vec4 x = inData[inBase + ic4];
                int wb = wBase + ic4 * 4;
                acc.x += dot(x, loadW(wb + 0));
                acc.y += dot(x, loadW(wb + 1));
                acc.z += dot(x, loadW(wb + 2));
                acc.w += dot(x, loadW(wb + 3));
            }
        }
    }
    outData[(oy * uOut.y + ox) * uOut.z + oc4] = applyAct(acc, uOut.w);
}
)";

        static const char *kCsDwConv = R"(#version 310 es
precision highp int;
precision mediump float;
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(std430, binding = 0) readonly buffer InA { vec4 inData[]; };
layout(std430, binding = 2) writeonly buffer OutBuf { vec4 outData[]; };
layout(std430, binding = 3) readonly buffer WeightBuf { uvec2 wData[]; };
uniform ivec4 uIn;     // inH, inW, inC4, stride
uniform ivec4 uOut;    // outH, outW, outC4, act
uniform ivec4 uKernel; // kH, kW, padH, padW
uniform ivec2 uOff;    // wOff, bOff

vec4 loadW(int idx) {
    uvec2 p = wData[idx];
    return vec4(unpackHalf2x16(p.x), unpackHalf2x16(p.y));
}

vec4 applyAct(vec4 v, int act) {
    if (act == 1) return max(v, vec4(0.0));
    if (act == 2) return v * clamp(v + 3.0, vec4(0.0), vec4(6.0)) * (1.0 / 6.0);
    if (act == 3) return 1.0 / (1.0 + exp(-v));
    return v;
}

void main() {
    int ox = int(gl_GlobalInvocationID.x);
    int oy = int(gl_GlobalInvocationID.y);
    int c4 = int(gl_GlobalInvocationID.z);
    if (ox >= uOut.y || oy >= uOut.x || c4 >= uOut.z) return;

    vec4 acc = loadW(uOff.y + c4);
    int inH = uIn.x, inW = uIn.y, inC4 = uIn.z, st = uIn.w;
    int kH = uKernel.x, kW = uKernel.y, padH = uKernel.z, padW = uKernel.w;
    int wCBase = uOff.x + c4 * kH * kW;

    for (int ky = 0; ky < kH; ++ky) {
        int iy = oy * st + ky - padH;
        if (iy < 0 || iy >= inH) continue;
        for (int kx = 0; kx < kW; ++kx) {
            int ix = ox * st + kx - padW;
            if (ix < 0 || ix >= inW) continue;
            vec4 x = inData[(iy * inW + ix) * inC4 + c4];
            vec4 w = loadW(wCBase + ky * kW + kx);
            acc += x * w;
        }
    }
    outData[(oy * uOut.y + ox) * uOut.z + c4] = applyAct(acc, uOut.w);
}
)";

        static const char *kCsAvgPool = R"(#version 310 es
precision highp float;
layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;
layout(std430, binding = 0) readonly buffer InA { vec4 inData[]; };
layout(std430, binding = 2) writeonly buffer OutBuf { vec4 outData[]; };
uniform ivec3 uDims; // inH, inW, inC4
shared vec4 sAcc[64];
void main() {
    int c4 = int(gl_WorkGroupID.x);
    int tid = int(gl_LocalInvocationID.x);
    int totalPix = uDims.x * uDims.y;
    vec4 sum = vec4(0.0);
    for (int i = tid; i < totalPix; i += 64) {
        sum += inData[i * uDims.z + c4];
    }
    sAcc[tid] = sum;
    barrier();
    for (int step = 32; step > 0; step >>= 1) {
        if (tid < step) {
            sAcc[tid] += sAcc[tid + step];
        }
        barrier();
    }
    if (tid == 0) {
        outData[c4] = sAcc[0] / float(max(1, totalPix));
    }
}
)";

        static const char *kCsElem = R"(#version 310 es
precision highp int;
precision mediump float;
layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;
layout(std430, binding = 0) readonly buffer InA { vec4 inA[]; };
layout(std430, binding = 1) readonly buffer InB { vec4 inB[]; };
layout(std430, binding = 2) writeonly buffer OutBuf { vec4 outData[]; };
uniform ivec4 uCfg; // totalVec4, outC4, mode (0=ADD, 1=MUL_CH, 2=ACT), act

vec4 applyAct(vec4 v, int act) {
    if (act == 1) return max(v, vec4(0.0));
    if (act == 2) return v * clamp(v + 3.0, vec4(0.0), vec4(6.0)) * (1.0 / 6.0);
    if (act == 3) return 1.0 / (1.0 + exp(-v));
    return v;
}

void main() {
    int i = int(gl_GlobalInvocationID.x);
    if (i >= uCfg.x) return;
    vec4 v = inA[i];
    if (uCfg.z == 0) {
        v = v + inB[i];
    } else if (uCfg.z == 1) {
        v = v * inB[i % uCfg.y];
    }
    outData[i] = applyAct(v, uCfg.w);
}
)";

        static const char *kCsResize = R"(#version 310 es
precision highp int;
precision mediump float;
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(std430, binding = 0) readonly buffer InA { vec4 inData[]; };
layout(std430, binding = 2) writeonly buffer OutBuf { vec4 outData[]; };
uniform ivec4 uDims; // inH, inW, outH, outW
uniform int uC4;
void main() {
    int ox = int(gl_GlobalInvocationID.x);
    int oy = int(gl_GlobalInvocationID.y);
    int c4 = int(gl_GlobalInvocationID.z);
    if (ox >= uDims.w || oy >= uDims.z || c4 >= uC4) return;

    float fy = max(0.0, (float(oy) + 0.5) * (float(uDims.x) / float(uDims.z)) - 0.5);
    float fx = max(0.0, (float(ox) + 0.5) * (float(uDims.y) / float(uDims.w)) - 0.5);
    int y0 = int(floor(fy));
    int x0 = int(floor(fx));
    int y1 = min(y0 + 1, uDims.x - 1);
    int x1 = min(x0 + 1, uDims.y - 1);
    float wy = fy - float(y0);
    float wx = fx - float(x0);

    vec4 p00 = inData[(y0 * uDims.y + x0) * uC4 + c4];
    vec4 p01 = inData[(y0 * uDims.y + x1) * uC4 + c4];
    vec4 p10 = inData[(y1 * uDims.y + x0) * uC4 + c4];
    vec4 p11 = inData[(y1 * uDims.y + x1) * uC4 + c4];

    vec4 top = mix(p00, p01, wx);
    vec4 bot = mix(p10, p11, wx);
    outData[(oy * uDims.w + ox) * uC4 + c4] = mix(top, bot, wy);
}
)";

        static const char *kCsDeconvOut = R"(#version 310 es
precision highp float;
layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;
layout(std430, binding = 0) readonly buffer InA { vec4 inData[]; };
layout(std430, binding = 3) readonly buffer WeightBuf { uvec2 wData[]; };
layout(rgba8, binding = 0) readonly uniform mediump image2D uPrevMask;
layout(rgba8, binding = 1) writeonly uniform mediump image2D uOutMask;
uniform ivec4 uCfg; // inH, inW, inC4, act
uniform ivec3 uOff; // wOff, bOff, firstFrame

vec4 loadW(int idx) {
    uvec2 p = wData[idx];
    return vec4(unpackHalf2x16(p.x), unpackHalf2x16(p.y));
}

void main() {
    int ox = int(gl_GlobalInvocationID.x);
    int oy = int(gl_GlobalInvocationID.y);
    if (ox >= 256 || oy >= 256) return;

    int iy = oy >> 1;
    int ix = ox >> 1;
    int ky = oy & 1;
    int kx = ox & 1;
    int inC4 = uCfg.z;

    float sum = loadW(uOff.y).x;
    int inBase = (iy * uCfg.y + ix) * inC4;
    int wBase = uOff.x + (ky * 2 + kx) * inC4;
    for (int ic4 = 0; ic4 < inC4; ++ic4) {
        sum += dot(inData[inBase + ic4], loadW(wBase + ic4));
    }
    float m = 1.0 / (1.0 + exp(-sum));
    float smoothed = m;
    if (uOff.z == 0) {
        float prev = imageLoad(uPrevMask, ivec2(ox, oy)).r;
        // Fast responsiveness on large movement, zero flicker on steady hair edges
        float diff = abs(m - prev);
        float alpha = mix(0.45, 0.85, smoothstep(0.08, 0.35, diff));
        smoothed = mix(prev, m, alpha);
    }
    imageStore(uOutMask, ivec2(ox, oy), vec4(smoothed, m, 0.0, 1.0));
}
)";

        progInput_ = CompileCompute(kCsInput);
        progConv_ = CompileCompute(kCsConv);
        progDwConv_ = CompileCompute(kCsDwConv);
        progAvgPool_ = CompileCompute(kCsAvgPool);
        progElem_ = CompileCompute(kCsElem);
        progResize_ = CompileCompute(kCsResize);
        progDeconvOut_ = CompileCompute(kCsDeconvOut);
        if (!progInput_ || !progConv_ || !progDwConv_ || !progAvgPool_ ||
            !progElem_ || !progResize_ || !progDeconvOut_) {
            return false;
        }

        uInputTex_ = glGetUniformLocation(progInput_, "uInTex");
        uConvIn_ = glGetUniformLocation(progConv_, "uIn");
        uConvOut_ = glGetUniformLocation(progConv_, "uOut");
        uConvKernel_ = glGetUniformLocation(progConv_, "uKernel");
        uConvOff_ = glGetUniformLocation(progConv_, "uOff");
        uDwIn_ = glGetUniformLocation(progDwConv_, "uIn");
        uDwOut_ = glGetUniformLocation(progDwConv_, "uOut");
        uDwKernel_ = glGetUniformLocation(progDwConv_, "uKernel");
        uDwOff_ = glGetUniformLocation(progDwConv_, "uOff");
        uPoolDims_ = glGetUniformLocation(progAvgPool_, "uDims");
        uElemCfg_ = glGetUniformLocation(progElem_, "uCfg");
        uResizeDims_ = glGetUniformLocation(progResize_, "uDims");
        uResizeC4_ = glGetUniformLocation(progResize_, "uC4");
        uDeconvCfg_ = glGetUniformLocation(progDeconvOut_, "uCfg");
        uDeconvOff_ = glGetUniformLocation(progDeconvOut_, "uOff");
        return true;
    }

    bool modelParsed_ = false;
    bool glReady_ = false;
    bool hasMaskFrame_ = false;
    int maskPing_ = 0;

    std::vector<uint32_t> slotSizes_;
    std::vector<PnnOpRecord> ops_;
    std::vector<uint32_t> weightData_;

    GLuint progInput_ = 0;
    GLuint progConv_ = 0;
    GLuint progDwConv_ = 0;
    GLuint progAvgPool_ = 0;
    GLuint progElem_ = 0;
    GLuint progResize_ = 0;
    GLuint progDeconvOut_ = 0;

    GLint uInputTex_ = -1;
    GLint uConvIn_ = -1, uConvOut_ = -1, uConvKernel_ = -1, uConvOff_ = -1;
    GLint uDwIn_ = -1, uDwOut_ = -1, uDwKernel_ = -1, uDwOff_ = -1;
    GLint uPoolDims_ = -1;
    GLint uElemCfg_ = -1;
    GLint uResizeDims_ = -1, uResizeC4_ = -1;
    GLint uDeconvCfg_ = -1, uDeconvOff_ = -1;

    GLuint weightSsbo_ = 0;
    std::vector<GLuint> slotSsbos_;
    GLuint maskTex_[2] = {0, 0};
};

} // namespace prismcam

#endif // PRISM_CAM_GPU_SELFIE_SEG_H
