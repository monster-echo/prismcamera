# 棱镜相机 Prism Camera

> **应用名称**：棱镜相机（`Prism Camera`）
> **包名**：`tech.zhongbei.prismcamera`
> **目标平台**：HarmonyOS NEXT（`compatibleSdkVersion: 6.0.0(20)` / `targetSdkVersion: 26.0.0`）

将鸿蒙手机作为 OBS Studio 的低延迟无线/有线专业机位，全程端侧本地 GPU 实时处理，零电脑驱动、零账号登录、零云端上传。

## 核心能力

- **低延迟直推 OBS Studio**：局域网 HTTP-FLV 硬件编码推流（9:16 / 16:9 / 4:3，最高 4K60 / 1080p60），支持扫码通过 `obs-websocket v5` 一键建源，也支持内置桌面网页控制台（`http://<手机IP>:9000/studio`）远程操控。
- **光学镜头与画面控制**：多物理焦段无缝切换（超广角 / 主摄 / 潜望长焦 / 前置）、微距模式、镜像翻转、90° 旋转、曝光/对焦锁定与画面定格。
- **纯 GPU 端侧人像与特效**：
  - 实时人像背景虚化、人像描边、聚光灯、虚化换背景与绿幕抠像
  - 美颜磨皮、瘦脸大眼与实时人脸特效贴纸
  - 纯 GPU GLES 3.1 Compute + 1080p Color-Line Matting **AI 实时染发**（8 种沙龙发色与浓度调节）
- **专业调色与画布图层**：内置电影感 3D LUT 与自定义 `.cube` 文件导入、色温/曝光/对比度/饱和度精调；支持场景模板、自定义 PNG Logo、主讲人名片条、文字/贴纸图层拖拽编排，以及可开关的右下角棱镜品牌角标水印。
- **独立音频推流**：支持麦克风音频采集、增益调节与降噪，按需随 FLV 流同步推入 OBS。

## 项目结构

```text
prism-cam/
├── AppScope/                          # 应用级配置与桌面分层图标
├── entry/src/main/
│   ├── cpp/                           # C++ NDK：AVCodec 硬编、HTTP-FLV/Web 控制台、GLES 3.1 GPU 合成与 AI 推理
│   ├── ets/                           # ArkTS UI 与状态管理（Index / ObsPages / SettingsPages / StudioModals / CamStore）
│   └── resources/                     # 多语言字符串、语义色板、LUT、端侧模型与隐私/协议正文
├── scripts/check-whatsnew.sh          # AppGallery 更新说明预检脚本
├── whatsnew/zh-CN.txt                 # 商店版本更新说明（≤500 字）
└── .github/workflows/
    └── harmony-release-github-runner.yml  # GitHub Actions 自动构建、签名与 AGC 上传流水线
```

## 构建与发版

- **本地构建 `.app`**：
  ```bash
  hvigorw assembleHap --mode module -p module=entry@default -p product=default --no-daemon
  hvigorw assembleApp --mode project -p product=default --no-daemon
  ```
- **GitHub Actions 自动发版**：
  - `git tag v1.0.0 && git push origin v1.0.0`：构建签名并发布 GitHub Release
  - `git tag harmony-v1.0.0 && git push origin harmony-v1.0.0`：构建签名、发布 GitHub Release 并自动上传至华为 AppGallery Connect（提交审核需在 AGC 控制台确认）
