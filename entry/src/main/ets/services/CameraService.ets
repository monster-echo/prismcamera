import { camera } from '@kit.CameraKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import nativeStreamer from 'libprismcam.so';
import { FocusModeKind, LensSlot } from '../common/Types';
import { StreamPresetSpec } from '../common/Constants';

const TAG = 'PrismCameraPipeline';

export interface CameraHardwareCaps {
  hasMacro: boolean;
  hasManualFocus: boolean;
  hasFaceDetection: boolean;
  hasControlCenter: boolean;
  zoomMin: number;
  zoomMax: number;
  evMin: number;
  evMax: number;
  videoRotationDeg: number;
}

export class CameraService {
  private cameraMgr?: camera.CameraManager;
  private camInput?: camera.CameraInput;
  private previewOutput?: camera.PreviewOutput;
  private videoOutput?: camera.VideoOutput;
  private metadataOutput?: camera.MetadataOutput;
  private videoSession?: camera.VideoSession;
  private lastPreviewSurfaceId: string = '';
  private currentIsFront: boolean = false;
  private currentOpticalZoom: number = 1.0;
  isSimulatorNoCamera: boolean = false;
  isHardwareGpuAvailable: boolean = false;

  caps: CameraHardwareCaps = {
    hasMacro: false,
    hasManualFocus: false,
    hasFaceDetection: false,
    hasControlCenter: false,
    zoomMin: 0.6,
    zoomMax: 10.0,
    evMin: -4.0,
    evMax: 4.0,
    videoRotationDeg: 90
  };

