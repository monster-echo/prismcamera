#ifndef PRISM_CAM_CUBE_LUT_H
#define PRISM_CAM_CUBE_LUT_H

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <sstream>
#include <string>
#include <vector>

namespace prismcam {

inline float Clamp01(float v) {
    return v < 0.0f ? 0.0f : (v > 1.0f ? 1.0f : v);
}

inline float SmoothCurve(float x, float contrast) {
    // Symmetric filmic S-curve centered at 0.5
    float t = Clamp01(x) - 0.5f;
    float y = 0.5f + t * contrast / (1.0f + std::fabs(t) * (contrast - 1.0f) * 1.45f);
    return Clamp01(y);
}

/**
 * Built-in 33x33x33 3D LUT generator matching Camo Studio's signature color profiles:
 * 0: None (Identity)
 * 1: Pop (Crisp contrast + punchy vibrance)
 * 2: Warm (Podcast warm golden skin tone)
 * 3: Cool (Clean studio cyan-slate tech look)
 * 4: Sunkissed (Golden hour warm highlights + rich shadows)
 * 5: Cinematic (Teal shadows + warm orange highlights)
 * 6: Quiet (Desaturated editorial calm background)
 * 7: B&W Film (High-contrast silver monochrome)
 * 8: Green Booster (Vivid foliage & chroma green boost)
 */
inline void BuildPresetLut33(int presetId, std::vector<uint8_t> &outRgba, int &outSize) {
    const int N = 33;
    outSize = N;
    outRgba.resize(static_cast<size_t>(N * N * N * 4));

    for (int bIdx = 0; bIdx < N; ++bIdx) {
        for (int gIdx = 0; gIdx < N; ++gIdx) {
            for (int rIdx = 0; rIdx < N; ++rIdx) {
                float r = static_cast<float>(rIdx) / static_cast<float>(N - 1);
                float g = static_cast<float>(gIdx) / static_cast<float>(N - 1);
                float b = static_cast<float>(bIdx) / static_cast<float>(N - 1);

                float luma = 0.2126f * r + 0.7152f * g + 0.0722f * b;

                switch (presetId) {
                    case 1: { // Pop
                        r = SmoothCurve(r, 1.22f);
                        g = SmoothCurve(g, 1.22f);
                        b = SmoothCurve(b, 1.22f);
                        float l2 = 0.2126f * r + 0.7152f * g + 0.0722f * b;
                        r = Clamp01(l2 + (r - l2) * 1.26f);
                        g = Clamp01(l2 + (g - l2) * 1.26f);
                        b = Clamp01(l2 + (b - l2) * 1.26f);
                        break;
                    }
                    case 2: { // Warm (YouTube Podcast)
                        r = Clamp01(SmoothCurve(r, 1.10f) * 1.06f + 0.015f);
                        g = Clamp01(SmoothCurve(g, 1.08f) * 1.01f + 0.005f);
                        b = Clamp01(SmoothCurve(b, 1.08f) * 0.91f);
                        break;
                    }
                    case 3: { // Cool
                        r = Clamp01(SmoothCurve(r, 1.12f) * 0.92f);
                        g = Clamp01(SmoothCurve(g, 1.12f) * 1.01f);
                        b = Clamp01(SmoothCurve(b, 1.14f) * 1.09f + 0.015f);
                        break;
                    }
                    case 4: { // Sunkissed
                        float hi = luma * luma;
                        r = Clamp01(SmoothCurve(r, 1.15f) + 0.06f * hi + 0.01f);
                        g = Clamp01(SmoothCurve(g, 1.12f) + 0.025f * hi);
                        b = Clamp01(SmoothCurve(b, 1.10f) - 0.04f * hi + 0.015f * (1.0f - luma));
                        break;
                    }
                    case 5: { // Cinematic Teal & Orange
                        float sh = (1.0f - luma) * (1.0f - luma);
                        float hi = luma * luma;
                        r = Clamp01(SmoothCurve(r, 1.24f) - 0.05f * sh + 0.06f * hi);
                        g = Clamp01(SmoothCurve(g, 1.20f) + 0.015f * sh + 0.015f * hi);
                        b = Clamp01(SmoothCurve(b, 1.20f) + 0.075f * sh - 0.05f * hi);
                        break;
                    }
                    case 6: { // Quiet Background (editorial low saturation + lifted blacks)
                        float rc = 0.04f + SmoothCurve(r, 1.06f) * 0.92f;
                        float gc = 0.04f + SmoothCurve(g, 1.06f) * 0.92f;
                        float bc = 0.04f + SmoothCurve(b, 1.06f) * 0.92f;
                        float l2 = 0.2126f * rc + 0.7152f * gc + 0.0722f * bc;
                        r = Clamp01(l2 + (rc - l2) * 0.68f);
                        g = Clamp01(l2 + (gc - l2) * 0.68f);
                        b = Clamp01(l2 + (bc - l2) * 0.68f);
                        break;
                    }
                    case 7: { // B&W Film
                        float bw = SmoothCurve(0.299f * r + 0.587f * g + 0.114f * b, 1.32f);
                        r = g = b = bw;
                        break;
                    }
                    case 8: { // Green Booster
                        float greenDom = std::max(0.0f, g - std::max(r, b));
                        g = Clamp01(g + greenDom * 0.45f);
                        r = Clamp01(r - greenDom * 0.15f);
                        b = Clamp01(b - greenDom * 0.15f);
                        break;
                    }
                    default:
                        break;
                }

                size_t offset = static_cast<size_t>(((bIdx * N + gIdx) * N + rIdx) * 4);
                outRgba[offset + 0] = static_cast<uint8_t>( std::round(Clamp01(r) * 255.0f) );
                outRgba[offset + 1] = static_cast<uint8_t>( std::round(Clamp01(g) * 255.0f) );
                outRgba[offset + 2] = static_cast<uint8_t>( std::round(Clamp01(b) * 255.0f) );
                outRgba[offset + 3] = 255;
            }
        }
    }
}

/**
 * Standard Adobe / DaVinci Resolve .cube 3D LUT parser.
 * Supports LUT_3D_SIZE N (8 <= N <= 65), TITLE, DOMAIN_MIN, DOMAIN_MAX, and # comments.
 */
inline bool ParseCubeLutFile(const std::string &content,
                             std::vector<uint8_t> &outRgba,
                             int &outSize,
                             std::string &outTitle) {
    std::istringstream iss(content);
    std::string line;
    int lutSize = 0;
    float domMin[3] = {0.0f, 0.0f, 0.0f};
    float domMax[3] = {1.0f, 1.0f, 1.0f};
    std::vector<uint8_t> rgba;
    size_t writeCount = 0;
    size_t expectedTriplets = 0;

    while (std::getline(iss, line)) {
        // Strip CR and comments
        if (!line.empty() && line.back() == '\r') {
            line.pop_back();
        }
        size_t hashPos = line.find('#');
        if (hashPos != std::string::npos) {
            line = line.substr(0, hashPos);
        }
        // Trim leading whitespace
        size_t first = line.find_first_not_of(" \t");
        if (first == std::string::npos) continue;
        std::string trimmed = line.substr(first);

        if (trimmed.rfind("TITLE", 0) == 0) {
            size_t q1 = trimmed.find('"');
            size_t q2 = trimmed.rfind('"');
            if (q1 != std::string::npos && q2 != std::string::npos && q2 > q1) {
                outTitle = trimmed.substr(q1 + 1, q2 - q1 - 1);
            }
            continue;
        }
        if (trimmed.rfind("LUT_3D_SIZE", 0) == 0) {
            std::istringstream ls(trimmed.substr(11));
            ls >> lutSize;
            if (lutSize < 4 || lutSize > 65) {
                return false;
            }
            expectedTriplets = static_cast<size_t>(lutSize) * lutSize * lutSize;
            rgba.resize(expectedTriplets * 4);
            continue;
        }
        if (trimmed.rfind("DOMAIN_MIN", 0) == 0) {
            std::istringstream ls(trimmed.substr(10));
            ls >> domMin[0] >> domMin[1] >> domMin[2];
            continue;
        }
        if (trimmed.rfind("DOMAIN_MAX", 0) == 0) {
            std::istringstream ls(trimmed.substr(10));
            ls >> domMax[0] >> domMax[1] >> domMax[2];
            continue;
        }
        if (trimmed.rfind("LUT_", 0) == 0 || trimmed.rfind("DOMAIN_", 0) == 0) {
            continue;
        }

        // Parse R G B float triplet
        const char *p = trimmed.c_str();
        char *end1 = nullptr;
        float rf = std::strtof(p, &end1);
        if (end1 == p) continue;
        char *end2 = nullptr;
        float gf = std::strtof(end1, &end2);
        if (end2 == end1) continue;
        char *end3 = nullptr;
        float bf = std::strtof(end2, &end3);
        if (end3 == end2) continue;

        if (lutSize > 0 && writeCount < expectedTriplets) {
            auto norm = [&](float v, int c) -> uint8_t {
                float span = domMax[c] - domMin[c];
                float n = (span > 1e-5f) ? ((v - domMin[c]) / span) : v;
                return static_cast<uint8_t>(std::round(Clamp01(n) * 255.0f));
            };
            rgba[writeCount * 4 + 0] = norm(rf, 0);
            rgba[writeCount * 4 + 1] = norm(gf, 1);
            rgba[writeCount * 4 + 2] = norm(bf, 2);
            rgba[writeCount * 4 + 3] = 255;
            ++writeCount;
        }
    }

    if (lutSize <= 0 || writeCount != expectedTriplets) {
        return false;
    }
    outSize = lutSize;
    outRgba.swap(rgba);
    return true;
}

} // namespace prismcam

#endif // PRISM_CAM_CUBE_LUT_H
