# ncnn (vendored)

- Upstream: https://github.com/Tencent/ncnn
- Version: 20261020 (HarmonyOS arm64-v8a prebuilt release)
- Binary: `lib/arm64-v8a/libncnn.a` (CPU, OpenMP)
- License: BSD-3-Clause, see `LICENSE` and `licenses/`.

The face landmark model under `rawfile/models/face_landmark.*` is the ZQCNN
Lnet106 model from MirrorYuChen/ncnn_example (MIT), with the upstream ZQCNN
model code by zuoqing1988 (MIT). See the two license files in `licenses/`.
This vendored version is for evaluation/development; legal review is required
before public distribution.