  async startDualPipeline(
    ctx: common.UIAbilityContext,
    previewSurfaceId: string,
    lensSlot: LensSlot,
    preset: StreamPresetSpec,
    port: number
  ): Promise<boolean> {
    await this.stopPipeline(false);
    if (previewSurfaceId) {
      this.lastPreviewSurfaceId = previewSurfaceId;
    }
    if (!this.lastPreviewSurfaceId) {
      return false;
    }

    try {
      this.cameraMgr = camera.getCameraManager(ctx);
      const devices = this.cameraMgr.getSupportedCameras();
      if (!devices || devices.length === 0) {
        this.isSimulatorNoCamera = true;
        return nativeStreamer.startStream(port);
      }
      this.isSimulatorNoCamera = false;

      const isFront = (lensSlot === 'front');
      this.currentIsFront = isFront;
      // 关键细节：后置 0.6x/1x/3.5x 统一打开默认逻辑多摄，切焦段时用 setSmoothZoom 零黑屏、零卡顿、不重建编码器！
      const targetDevice = this.selectLogicalCameraDevice(devices, isFront);
      const capability = this.cameraMgr.getSupportedOutputCapability(targetDevice, camera.SceneMode.NORMAL_VIDEO);

      const videoProfile = this.pickVideoProfile(
        capability.videoProfiles, preset.sensorW, preset.sensorH, preset.fps);
      const drainProfile = this.pickPreviewProfile(
        capability.previewProfiles, videoProfile.size.width, videoProfile.size.height);

      const actualFps = Math.min(preset.fps, videoProfile.frameRateRange.max);
      const defaultRot = isFront ? 270 : 90;

      const gpuSurfaces = nativeStreamer.initGpuPipeline(
        this.lastPreviewSurfaceId,
        videoProfile.size.width,
        videoProfile.size.height,
        drainProfile.size.width,
        drainProfile.size.height,
        preset.width,
        preset.height,
        actualFps,
        preset.bitrate,
        defaultRot,
        isFront
      );

      if (!gpuSurfaces.videoSurfaceId || !gpuSurfaces.drainSurfaceId) {
        this.isHardwareGpuAvailable = false;
        hilog.warn(0x3201, TAG, 'Hardware GPU unavailable; disabling GPU effects & running raw zero-copy feed');
        const directEncId = nativeStreamer.initEncoder(
          videoProfile.size.width,
          videoProfile.size.height,
          actualFps,
          preset.bitrate
        );
        this.camInput = this.cameraMgr.createCameraInput(targetDevice);
        await this.camInput.open();
        this.previewOutput = this.cameraMgr.createPreviewOutput(drainProfile, this.lastPreviewSurfaceId);
        if (directEncId) {
          this.videoOutput = this.cameraMgr.createVideoOutput(videoProfile, directEncId);
        } else {
          this.isSimulatorNoCamera = true;
        }
        this.videoSession = this.cameraMgr.createSession(camera.SceneMode.NORMAL_VIDEO) as camera.VideoSession;
        this.videoSession.beginConfig();
        this.videoSession.addInput(this.camInput);
        this.videoSession.addOutput(this.previewOutput);
        if (this.videoOutput) {
          this.videoSession.addOutput(this.videoOutput);
        }
        await this.videoSession.commitConfig();
        this.disableLookaheadEis();
        await this.videoSession.start();
        const srvOk = nativeStreamer.startStream(port);
        if (this.videoOutput) {
          await this.videoOutput.start();
        }
        return srvOk;
      }

      this.isHardwareGpuAvailable = true;

      this.camInput = this.cameraMgr.createCameraInput(targetDevice);
      await this.camInput.open();

      this.previewOutput = this.cameraMgr.createPreviewOutput(drainProfile, gpuSurfaces.drainSurfaceId);
      this.videoOutput = this.cameraMgr.createVideoOutput(videoProfile, gpuSurfaces.videoSurfaceId);

      // 挂接硬件 ISP 60fps 人脸元数据通道（0ms CPU 损耗，驱动人脸跟随 / Emoji 遮脸 / 大头特效）
      let faceMetaOk = false;
      try {
        const metaTypes = capability.supportedMetadataObjectTypes || [];
        const faceType = metaTypes.includes(camera.MetadataObjectType.FACE_DETECTION)
          ? camera.MetadataObjectType.FACE_DETECTION
          : (metaTypes.includes(camera.MetadataObjectType.BASIC_FACE_DETECTION)
              ? camera.MetadataObjectType.BASIC_FACE_DETECTION
              : -1);
        if (faceType >= 0) {
          this.metadataOutput = this.cameraMgr.createMetadataOutput([faceType as camera.MetadataObjectType]);
          this.bindFaceMetadataListener(this.metadataOutput);
          faceMetaOk = true;
        }
      } catch (_e) {
        this.metadataOutput = undefined;
      }

      this.videoSession = this.cameraMgr.createSession(camera.SceneMode.NORMAL_VIDEO) as camera.VideoSession;
      this.videoSession.beginConfig();
      this.videoSession.addInput(this.camInput);
      this.videoSession.addOutput(this.previewOutput);
      this.videoSession.addOutput(this.videoOutput);
      if (this.metadataOutput) {
        try {
          this.videoSession.addOutput(this.metadataOutput);
        } catch (_e) {
          this.metadataOutput = undefined;
          faceMetaOk = false;
        }
      }
      await this.videoSession.commitConfig();

      this.disableLookaheadEis();
      await this.videoSession.start();
      this.probeCapabilities(isFront, faceMetaOk);
      this.applyLensMode(lensSlot, false);

      const serverOk = nativeStreamer.startStream(port);
      await this.videoOutput.start();
      if (this.metadataOutput) {
        try {
          await this.metadataOutput.start();
        } catch (_e) {}
      }
      return serverOk;
    } catch (e) {
      hilog.error(0x3201, TAG, 'startDualPipeline error: %{public}s', JSON.stringify(e));
      this.isHardwareGpuAvailable = false;
      this.isSimulatorNoCamera = true;
      return nativeStreamer.startStream(port);
    }
  }

