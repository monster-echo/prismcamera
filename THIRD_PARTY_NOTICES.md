# Third-party notices

## ncnn

- Version: 20261020
- Upstream: https://github.com/Tencent/ncnn
- License: BSD-3-Clause
- Files: `entry/src/main/cpp/third_party/ncnn/*`
- Pending legal review before public distribution.

## ZQCNN Lnet106 face landmark model

- Model: `fl.param`, `fl.bin` (renamed `face_landmark.param`, `face_landmark.bin`)
- Origin: MirrorYuChen/ncnn_example and zuoqing1988/ZQCNN
- License: MIT
- Files: `entry/src/main/resources/rawfile/models/face_landmark.*`
- License texts: `entry/src/main/cpp/third_party/ncnn/licenses/`

## Other assets

The 3D LUT files and thumbnails added for the filter library are generated
by `scripts/build-filters.py` in this repository.

## OpenMP runtime

The HarmonyOS NDK's LLVM OpenMP runtime (`libomp.a`) is linked statically
into `libprismcam.so` to satisfy the prebuilt ncnn archive without requiring a
device-provided `libomp.so`. LLVM/OpenMP is licensed under Apache-2.0 with the
LLVM exception. See `entry/src/main/cpp/third_party/ncnn/licenses/LLVM-OpenMP-LICENSE.txt`.
