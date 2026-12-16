#ifndef PRISM_CAM_FACE_LANDMARK_ENGINE_H
#define PRISM_CAM_FACE_LANDMARK_ENGINE_H

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <mutex>
#include <string>
#include <vector>

#include <ncnn/datareader.h>
#include <ncnn/net.h>

namespace prismcam {

/**
 * ZQCNN Lnet106 (MIT) 106-point face landmark inference.
 *
 * Input:  BGR/RGBA face crop (top-left origin), any square-ish size.
 * Output: 106 normalized (x, y) points, coordinates relative to the crop.
 * The model expects 112x112 BGR input normalized to [-1, 1].
 */
class FaceLandmarkEngine {
public:
    bool LoadModel(const uint8_t *param, size_t paramSize, const uint8_t *bin, size_t binSize) {
        std::lock_guard<std::mutex> lock(mtx_);
        ready_ = false;
        if (!param || !bin || paramSize < 16 || binSize < 16) {
            return false;
        }
        net_.clear();
        net_.opt.num_threads = 1;
        net_.opt.use_vulkan_compute = false;

        // ncnn may reference the weight buffer for the lifetime of the net.
        // Copy both buffers so the JS/NAPI memory can be reclaimed safely.
        paramCopy_.assign(reinterpret_cast<const char *>(param), paramSize);
        binCopy_.assign(bin, bin + binSize);
        if (net_.load_param_mem(paramCopy_.c_str()) != 0) {
            return false;
        }

        const unsigned char *weights = binCopy_.data();
        ncnn::DataReaderFromMemory reader(weights, binCopy_.size());
        if (net_.load_model(reader) != 0) {
            return false;
        }
        ready_ = true;
        return true;
    }

    bool IsReady() const {
        return ready_.load();
    }

    bool Detect(const uint8_t *rgba, int width, int height, std::vector<float> &outPoints) {
        std::lock_guard<std::mutex> lock(mtx_);
        outPoints.clear();
        if (!ready_ || !rgba || width <= 1 || height <= 1) {
            return false;
        }

        // ncnn's ZQCNN example consumes BGR pixels.
        std::vector<unsigned char> bgr(static_cast<size_t>(width) * height * 3);
        for (int i = 0, n = width * height; i < n; ++i) {
            bgr[static_cast<size_t>(i) * 3 + 0] = rgba[static_cast<size_t>(i) * 4 + 2];
            bgr[static_cast<size_t>(i) * 3 + 1] = rgba[static_cast<size_t>(i) * 4 + 1];
            bgr[static_cast<size_t>(i) * 3 + 2] = rgba[static_cast<size_t>(i) * 4 + 0];
        }

        ncnn::Mat in = ncnn::Mat::from_pixels_resize(
            bgr.data(), ncnn::Mat::PIXEL_BGR, width, height, 112, 112);
        const float meanVals[3] = {127.5f, 127.5f, 127.5f};
        const float normVals[3] = {0.0078125f, 0.0078125f, 0.0078125f};
        in.substract_mean_normalize(meanVals, normVals);

        ncnn::Extractor ex = net_.create_extractor();
        ex.input("data", in);
        ncnn::Mat out;
        if (ex.extract("bn6_3", out) != 0 || out.empty()) {
            return false;
        }
        const int count = std::min(212, static_cast<int>(out.w) * out.h * out.c);
        if (count < 212) {
            return false;
        }
        outPoints.reserve(212);
        const float *values = out.channel(0);
        if (!values) {
            return false;
        }
        for (int i = 0; i < 212; ++i) {
            outPoints.push_back(std::fabs(values[i]));
        }
        return true;
    }

private:
    mutable std::mutex mtx_;
    ncnn::Net net_;
    std::string paramCopy_;
    std::vector<uint8_t> binCopy_;
    std::atomic<bool> ready_{false};
};

}  // namespace prismcam

#endif  // PRISM_CAM_FACE_LANDMARK_ENGINE_H