  private bindFaceMetadataListener(metaOut: camera.MetadataOutput): void {
    metaOut.on('metadataObjectsAvailable', (_err, objs: Array<camera.MetadataObject>) => {
      if (!objs || objs.length === 0) {
        nativeStreamer.setFaceRect(false, 0.5, 0.42, 0.24, 0.30);
        nativeStreamer.setFaceEyes(false, 0, 0, 0, 0, 0, 0, 0, 0);
        return;
      }
      let best: camera.MetadataObject | undefined = undefined;
      let bestArea = -1;
      for (const o of objs) {
        if (o.type === camera.MetadataObjectType.FACE_DETECTION ||
            o.type === camera.MetadataObjectType.BASIC_FACE_DETECTION) {
          const area = o.boundingBox.width * o.boundingBox.height;
          if (area > bestArea) {
            bestArea = area;
            best = o;
          }
        }
      }
      if (!best || bestArea <= 0.0005) {
        nativeStreamer.setFaceRect(false, 0.5, 0.42, 0.24, 0.30);
        nativeStreamer.setFaceEyes(false, 0, 0, 0, 0, 0, 0, 0, 0);
        return;
      }
      const b = best.boundingBox;
      const mapped = this.toUprightFaceBox(
        b.topLeftX + b.width * 0.5,
        b.topLeftY + b.height * 0.5,
        b.width,
        b.height
      );
      nativeStreamer.setFaceRect(true, mapped[0], mapped[1], mapped[2], mapped[3]);

      let eyesSent = false;
      try {
        const faceInfo = best as camera.MetadataBasicFaceObject;
        const leftEye = faceInfo.leftEyeBoundingBox;
        const rightEye = faceInfo.rightEyeBoundingBox;
        if (leftEye && rightEye && leftEye.width > 0 && leftEye.height > 0 &&
          rightEye.width > 0 && rightEye.height > 0) {
          const lm = this.toUprightFaceBox(
            leftEye.topLeftX + leftEye.width * 0.5,
            leftEye.topLeftY + leftEye.height * 0.5,
            leftEye.width,
            leftEye.height
          );
          const rm = this.toUprightFaceBox(
            rightEye.topLeftX + rightEye.width * 0.5,
            rightEye.topLeftY + rightEye.height * 0.5,
            rightEye.width,
            rightEye.height
          );
          nativeStreamer.setFaceEyes(true, lm[0], lm[1], rm[0], rm[1], lm[2], lm[3], rm[2], rm[3]);
          eyesSent = true;
        }
      } catch (_e) {}
      if (!eyesSent) {
        nativeStreamer.setFaceEyes(false, 0, 0, 0, 0, 0, 0, 0, 0);
      }
    });
  }

  /**
   * Exact mathematical inverse of GpuCompositor::mapToSensorUv():
   *   rot=90  -> sUv=(c.y, 1-c.x) => c.x=1-sy, c.y=sx
   *   rot=270 -> sUv=(1-c.y, c.x) => c.x=sy,   c.y=1-sx
   *   rot=180 -> sUv=(1-c.x, 1-c.y) => c.x=1-sx, c.y=1-sy
   *   rot=0   -> sUv=(c.x, c.y)   => c.x=sx,   c.y=sy
   * Then invert front horizontal mirror.
   */
  private toUprightFaceBox(cx: number, cy: number, w: number, h: number): number[] {
    const rot = this.caps.videoRotationDeg;
    let ox = cx;
    let oy = cy;
    let rw = w;
    let rh = h;
    if (rot === 90) {
      ox = 1.0 - cy;
      oy = cx;
      rw = h;
      rh = w;
    } else if (rot === 270) {
      ox = cy;
      oy = 1.0 - cx;
      rw = h;
      rh = w;
    } else if (rot === 180) {
      ox = 1.0 - cx;
      oy = 1.0 - cy;
    }
    if (this.currentIsFront) {
      ox = 1.0 - ox;
    }
    return [ox, oy, rw, rh];
  }

  private selectLogicalCameraDevice(devices: camera.CameraDevice[], isFront: boolean): camera.CameraDevice {
    const pos = isFront
      ? camera.CameraPosition.CAMERA_POSITION_FRONT
      : camera.CameraPosition.CAMERA_POSITION_BACK;
    const defCam = devices.find(
      (d: camera.CameraDevice): boolean =>
        d.cameraPosition === pos && d.cameraType === camera.CameraType.CAMERA_TYPE_DEFAULT);
    if (defCam) {
      return defCam;
    }
    const wideCam = devices.find(
      (d: camera.CameraDevice): boolean =>
        d.cameraPosition === pos && d.cameraType === camera.CameraType.CAMERA_TYPE_WIDE_ANGLE);
    if (wideCam) {
      return wideCam;
    }
    const anyPos = devices.find((d: camera.CameraDevice): boolean => d.cameraPosition === pos);
    return anyPos || devices[0];
  }

  private pickVideoProfile(profiles: camera.VideoProfile[], w: number, h: number,
    fps: number): camera.VideoProfile {
    const exact = profiles.find((p: camera.VideoProfile): boolean =>
      p.size.width === w && p.size.height === h && p.frameRateRange.max >= fps);
    if (exact) {
      return exact;
    }
    const sameRes = profiles.find((p: camera.VideoProfile): boolean =>
      p.size.width === w && p.size.height === h);
    if (sameRes) {
      return sameRes;
    }
    const hd = profiles.find((p: camera.VideoProfile): boolean =>
      p.size.width === 1920 && p.size.height === 1080);
    return hd || profiles[0];
  }

