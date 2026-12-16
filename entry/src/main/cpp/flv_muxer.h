#ifndef PRISM_CAM_FLV_MUXER_H
#define PRISM_CAM_FLV_MUXER_H

#include <cstdint>
#include <cstring>
#include <vector>

namespace prismcam {

struct NaluSlice {
    const uint8_t *data;
    size_t size;
    uint8_t type;
};

inline std::vector<NaluSlice> SplitAnnexBNalus(const uint8_t *buf, size_t len) {
    std::vector<NaluSlice> out;
    auto findStart = [&](size_t from, size_t &prefixLen) -> size_t {
        for (size_t p = from; p + 3 <= len; ++p) {
            if (buf[p] == 0 && buf[p + 1] == 0) {
                if (buf[p + 2] == 1) {
                    prefixLen = 3;
                    return p;
                }
                if (p + 4 <= len && buf[p + 2] == 0 && buf[p + 3] == 1) {
                    prefixLen = 4;
                    return p;
                }
            }
        }
        prefixLen = 0;
        return len;
    };

    size_t pref = 0;
    size_t pos = findStart(0, pref);
    while (pos < len) {
        size_t payloadStart = pos + pref;
        size_t nextPref = 0;
        size_t nextPos = findStart(payloadStart, nextPref);
        if (nextPos > payloadStart) {
            const uint8_t *nalPtr = buf + payloadStart;
            size_t nalLen = nextPos - payloadStart;
            uint8_t nalType = nalPtr[0] & 0x1F;
            out.push_back({nalPtr, nalLen, nalType});
        }
        pos = nextPos;
        pref = nextPref;
    }
    return out;
}

inline void AppendBE24(std::vector<uint8_t> &v, uint32_t val) {
    v.push_back(static_cast<uint8_t>((val >> 16) & 0xFF));
    v.push_back(static_cast<uint8_t>((val >> 8) & 0xFF));
    v.push_back(static_cast<uint8_t>(val & 0xFF));
}

inline void AppendBE32(std::vector<uint8_t> &v, uint32_t val) {
    v.push_back(static_cast<uint8_t>((val >> 24) & 0xFF));
    v.push_back(static_cast<uint8_t>((val >> 16) & 0xFF));
    v.push_back(static_cast<uint8_t>((val >> 8) & 0xFF));
    v.push_back(static_cast<uint8_t>(val & 0xFF));
}

// 13-byte FLV header: flags 0x05 (Audio + Video) when audio is enabled, else 0x01 (Video only)
inline std::vector<uint8_t> BuildFlvHeader(bool hasAudio = false) {
    return {
        'F', 'L', 'V',
        0x01,
        static_cast<uint8_t>(hasAudio ? 0x05 : 0x01),
        0x00, 0x00, 0x00, 0x09,
        0x00, 0x00, 0x00, 0x00
    };
}

// Build FLV Video Tag #0 containing AVCDecoderConfigurationRecord from SPS & PPS NALUs
inline std::vector<uint8_t> BuildFlvAvcSeqHeaderTag(const std::vector<uint8_t> &sps,
                                                    const std::vector<uint8_t> &pps) {
    if (sps.size() < 4 || pps.empty()) {
        return {};
    }
    std::vector<uint8_t> body;
    body.reserve(16 + sps.size() + pps.size());
    body.push_back(0x17); // Keyframe (1) + AVC (7)
    body.push_back(0x00); // AVC sequence header
    body.push_back(0x00);
    body.push_back(0x00);
    body.push_back(0x00);

    body.push_back(0x01);
    body.push_back(sps[1]);
    body.push_back(sps[2]);
    body.push_back(sps[3]);
    body.push_back(0xFF);
    body.push_back(0xE1);
    body.push_back(static_cast<uint8_t>((sps.size() >> 8) & 0xFF));
    body.push_back(static_cast<uint8_t>(sps.size() & 0xFF));
    body.insert(body.end(), sps.begin(), sps.end());

    body.push_back(0x01);
    body.push_back(static_cast<uint8_t>((pps.size() >> 8) & 0xFF));
    body.push_back(static_cast<uint8_t>(pps.size() & 0xFF));
    body.insert(body.end(), pps.begin(), pps.end());

    std::vector<uint8_t> tag;
    tag.reserve(11 + body.size() + 4);
    tag.push_back(0x09);
    AppendBE24(tag, static_cast<uint32_t>(body.size()));
    AppendBE24(tag, 0);
    tag.push_back(0);
    AppendBE24(tag, 0);
    tag.insert(tag.end(), body.begin(), body.end());
    AppendBE32(tag, static_cast<uint32_t>(11 + body.size()));
    return tag;
}

inline std::vector<uint8_t> BuildFlvVideoFrameTag(const uint8_t *annexB,
                                                  size_t len,
                                                  uint32_t ptsMs,
                                                  bool isKeyFrame) {
    auto nalus = SplitAnnexBNalus(annexB, len);
    size_t avccBytes = 0;
    for (const auto &n : nalus) {
        if (n.type == 7 || n.type == 8 || n.type == 9) continue;
        avccBytes += 4 + n.size;
    }
    if (avccBytes == 0) {
        return {};
    }

    uint32_t dataSize = static_cast<uint32_t>(5 + avccBytes);
    std::vector<uint8_t> tag;
    tag.reserve(11 + dataSize + 4);
    tag.push_back(0x09);
    AppendBE24(tag, dataSize);
    AppendBE24(tag, ptsMs & 0x00FFFFFF);
    tag.push_back(static_cast<uint8_t>((ptsMs >> 24) & 0xFF));
    AppendBE24(tag, 0);

    tag.push_back(isKeyFrame ? 0x17 : 0x27);
    tag.push_back(0x01);
    AppendBE24(tag, 0);

    for (const auto &n : nalus) {
        if (n.type == 7 || n.type == 8 || n.type == 9) continue;
        AppendBE32(tag, static_cast<uint32_t>(n.size));
        tag.insert(tag.end(), n.data, n.data + n.size);
    }
    AppendBE32(tag, 11 + dataSize);
    return tag;
}

// AAC-LC 48000Hz 1ch AudioSpecificConfig = {0x11, 0x88} (objectType=2 AAC-LC, freqIdx=3 48kHz, chanCfg=1)
inline std::vector<uint8_t> BuildFlvAacSeqHeaderTag(const uint8_t *asc = nullptr, size_t ascLen = 0) {
    const uint8_t defaultAsc[2] = {0x11, 0x88};
    if (!asc || ascLen == 0) {
        asc = defaultAsc;
        ascLen = 2;
    }
    uint32_t dataSize = static_cast<uint32_t>(2 + ascLen);
    std::vector<uint8_t> tag;
    tag.reserve(11 + dataSize + 4);
    tag.push_back(0x08); // Audio tag
    AppendBE24(tag, dataSize);
    AppendBE24(tag, 0);
    tag.push_back(0);
    AppendBE24(tag, 0);

    tag.push_back(0xAE); // SoundFormat=10(AAC), Rate=3(44/48kHz), Size=1(16-bit), Type=0(Mono) -> 0xAE
    tag.push_back(0x00); // AAC sequence header
    tag.insert(tag.end(), asc, asc + ascLen);
    AppendBE32(tag, 11 + dataSize);
    return tag;
}

// Wrap AAC raw frame (auto-stripping 7/9-byte ADTS header if present) into FLV Audio Tag
inline std::vector<uint8_t> BuildFlvAacFrameTag(const uint8_t *aacData,
                                                size_t len,
                                                uint32_t ptsMs) {
    if (!aacData || len == 0) return {};
    // Strip ADTS syncword 0xFFFx if emitted by codec
    if (len > 7 && aacData[0] == 0xFF && (aacData[1] & 0xF0) == 0xF0) {
        size_t hdrLen = (aacData[1] & 0x01) ? 7 : 9;
        if (len <= hdrLen) return {};
        aacData += hdrLen;
        len -= hdrLen;
    }
    uint32_t dataSize = static_cast<uint32_t>(2 + len);
    std::vector<uint8_t> tag;
    tag.reserve(11 + dataSize + 4);
    tag.push_back(0x08);
    AppendBE24(tag, dataSize);
    AppendBE24(tag, ptsMs & 0x00FFFFFF);
    tag.push_back(static_cast<uint8_t>((ptsMs >> 24) & 0xFF));
    AppendBE24(tag, 0);

    tag.push_back(0xAE); // AAC
    tag.push_back(0x01); // AAC raw frame
    tag.insert(tag.end(), aacData, aacData + len);
    AppendBE32(tag, 11 + dataSize);
    return tag;
}

} // namespace prismcam

#endif // PRISM_CAM_FLV_MUXER_H