  private pickPreviewProfile(profiles: camera.Profile[], targetW: number, targetH: number): camera.Profile {
    const ratio = targetW / Math.max(1, targetH);
    const sameAspect = profiles
      .filter((p: camera.Profile): boolean =>
        Math.abs((p.size.width / Math.max(1, p.size.height)) - ratio) < 0.04)
      .sort((a: camera.Profile, b: camera.Profile): number => a.size.width - b.size.width);
    if (sameAspect.length > 0) {
      return sameAspect[0];
    }
    return profiles[0];
  }

  private disableLookaheadEis(): void {
    const s = this.videoSession;
    if (!s) {
      return;
    }
    try {
      if (s.isVideoStabilizationModeSupported(camera.VideoStabilizationMode.OFF)) {
        s.setVideoStabilizationMode(camera.VideoStabilizationMode.OFF);
      }
    } catch (_e) {}
    // 启用鸿蒙原生相机控制器（系统级硬件美颜 / 人像 / 自动构图联动）
    try {
      if (s.isControlCenterSupported()) {
        s.enableControlCenter(true);
      }
    } catch (_e) {}
  }

  private probeCapabilities(isFront: boolean, hasFaceMeta: boolean): void {
    const s = this.videoSession;
    if (!s) {
      return;
    }
    let hasMacro = false;
    try { hasMacro = s.isMacroSupported(); } catch (_e) {}

    let hasManualFocus = false;
    try { hasManualFocus = s.isFocusDistanceSupported(); } catch (_e) {}

    let hasControlCenter = false;
    try { hasControlCenter = s.isControlCenterSupported(); } catch (_e) {}

    let zoomMin = 1.0;
    let zoomMax = 10.0;
    try {
      const zr = s.getZoomRatioRange();
      if (zr && zr.length >= 2) {
        zoomMin = zr[0];
        zoomMax = zr[1];
      }
    } catch (_e) {}

    let evMin = -4.0;
    let evMax = 4.0;
    try {
      const er = s.getExposureBiasRange();
      if (er && er.length >= 2) {
        evMin = er[0];
        evMax = er[1];
      }
    } catch (_e) {}

    let rotDeg = isFront ? 270 : 90;
    try {
      if (this.videoOutput) {
        rotDeg = Number(this.videoOutput.getVideoRotation());
      }
    } catch (_e) {}

    nativeStreamer.updateSensorOrientation(rotDeg, isFront);

    this.caps = {
      hasMacro: hasMacro,
      hasManualFocus: hasManualFocus,
      hasFaceDetection: hasFaceMeta,
      hasControlCenter: hasControlCenter,
      zoomMin: zoomMin,
      zoomMax: zoomMax,
      evMin: evMin,
      evMax: evMax,
      videoRotationDeg: rotDeg
    };
    hilog.info(0x3201, TAG, 'Caps: zoom=[%{public}f..%{public}f] macro=%{public}s face=%{public}s rot=%{public}d',
      zoomMin, zoomMax, String(hasMacro), String(hasFaceMeta), rotDeg);
  }

  /**
   * 丝滑无黑屏切换 0.6x / 1x / 3.5x 光学焦段（不重启 Session、不中断 OBS 推流！）
   */
  applyLensMode(slot: LensSlot, smooth: boolean = true): number {
    const s = this.videoSession;
    if (!s || slot === 'front') {
      return 1.0;
    }
    const target = slot === 'ultra' ? 0.6 : (slot === 'macro' ? 3.5 : 1.0);
    const clamped = Math.max(this.caps.zoomMin, Math.min(this.caps.zoomMax, target));
    try {
      if (this.caps.hasMacro) {
        s.enableMacro(slot === 'macro');
      }
    } catch (_e) {}

    this.setOpticalZoom(clamped, smooth);
    return clamped;
  }

  setOpticalZoom(ratio: number, smooth: boolean = false): number {
    const s = this.videoSession;
    const clamped = Math.max(this.caps.zoomMin, Math.min(this.caps.zoomMax, ratio));
    this.currentOpticalZoom = clamped;
    if (!s) {
      return clamped;
    }
    try {
      if (smooth) {
        s.setSmoothZoom(clamped, camera.SmoothZoomMode.NORMAL);
      } else {
        s.setZoomRatio(clamped);
      }
    } catch (_e) {
      try {
        s.setZoomRatio(clamped);
      } catch (_e2) {}
    }
    return clamped;
  }

  getOpticalZoom(): number {
    return this.currentOpticalZoom;
  }

  /**
   * 画面单指点击对焦与点测光（坐标为竖屏归一化 0..1）
   */
  focusAndMeterAt(normX: number, normY: number): void {
    const s = this.videoSession;
    if (!s) {
      return;
    }
    const x = Math.max(0.02, Math.min(0.98, normX));
    const y = Math.max(0.02, Math.min(0.98, normY));
    const pt: camera.Point = this.currentIsFront
      ? { x: 1.0 - y, y: x }
      : { x: y, y: 1.0 - x };
    try {
      if (s.isExposureModeSupported(camera.ExposureMode.EXPOSURE_MODE_CONTINUOUS_AUTO)) {
        s.setExposureMode(camera.ExposureMode.EXPOSURE_MODE_CONTINUOUS_AUTO);
      }
      s.setMeteringPoint(pt);
    } catch (_e) {}
    try {
      if (s.isFocusModeSupported(camera.FocusMode.FOCUS_MODE_AUTO)) {
        s.setFocusMode(camera.FocusMode.FOCUS_MODE_AUTO);
      }
      s.setFocusPoint(pt);
    } catch (_e) {}
  }

  setHardwareExposureBias(bias: number): number {
    const s = this.videoSession;
    const clamped = Math.max(this.caps.evMin, Math.min(this.caps.evMax, bias));
    if (!s) {
      return clamped;
    }
    try {
      s.setExposureBias(clamped);
    } catch (_e) {}
    return clamped;
  }

  setAeAfLocked(locked: boolean): void {
    const s = this.videoSession;
    if (!s) {
      return;
    }
    try {
      if (locked) {
        if (s.isExposureModeSupported(camera.ExposureMode.EXPOSURE_MODE_LOCKED)) {
          s.setExposureMode(camera.ExposureMode.EXPOSURE_MODE_LOCKED);
        }
        if (s.isFocusModeSupported(camera.FocusMode.FOCUS_MODE_LOCKED)) {
          s.setFocusMode(camera.FocusMode.FOCUS_MODE_LOCKED);
        }
      } else {
        if (s.isExposureModeSupported(camera.ExposureMode.EXPOSURE_MODE_CONTINUOUS_AUTO)) {
          s.setExposureMode(camera.ExposureMode.EXPOSURE_MODE_CONTINUOUS_AUTO);
        }
        if (s.isFocusModeSupported(camera.FocusMode.FOCUS_MODE_CONTINUOUS_AUTO)) {
          s.setFocusMode(camera.FocusMode.FOCUS_MODE_CONTINUOUS_AUTO);
        }
      }
    } catch (_e) {}
  }

  setFocusMode(kind: FocusModeKind, manualDistanceNorm: number): void {
    const s = this.videoSession;
    if (!s) {
      return;
    }
    try {
      if (kind === 'af') {
        if (s.isFocusModeSupported(camera.FocusMode.FOCUS_MODE_CONTINUOUS_AUTO)) {
          s.setFocusMode(camera.FocusMode.FOCUS_MODE_CONTINUOUS_AUTO);
        }
      } else {
        if (s.isFocusModeSupported(camera.FocusMode.FOCUS_MODE_MANUAL)) {
          s.setFocusMode(camera.FocusMode.FOCUS_MODE_MANUAL);
        }
        if (this.caps.hasManualFocus) {
          s.setFocusDistance(Math.max(0.0, Math.min(1.0, manualDistanceNorm)));
        }
      }
    } catch (_e) {}
  }

  async stopPipeline(stopHttpServer: boolean): Promise<void> {
    try {
      this.metadataOutput?.off('metadataObjectsAvailable');
      await this.metadataOutput?.stop();
    } catch (_e) {}
    try {
      await this.videoOutput?.stop();
    } catch (_e) {}
    try {
      await this.videoSession?.stop();
    } catch (_e) {}
    try {
      await this.metadataOutput?.release();
      await this.videoOutput?.release();
      await this.previewOutput?.release();
      await this.camInput?.close();
      await this.videoSession?.release();
    } catch (_e) {}

    this.metadataOutput = undefined;
    this.videoOutput = undefined;
    this.previewOutput = undefined;
    this.camInput = undefined;
    this.videoSession = undefined;

    if (stopHttpServer) {
      nativeStreamer.stopStream();
    } else {
      nativeStreamer.stopEncoder();
    }
  }
}
