import { abilityAccessCtrl, common, ConfigurationConstant } from '@kit.AbilityKit';
import { preferences, uniformTypeDescriptor as utd } from '@kit.ArkData';
import { systemShare } from '@kit.ShareKit';
import { LengthMetricsUnit, window } from '@kit.ArkUI';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { asset } from '@kit.AssetStoreKit';
import { wifiManager } from '@kit.ConnectivityKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';
import { vibrator } from '@kit.SensorServiceKit';
import { audio } from '@kit.AudioKit';
import nativeStreamer, { GpuStudioParamsInput, StreamStats } from 'libprismcam.so';
import { Colors } from '../common/Colors';
import {
  AccentColorSwatch,
  AppConstants,
  BreakpointType,
  CustomCanvasLayer,
  HairColorPreset,
  SceneTemplateItem,
  StreamPresetSpec,
  StudioBgSwatch
} from '../common/Constants';
import { Layout } from '../common/Layout';
import {
  ActiveModalKind,
  CanvasLayerKind,
  FocusModeKind,
  LensSlot,
  ObsWsConfig,
  RecentComputer,
  RemoteStudioCommand
} from '../common/Types';
import { CameraService } from './CameraService';
import { IapService } from './IapService';
import { ObsSetupResult, ObsWebSocketClient } from './ObsWebSocketClient';

interface WebSceneBrief {
  id: string;
  name: string;
}

@ObservedV2
export class CamStore {
  private static instance?: CamStore;

  static get(): CamStore {
    if (!CamStore.instance) {
      CamStore.instance = new CamStore();
    }
    return CamStore.instance;
  }

  readonly cameraService: CameraService = new CameraService();
  readonly navStack: NavPathStack = new NavPathStack();

  private prefs?: preferences.Preferences;
  private abilityCtx?: common.UIAbilityContext;
  private previewSurfaceId: string = '';
  private telemetryTimer: number = -1;
  @Trace logoPreview: image.PixelMap | null = null;
  @Trace backgroundPreview: image.PixelMap | null = null;
  private watermarkLogo: image.PixelMap | null = null;
  private aiModelLoaded: boolean = false;
  private hairModelLoaded: boolean = false;
  private faceLandmarkModelLoaded: boolean = false;
  private pausedForScanner: boolean = false;
  private saveDebounceTimer: number = -1;
  private restoringPrefs: boolean = false;
  private lastHapticAt: number = 0;
  private dimTimer: number = -1;
  private screenDimmed: boolean = false;
  private pipelineTask: Promise<void> = Promise.resolve();
  private pipelineRestartPending: boolean = false;
  private surfaceStartTimer: number = -1;
  private overlayRenderTimer: number = -1;
  private overlayRenderDirty: boolean = false;
  private blackoutDimTimer: number = -1;
  private overlayCanvasCtx?: OffscreenCanvasRenderingContext2D;
  private overlayCanvasW: number = 0;
  private overlayCanvasH: number = 0;
  private lastAiLabelActive: boolean = false;

  @Trace breakpoint: BreakpointType = 'sm';
  @Trace safeTopVp: number = 36;
  @Trace safeBottomVp: number = 16;

  // 隐私同意与权限/硬件能力状态
  @Trace privacyAccepted: boolean = false;
  @Trace privacyChecked: boolean = false;
  @Trace permissionChecked: boolean = false;
  @Trace hasCameraPermission: boolean = false;
  @Trace hasMicPermission: boolean = false;
  @Trace isStreaming: boolean = false;
  @Trace studioOutputStopped: boolean = false;
  @Trace isSimulatorPreview: boolean = false;
  @Trace gpuAvailable: boolean = false;
  @Trace aiSegAvailable: boolean = false;
  @Trace hairSegAvailable: boolean = false;
  @Trace hasFaceDetection: boolean = false;
  @Trace gpuRenderer: string = '';
  @Trace isFrozen: boolean = false;
  @Trace toastMessage: string = '';

  // 主取景器 Modal 与 HUD 状态
  @Trace activeModal: ActiveModalKind = 'none';
  @Trace hudVisible: boolean = true;
  @Trace previewBlackout: boolean = false;
  @Trace gridGuideGrid: boolean = false;
  @Trace gridGuideFilm: boolean = false;
  @Trace gridGuideCross: boolean = false;
  @Trace framingTab: number = 0;
  @Trace autoHideControls: boolean = true;
  @Trace doubleTapFlip: boolean = true;
  @Trace dimAfterStream: boolean = true;
  @Trace dimDelaySec: number = 60;

  // 局域网与 OBS 遥测
  @Trace lanIp: string = '127.0.0.1';
  @Trace streamPort: number = AppConstants.DEFAULT_STREAM_PORT;
  @Trace presetId: string = 'v_1080p60';
  @Trace bitrateCapMbps: number = 0;
  @Trace liveFps: number = 0;
  @Trace liveKbps: number = 0;
  @Trace obsClients: number = 0;
  @Trace obsPairStatus: string = '未配对电脑 OBS';
  @Trace obsHost: string = '';
  @Trace obsPort: number = AppConstants.DEFAULT_OBS_WS_PORT;
  @Trace obsPassword: string = '';
  @Trace recentComputers: RecentComputer[] = [];

  // 麦克风声音输出（收纳于设置页独立音频工作站）
  @Trace audioEnabled: boolean = false;
  @Trace audioGainPct: number = 100;
  @Trace audioLevel: number = 0;
  @Trace audioNoiseReduction: boolean = false;
  @Trace audioInputName: string = '系统默认';

  // 1. 摄像头焦段、对焦、镜像与旋转构图
  @Trace lensSlot: LensSlot = 'wide';
  @Trace opticalZoom: number = 1.0;
  @Trace aeAfLocked: boolean = false;
  @Trace hwEvBias: number = 0.0;
  @Trace focusMode: FocusModeKind = 'af';
  @Trace focusNorm: number = 0.35;
  @Trace mirror: boolean = false;
  @Trace rotateStep: number = 0;
  @Trace zoomRatio: number = 1.0;
  @Trace panX: number = 0.0;
  @Trace panY: number = 0.0;

  // 2. 真 GPU 神经网络人像背景 + 人物描边 + 美颜塑形（磨皮/美白/瘦脸/大眼）+ 人脸特效
  @Trace bgMode: number = 0;         // 0=原背景, 1=浅景深, 2=隐私虚化, 3=虚拟绿幕, 4=棚拍背景
  @Trace bgOutlinePct: number = 0;   // 0..100 人物抠像边缘描边宽度
  @Trace bgOutlineColorIdx: number = 0; // 0..5 描边颜色索引
  @Trace spotlightPct: number = 0;
  @Trace retouchPct: number = 0;     // 磨皮柔肤 0..100
  @Trace beautyWhitenPct: number = 0;// 自然美白 0..100
  @Trace beautySlimPct: number = 0;  // 自然瘦脸 0..100
  @Trace beautyEyePct: number = 0;   // 自然大眼 0..100
  @Trace hairColorId: number = 0;    // 0=原发, 1..8=AI 实时染发潮色
  @Trace hairIntensityPct: number = 82; // 0..100 染发显色强度
  @Trace effectId: number = 0;       // 0=原画, 1=人脸跟随, 2=Emoji遮脸, 3=大头, 4=背景黑白, 5=8-Bit, 6=素描
  @Trace emojiFaceIdx: number = 0;

  // 3. 3D .cube LUT 专业调色与 10 项苹果风轮盘调校
  @Trace lutPreset: number = 0;
  @Trace customLutTitle: string = '';
  @Trace activeLutAssetId: string = '';
  @Trace defaultLutAssetId: string = 'kodak';
  @Trace lutIntensityPct: number = 85;
  @Trace exposureEv: number = 0.0;
  @Trace wbTempPct: number = 0;
  @Trace wbTintPct: number = 0;
  @Trace brightnessPct: number = 0;
  @Trace hueDeg: number = 0;
  @Trace saturationPct: number = 100;
  @Trace vibrancePct: number = 0;
  @Trace contrastPct: number = 100;
  @Trace gammaPct: number = 100;
  @Trace sharpnessPct: number = 10;

  // 4. Canvas 风格场景模板与可拖拽编辑图层
  @Trace activeSceneId: string = 'blank';
  @Trace customScenes: SceneTemplateItem[] = [];
  @Trace selectedLayer: CanvasLayerKind = 'card';
  @Trace selectedCustomLayerId: string = '';
  @Trace customLayers: CustomCanvasLayer[] = [];
  @Trace showCameraLayer: boolean = true;
  @Trace showBackgroundLayer: boolean = true;
  @Trace logoAssetReady: boolean = false;
  // 相机主体层
  @Trace camX: number = 0.0;
  @Trace camY: number = 0.0;
  @Trace camW: number = 1.0;
  @Trace camH: number = 1.0;
  @Trace camOpacityPct: number = 100;
  @Trace cornerRadiusPx: number = 0;
  @Trace borderWidthPx: number = 0;
  @Trace borderColorIdx: number = 0;
  // 背景层
  @Trace canvasBgStyle: number = 1; // 0=暗调模糊原画, 1=棚拍渐变纯色, 2=自定义图片, 3=绿幕
  @Trace studioBgIdx: number = 0;
  @Trace hasCustomBg: boolean = false;
  // 文字/名片图层（支持 Canvas 直接拖拽 + 改字 + 改色 + 缩放）
  @Trace showLiveBadge: boolean = false;
  @Trace isPro: boolean = false;
  @Trace showWatermark: boolean = true;
  @Trace showSpeakerCard: boolean = false;
  @Trace speakerName: string = '棱镜工作室';
  @Trace speakerTitle: string = 'HarmonyOS 独立开发 · LIVE';
  @Trace cardX: number = 0.06;
  @Trace cardY: number = 0.80;
  @Trace cardScale: number = 1.0;
  @Trace cardAccentIdx: number = 2; // Amber
  // 贴纸图层（支持 Canvas 直接拖拽 + 换贴纸 + 缩放）
  @Trace showSticker: boolean = false;
  @Trace stickerIdx: number = 0;
  @Trace stickerX: number = 0.78;
  @Trace stickerY: number = 0.16;
  @Trace stickerScale: number = 1.0;
  // Logo 图层（支持 Canvas 直接拖拽 + 缩放 + 透明度）
  @Trace hasCustomLogo: boolean = false;
  @Trace logoX: number = 0.06;
  @Trace logoY: number = 0.05;
  @Trace logoScale: number = 1.0;
  @Trace logoOpacityPct: number = 95;

  async init(ctx: common.UIAbilityContext): Promise<void> {
    this.abilityCtx = ctx;
    this.restoringPrefs = true;
    try {
      this.prefs = await preferences.getPreferences(ctx, AppConstants.PREFS_NAME);
      this.privacyAccepted = Boolean(await this.prefs.get('privacyAccepted', false));
      // 仅在用户已明确同意隐私政策后，在首帧前同步检查权限状态
      if (this.privacyAccepted) {
        this.checkPermissionsSync();
      } else {
        this.hasCameraPermission = false;
      }
      this.presetId = String(await this.prefs.get('presetId', 'v_1080p60'));
      this.streamPort = Number(await this.prefs.get('streamPort', AppConstants.DEFAULT_STREAM_PORT));
      this.speakerName = String(await this.prefs.get('speakerName', this.speakerName));
      this.speakerTitle = String(await this.prefs.get('speakerTitle', this.speakerTitle));
      this.obsHost = String(await this.prefs.get('obsHost', ''));
      this.obsPort = Number(await this.prefs.get('obsPort', AppConstants.DEFAULT_OBS_WS_PORT));
      const legacyGuide = Number(await this.prefs.get('gridGuide', 0));
      this.gridGuideGrid = Boolean(await this.prefs.get('gridGuideGrid', legacyGuide === 1));
      this.gridGuideFilm = Boolean(await this.prefs.get('gridGuideFilm', legacyGuide === 2));
      this.gridGuideCross = Boolean(await this.prefs.get('gridGuideCross', legacyGuide === 3));
      this.autoHideControls = Boolean(await this.prefs.get('autoHideControls', true));
      this.doubleTapFlip = Boolean(await this.prefs.get('doubleTapFlip', true));
      this.dimAfterStream = Boolean(await this.prefs.get('dimAfterStream', true));
      this.dimDelaySec = Number(await this.prefs.get('dimDelaySec', 60));
      this.isPro = Boolean(await this.prefs.get('proUnlocked', false));

      const rawSnapshot = String(await this.prefs.get('studioSnapshotJson', ''));
      const rawScenes = String(await this.prefs.get('customScenesJson', ''));
      const rawRecent = String(await this.prefs.get('recentComputersJson', ''));
      if (rawRecent.length > 2) {
        this.restoreRecentComputers(rawRecent);
      }
      if (rawScenes.length > 2) {
        this.restoreCustomScenes(rawScenes);
      }
      if (rawSnapshot.length > 2) {
        this.restoreStudioSnapshot(rawSnapshot);
      }
      if (this.lutPreset < 0) {
        this.restoreSavedCustomCubeFile();
      }
    } catch (_e) {
    } finally {
      this.restoringPrefs = false;
      this.privacyChecked = true;
    }

    void this.loadWatermarkLogo();
    await this.restorePersistedImageAssets();
    await this.loadBrandLogoForWeb();
    await this.loadBundledAiSegModel();
    await this.loadBundledHairSegModel();
    await this.loadBundledFaceLandmarkModel();

    if (!this.privacyAccepted) {
      this.hasCameraPermission = false;
      return;
    }

    this.refreshLanIp();
    void this.syncProEntitlementSilent();
    await this.checkPermissionsOnly();
    this.pushWebStudioState();
    if (this.hasCameraPermission && this.previewSurfaceId && !this.isStreaming) {
      await this.restartCameraPipeline();
    }
    this.startTelemetryAndRemotePoll();
    this.refreshDimSchedule();
  }

  async acceptPrivacy(): Promise<void> {
    this.privacyAccepted = true;
    try {
      if (!this.prefs && this.abilityCtx) {
        this.prefs = await preferences.getPreferences(this.abilityCtx, AppConstants.PREFS_NAME);
      }
      if (this.prefs) {
        await this.prefs.put('privacyAccepted', true);
        await this.prefs.flush();
      }
    } catch (_e) {}
    this.checkPermissionsSync();
    this.refreshLanIp();
    void this.syncProEntitlementSilent();
    this.pushWebStudioState();
    this.startTelemetryAndRemotePoll();
    this.refreshDimSchedule();
    if (this.hasCameraPermission && this.previewSurfaceId && !this.isStreaming) {
      await this.restartCameraPipeline();
    }
  }

  declinePrivacy(): void {
    this.privacyAccepted = false;
    this.hasCameraPermission = false;
    this.abilityCtx?.terminateSelf().catch(() => {});
  }

  private async loadBrandLogoForWeb(): Promise<void> {
    if (!this.abilityCtx) {
      return;
    }
    try {
      const pngBytes = await this.abilityCtx.resourceManager.getMediaByName('ic_brand_cam');
      if (pngBytes && pngBytes.byteLength > 64) {
        nativeStreamer.setBrandLogoPng(pngBytes);
      }
    } catch (_e) {}
  }

  pushWebStudioState(): void {
    try {
      const scenesBrief: WebSceneBrief[] = [];
      for (let i = 0; i < this.customScenes.length; i++) {
        scenesBrief.push({ id: this.customScenes[i].id, name: this.customScenes[i].name });
      }
      const dims = this.overlayAspectSize();
      const st: Record<string, Object> = {
        'presetId': this.presetId,
        'lensSlot': this.lensSlot,
        'isFrozen': this.isFrozen,
        'audioEnabled': this.audioEnabled,
        'audioGainPct': this.audioGainPct,
        'audioNoiseReduction': this.audioNoiseReduction,
        'mirror': this.mirror,
        'rotateStep': this.rotateStep,
        'zoomRatio': this.zoomRatio,
        'panX': this.panX,
        'panY': this.panY,
        'bgMode': this.bgMode,
        'bgOutlinePct': this.bgOutlinePct,
        'bgOutlineColorIdx': this.bgOutlineColorIdx,
        'spotlightPct': this.spotlightPct,
        'retouchPct': this.retouchPct,
        'beautyWhitenPct': this.beautyWhitenPct,
        'beautySlimPct': this.beautySlimPct,
        'beautyEyePct': this.beautyEyePct,
        'hairColorId': this.hairColorId,
        'hairIntensityPct': this.hairIntensityPct,
        'effectId': this.effectId,
        'emojiFaceIdx': this.emojiFaceIdx,
        'lutPreset': this.lutPreset,
        'activeLutAssetId': this.activeLutAssetId,
        'customLutTitle': this.customLutTitle,
        'lutIntensityPct': this.lutIntensityPct,
        'exposureEv': this.exposureEv,
        'wbTempPct': this.wbTempPct,
        'wbTintPct': this.wbTintPct,
        'brightnessPct': this.brightnessPct,
        'hueDeg': this.hueDeg,
        'saturationPct': this.saturationPct,
        'vibrancePct': this.vibrancePct,
        'contrastPct': this.contrastPct,
        'gammaPct': this.gammaPct,
        'sharpnessPct': this.sharpnessPct,
        'activeSceneId': this.activeSceneId,
        'customScenes': scenesBrief,
        'selectedLayer': this.selectedLayer,
        'selectedCustomLayerId': this.selectedCustomLayerId,
        'showCameraLayer': this.showCameraLayer,
        'showBackgroundLayer': this.showBackgroundLayer,
        'showLiveBadge': this.showLiveBadge,
        'isPro': this.isPro,
        'showWatermark': !this.isPro || this.showWatermark,
        'showSpeakerCard': this.showSpeakerCard,
        'speakerName': this.speakerName,
        'speakerTitle': this.speakerTitle,
        'cardX': this.cardX,
        'cardY': this.cardY,
        'cardScale': this.cardScale,
        'cardAccentIdx': this.cardAccentIdx,
        'showSticker': this.showSticker,
        'stickerIdx': this.stickerIdx,
        'stickerX': this.stickerX,
        'stickerY': this.stickerY,
        'stickerScale': this.stickerScale,
        'logoAssetReady': this.logoAssetReady,
        'hasCustomLogo': this.hasCustomLogo,
        'logoX': this.logoX,
        'logoY': this.logoY,
        'logoScale': this.logoScale,
        'logoOpacityPct': this.logoOpacityPct,
        'hasCustomBg': this.hasCustomBg,
        'camX': this.camX,
        'camY': this.camY,
        'camW': this.camW,
        'camH': this.camH,
        'camOpacityPct': this.camOpacityPct,
        'cornerRadiusPx': this.cornerRadiusPx,
        'borderWidthPx': this.borderWidthPx,
        'borderColorIdx': this.borderColorIdx,
        'canvasBgStyle': this.canvasBgStyle,
        'studioBgIdx': this.studioBgIdx,
        'customLayers': this.customLayers,
        'ovW': dims[0],
        'ovH': dims[1]
      };
      nativeStreamer.setStudioStateJson(JSON.stringify(st));
    } catch (_e) {}
  }

  private buildStudioSnapshotJson(): string {
    const snap: Record<string, Object> = {
      'lensSlot': this.lensSlot,
      'bitrateCapMbps': this.bitrateCapMbps,
      'mirror': this.mirror,
      'rotateStep': this.rotateStep,
      'zoomRatio': this.zoomRatio,
      'panX': this.panX,
      'panY': this.panY,
      'audioGainPct': this.audioGainPct,
      'audioNoiseReduction': this.audioNoiseReduction,
      'bgMode': this.bgMode,
      'bgOutlinePct': this.bgOutlinePct,
      'bgOutlineColorIdx': this.bgOutlineColorIdx,
      'spotlightPct': this.spotlightPct,
      'retouchPct': this.retouchPct,
      'beautyWhitenPct': this.beautyWhitenPct,
      'beautySlimPct': this.beautySlimPct,
      'beautyEyePct': this.beautyEyePct,
      'hairColorId': this.hairColorId,
      'hairIntensityPct': this.hairIntensityPct,
      'effectId': this.effectId,
      'emojiFaceIdx': this.emojiFaceIdx,
      'lutPreset': this.lutPreset,
      'customLutTitle': this.customLutTitle,
      'activeLutAssetId': this.activeLutAssetId,
      'defaultLutAssetId': this.defaultLutAssetId,
      'lutIntensityPct': this.lutIntensityPct,
      'exposureEv': this.exposureEv,
      'wbTempPct': this.wbTempPct,
      'wbTintPct': this.wbTintPct,
      'brightnessPct': this.brightnessPct,
      'hueDeg': this.hueDeg,
      'saturationPct': this.saturationPct,
      'vibrancePct': this.vibrancePct,
      'contrastPct': this.contrastPct,
      'gammaPct': this.gammaPct,
      'sharpnessPct': this.sharpnessPct,
      'activeSceneId': this.activeSceneId,
      'camX': this.camX,
      'camY': this.camY,
      'camW': this.camW,
      'camH': this.camH,
      'camOpacityPct': this.camOpacityPct,
      'cornerRadiusPx': this.cornerRadiusPx,
      'borderWidthPx': this.borderWidthPx,
      'borderColorIdx': this.borderColorIdx,
      'canvasBgStyle': this.canvasBgStyle,
      'studioBgIdx': this.studioBgIdx,
      'showLiveBadge': this.showLiveBadge,
      'showWatermark': this.showWatermark,
      'showSpeakerCard': this.showSpeakerCard,
      'cardX': this.cardX,
      'cardY': this.cardY,
      'cardScale': this.cardScale,
      'cardAccentIdx': this.cardAccentIdx,
      'showSticker': this.showSticker,
      'stickerIdx': this.stickerIdx,
      'stickerX': this.stickerX,
      'stickerY': this.stickerY,
      'stickerScale': this.stickerScale,
      'logoX': this.logoX,
      'logoY': this.logoY,
      'logoScale': this.logoScale,
      'logoOpacityPct': this.logoOpacityPct,
      'hasCustomLogo': this.hasCustomLogo,
      'hasCustomBg': this.hasCustomBg,
      'showCameraLayer': this.showCameraLayer,
      'showBackgroundLayer': this.showBackgroundLayer,
      'customLayers': this.customLayers
    };
    return JSON.stringify(snap);
  }

  private restoreStudioSnapshot(raw: string): void {
    try {
      const m = JSON.parse(raw) as Record<string, Object>;
      const str = (k: string, d: string): string => typeof m[k] === 'string' ? (m[k] as string) : d;
      const num = (k: string, d: number): number => typeof m[k] === 'number' ? (m[k] as number) : d;
      const boo = (k: string, d: boolean): boolean => typeof m[k] === 'boolean' ? (m[k] as boolean) : d;

      const ls = str('lensSlot', 'wide');
      if (ls === 'ultra' || ls === 'wide' || ls === 'macro' || ls === 'front') {
        this.lensSlot = ls;
      }
      this.mirror = boo('mirror', false);
      this.rotateStep = num('rotateStep', 0);
      this.zoomRatio = num('zoomRatio', 1.0);
      this.panX = num('panX', 0.0);
      this.panY = num('panY', 0.0);
      this.audioGainPct = num('audioGainPct', 100);
      this.audioNoiseReduction = boo('audioNoiseReduction', false);
      this.bgMode = num('bgMode', 0);
      this.bgOutlinePct = num('bgOutlinePct', 0);
      this.bgOutlineColorIdx = num('bgOutlineColorIdx', 0);
      this.spotlightPct = num('spotlightPct', 0);
      this.retouchPct = num('retouchPct', 0);
      this.beautyWhitenPct = num('beautyWhitenPct', 0);
      this.beautySlimPct = num('beautySlimPct', 0);
      this.beautyEyePct = num('beautyEyePct', 0);
      this.hairColorId = Math.max(0, Math.min(AppConstants.HAIR_COLOR_PRESETS.length - 1, Math.round(num('hairColorId', 0))));
      this.hairIntensityPct = Math.max(0, Math.min(100, Math.round(num('hairIntensityPct', 82))));
      this.effectId = num('effectId', 0);
      this.emojiFaceIdx = num('emojiFaceIdx', 0);
      this.lutPreset = num('lutPreset', 0);
      this.customLutTitle = str('customLutTitle', '');
      this.activeLutAssetId = this.lutPreset < 0 ? str('activeLutAssetId', '') : '';
      this.defaultLutAssetId = str('defaultLutAssetId', 'kodak');
      this.lutIntensityPct = num('lutIntensityPct', 85);
      this.exposureEv = num('exposureEv', 0.0);
      this.wbTempPct = num('wbTempPct', 0);
      this.wbTintPct = num('wbTintPct', 0);
      this.brightnessPct = num('brightnessPct', 0);
      this.hueDeg = num('hueDeg', 0);
      this.saturationPct = num('saturationPct', 100);
      this.vibrancePct = num('vibrancePct', 0);
      this.contrastPct = num('contrastPct', 100);
      this.gammaPct = num('gammaPct', 100);
      this.sharpnessPct = num('sharpnessPct', 10);
      this.activeSceneId = str('activeSceneId', 'blank');
      this.camX = num('camX', 0.0);
      this.camY = num('camY', 0.0);
      this.camW = num('camW', 1.0);
      this.camH = num('camH', 1.0);
      this.camOpacityPct = num('camOpacityPct', 100);
      this.cornerRadiusPx = num('cornerRadiusPx', 0);
      this.borderWidthPx = num('borderWidthPx', 0);
      this.borderColorIdx = num('borderColorIdx', 0);
      this.canvasBgStyle = num('canvasBgStyle', 1);
      this.studioBgIdx = num('studioBgIdx', 0);
      this.showLiveBadge = boo('showLiveBadge', false);
      this.showWatermark = boo('showWatermark', true);
      this.showSpeakerCard = boo('showSpeakerCard', false);
      this.cardX = num('cardX', 0.06);
      this.cardY = num('cardY', 0.66);
      this.cardScale = num('cardScale', 1.0);
      this.cardAccentIdx = num('cardAccentIdx', 2);
      this.showSticker = boo('showSticker', false);
      this.stickerIdx = num('stickerIdx', 0);
      this.stickerX = num('stickerX', 0.78);
      this.stickerY = num('stickerY', 0.16);
      this.stickerScale = num('stickerScale', 1.0);
      this.logoX = num('logoX', 0.06);
      this.logoY = num('logoY', 0.05);
      this.logoScale = num('logoScale', 1.0);
      this.logoOpacityPct = num('logoOpacityPct', 95);
      this.hasCustomLogo = boo('hasCustomLogo', false);
      this.hasCustomBg = boo('hasCustomBg', false);
      this.showCameraLayer = boo('showCameraLayer', true);
      this.showBackgroundLayer = boo('showBackgroundLayer', true);
      const rawLayers = m['customLayers'];
      if (Array.isArray(rawLayers)) {
        this.customLayers = this.sanitizeCustomLayers(rawLayers as CustomCanvasLayer[]);
      }
    } catch (_e) {}
  }

  private saveCustomCubeToSandbox(cubeText: string): void {
    if (!this.abilityCtx) return;
    try {
      const p = `${this.abilityCtx.filesDir}/saved_custom.cube`;
      const f = fs.openSync(p, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
      fs.writeSync(f.fd, cubeText);
      fs.closeSync(f);
    } catch (_e) {}
  }

  private persistImageAsset(uri: string, fileName: string): void {
    if (!this.abilityCtx) {
      return;
    }
    try {
      const dest = `${this.abilityCtx.filesDir}/${fileName}`;
      const src = fs.openSync(uri, fs.OpenMode.READ_ONLY);
      try {
        fs.copyFileSync(src.fd, dest);
      } finally {
        fs.closeSync(src);
      }
    } catch (_e) {}
  }

  private removeImageAsset(fileName: string): void {
    if (!this.abilityCtx) {
      return;
    }
    try {
      const dest = `${this.abilityCtx.filesDir}/${fileName}`;
      fs.unlinkSync(dest);
    } catch (_e) {}
  }

  private assetPath(fileName: string): string {
    return this.abilityCtx ? `${this.abilityCtx.filesDir}/${fileName}` : '';
  }

  private restoreLogoFromSandbox(): void {
    const path = this.assetPath('custom_logo.bin');
    if (!path) {
      return;
    }
    try {
      if (!fs.accessSync(path)) {
        this.logoAssetReady = false;
        this.hasCustomLogo = false;
        return;
      }
      const file = fs.openSync(path, fs.OpenMode.READ_ONLY);
      const imgSrc = image.createImageSource(file.fd);
      imgSrc.createPixelMap({ desiredSize: { width: 192, height: 192 } }).then((pm: image.PixelMap) => {
        fs.closeSync(file);
        if (this.logoPreview) {
          try { this.logoPreview.release(); } catch (_e) {}
        }
        this.logoPreview = pm;
        this.logoAssetReady = true;
        this.rebuildOverlayLayer();
      }).catch(() => {
        try { fs.closeSync(file); } catch (_e) {}
      });
      this.logoAssetReady = true;
    } catch (_e) {
      this.logoAssetReady = false;
    }
  }

  private restoreBackgroundFromSandbox(): void {
    const path = this.assetPath('custom_bg.bin');
    if (!path) {
      return;
    }
    try {
      if (!fs.accessSync(path)) {
        this.hasCustomBg = false;
        if (this.canvasBgStyle === 2) {
          this.canvasBgStyle = 1;
        }
        return;
      }
      const file = fs.openSync(path, fs.OpenMode.READ_ONLY);
      const imgSrc = image.createImageSource(file.fd);
      const dims = this.overlayAspectSize();
      const w = dims[0];
      const h = dims[1];
      const fullPromise = imgSrc.createPixelMap({
        desiredSize: { width: w, height: h },
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      });
      const previewPromise = imgSrc.createPixelMap({
        desiredSize: { width: 96, height: 96 },
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      });
      Promise.all([fullPromise, previewPromise]).then((maps: image.PixelMap[]) => {
        fs.closeSync(file);
        const pm = maps[0];
        if (this.backgroundPreview) {
          try { this.backgroundPreview.release(); } catch (_e) {}
        }
        this.backgroundPreview = maps[1];
        const buf = new ArrayBuffer(w * h * 4);
        pm.readPixelsToBuffer(buf).then(() => {
          pm.release();
          nativeStreamer.setCustomBgRgba(w, h, buf);
          this.hasCustomBg = true;
          this.syncGpuParams();
        }).catch(() => {
          try { pm.release(); } catch (_e) {}
        });
      }).catch(() => {
        try { fs.closeSync(file); } catch (_e) {}
      });
      this.hasCustomBg = true;
    } catch (_e) {
      this.hasCustomBg = false;
    }
  }

  private async restorePersistedImageAssets(): Promise<void> {
    this.restoreLogoFromSandbox();
    this.restoreBackgroundFromSandbox();
  }

  private restoreSavedCustomCubeFile(): void {
    if (!this.abilityCtx) return;
    try {
      const p = `${this.abilityCtx.filesDir}/saved_custom.cube`;
      if (!fs.accessSync(p)) {
        this.lutPreset = 0;
        this.activeLutAssetId = '';
        this.customLutTitle = '';
        return;
      }
      const f = fs.openSync(p, fs.OpenMode.READ_ONLY);
      const stat = fs.statSync(f.fd);
      const buf = new ArrayBuffer(Math.min(stat.size, 4 * 1024 * 1024));
      fs.readSync(f.fd, buf);
      fs.closeSync(f);
      const text = util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(buf));
      const title = nativeStreamer.loadCubeLut(text);
      if (!title) {
        this.lutPreset = 0;
        this.activeLutAssetId = '';
        this.customLutTitle = '';
      }
    } catch (_e) {
      this.lutPreset = 0;
      this.activeLutAssetId = '';
      this.customLutTitle = '';
    }
  }

  scheduleSavePrefs(): void {
    if (this.restoringPrefs || !this.prefs) {
      return;
    }
    clearTimeout(this.saveDebounceTimer);
    this.saveDebounceTimer = setTimeout(() => {
      this.savePrefs();
    }, 260);
  }

  async shareConnectInfoToComputer(): Promise<void> {
    const ctx = this.abilityCtx;
    if (!ctx) {
      this.copyToClipboard(this.flvStreamUrl, 'OBS 推流地址');
      return;
    }
    try {
      const content =
        `【棱镜相机 · 电脑接入地址】\n` +
        `OBS 媒体源地址：\n${this.flvStreamUrl}\n\n` +
        `电脑浏览器实时控台：\n${this.webStudioUrl}`;
      const sharedData = new systemShare.SharedData({
        utd: utd.UniformDataType.PLAIN_TEXT,
        title: '棱镜相机 OBS 接入地址',
        content: content
      });
      const ctrl = new systemShare.ShareController(sharedData);
      await ctrl.show(ctx, {
        previewMode: systemShare.SharePreviewMode.DEFAULT,
        selectionMode: systemShare.SelectionMode.SINGLE
      });
    } catch (_e) {
      this.copyToClipboard(this.flvStreamUrl, 'OBS 推流地址');
    }
  }

  private async loadBundledAiSegModel(): Promise<void> {
    if (this.aiModelLoaded || !this.abilityCtx) {
      return;
    }
    try {
      const modelBytes = await this.abilityCtx.resourceManager.getRawFileContent('models/selfie_seg.pnn');
      if (modelBytes && modelBytes.byteLength > 1024) {
        this.aiModelLoaded = nativeStreamer.loadAiSegModel(modelBytes);
      }
    } catch (_e) {}
  }

  private async loadBundledHairSegModel(): Promise<void> {
    if (this.hairModelLoaded || !this.abilityCtx) {
      return;
    }
    try {
      const modelBytes = await this.abilityCtx.resourceManager.getRawFileContent('models/hair_seg.pnn');
      if (modelBytes && modelBytes.byteLength > 1024) {
        this.hairModelLoaded = nativeStreamer.loadHairSegModel(modelBytes);
      }
    } catch (_e) {}
  }

  private async loadBundledFaceLandmarkModel(): Promise<void> {
    if (this.faceLandmarkModelLoaded || !this.abilityCtx) {
      return;
    }
    try {
      const param = await this.abilityCtx.resourceManager.getRawFileContent('models/face_landmark.param');
      const bin = await this.abilityCtx.resourceManager.getRawFileContent('models/face_landmark.bin');
      if (param && bin && param.byteLength > 128 && bin.byteLength > 1024) {
        this.faceLandmarkModelLoaded = nativeStreamer.loadFaceLandmarkModel(param, bin);
      }
    } catch (_e) {}
  }

  async savePrefs(): Promise<void> {
    if (!this.prefs) {
      return;
    }
    try {
      await this.prefs.put('presetId', this.presetId);
      await this.prefs.put('streamPort', this.streamPort);
      await this.prefs.put('speakerName', this.speakerName);
      await this.prefs.put('speakerTitle', this.speakerTitle);
      await this.prefs.put('obsHost', this.obsHost);
      await this.prefs.put('obsPort', this.obsPort);
      await this.prefs.put('gridGuideGrid', this.gridGuideGrid);
      await this.prefs.put('gridGuideFilm', this.gridGuideFilm);
      await this.prefs.put('gridGuideCross', this.gridGuideCross);
      await this.prefs.put('autoHideControls', this.autoHideControls);
      await this.prefs.put('doubleTapFlip', this.doubleTapFlip);
      await this.prefs.put('dimAfterStream', this.dimAfterStream);
      await this.prefs.put('dimDelaySec', this.dimDelaySec);
      await this.prefs.put('studioSnapshotJson', this.buildStudioSnapshotJson());
      await this.prefs.put('customScenesJson', JSON.stringify(this.customScenes));
      await this.prefs.put('recentComputersJson', JSON.stringify(this.recentComputers));
      await this.prefs.flush();
    } catch (_e) {}
  }

  showToast(msg: string): void {
    this.toastMessage = msg;
    setTimeout(() => {
      if (this.toastMessage === msg) {
        this.toastMessage = '';
      }
    }, 2400);
  }

  refreshLanIp(): void {
    if (!this.privacyAccepted) {
      this.lanIp = '127.0.0.1';
      return;
    }
    try {
      const ipNum = wifiManager.getIpInfo().ipAddress;
      if (ipNum && ipNum !== 0) {
        this.lanIp = `${(ipNum >>> 24) & 0xFF}.${(ipNum >>> 16) & 0xFF}.${(ipNum >>> 8) & 0xFF}.${ipNum & 0xFF}`;
        return;
      }
    } catch (_e) {}
    this.lanIp = '127.0.0.1';
  }

  get flvStreamUrl(): string {
    return `http://${this.lanIp}:${this.streamPort}/live.flv`;
  }

  get h264StreamUrl(): string {
    return `http://${this.lanIp}:${this.streamPort}/live.h264`;
  }

  get webStudioUrl(): string {
    return `http://${this.lanIp}:${this.streamPort}/studio`;
  }

  get activePreset(): StreamPresetSpec {
    const found = AppConstants.STREAM_PRESETS.find((p: StreamPresetSpec): boolean => p.id === this.presetId);
    return found || AppConstants.STREAM_PRESETS[0];
  }

  get effectiveBitrateMbps(): number {
    return this.bitrateCapMbps > 0 ? this.bitrateCapMbps : this.activePreset.bitrate / 1000000;
  }

  private overlayAspectSize(): number[] {
    const p = this.activePreset;
    const maxSide = Math.max(p.width, p.height);
    // 1:1 物理输出像素渲染叠加层（最高 1920 长边），杜绝小图拉伸导致文字发糊！
    const cap = 1920;
    const scale = maxSide > cap ? cap / maxSide : 1;
    return [Math.max(1, Math.round(p.width * scale)), Math.max(1, Math.round(p.height * scale))];
  }

  get overlayRenderSize(): number[] {
    return this.overlayAspectSize();
  }

  get hudSpecLabel(): string {
    const p = this.activePreset;
    const shortSide = Math.min(p.width, p.height);
    const res = shortSide >= 2160 ? '4K' : `${shortSide}p`;
    return `${p.aspect} · ${res}`;
  }

  get activeLutLabel(): string {
    if (this.lutPreset < 0) {
      return this.customLutTitle || '自定义 .cube';
    }
    const found = AppConstants.LUT_PRESETS.find((l): boolean => l.id === this.lutPreset);
    return found ? found.name : '原片';
  }

  get framingModified(): boolean {
    return this.mirror || this.rotateStep > 0 || this.zoomRatio > 1.02 || this.isFrozen;
  }

  get portraitModified(): boolean {
    return this.bgMode > 0 || this.bgOutlinePct > 0 || this.spotlightPct > 0 ||
      this.retouchPct > 0 || this.beautyWhitenPct > 0 || this.beautySlimPct > 0 ||
      this.beautyEyePct > 0 || this.hairColorId > 0 || this.effectId > 0;
  }

  get isAiSynthesisActive(): boolean {
    if (!this.gpuAvailable) {
      return false;
    }
    const segActive = this.aiSegAvailable && (this.bgMode > 0 || this.spotlightPct > 0 || this.effectId === 4);
    const hairActive = this.hairSegAvailable && this.hairColorId > 0;
    const beautyActive = this.retouchPct > 0 || this.beautyWhitenPct > 0 ||
      this.beautySlimPct > 0 || this.beautyEyePct > 0;
    const faceEffectActive = this.effectId === 2 || this.effectId === 3;
    return segActive || hairActive || beautyActive || faceEffectActive;
  }

  get colorModified(): boolean {
    return this.lutPreset !== 0 || Math.abs(this.exposureEv) > 0.05 || this.wbTempPct !== 0 ||
      this.contrastPct !== 100 || this.saturationPct !== 100;
  }

  get guideLabel(): string {
    const parts: string[] = [];
    if (this.gridGuideGrid) parts.push('九宫格');
    if (this.gridGuideFilm) parts.push('2.35:1');
    if (this.gridGuideCross) parts.push('中心十字');
    if (parts.length === 0) return '关闭';
    if (parts.length === 1) return parts[0];
    return `${parts.length} 项`;
  }

  resetGuides(): void {
    this.gridGuideGrid = false;
    this.gridGuideFilm = false;
    this.gridGuideCross = false;
    this.savePrefs();
  }

  openFramingGuides(): void {
    if (!this.gpuAvailable) {
      return;
    }
    this.framingTab = 1;
    this.navStack.clear();
    this.hudVisible = true;
    this.activeModal = 'framing';
  }

  get layersModified(): boolean {
    return this.activeSceneId !== 'blank' || this.showSpeakerCard || this.showLiveBadge ||
      this.showSticker || this.hasCustomLogo || this.cornerRadiusPx > 0 || this.customLayers.length > 0;
  }

  copyToClipboard(text: string, label: string): void {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setData(data);
      this.showToast(`已复制${label}`);
    } catch (_e) {
      this.showToast(text);
    }
  }

  private checkPermissionsSync(): void {
    if (!this.abilityCtx) {
      return;
    }
    try {
      const atMgr = abilityAccessCtrl.createAtManager();
      const tokenId = this.abilityCtx.applicationInfo.accessTokenId;
      const camGrant = atMgr.checkAccessTokenSync(tokenId, 'ohos.permission.CAMERA');
      this.hasCameraPermission = (camGrant === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED);
      const micGrant = atMgr.checkAccessTokenSync(tokenId, 'ohos.permission.MICROPHONE');
      this.hasMicPermission = (micGrant === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED);
    } catch (_e) {}
    this.permissionChecked = true;
  }

  private async checkPermissionsOnly(): Promise<void> {
    if (!this.abilityCtx) {
      return;
    }
    try {
      const atMgr = abilityAccessCtrl.createAtManager();
      const tokenId = this.abilityCtx.applicationInfo.accessTokenId;
      const camGrant = await atMgr.checkAccessToken(tokenId, 'ohos.permission.CAMERA');
      this.hasCameraPermission = (camGrant === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED);
      const micGrant = await atMgr.checkAccessToken(tokenId, 'ohos.permission.MICROPHONE');
      this.hasMicPermission = (micGrant === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED);
    } catch (_e) {}
    this.permissionChecked = true;
  }

  async requestCameraAndStart(surfaceId?: string): Promise<void> {
    if (surfaceId) {
      this.previewSurfaceId = surfaceId;
    }
    if (!this.privacyAccepted || !this.abilityCtx) {
      return;
    }
    try {
      const atMgr = abilityAccessCtrl.createAtManager();
      const res = await atMgr.requestPermissionsFromUser(this.abilityCtx, ['ohos.permission.CAMERA']);
      const granted = res.authResults.length > 0 && res.authResults[0] === 0;
      this.hasCameraPermission = granted;
      if (!granted) {
        this.showToast('需要相机权限才能开启取景与 OBS 推流');
        return;
      }
      await this.restartCameraPipeline();
    } catch (_e) {
      this.showToast('相机权限申请失败');
    }
  }

  async toggleAudioOutput(enable: boolean): Promise<void> {
    if (!enable) {
      nativeStreamer.setAudioEnabled(false);
      this.audioEnabled = false;
      this.audioLevel = 0;
      this.pushWebStudioState();
      this.showToast('已静音麦克风输出');
      return;
    }
    if (!this.privacyAccepted || !this.abilityCtx) {
      return;
    }
    if (!this.hasMicPermission) {
      try {
        const atMgr = abilityAccessCtrl.createAtManager();
        const res = await atMgr.requestPermissionsFromUser(this.abilityCtx, ['ohos.permission.MICROPHONE']);
        this.hasMicPermission = res.authResults.length > 0 && res.authResults[0] === 0;
      } catch (_e) {
        this.hasMicPermission = false;
      }
      if (!this.hasMicPermission) {
        this.audioEnabled = false;
        this.pushWebStudioState();
        this.showToast('未授予麦克风权限');
        return;
      }
    }
    nativeStreamer.setAudioGain(this.audioGainPct / 100);
    nativeStreamer.setAudioNoiseReduction(this.audioNoiseReduction);
    const ok = nativeStreamer.setAudioEnabled(true);
    this.audioEnabled = ok;
    this.pushWebStudioState();
    this.showToast(ok ? '已开启麦克风音频输出至 OBS' : '麦克风启动失败');
  }

  setBitrateCapMbps(mbps: number): void {
    this.bitrateCapMbps = Math.max(2, Math.min(60, Math.round(mbps)));
    if (this.isStreaming) {
      nativeStreamer.updateBitrate(Math.round(this.bitrateCapMbps * 1000000));
    }
    this.scheduleSavePrefs();
  }

  updateAudioGain(pct: number): void {
    this.audioGainPct = Math.max(0, Math.min(200, Math.round(pct)));
    nativeStreamer.setAudioGain(this.audioGainPct / 100);
    this.pushWebStudioState();
    this.scheduleSavePrefs();
  }


  audioInputLabel(device: audio.AudioDeviceDescriptor): string {
    if (device.deviceType === audio.DeviceType.MIC) return '机身麦克风';
    if (device.deviceType === audio.DeviceType.WIRED_HEADSET) return '有线耳机麦克风';
    if (device.deviceType === audio.DeviceType.BLUETOOTH_SCO ||
      device.deviceType === audio.DeviceType.BLUETOOTH_A2DP) return '蓝牙麦克风';
    if (device.deviceType === audio.DeviceType.USB_HEADSET ||
      device.deviceType === audio.DeviceType.USB_DEVICE) return 'USB 麦克风';
    return device.name && device.name.length > 0 ? device.name : '外部麦克风';
  }

  async refreshAudioInputLabel(): Promise<void> {
    try {
      const mgr = audio.getAudioManager();
      let device: audio.AudioDeviceDescriptor | undefined = undefined;
      try {
        const selected = mgr.getSessionManager().getSelectedMediaInputDevice();
        if (selected && selected.deviceType !== audio.DeviceType.INVALID) {
          device = selected;
        }
      } catch (_e) {}
      if (!device) {
        try {
          const preferred = await mgr.getRoutingManager().getPreferredInputDeviceForCapturerInfo({
            source: audio.SourceType.SOURCE_TYPE_MIC,
            capturerFlags: 0
          });
          if (preferred && preferred.length > 0) {
            device = preferred[0];
          }
        } catch (_e) {}
      }
      this.audioInputName = device ? this.audioInputLabel(device) : '系统默认';
    } catch (_e) {
      this.audioInputName = '系统默认';
    }
  }

  async listAudioInputDevices(): Promise<audio.AudioDeviceDescriptor[]> {
    try {
      return audio.getAudioManager().getRoutingManager().getAvailableDevices(audio.DeviceUsage.MEDIA_INPUT_DEVICES);
    } catch (_e) {
      return [];
    }
  }

  async selectAudioInput(device: audio.AudioDeviceDescriptor): Promise<boolean> {
    try {
      const mgr = audio.getAudioManager();
      let applied = false;
      try {
        const enhance = mgr.getDeviceEnhanceManager();
        if (enhance.isEnhancedRoutingSupported()) {
          await enhance.selectInputDevice(device);
          applied = true;
        }
      } catch (_e) {}
      if (!applied) {
        await mgr.getSessionManager().selectMediaInputDevice(device);
      }
      this.audioInputName = this.audioInputLabel(device);
      if (this.audioEnabled) {
        nativeStreamer.setAudioEnabled(false);
        nativeStreamer.setAudioEnabled(true);
      }
      this.showToast(`输入源：${this.audioInputName}`);
      return true;
    } catch (_e) {
      this.showToast('暂不可用');
      return false;
    }
  }

  setAudioNoiseReduction(enabled: boolean): void {
    this.audioNoiseReduction = enabled;
    nativeStreamer.setAudioNoiseReduction(enabled);
    this.pushWebStudioState();
    this.scheduleSavePrefs();
  }

  onXComponentReady(surfaceId: string): void {
    this.previewSurfaceId = surfaceId;
    if (this.surfaceStartTimer >= 0) {
      clearTimeout(this.surfaceStartTimer);
      this.surfaceStartTimer = -1;
    }
    if (!this.privacyAccepted || !this.hasCameraPermission || this.pausedForScanner) {
      return;
    }
    // 首次进入时 XComponent 的表面刚创建，给窗口和 surface 一点稳定时间再起管线。
    this.surfaceStartTimer = setTimeout(() => {
      this.surfaceStartTimer = -1;
      if (this.privacyAccepted && this.hasCameraPermission && !this.pausedForScanner && this.previewSurfaceId.length > 0) {
        this.restartCameraPipeline();
      }
    }, 250);
  }

  async pauseCameraForScanner(): Promise<void> {
    if (this.previewBlackout) {
      this.exitPreviewBlackout();
    }
    this.pausedForScanner = true;
    await this.cameraService.stopPipeline(false);
  }

  async resumeCameraAfterScanner(): Promise<void> {
    if (!this.pausedForScanner) {
      return;
    }
    this.pausedForScanner = false;
    if (this.hasCameraPermission && this.previewSurfaceId) {
      await this.restartCameraPipeline();
    }
  }

  async pauseStudioOutput(): Promise<void> {
    if (this.studioOutputStopped) {
      return;
    }
    if (this.previewBlackout) {
      this.exitPreviewBlackout();
    }
    this.studioOutputStopped = true;
    await this.cameraService.stopPipeline(false);
    this.isStreaming = false;
  }

  async resumeStudioOutput(): Promise<void> {
    if (!this.studioOutputStopped) {
      return;
    }
    this.studioOutputStopped = false;
    await this.restartCameraPipeline();
  }

  restartCameraPipeline(): Promise<void> {
    if (this.surfaceStartTimer >= 0) {
      clearTimeout(this.surfaceStartTimer);
      this.surfaceStartTimer = -1;
    }
    this.pipelineRestartPending = true;
    this.pipelineTask = this.pipelineTask.then(
      (): Promise<void> => this.drainPipelineRestarts(),
      (): Promise<void> => this.drainPipelineRestarts()
    );
    return this.pipelineTask;
  }

  private async drainPipelineRestarts(): Promise<void> {
    if (!this.pipelineRestartPending) {
      return;
    }
    this.pipelineRestartPending = false;
    await this.restartCameraPipelineNow();
  }

  private async restartCameraPipelineNow(): Promise<void> {
    if (!this.privacyAccepted || !this.abilityCtx || !this.previewSurfaceId || !this.hasCameraPermission) {
      return;
    }
    try {
      await this.loadBundledAiSegModel();
      await this.loadBundledHairSegModel();
      this.refreshLanIp();
      const ok = await this.cameraService.startDualPipeline(
        this.abilityCtx,
        this.previewSurfaceId,
        this.lensSlot,
        this.activePreset,
        this.streamPort
      );
      this.isStreaming = ok;
      nativeStreamer.setPreviewEnabled(!this.previewBlackout);
      if (ok && this.bitrateCapMbps > 0) {
        nativeStreamer.updateBitrate(Math.round(this.bitrateCapMbps * 1000000));
      }
      this.isSimulatorPreview = this.cameraService.isSimulatorNoCamera;
      this.gpuAvailable = this.cameraService.isHardwareGpuAvailable;
      this.hasFaceDetection = this.cameraService.caps.hasFaceDetection;
      this.opticalZoom = this.cameraService.getOpticalZoom();
      this.aeAfLocked = false;

      const st = nativeStreamer.getStreamStats();
      this.aiSegAvailable = st.aiSegAvailable;
      this.hairSegAvailable = st.hairSegAvailable;
      if (st.gpuRenderer) {
        this.gpuRenderer = st.gpuRenderer;
      }
      if (this.gpuAvailable) {
        this.syncGpuParams();
        this.rebuildOverlayLayer();
        this.rebuildFaceSticker();
      }
    } catch (_e) {
      this.isStreaming = false;
    }
  }

  onAppForeground(): void {
    if (!this.privacyAccepted || !this.abilityCtx || this.pausedForScanner) {
      return;
    }
    this.checkPermissionsSync();
    if (!this.hasCameraPermission || !this.previewSurfaceId || this.studioOutputStopped) {
      return;
    }
    this.restartCameraPipeline();
  }

  onAppBackground(): void {
    if (this.previewBlackout) {
      this.exitPreviewBlackout();
    }
    this.clearDimTimer();
  }

  enterPreviewBlackout(): void {
    if (this.previewBlackout || !this.hasCameraPermission) {
      return;
    }
    if (!this.isStreaming) {
      this.showToast('请先开始输出');
      return;
    }
    this.previewBlackout = true;
    this.closeModal();
    this.hudVisible = false;
    this.clearDimTimer();
    this.screenDimmed = false;
    nativeStreamer.setPreviewEnabled(false);
    this.showToast('预览已关闭，轻触屏幕恢复');
    if (this.blackoutDimTimer >= 0) {
      clearTimeout(this.blackoutDimTimer);
    }
    this.blackoutDimTimer = setTimeout(() => {
      this.blackoutDimTimer = -1;
      if (this.previewBlackout) {
        this.applyWindowBrightness(0.0);
      }
    }, 2200);
  }

  exitPreviewBlackout(): void {
    if (!this.previewBlackout) {
      return;
    }
    if (this.blackoutDimTimer >= 0) {
      clearTimeout(this.blackoutDimTimer);
      this.blackoutDimTimer = -1;
    }
    this.previewBlackout = false;
    nativeStreamer.setPreviewEnabled(true);
    this.applyWindowBrightness(-1.0);
    this.refreshDimSchedule();
  }

  /**
   * 关键体验优化：后置 0.6x / 1x / 3.5x 之间直接走逻辑多摄硬件平滑变焦，零重启、零黑屏、零卡顿！
   * 仅前后摄像头切换时重启 Session。
   */
  async switchLens(slot: LensSlot): Promise<void> {
    if (this.lensSlot === slot) {
      return;
    }
    const wasFront = (this.lensSlot === 'front');
    const willBeFront = (slot === 'front');
    this.lensSlot = slot;
    this.pushWebStudioState();
    this.scheduleSavePrefs();
    if (!wasFront && !willBeFront && this.isStreaming && !this.isSimulatorPreview) {
      this.opticalZoom = this.cameraService.applyLensMode(slot, true);
      return;
    }
    await this.restartCameraPipeline();
  }

  setPinchOpticalZoom(ratio: number): void {
    if (this.lensSlot === 'front') {
      this.zoomRatio = Math.max(1.0, Math.min(3.0, ratio));
      this.syncGpuParams();
      return;
    }
    this.opticalZoom = this.cameraService.setOpticalZoom(ratio, false);
    if (this.opticalZoom < 0.85) {
      this.lensSlot = 'ultra';
    } else if (this.opticalZoom >= 2.8) {
      this.lensSlot = 'macro';
    } else {
      this.lensSlot = 'wide';
    }
  }

  focusAt(normX: number, normY: number): void {
    this.aeAfLocked = false;
    this.hwEvBias = 0.0;
    this.cameraService.focusAndMeterAt(normX, normY);
    this.cameraService.setHardwareExposureBias(0.0);
  }

  adjustHardwareEv(bias: number): void {
    this.hwEvBias = this.cameraService.setHardwareExposureBias(bias);
  }

  toggleAeAfLock(): void {
    this.aeAfLocked = !this.aeAfLocked;
    this.cameraService.setAeAfLocked(this.aeAfLocked);
    this.showToast(this.aeAfLocked ? '已锁定曝光与对焦' : '已恢复自动曝光与对焦');
  }

  openModal(kind: ActiveModalKind): void {
    const gpuModals: ActiveModalKind[] = ['framing', 'portrait', 'color', 'layers'];
    if (gpuModals.includes(kind) && !this.gpuAvailable) {
      return;
    }
    if (kind === 'framing') {
      this.framingTab = 0;
    }
    this.hudVisible = true;
    this.activeModal = (this.activeModal === kind) ? 'none' : kind;
    this.refreshDimSchedule();
  }

  closeModal(): void {
    this.activeModal = 'none';
    this.refreshDimSchedule();
  }

  async selectPreset(spec: StreamPresetSpec): Promise<void> {
    if (this.presetId === spec.id) {
      return;
    }
    this.presetId = spec.id;
    this.bitrateCapMbps = 0;
    this.pushWebStudioState();
    await this.savePrefs();
    await this.restartCameraPipeline();
    this.showToast(`输出已切换：${spec.shortLabel}`);
  }

  toggleFreeze(): void {
    this.isFrozen = !this.isFrozen;
    nativeStreamer.setFreezeFrame(this.isFrozen);
    this.pushWebStudioState();
    this.showToast(this.isFrozen ? 'OBS 画面已定格' : '已恢复实时推流');
  }

  toggleMirror(): void {
    this.mirror = !this.mirror;
    this.syncGpuParams();
  }

  rotate90(): void {
    this.rotateStep = (this.rotateStep + 1) % 4;
    this.syncGpuParams();
  }

  resetFraming(): void {
    this.mirror = false;
    this.rotateStep = 0;
    this.zoomRatio = 1.0;
    this.panX = 0.0;
    this.panY = 0.0;
    this.isFrozen = false;
    nativeStreamer.setFreezeFrame(false);
    this.syncGpuParams();
  }

  resetLutToDefault(): void {
    this.lutIntensityPct = 85;
    const asset = AppConstants.LUT_ASSETS.find((a): boolean => a.id === this.defaultLutAssetId);
    if (asset) {
      this.loadLutAssetById(asset.id, false);
    } else {
      this.lutPreset = 0;
      this.customLutTitle = '';
      this.activeLutAssetId = '';
      this.syncGpuParams();
    }
  }

  clearCustomLutAsset(): void {
    if (this.abilityCtx) {
      try {
        fs.unlinkSync(`${this.abilityCtx.filesDir}/saved_custom.cube`);
      } catch (_e) {}
    }
    this.lutPreset = 0;
    this.customLutTitle = '';
    this.activeLutAssetId = '';
    this.syncGpuParams();
    this.showToast('已移除自定义 LUT');
  }

  setDefaultLutAsset(id: string): void {
    const asset = AppConstants.LUT_ASSETS.find((a): boolean => a.id === id);
    if (!asset) {
      return;
    }
    this.defaultLutAssetId = id;
    this.scheduleSavePrefs();
    this.showToast(`默认 LUT：${asset.name}`);
  }

  resetPortraitBackground(): void {
    this.bgMode = 0;
    this.bgOutlinePct = 0;
    this.bgOutlineColorIdx = 0;
    this.spotlightPct = 0;
    this.syncGpuParams();
  }

  resetColorAdjustments(): void {
    this.exposureEv = 0.0;
    this.wbTempPct = 0;
    this.wbTintPct = 0;
    this.brightnessPct = 0;
    this.hueDeg = 0;
    this.saturationPct = 100;
    this.vibrancePct = 0;
    this.contrastPct = 100;
    this.gammaPct = 100;
    this.sharpnessPct = 10;
    this.syncGpuParams();
  }

  getColorWheelValue(key: string): number {
    if (key === 'exposureEv') return Math.round(this.exposureEv * 10);
    if (key === 'wbTempPct') return this.wbTempPct;
    if (key === 'wbTintPct') return this.wbTintPct;
    if (key === 'brightnessPct') return this.brightnessPct;
    if (key === 'contrastPct') return this.contrastPct;
    if (key === 'saturationPct') return this.saturationPct;
    if (key === 'vibrancePct') return this.vibrancePct;
    if (key === 'hueDeg') return this.hueDeg;
    if (key === 'gammaPct') return this.gammaPct;
    if (key === 'sharpnessPct') return this.sharpnessPct;
    return 0;
  }

  setColorWheelValue(key: string, val: number): void {
    if (key === 'exposureEv') this.exposureEv = Math.round(val) / 10;
    else if (key === 'wbTempPct') this.wbTempPct = Math.round(val);
    else if (key === 'wbTintPct') this.wbTintPct = Math.round(val);
    else if (key === 'brightnessPct') this.brightnessPct = Math.round(val);
    else if (key === 'contrastPct') this.contrastPct = Math.round(val);
    else if (key === 'saturationPct') this.saturationPct = Math.round(val);
    else if (key === 'vibrancePct') this.vibrancePct = Math.round(val);
    else if (key === 'hueDeg') this.hueDeg = Math.round(val);
    else if (key === 'gammaPct') this.gammaPct = Math.round(val);
    else if (key === 'sharpnessPct') this.sharpnessPct = Math.round(val);
    this.syncGpuParams();
  }

  toggleFixedLayerVisibility(kind: CanvasLayerKind): void {
    if (kind === 'card') {
      const on = this.showSpeakerCard || this.showLiveBadge;
      this.showSpeakerCard = !on;
      this.showLiveBadge = !on;
      this.rebuildOverlayLayer();
    } else if (kind === 'sticker') {
      this.showSticker = !this.showSticker;
      this.rebuildOverlayLayer();
    } else if (kind === 'logo') {
      if (!this.logoAssetReady) {
        return;
      }
      this.hasCustomLogo = !this.hasCustomLogo;
      this.rebuildOverlayLayer();
    } else if (kind === 'camera') {
      this.showCameraLayer = !this.showCameraLayer;
      this.syncGpuParams();
    } else if (kind === 'background') {
      this.showBackgroundLayer = !this.showBackgroundLayer;
      this.syncGpuParams();
    }
  }

  hapticTick(intervalMs: number = 28): void {
    const now = Date.now();
    if (now - this.lastHapticAt < intervalMs) {
      return;
    }
    this.lastHapticAt = now;
    try {
      vibrator.startVibration({ type: 'time', duration: 7 }, { id: 0, usage: 'touch' }).catch(() => {});
    } catch (_e) {}
  }

  resetAllStudioEffects(): void {
    this.resetFraming();
    this.bgMode = 0;
    this.bgOutlinePct = 0;
    this.bgOutlineColorIdx = 0;
    this.spotlightPct = 0;
    this.retouchPct = 0;
    this.beautyWhitenPct = 0;
    this.beautySlimPct = 0;
    this.beautyEyePct = 0;
    this.hairColorId = 0;
    this.hairIntensityPct = 82;
    this.lutPreset = 0;
    this.customLutTitle = '';
    this.activeLutAssetId = '';
    this.lutIntensityPct = 85;
    this.effectId = 0;
    this.showSticker = false;
    this.customLayers = [];
    this.selectedCustomLayerId = '';
    this.resetColorAdjustments();
    this.applySceneTemplate(AppConstants.SCENE_TEMPLATES[0]);
    this.resetLutToDefault();
    this.savePrefs();
    this.showToast('全部画面效果已恢复默认');
  }

  syncGpuParams(): void {
    this.scheduleSavePrefs();
    this.pushWebStudioState();
    if (!this.gpuAvailable) {
      return;
    }
    const bgSw: StudioBgSwatch = AppConstants.STUDIO_BG_SWATCHES[this.studioBgIdx] || AppConstants.STUDIO_BG_SWATCHES[0];
    const bdrSw: AccentColorSwatch = AppConstants.ACCENT_SWATCHES[this.borderColorIdx] || AppConstants.ACCENT_SWATCHES[0];
    const outSw: AccentColorSwatch = AppConstants.ACCENT_SWATCHES[this.bgOutlineColorIdx] || AppConstants.ACCENT_SWATCHES[0];
    const hairSw: HairColorPreset = AppConstants.HAIR_COLOR_PRESETS[this.hairColorId] || AppConstants.HAIR_COLOR_PRESETS[0];
    const payload: GpuStudioParamsInput = {
      mirror: this.mirror,
      rotateStep: this.rotateStep,
      zoom: this.zoomRatio,
      panX: this.panX,
      panY: this.panY,
      bgMode: this.aiSegAvailable ? this.bgMode : 0,
      bgOutline: this.aiSegAvailable ? (this.bgOutlinePct / 100) : 0,
      outlineR: outSw.r,
      outlineG: outSw.g,
      outlineB: outSw.b,
      spotlight: this.aiSegAvailable ? (this.spotlightPct / 100) : 0,
      retouch: this.retouchPct / 100,
      beautyWhiten: this.beautyWhitenPct / 100,
      beautySlim: this.beautySlimPct / 100,
      beautyEye: this.beautyEyePct / 100,
      hairColorId: this.hairSegAvailable ? hairSw.id : 0,
      hairIntensity: this.hairSegAvailable ? (this.hairIntensityPct / 100) : 0,
      hairR: hairSw.r,
      hairG: hairSw.g,
      hairB: hairSw.b,
      hairBleach: hairSw.bleach,
      lutPreset: this.lutPreset,
      lutIntensity: this.lutIntensityPct / 100,
      effectId: (this.effectId === 4 && !this.aiSegAvailable) ? 0 : this.effectId,
      exposureEv: this.exposureEv,
      wbTemp: this.wbTempPct / 100,
      wbTint: this.wbTintPct / 100,
      brightness: this.brightnessPct / 100,
      hueDeg: this.hueDeg,
      saturation: this.saturationPct / 100,
      vibrance: this.vibrancePct / 100,
      contrast: this.contrastPct / 100,
      gamma: this.gammaPct / 100,
      sharpness: this.sharpnessPct / 100,
      camX: this.camX,
      camY: this.camY,
      camW: this.camW,
      camH: this.camH,
      camOpacity: this.showCameraLayer ? this.camOpacityPct / 100 : 0,
      cornerRadiusPx: this.cornerRadiusPx,
      borderWidthPx: this.borderWidthPx,
      borderR: bdrSw.r,
      borderG: bdrSw.g,
      borderB: bdrSw.b,
      canvasBgStyle: this.showBackgroundLayer ? this.canvasBgStyle : 4,
      bgColorAR: bgSw.rA,
      bgColorAG: bgSw.gA,
      bgColorAB: bgSw.bA,
      bgColorBR: bgSw.rB,
      bgColorBG: bgSw.gB,
      bgColorBB: bgSw.bB
    };
    nativeStreamer.updateStudioParams(payload);
    if (this.isAiSynthesisActive !== this.lastAiLabelActive) {
      this.rebuildOverlayLayer();
    }
  }

  /**
   * 渲染高清 Emoji 人脸遮挡贴纸纹理上传至 GPU（Emoji Face 特效用）
   */
  rebuildFaceSticker(): void {
    if (!this.gpuAvailable) {
      return;
    }
    try {
      const side = 192;
      const settings = new RenderingContextSettings(true);
      const ctx = new OffscreenCanvasRenderingContext2D(side, side, settings, LengthMetricsUnit.PX);
      ctx.clearRect(0, 0, side, side);
      const emoji = AppConstants.EMOJI_FACES[this.emojiFaceIdx] || '😎';
      ctx.font = '136px sans-serif';
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.fillText(emoji, side / 2, side / 2 + 8);
      const imgData = ctx.getImageData(0, 0, side, side);
      nativeStreamer.setFaceStickerRgba(imgData.width, imgData.height, imgData.data.buffer);
    } catch (_e) {}
  }

  selectEmojiFace(idx: number): void {
    this.emojiFaceIdx = Math.max(0, Math.min(AppConstants.EMOJI_FACES.length - 1, idx));
    this.effectId = 2;
    this.rebuildFaceSticker();
    this.syncGpuParams();
  }

  private cloneCustomLayer(layer: CustomCanvasLayer): CustomCanvasLayer {
    return {
      id: layer.id,
      kind: layer.kind,
      visible: layer.visible,
      x: layer.x,
      y: layer.y,
      scale: layer.scale,
      text: layer.text,
      subtext: layer.subtext,
      accentIdx: layer.accentIdx,
      emojiIdx: layer.emojiIdx
    };
  }

  private sanitizeCustomLayers(raw: CustomCanvasLayer[]): CustomCanvasLayer[] {
    const out: CustomCanvasLayer[] = [];
    const maxCount = Math.min(raw.length, 30);
    for (let i = 0; i < maxCount; i++) {
      const l = raw[i];
      if (!l) {
        continue;
      }
      const kind = l.kind === 'sticker' ? 'sticker' : 'text';
      const x = typeof l.x === 'number' ? Math.max(0.02, Math.min(0.98, l.x)) : 0.5;
      const y = typeof l.y === 'number' ? Math.max(0.02, Math.min(0.98, l.y)) : 0.5;
      const scale = typeof l.scale === 'number' ? Math.max(0.5, Math.min(2.4, l.scale)) : 1.0;
      out.push({
        id: typeof l.id === 'string' && l.id.length > 0 ? l.id : `custom_${i}`,
        kind: kind,
        visible: l.visible !== false,
        x: x,
        y: y,
        scale: scale,
        text: typeof l.text === 'string' ? l.text : '',
        subtext: typeof l.subtext === 'string' ? l.subtext : '',
        accentIdx: typeof l.accentIdx === 'number' ? Math.max(0, Math.min(AppConstants.ACCENT_SWATCHES.length - 1, Math.round(l.accentIdx))) : 2,
        emojiIdx: typeof l.emojiIdx === 'number' ? Math.max(0, Math.min(AppConstants.CANVAS_STICKERS.length - 1, Math.round(l.emojiIdx))) : 0
      });
    }
    return out;
  }

  private restoreCustomScenes(raw: string): void {
    try {
      const parsed = JSON.parse(raw) as SceneTemplateItem[];
      if (!Array.isArray(parsed)) {
        return;
      }
      const out: SceneTemplateItem[] = [];
      for (let i = 0; i < parsed.length; i++) {
        const scene = parsed[i];
        if (!scene || typeof scene.id !== 'string' || !scene.id.startsWith('custom_')) {
          continue;
        }
        out.push(scene);
      }
      this.customScenes = out;
    } catch (_e) {}
  }

  get allScenes(): SceneTemplateItem[] {
    return AppConstants.SCENE_TEMPLATES.concat(this.customScenes);
  }

  get activeCustomSceneName(): string {
    for (let i = 0; i < this.customScenes.length; i++) {
      if (this.customScenes[i].id === this.activeSceneId) {
        return this.customScenes[i].name;
      }
    }
    return '';
  }

  get selectedCustomLayer(): CustomCanvasLayer | undefined {
    if (this.selectedCustomLayerId.length === 0) {
      return undefined;
    }
    return this.customLayers.find((l): boolean => l.id === this.selectedCustomLayerId);
  }

  private captureSceneLayout(id: string, name: string, thumbA: string, thumbB: string, isCustom: boolean): SceneTemplateItem {
    const layers: CustomCanvasLayer[] = [];
    for (let i = 0; i < this.customLayers.length; i++) {
      layers.push(this.cloneCustomLayer(this.customLayers[i]));
    }
    return {
      id: id,
      name: name,
      subtitle: isCustom ? '自定义布局' : '当前布局',
      thumbA: thumbA,
      thumbB: thumbB,
      isCustom: isCustom,
      camX: this.camX,
      camY: this.camY,
      camW: this.camW,
      camH: this.camH,
      camOpacityPct: this.camOpacityPct,
      cornerRadiusPx: this.cornerRadiusPx,
      borderWidthPx: this.borderWidthPx,
      borderColorIdx: this.borderColorIdx,
      canvasBgStyle: this.showBackgroundLayer ? this.canvasBgStyle : 4,
      studioBgIdx: this.studioBgIdx,
      showLiveBadge: this.showLiveBadge,
      showSpeakerCard: this.showSpeakerCard,
      speakerName: this.speakerName,
      speakerTitle: this.speakerTitle,
      cardX: this.cardX,
      cardY: this.cardY,
      cardScale: this.cardScale,
      cardAccentIdx: this.cardAccentIdx,
      showSticker: this.showSticker,
      stickerIdx: this.stickerIdx,
      stickerX: this.stickerX,
      stickerY: this.stickerY,
      stickerScale: this.stickerScale,
      hasCustomLogo: this.hasCustomLogo,
      logoX: this.logoX,
      logoY: this.logoY,
      logoScale: this.logoScale,
      logoOpacityPct: this.logoOpacityPct,
      hasCustomBg: this.hasCustomBg,
      showCameraLayer: this.showCameraLayer,
      showBackgroundLayer: this.showBackgroundLayer,
      customLayers: layers
    };
  }

  saveCurrentAsScene(name: string): void {
    const count = this.customScenes.length + 1;
    const id = `custom_${Date.now()}_${count}`;
    const title = name.trim().length > 0 ? name.trim() : `自定义场景 ${count}`;
    const scene = this.captureSceneLayout(id, title, Colors.swatchVioletA, Colors.swatchVioletB, true);
    this.customScenes = this.customScenes.concat([scene]);
    this.activeSceneId = id;
    this.pushWebStudioState();
    this.savePrefs();
    this.showToast('已保存为自定义场景');
  }

  updateCustomScene(id: string): void {
    let found: SceneTemplateItem | undefined = undefined;
    for (let i = 0; i < this.customScenes.length; i++) {
      if (this.customScenes[i].id === id) {
        found = this.customScenes[i];
        break;
      }
    }
    if (!found) {
      return;
    }
    const scene = this.captureSceneLayout(found.id, found.name, found.thumbA, found.thumbB, true);
    const next: SceneTemplateItem[] = [];
    for (let i = 0; i < this.customScenes.length; i++) {
      next.push(this.customScenes[i].id === id ? scene : this.customScenes[i]);
    }
    this.customScenes = next;
    this.activeSceneId = id;
    this.pushWebStudioState();
    this.savePrefs();
    this.showToast('已更新自定义场景');
  }

  renameCustomScene(id: string, name: string): void {
    const title = name.trim();
    if (title.length === 0) {
      return;
    }
    const next: SceneTemplateItem[] = [];
    for (let i = 0; i < this.customScenes.length; i++) {
      const s = this.customScenes[i];
      if (s.id === id) {
        const renamed: SceneTemplateItem = {
          id: s.id, name: title, subtitle: s.subtitle, thumbA: s.thumbA, thumbB: s.thumbB,
          isCustom: true, camX: s.camX, camY: s.camY, camW: s.camW, camH: s.camH,
          camOpacityPct: s.camOpacityPct, cornerRadiusPx: s.cornerRadiusPx, borderWidthPx: s.borderWidthPx,
          borderColorIdx: s.borderColorIdx, canvasBgStyle: s.canvasBgStyle, studioBgIdx: s.studioBgIdx,
          showLiveBadge: s.showLiveBadge, showSpeakerCard: s.showSpeakerCard, speakerName: s.speakerName,
          speakerTitle: s.speakerTitle, cardX: s.cardX, cardY: s.cardY, cardScale: s.cardScale,
          cardAccentIdx: s.cardAccentIdx, showSticker: s.showSticker, stickerIdx: s.stickerIdx,
          stickerX: s.stickerX, stickerY: s.stickerY, stickerScale: s.stickerScale,
          hasCustomLogo: s.hasCustomLogo, logoX: s.logoX, logoY: s.logoY, logoScale: s.logoScale,
          logoOpacityPct: s.logoOpacityPct, hasCustomBg: s.hasCustomBg, customLayers: s.customLayers
        };
        next.push(renamed);
      } else {
        next.push(s);
      }
    }
    this.customScenes = next;
    this.pushWebStudioState();
    this.savePrefs();
  }

  deleteCustomScene(id: string): void {
    const next: SceneTemplateItem[] = [];
    for (let i = 0; i < this.customScenes.length; i++) {
      if (this.customScenes[i].id !== id) {
        next.push(this.customScenes[i]);
      }
    }
    this.customScenes = next;
    if (this.activeSceneId === id) {
      this.activeSceneId = 'blank';
    }
    this.pushWebStudioState();
    this.savePrefs();
    this.showToast('已删除自定义场景');
  }

  applySceneTemplate(tpl: SceneTemplateItem): void {
    this.activeSceneId = tpl.id;
    this.selectedCustomLayerId = '';
    this.camX = tpl.camX;
    this.camY = tpl.camY;
    this.camW = tpl.camW;
    this.camH = tpl.camH;
    this.camOpacityPct = tpl.camOpacityPct !== undefined ? tpl.camOpacityPct : 100;
    this.cornerRadiusPx = tpl.cornerRadiusPx;
    this.borderWidthPx = tpl.borderWidthPx;
    this.borderColorIdx = tpl.borderColorIdx !== undefined ? tpl.borderColorIdx : 0;
    this.canvasBgStyle = tpl.canvasBgStyle;
    this.studioBgIdx = tpl.studioBgIdx !== undefined ? tpl.studioBgIdx : 0;
    this.showCameraLayer = tpl.showCameraLayer !== undefined ? tpl.showCameraLayer : true;
    this.showBackgroundLayer = tpl.showBackgroundLayer !== undefined ? tpl.showBackgroundLayer : true;

    if (tpl.isCustom) {
      this.showLiveBadge = tpl.showLiveBadge === true;
      this.showSpeakerCard = tpl.showSpeakerCard === true;
      if (tpl.speakerName !== undefined) this.speakerName = tpl.speakerName;
      if (tpl.speakerTitle !== undefined) this.speakerTitle = tpl.speakerTitle;
      this.cardX = tpl.cardX !== undefined ? tpl.cardX : 0.06;
      this.cardY = tpl.cardY !== undefined ? tpl.cardY : 0.66;
      this.cardScale = tpl.cardScale !== undefined ? tpl.cardScale : 1.0;
      this.cardAccentIdx = tpl.cardAccentIdx !== undefined ? tpl.cardAccentIdx : 2;
      this.showSticker = tpl.showSticker === true;
      this.stickerIdx = tpl.stickerIdx !== undefined ? tpl.stickerIdx : 0;
      this.stickerX = tpl.stickerX !== undefined ? tpl.stickerX : 0.78;
      this.stickerY = tpl.stickerY !== undefined ? tpl.stickerY : 0.16;
      this.stickerScale = tpl.stickerScale !== undefined ? tpl.stickerScale : 1.0;
      this.hasCustomLogo = tpl.hasCustomLogo === true;
      this.logoX = tpl.logoX !== undefined ? tpl.logoX : 0.06;
      this.logoY = tpl.logoY !== undefined ? tpl.logoY : 0.05;
      this.logoScale = tpl.logoScale !== undefined ? tpl.logoScale : 1.0;
      this.logoOpacityPct = tpl.logoOpacityPct !== undefined ? tpl.logoOpacityPct : 95;
      this.hasCustomBg = tpl.hasCustomBg === true;
    } else {
      if (tpl.id === 'podcast') {
        this.cardAccentIdx = 2;
        this.showLiveBadge = true;
        this.showSpeakerCard = true;
        this.cardX = 0.06;
        this.cardY = 0.66;
        this.showSticker = false;
      } else if (tpl.id === 'meet') {
        this.cardAccentIdx = 1;
        this.showLiveBadge = false;
        this.showSpeakerCard = true;
        this.cardX = 0.05;
        this.cardY = 0.06;
        this.showSticker = false;
      } else if (tpl.id === 'presentation') {
        this.cardAccentIdx = 1;
        this.showLiveBadge = true;
        this.showSpeakerCard = true;
        this.cardX = 0.06;
        this.cardY = 0.08;
        this.showSticker = false;
      } else {
        this.showLiveBadge = false;
        this.showSpeakerCard = false;
        this.showSticker = false;
      }
    }

    const layers: CustomCanvasLayer[] = [];
    if (tpl.isCustom && tpl.customLayers !== undefined) {
      for (let i = 0; i < tpl.customLayers.length; i++) {
        layers.push(this.cloneCustomLayer(tpl.customLayers[i]));
      }
    }
    this.customLayers = this.sanitizeCustomLayers(layers);

    this.syncGpuParams();
    this.rebuildOverlayLayer();
  }

  addCustomTextLayer(): void {
    const id = `layer_${Date.now()}_t${this.customLayers.length}`;
    const layer: CustomCanvasLayer = {
      id: id,
      kind: 'text',
      visible: true,
      x: 0.12,
      y: 0.28,
      scale: 1.0,
      text: '自定义文字',
      subtext: '',
      accentIdx: 2,
      emojiIdx: 0
    };
    this.customLayers = this.customLayers.concat([layer]);
    this.selectedCustomLayerId = id;
    this.rebuildOverlayLayer();
  }

  addCustomStickerLayer(): void {
    const id = `layer_${Date.now()}_s${this.customLayers.length}`;
    const layer: CustomCanvasLayer = {
      id: id,
      kind: 'sticker',
      visible: true,
      x: 0.5,
      y: 0.4,
      scale: 1.0,
      text: '',
      subtext: '',
      accentIdx: 0,
      emojiIdx: 0
    };
    this.customLayers = this.customLayers.concat([layer]);
    this.selectedCustomLayerId = id;
    this.rebuildOverlayLayer();
  }

  private replaceCustomLayer(updated: CustomCanvasLayer): void {
    const next: CustomCanvasLayer[] = [];
    for (let i = 0; i < this.customLayers.length; i++) {
      next.push(this.customLayers[i].id === updated.id ? updated : this.customLayers[i]);
    }
    this.customLayers = next;
  }

  updateCustomTextLayer(id: string, text: string, subtext: string, accentIdx: number): void {
    const found = this.customLayers.find((l): boolean => l.id === id);
    if (!found) {
      return;
    }
    const next = this.cloneCustomLayer(found);
    next.text = text;
    next.subtext = subtext;
    next.accentIdx = Math.max(0, Math.min(AppConstants.ACCENT_SWATCHES.length - 1, accentIdx));
    this.replaceCustomLayer(next);
    this.rebuildOverlayLayer();
  }

  updateCustomTextContent(id: string, text: string, subtext: string): void {
    const found = this.customLayers.find((l): boolean => l.id === id);
    if (!found) {
      return;
    }
    found.text = text;
    found.subtext = subtext;
    this.rebuildOverlayLayer();
  }

  updateCustomStickerLayer(id: string, emojiIdx: number): void {
    const found = this.customLayers.find((l): boolean => l.id === id);
    if (!found) {
      return;
    }
    const next = this.cloneCustomLayer(found);
    next.emojiIdx = Math.max(0, Math.min(AppConstants.CANVAS_STICKERS.length - 1, emojiIdx));
    this.replaceCustomLayer(next);
    this.rebuildOverlayLayer();
  }

  setCustomLayerScale(id: string, scale: number): void {
    const found = this.customLayers.find((l): boolean => l.id === id);
    if (!found) {
      return;
    }
    const next = this.cloneCustomLayer(found);
    next.scale = Math.max(0.55, Math.min(2.2, scale));
    this.replaceCustomLayer(next);
    this.scheduleOverlayLayer();
  }

  toggleCustomLayerVisibility(id: string): void {
    const found = this.customLayers.find((l): boolean => l.id === id);
    if (!found) {
      return;
    }
    const next = this.cloneCustomLayer(found);
    next.visible = !next.visible;
    this.replaceCustomLayer(next);
    this.rebuildOverlayLayer();
  }

  deleteCustomLayer(id: string): void {
    const next: CustomCanvasLayer[] = [];
    for (let i = 0; i < this.customLayers.length; i++) {
      if (this.customLayers[i].id !== id) {
        next.push(this.customLayers[i]);
      }
    }
    this.customLayers = next;
    if (this.selectedCustomLayerId === id) {
      this.selectedCustomLayerId = '';
    }
    this.rebuildOverlayLayer();
  }

  private clampLayerPosition(kind: string, x: number, y: number, rawScale: number): number[] {
    const dims = this.overlayAspectSize();
    const ovW = Math.max(1, dims[0]);
    const ovH = Math.max(1, dims[1]);
    const ui = Math.min(ovW, ovH) / 540.0;
    const clamp = (v: number, lo: number, hi: number): number => Math.max(lo, Math.min(hi, v));

    if (kind === 'card') {
      const sc = Math.max(0.65, Math.min(1.5, rawScale)) * ui;
      const pad = 12 * ui;
      const w = Math.min(ovW - pad * 2, 376 * sc);
      const h = 80 * sc;
      const minX = pad / ovW;
      const maxX = Math.max(minX, (ovW - w - pad) / ovW);
      const minY = pad / ovH;
      const maxY = Math.max(minY, (ovH - h - pad) / ovH);
      return [clamp(x, minX, maxX), clamp(y, minY, maxY)];
    }
    if (kind === 'custom_text') {
      const sc = Math.max(0.55, Math.min(2.2, rawScale)) * ui;
      const pad = 12 * ui;
      const w = Math.min(ovW - pad * 2, 320 * sc);
      const h = 70 * sc;
      const minX = pad / ovW;
      const maxX = Math.max(minX, (ovW - w - pad) / ovW);
      const minY = pad / ovH;
      const maxY = Math.max(minY, (ovH - h - pad) / ovH);
      return [clamp(x, minX, maxX), clamp(y, minY, maxY)];
    }
    if (kind === 'sticker' || kind === 'custom_sticker') {
      const sc = Math.max(0.55, Math.min(2.2, rawScale)) * ui;
      const half = 38 * sc;
      const minX = clamp(half / ovW, 0.04, 0.45);
      const minY = clamp(half / ovH, 0.04, 0.45);
      return [clamp(x, minX, 1.0 - minX), clamp(y, minY, 1.0 - minY)];
    }
    if (kind === 'logo') {
      const size = 80 * Math.max(0.5, Math.min(2.2, rawScale)) * ui;
      const pad = 8 * ui;
      const minX = pad / ovW;
      const maxX = Math.max(minX, (ovW - size - pad) / ovW);
      const minY = pad / ovH;
      const maxY = Math.max(minY, (ovH - size - pad) / ovH);
      return [clamp(x, minX, maxX), clamp(y, minY, maxY)];
    }
    return [
      clamp(x, 0.0, Math.max(0.0, 1.0 - this.camW)),
      clamp(y, 0.0, Math.max(0.0, 1.0 - this.camH))
    ];
  }

  /**
   * 画布直接拖拽当前选中图层（名片文字 / 贴纸 / Logo / 相机画中画窗口）
   */
  dragSelectedLayer(dxNorm: number, dyNorm: number): void {
    if (this.selectedCustomLayerId.length > 0) {
      const found = this.customLayers.find((l): boolean => l.id === this.selectedCustomLayerId);
      if (!found) {
        this.selectedCustomLayerId = '';
        return;
      }
      const next = this.cloneCustomLayer(found);
      const pos = this.clampLayerPosition(
        found.kind === 'sticker' ? 'custom_sticker' : 'custom_text',
        next.x + dxNorm,
        next.y + dyNorm,
        next.scale
      );
      next.x = pos[0];
      next.y = pos[1];
      this.replaceCustomLayer(next);
      this.scheduleOverlayLayer();
      return;
    }
    if (this.selectedLayer === 'card' && this.showSpeakerCard) {
      const pos = this.clampLayerPosition('card', this.cardX + dxNorm, this.cardY + dyNorm, this.cardScale);
      this.cardX = pos[0];
      this.cardY = pos[1];
      this.scheduleOverlayLayer();
    } else if (this.selectedLayer === 'sticker' && this.showSticker) {
      const pos = this.clampLayerPosition('sticker', this.stickerX + dxNorm, this.stickerY + dyNorm, this.stickerScale);
      this.stickerX = pos[0];
      this.stickerY = pos[1];
      this.scheduleOverlayLayer();
    } else if (this.selectedLayer === 'logo' && this.hasCustomLogo) {
      const pos = this.clampLayerPosition('logo', this.logoX + dxNorm, this.logoY + dyNorm, this.logoScale);
      this.logoX = pos[0];
      this.logoY = pos[1];
      this.scheduleOverlayLayer();
    } else if (this.selectedLayer === 'camera' && (this.camW < 0.99 || this.camH < 0.99)) {
      const pos = this.clampLayerPosition('camera', this.camX + dxNorm, this.camY + dyNorm, 1.0);
      this.camX = pos[0];
      this.camY = pos[1];
      this.syncGpuParams();
    }
  }

  setLayerPosition(customId: string, kind: string, xNorm: number, yNorm: number): void {
    if (customId.length > 0) {
      const found = this.customLayers.find((l): boolean => l.id === customId);
      if (!found) {
        return;
      }
      const next = this.cloneCustomLayer(found);
      const pos = this.clampLayerPosition(
        found.kind === 'sticker' ? 'custom_sticker' : 'custom_text',
        xNorm,
        yNorm,
        next.scale
      );
      next.x = pos[0];
      next.y = pos[1];
      this.selectedCustomLayerId = customId;
      this.replaceCustomLayer(next);
      this.rebuildOverlayLayer();
      return;
    }
    if (kind === 'card' && this.showSpeakerCard) {
      const pos = this.clampLayerPosition('card', xNorm, yNorm, this.cardScale);
      this.selectedCustomLayerId = '';
      this.selectedLayer = 'card';
      this.cardX = pos[0];
      this.cardY = pos[1];
      this.rebuildOverlayLayer();
    } else if (kind === 'sticker' && this.showSticker) {
      const pos = this.clampLayerPosition('sticker', xNorm, yNorm, this.stickerScale);
      this.selectedCustomLayerId = '';
      this.selectedLayer = 'sticker';
      this.stickerX = pos[0];
      this.stickerY = pos[1];
      this.rebuildOverlayLayer();
    } else if (kind === 'logo' && this.hasCustomLogo) {
      const pos = this.clampLayerPosition('logo', xNorm, yNorm, this.logoScale);
      this.selectedCustomLayerId = '';
      this.selectedLayer = 'logo';
      this.logoX = pos[0];
      this.logoY = pos[1];
      this.rebuildOverlayLayer();
    } else if (kind === 'camera' && (this.camW < 0.99 || this.camH < 0.99)) {
      const pos = this.clampLayerPosition('camera', xNorm, yNorm, 1.0);
      this.selectedCustomLayerId = '';
      this.selectedLayer = 'camera';
      this.camX = pos[0];
      this.camY = pos[1];
      this.syncGpuParams();
    }
  }

  scaleSelectedLayer(scaleFactor: number): void {
    if (this.selectedCustomLayerId.length > 0) {
      const found = this.customLayers.find((l): boolean => l.id === this.selectedCustomLayerId);
      if (!found) {
        this.selectedCustomLayerId = '';
        return;
      }
      const next = this.cloneCustomLayer(found);
      next.scale = Math.max(0.55, Math.min(2.2, next.scale * scaleFactor));
      this.replaceCustomLayer(next);
      this.scheduleOverlayLayer();
      return;
    }
    if (this.selectedLayer === 'card' && this.showSpeakerCard) {
      this.cardScale = Math.max(0.65, Math.min(1.5, this.cardScale * scaleFactor));
      this.scheduleOverlayLayer();
    } else if (this.selectedLayer === 'sticker' && this.showSticker) {
      this.stickerScale = Math.max(0.55, Math.min(2.2, this.stickerScale * scaleFactor));
      this.scheduleOverlayLayer();
    } else if (this.selectedLayer === 'logo' && this.hasCustomLogo) {
      this.logoScale = Math.max(0.5, Math.min(2.2, this.logoScale * scaleFactor));
      this.scheduleOverlayLayer();
    } else if (this.selectedLayer === 'camera') {
      const nw = Math.max(0.28, Math.min(1.0, this.camW * scaleFactor));
      const nh = Math.max(0.24, Math.min(1.0, this.camH * scaleFactor));
      this.camW = nw;
      this.camH = nh;
      this.camX = Math.max(0.0, Math.min(1.0 - this.camW, this.camX));
      this.camY = Math.max(0.0, Math.min(1.0 - this.camH, this.camY));
      this.syncGpuParams();
    }
  }

  /**
   * 实时 Canvas 图层合成（名片条 + LIVE 标 + 自由贴纸 + 自定义 Logo），像素级同步进 OBS 画面
   */
  scheduleOverlayLayer(): void {
    this.overlayRenderDirty = true;
    if (this.overlayRenderTimer >= 0) {
      return;
    }
    this.overlayRenderTimer = setTimeout(() => {
      this.overlayRenderTimer = -1;
      if (!this.overlayRenderDirty) {
        return;
      }
      this.overlayRenderDirty = false;
      this.rebuildOverlayLayer();
    }, 33);
  }

  flushOverlayLayer(): void {
    if (this.overlayRenderTimer >= 0) {
      clearTimeout(this.overlayRenderTimer);
      this.overlayRenderTimer = -1;
    }
    if (!this.overlayRenderDirty) {
      return;
    }
    this.overlayRenderDirty = false;
    this.rebuildOverlayLayer();
  }

  private async loadWatermarkLogo(): Promise<void> {
    if (this.watermarkLogo || !this.abilityCtx) {
      return;
    }
    try {
      const bytes = await this.abilityCtx.resourceManager.getRawFileContent('watermark_logo.png');
      const buf = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
      const src = image.createImageSource(buf);
      this.watermarkLogo = await src.createPixelMap();
      src.release();
      if (this.showWatermark && this.gpuAvailable) {
        this.rebuildOverlayLayer();
      }
    } catch (_e) {}
  }

  getAbilityContext(): common.UIAbilityContext | undefined {
    return this.abilityCtx;
  }

  private async syncProEntitlementSilent(): Promise<void> {
    const ctx = this.abilityCtx;
    if (!this.privacyAccepted || !ctx || this.isPro || !IapService.isSupported()) {
      return;
    }
    try {
      const res = await IapService.restorePurchases(ctx);
      if (res.success) {
        await this.setProActive(true);
      }
    } catch (_e) {}
  }

  async setProActive(active: boolean): Promise<void> {
    const newlyUnlocked = active && !this.isPro;
    this.isPro = active;
    if (newlyUnlocked) {
      this.showWatermark = false;
    }
    try {
      if (this.prefs) {
        await this.prefs.put('proUnlocked', active);
        await this.prefs.flush();
      }
    } catch (_e) {}
    this.rebuildOverlayLayer();
  }

  setShowWatermark(enabled: boolean): void {
    if (!enabled && !this.isPro) {
      this.pushPage('pro_upgrade');
      return;
    }
    if (this.showWatermark === enabled) {
      return;
    }
    this.showWatermark = enabled;
    this.rebuildOverlayLayer();
  }

  rebuildOverlayLayer(): void {
    this.scheduleSavePrefs();
    this.pushWebStudioState();
    if (!this.gpuAvailable) {
      return;
    }
    const dims = this.overlayAspectSize();
    const ovW = dims[0];
    const ovH = dims[1];
    const watermarkActive = !this.isPro || this.showWatermark;
    const aiLabelActive = this.isAiSynthesisActive && !this.isPro;
    this.lastAiLabelActive = this.isAiSynthesisActive;

    if (!watermarkActive && !aiLabelActive && !this.showLiveBadge && !this.showSpeakerCard && !this.showSticker &&
      !(this.logoPreview && this.hasCustomLogo) && !this.customLayers.some((l): boolean => l.visible)) {
      nativeStreamer.setOverlayRgba(0, 0, new ArrayBuffer(0));
      return;
    }

    try {
      if (!this.overlayCanvasCtx || this.overlayCanvasW !== ovW || this.overlayCanvasH !== ovH) {
        const settings = new RenderingContextSettings(true);
        this.overlayCanvasCtx = new OffscreenCanvasRenderingContext2D(ovW, ovH, settings, LengthMetricsUnit.PX);
        this.overlayCanvasW = ovW;
        this.overlayCanvasH = ovH;
      }
      const ctx = this.overlayCanvasCtx;
      ctx.globalAlpha = 1.0;
      ctx.textAlign = 'left';
      ctx.textBaseline = 'alphabetic';
      ctx.clearRect(0, 0, ovW, ovH);
      // 相对 540px 基准短边的物理像素缩放倍率（720p -> 1.333x, 1080p -> 2.0x），字形始终 1:1 锐利！
      const ui = Math.min(ovW, ovH) / 540.0;

      // 1. 自定义 Logo 水印层（可自由拖拽与调缩放/透明度）
      if (this.logoPreview && this.hasCustomLogo) {
        const size = Math.round(80 * this.logoScale * ui);
        const lx = Math.round(this.logoX * ovW);
        const ly = Math.round(this.logoY * ovH);
        ctx.globalAlpha = Math.max(0.15, Math.min(1.0, this.logoOpacityPct / 100));
        ctx.drawImage(this.logoPreview, lx, ly, size, size);
        ctx.globalAlpha = 1.0;
      }

      // 2. LIVE 呼吸徽章
      if (this.showLiveBadge) {
        const pillW = Math.round(108 * ui);
        const pillH = Math.round(36 * ui);
        const px = ovW - pillW - Math.round(24 * ui);
        const py = Math.round(24 * ui);
        ctx.fillStyle = Colors.overlayLivePillBg;
        ctx.beginPath();
        ctx.roundRect(px, py, pillW, pillH, Math.round(18 * ui));
        ctx.fill();

        ctx.fillStyle = Colors.tallyRec;
        ctx.beginPath();
        ctx.arc(px + Math.round(20 * ui), py + Math.round(18 * ui), Math.max(4, Math.round(6 * ui)), 0, Math.PI * 2);
        ctx.fill();

        ctx.fillStyle = Colors.white;
        ctx.font = `bold ${Math.round(17 * ui)}px sans-serif`;
        ctx.textAlign = 'left';
        ctx.textBaseline = 'middle';
        ctx.fillText('LIVE', px + Math.round(36 * ui), py + Math.round(18 * ui));
        ctx.textBaseline = 'alphabetic';
      }

      // 3. 可拖拽贴纸层
      if (this.showSticker) {
        const emoji = AppConstants.CANVAS_STICKERS[this.stickerIdx] || '✨';
        const fontPx = Math.round(68 * this.stickerScale * ui);
        ctx.font = `${fontPx}px sans-serif`;
        ctx.textAlign = 'center';
        ctx.textBaseline = 'middle';
        ctx.fillText(emoji, Math.round(this.stickerX * ovW), Math.round(this.stickerY * ovH));
        ctx.textAlign = 'left';
        ctx.textBaseline = 'alphabetic';
      }

      // 4. 可拖拽/改色/改字的主讲人名片条图层（全分辨率锐利高对比排版）
      if (this.showSpeakerCard) {
        const accent = (AppConstants.ACCENT_SWATCHES[this.cardAccentIdx] || AppConstants.ACCENT_SWATCHES[2]).hex;
        const sc = this.cardScale * ui;
        const padEdge = Math.round(12 * ui);
        const cardW = Math.round(Math.min(ovW - padEdge * 2, 376 * sc));
        const cardH = Math.round(80 * sc);
        const cx = Math.round(Math.min(ovW - cardW - padEdge, Math.max(padEdge, this.cardX * ovW)));
        const cy = Math.round(Math.min(ovH - cardH - padEdge, Math.max(padEdge, this.cardY * ovH)));

        ctx.fillStyle = Colors.overlayCardBg;
        ctx.beginPath();
        ctx.roundRect(cx, cy, cardW, cardH, Math.round(18 * sc));
        ctx.fill();

        ctx.strokeStyle = Colors.overlayCardStroke;
        ctx.lineWidth = Math.max(1.5, Math.round(1.6 * ui));
        ctx.beginPath();
        ctx.roundRect(cx, cy, cardW, cardH, Math.round(18 * sc));
        ctx.stroke();

        ctx.fillStyle = accent;
        ctx.beginPath();
        ctx.roundRect(cx + Math.round(15 * sc), cy + Math.round(15 * sc),
          Math.max(4, Math.round(6 * sc)), cardH - Math.round(30 * sc), Math.max(2, Math.round(3 * sc)));
        ctx.fill();

        const maxTextW = Math.max(32, cardW - Math.round(46 * sc));
        ctx.fillStyle = Colors.white;
        ctx.font = `bold ${Math.round(23 * sc)}px sans-serif`;
        ctx.textAlign = 'left';
        ctx.textBaseline = 'alphabetic';
        ctx.fillText(this.speakerName, cx + Math.round(32 * sc), cy + Math.round(36 * sc), maxTextW);

        ctx.fillStyle = Colors.swatchCreamA;
        ctx.font = `500 ${Math.round(16 * sc)}px sans-serif`;
        ctx.fillText(this.speakerTitle, cx + Math.round(32 * sc), cy + Math.round(62 * sc), maxTextW);
      }

      // 5. 用户自定义文字 / 贴纸图层（全分辨率锐利排版，可拖拽、缩放、删除）
      for (let li = 0; li < this.customLayers.length; li++) {
        const layer = this.customLayers[li];
        if (!layer.visible) {
          continue;
        }
        const s = Math.max(0.55, Math.min(2.2, layer.scale)) * ui;
        if (layer.kind === 'text') {
          const padEdge = Math.round(12 * ui);
          const cardW = Math.round(Math.min(ovW - padEdge * 2, 320 * s));
          const cardH = Math.round(70 * s);
          const cx = Math.round(Math.min(ovW - cardW - padEdge, Math.max(padEdge, layer.x * ovW)));
          const cy = Math.round(Math.min(ovH - cardH - padEdge, Math.max(padEdge, layer.y * ovH)));
          const accent = (AppConstants.ACCENT_SWATCHES[layer.accentIdx] || AppConstants.ACCENT_SWATCHES[2]).hex;
          ctx.fillStyle = Colors.overlayCardBg;
          ctx.beginPath();
          ctx.roundRect(cx, cy, cardW, cardH, Math.round(16 * s));
          ctx.fill();
          ctx.strokeStyle = Colors.overlaySoftStroke;
          ctx.lineWidth = Math.max(1.2, Math.round(1.4 * ui));
          ctx.beginPath();
          ctx.roundRect(cx, cy, cardW, cardH, Math.round(16 * s));
          ctx.stroke();
          ctx.fillStyle = accent;
          ctx.beginPath();
          ctx.roundRect(cx + Math.round(13 * s), cy + Math.round(13 * s),
            Math.max(4, Math.round(5 * s)), cardH - Math.round(26 * s), Math.max(2, Math.round(3 * s)));
          ctx.fill();
          const maxW = Math.max(32, cardW - Math.round(42 * s));
          ctx.fillStyle = Colors.white;
          ctx.font = `bold ${Math.round(22 * s)}px sans-serif`;
          ctx.textAlign = 'left';
          ctx.textBaseline = 'alphabetic';
          ctx.fillText(layer.text.length > 0 ? layer.text : '文字', cx + Math.round(28 * s),
            cy + Math.round(cardH * 0.47), maxW);
          if (layer.subtext.length > 0) {
            ctx.fillStyle = Colors.swatchCreamA;
            ctx.font = `500 ${Math.round(15 * s)}px sans-serif`;
            ctx.fillText(layer.subtext, cx + Math.round(28 * s), cy + Math.round(cardH * 0.80), maxW);
          }
        } else {
          const emoji = AppConstants.CANVAS_STICKERS[layer.emojiIdx] || '✨';
          const fontPx = Math.round(68 * s);
          ctx.font = `${fontPx}px sans-serif`;
          ctx.textAlign = 'center';
          ctx.textBaseline = 'middle';
          ctx.fillText(emoji, Math.round(layer.x * ovW), Math.round(layer.y * ovH));
          ctx.textAlign = 'left';
          ctx.textBaseline = 'alphabetic';
        }
      }

      // 6. 棱镜相机右下角品牌水印（半透明磨砂胶囊 + 真实品牌金属棱镜镜头 Logo）
      if (watermarkActive) {
        const margin = Math.round(20 * ui);
        const pillH = Math.round(34 * ui);
        const iconBox = Math.round(24 * ui);
        const padL = Math.round(6 * ui);
        const gap = Math.round(6 * ui);
        const padR = Math.round(12 * ui);
        ctx.font = `600 ${Math.round(13 * ui)}px sans-serif`;
        const label = '棱镜相机';
        const textW = Math.ceil(ctx.measureText(label).width);
        const pillW = padL + iconBox + gap + textW + padR;
        const wx = ovW - pillW - margin;
        const wy = ovH - pillH - margin;

        ctx.save();
        ctx.globalAlpha = 0.78;
        ctx.fillStyle = Colors.overlayWatermarkBg;
        ctx.beginPath();
        ctx.roundRect(wx, wy, pillW, pillH, Math.round(pillH / 2));
        ctx.fill();

        ctx.strokeStyle = Colors.overlaySoftStroke;
        ctx.lineWidth = Math.max(1, Math.round(1.1 * ui));
        ctx.beginPath();
        ctx.roundRect(wx, wy, pillW, pillH, Math.round(pillH / 2));
        ctx.stroke();

        // 左侧真实棱镜相机镜头 Logo（带彩虹折光与绿色 Tally 指示灯）
        const icX = wx + padL;
        const icY = wy + Math.round((pillH - iconBox) / 2);
        if (this.watermarkLogo) {
          ctx.drawImage(this.watermarkLogo, icX, icY, iconBox, iconBox);
        }

        // 右侧品牌文字
        ctx.fillStyle = Colors.white;
        ctx.textAlign = 'left';
        ctx.textBaseline = 'middle';
        ctx.fillText(label, wx + padL + iconBox + gap, wy + pillH / 2 + Math.round(0.5 * ui));
        ctx.restore();
      }

      // 7. 人工智能生成合成显式标识（左下角半透明胶囊，与右下角品牌水印对称不遮挡）
      if (aiLabelActive) {
        const margin = Math.round(20 * ui);
        const pillH = Math.round(32 * ui);
        const padX = Math.round(12 * ui);
        const label = 'AI生成';
        ctx.font = `bold ${Math.round(13 * ui)}px sans-serif`;
        const textW = Math.ceil(ctx.measureText(label).width);
        const pillW = padX * 2 + textW;
        const ax = margin;
        const ay = ovH - pillH - margin;

        ctx.save();
        ctx.globalAlpha = 0.95;
        ctx.fillStyle = Colors.overlayWatermarkBg;
        ctx.beginPath();
        ctx.roundRect(ax, ay, pillW, pillH, Math.round(pillH / 2));
        ctx.fill();

        ctx.strokeStyle = Colors.overlaySoftStroke;
        ctx.lineWidth = Math.max(1, Math.round(1.1 * ui));
        ctx.beginPath();
        ctx.roundRect(ax, ay, pillW, pillH, Math.round(pillH / 2));
        ctx.stroke();

        ctx.fillStyle = Colors.white;
        ctx.textAlign = 'left';
        ctx.textBaseline = 'middle';
        ctx.fillText(label, ax + padX, ay + pillH / 2 + Math.round(0.5 * ui));
        ctx.restore();
      }

      const imgData = ctx.getImageData(0, 0, ovW, ovH);
      nativeStreamer.setOverlayRgba(imgData.width, imgData.height, imgData.data.buffer);
    } catch (_e) {}
  }

  async importExternalCubeFile(): Promise<void> {
    if (!this.abilityCtx) {
      return;
    }
    try {
      const docPicker = new picker.DocumentViewPicker(this.abilityCtx);
      const opts = new picker.DocumentSelectOptions();
      opts.maxSelectNumber = 1;
      opts.fileSuffixFilters = ['.cube', '.CUBE'];
      const uris = await docPicker.select(opts);
      if (!uris || uris.length === 0) {
        return;
      }
      const uri = uris[0];
      const file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
      const stat = fs.statSync(file.fd);
      const buf = new ArrayBuffer(Math.min(stat.size, 4 * 1024 * 1024));
      fs.readSync(file.fd, buf);
      fs.closeSync(file);

      const cubeText = util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(buf));
      const title = nativeStreamer.loadCubeLut(cubeText);
      if (!title) {
        this.showToast('.cube 调色文件解析失败');
        return;
      }
      const fallbackName = decodeURIComponent(uri.substring(uri.lastIndexOf('/') + 1)).replace(/\.cube$/i, '');
      this.customLutTitle = title === 'Custom LUT' && fallbackName ? fallbackName : title;
      this.lutPreset = -1;
      this.activeLutAssetId = '';
      this.saveCustomCubeToSandbox(cubeText);
      this.syncGpuParams();
      this.showToast(`已载入 3D LUT：${this.customLutTitle}`);
    } catch (_e) {
      this.showToast('已取消选择 .cube 文件');
    }
  }

  async loadSampleKodakCubeFile(): Promise<void> {
    await this.loadLutAssetById('kodak', true);
  }

  async loadLutAssetById(id: string, announce: boolean = true): Promise<void> {
    if (!this.abilityCtx) {
      return;
    }
    const asset = AppConstants.LUT_ASSETS.find((a): boolean => a.id === id);
    if (!asset) {
      return;
    }
    try {
      const rawBytes = await this.abilityCtx.resourceManager.getRawFileContent(asset.rawPath);
      const cubeText = util.TextDecoder.create('utf-8').decodeToString(rawBytes);
      const title = nativeStreamer.loadCubeLut(cubeText);
      if (!title) {
        if (announce) {
          this.showToast('LUT 解析失败');
        }
        return;
      }
      this.customLutTitle = asset.name;
      this.activeLutAssetId = asset.id;
      this.lutPreset = -1;
      this.saveCustomCubeToSandbox(cubeText);
      this.syncGpuParams();
      if (announce) {
        this.showToast(`已应用 ${asset.name}`);
      }
    } catch (_e) {
      if (announce) {
        this.showToast('LUT 读取失败');
      }
    }
  }

  async importLogoLayerImage(): Promise<void> {
    if (!this.abilityCtx) {
      return;
    }
    try {
      const docPicker = new picker.DocumentViewPicker(this.abilityCtx);
      const opts = new picker.DocumentSelectOptions();
      opts.maxSelectNumber = 1;
      opts.fileSuffixFilters = ['.png', '.webp', '.jpg', '.jpeg'];
      const uris = await docPicker.select(opts);
      if (!uris || uris.length === 0) {
        return;
      }
      this.persistImageAsset(uris[0], 'custom_logo.bin');
      const file = fs.openSync(uris[0], fs.OpenMode.READ_ONLY);
      const imgSrc = image.createImageSource(file.fd);
      const pm = await imgSrc.createPixelMap({ desiredSize: { width: 192, height: 192 } });
      fs.closeSync(file);
      if (this.logoPreview) {
        try { await this.logoPreview.release(); } catch (_e) {}
      }
      this.logoPreview = pm;
      this.logoAssetReady = true;
      this.hasCustomLogo = true;
      this.selectedLayer = 'logo';
      this.rebuildOverlayLayer();
      this.showToast('已添加 Logo 图层，可在画布拖动');
    } catch (_e) {}
  }

  async clearLogoLayer(): Promise<void> {
    if (this.logoPreview) {
      try { await this.logoPreview.release(); } catch (_e) {}
      this.logoPreview = null;
    }
    this.hasCustomLogo = false;
    this.logoAssetReady = false;
    this.removeImageAsset('custom_logo.bin');
    this.rebuildOverlayLayer();
  }

  async importCustomBgImage(): Promise<void> {
    if (!this.abilityCtx) {
      return;
    }
    try {
      const docPicker = new picker.DocumentViewPicker(this.abilityCtx);
      const opts = new picker.DocumentSelectOptions();
      opts.maxSelectNumber = 1;
      opts.fileSuffixFilters = ['.png', '.webp', '.jpg', '.jpeg'];
      const uris = await docPicker.select(opts);
      if (!uris || uris.length === 0) {
        return;
      }
      this.persistImageAsset(uris[0], 'custom_bg.bin');
      const file = fs.openSync(uris[0], fs.OpenMode.READ_ONLY);
      const imgSrc = image.createImageSource(file.fd);
      const dims = this.overlayAspectSize();
      const w = dims[0];
      const h = dims[1];
      const pm = await imgSrc.createPixelMap({
        desiredSize: { width: w, height: h },
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      });
      const preview = await imgSrc.createPixelMap({
        desiredSize: { width: 96, height: 96 },
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      });
      fs.closeSync(file);
      const buf = new ArrayBuffer(w * h * 4);
      await pm.readPixelsToBuffer(buf);
      await pm.release();
      if (this.backgroundPreview) {
        try { this.backgroundPreview.release(); } catch (_e) {}
      }
      this.backgroundPreview = preview;
      nativeStreamer.setCustomBgRgba(w, h, buf);
      this.hasCustomBg = true;
      this.canvasBgStyle = 2;
      if (this.aiSegAvailable && this.bgMode === 0 && this.camW >= 0.99) {
        this.bgMode = 4;
      }
      this.syncGpuParams();
      this.showToast('已替换自定义背景图');
    } catch (_e) {}
  }

  clearCustomBgImage(): void {
    nativeStreamer.setCustomBgRgba(0, 0, null);
    if (this.backgroundPreview) {
      try { this.backgroundPreview.release(); } catch (_e) {}
      this.backgroundPreview = null;
    }
    this.hasCustomBg = false;
    this.canvasBgStyle = 1;
    this.removeImageAsset('custom_bg.bin');
    this.syncGpuParams();
  }

  private encodeSecret(text: string): Uint8Array {
    return util.TextEncoder.create('utf-8').encodeInto(text);
  }

  private decodeSecret(bytes: Uint8Array): string {
    return util.TextDecoder.create('utf-8').decodeToString(bytes);
  }

  private obsSecretAlias(host: string, port: number): string {
    return `prism.obs.${host}:${port}`;
  }

  async saveObsPassword(host: string, port: number, password: string): Promise<void> {
    try {
      const aliasBytes = this.encodeSecret(this.obsSecretAlias(host, port));
      const query: asset.AssetMap = new Map();
      query.set(asset.Tag.ALIAS, aliasBytes);
      query.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
      if (!password) {
        try {
          await asset.remove(query);
        } catch (_e) {}
        return;
      }
      const secret = this.encodeSecret(password);
      const attrs: asset.AssetMap = new Map();
      attrs.set(asset.Tag.ALIAS, aliasBytes);
      attrs.set(asset.Tag.SECRET, secret);
      attrs.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
      try {
        await asset.add(attrs);
      } catch (err) {
        const be = err as BusinessError;
        if (be.code === 24000003) {
          const changes: asset.AssetMap = new Map();
          changes.set(asset.Tag.SECRET, secret);
          await asset.update(query, changes);
        }
      }
    } catch (_e) {}
  }

  async loadObsPassword(host: string, port: number): Promise<string> {
    try {
      const query: asset.AssetMap = new Map();
      query.set(asset.Tag.ALIAS, this.encodeSecret(this.obsSecretAlias(host, port)));
      query.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
      const res = await asset.query(query);
      if (res && res.length > 0) {
        const secret = res[0].get(asset.Tag.SECRET);
        if (secret instanceof Uint8Array) {
          return this.decodeSecret(secret);
        }
      }
    } catch (_e) {}
    return '';
  }

  private restoreRecentComputers(raw: string): void {
    try {
      const parsed = JSON.parse(raw) as RecentComputer[];
      if (!Array.isArray(parsed)) {
        return;
      }
      const out: RecentComputer[] = [];
      for (let i = 0; i < parsed.length && out.length < 8; i++) {
        const item = parsed[i];
        if (item && typeof item.host === 'string' && item.host.length > 0 && typeof item.port === 'number') {
          out.push(item);
        }
      }
      this.recentComputers = out;
    } catch (_e) {}
  }

  private rememberComputer(cfg: ObsWsConfig): void {
    const next: RecentComputer[] = [];
    next.push({ host: cfg.host, port: cfg.port, lastUsedAt: Date.now() });
    for (let i = 0; i < this.recentComputers.length && next.length < 8; i++) {
      const item = this.recentComputers[i];
      if (item.host === cfg.host && item.port === cfg.port) {
        continue;
      }
      next.push(item);
    }
    this.recentComputers = next;
  }

  async pairWithObsConfig(cfg: ObsWsConfig): Promise<ObsSetupResult> {
    this.obsHost = cfg.host;
    this.obsPort = cfg.port;
    this.obsPassword = cfg.password;
    await this.savePrefs();
    this.refreshLanIp();
    const res = await ObsWebSocketClient.connectAndSetupCleanFeed(cfg, this.flvStreamUrl, 0);
    if (res.ok) {
      this.obsPairStatus = `已连接 OBS (${cfg.host})`;
      this.rememberComputer(cfg);
      await this.savePrefs();
      await this.saveObsPassword(cfg.host, cfg.port, cfg.password);
    }
    this.showToast(res.message);
    return res;
  }

  private startTelemetryAndRemotePoll(): void {
    if (!this.privacyAccepted) {
      return;
    }
    clearInterval(this.telemetryTimer);
    this.telemetryTimer = setInterval(() => {
      const st: StreamStats = nativeStreamer.getStreamStats();
      if (this.liveFps !== st.fps) this.liveFps = st.fps;
      if (this.liveKbps !== st.kbps) this.liveKbps = st.kbps;
      if (this.obsClients !== st.clients) {
        this.obsClients = st.clients;
        this.refreshDimSchedule();
      }
      if (this.gpuAvailable !== st.gpuAvailable) this.gpuAvailable = st.gpuAvailable;
      if (this.aiSegAvailable !== st.aiSegAvailable) this.aiSegAvailable = st.aiSegAvailable;
      if (this.hairSegAvailable !== st.hairSegAvailable) this.hairSegAvailable = st.hairSegAvailable;
      if (this.isAiSynthesisActive !== this.lastAiLabelActive) {
        this.rebuildOverlayLayer();
      }
      if (st.gpuRenderer && this.gpuRenderer !== st.gpuRenderer) this.gpuRenderer = st.gpuRenderer;
      if (this.audioEnabled && this.audioLevel !== st.audioLevel) {
        this.audioLevel = st.audioLevel;
      }
      if (st.customLutTitle && this.lutPreset < 0 && this.customLutTitle !== st.customLutTitle) {
        this.customLutTitle = st.customLutTitle;
      }

      const cmds: string[] = nativeStreamer.drainRemoteCommands();
      for (const raw of cmds) {
        this.applyRemoteWebCommand(raw);
      }
    }, 200);
  }

  private applyRemoteWebCommand(rawJson: string): void {
    try {
      if (rawJson.includes('custom_lut_loaded')) {
        this.lutPreset = -1;
        this.activeLutAssetId = '';
        const st = nativeStreamer.getStreamStats();
        this.customLutTitle = st.customLutTitle || 'Web .cube';
        this.syncGpuParams();
        this.showToast(`已从电脑载入 .cube：${this.customLutTitle}`);
        return;
      }
      const cmd = JSON.parse(rawJson) as RemoteStudioCommand;
      const c = cmd.cmd || cmd.action || '';
      if (c === 'lens') {
        const slot = cmd.slot || String(cmd.value ?? '');
        if (slot === 'ultra' || slot === 'wide' || slot === 'macro' || slot === 'front') {
          this.switchLens(slot);
        }
      } else if (c === 'preset') {
        const pid = cmd.presetId || String(cmd.value ?? '');
        const found = AppConstants.STREAM_PRESETS.find((p): boolean => p.id === pid);
        if (found) this.selectPreset(found);
      } else if (c === 'scene') {
        const sid = cmd.sceneId || String(cmd.value ?? '');
        const tpl = this.allScenes.find((t): boolean => t.id === sid);
        if (tpl) this.applySceneTemplate(tpl);
      } else if (c === 'save_custom_scene') {
        this.saveCurrentAsScene(cmd.name || '');
      } else if (c === 'delete_custom_scene') {
        const sid = cmd.sceneId || cmd.id || '';
        if (sid) this.deleteCustomScene(sid);
      } else if (c === 'mirror') {
        this.toggleMirror();
      } else if (c === 'rotate') {
        this.rotate90();
      } else if (c === 'freeze') {
        this.toggleFreeze();
      } else if (c === 'audio_toggle') {
        this.toggleAudioOutput(Boolean(cmd.enabled));
      } else if (c === 'audio_gain') {
        this.updateAudioGain(Number(cmd.gain ?? 100));
      } else if (c === 'audio_nr') {
        this.setAudioNoiseReduction(Boolean(cmd.enabled));
      } else if (c === 'lut_asset') {
        const lid = cmd.lutAssetId || String(cmd.value ?? '');
        if (lid) this.loadLutAssetById(lid, false);
      } else if (c === 'toggle_fixed_layer') {
        const k = cmd.kind || '';
        if (k === 'card' || k === 'sticker' || k === 'logo' || k === 'camera' || k === 'background') {
          this.toggleFixedLayerVisibility(k);
        }
      } else if (c === 'select_layer') {
        if (cmd.id && cmd.id.length > 0) {
          this.selectedCustomLayerId = cmd.id;
        } else if (cmd.kind === 'card' || cmd.kind === 'sticker' || cmd.kind === 'logo' ||
          cmd.kind === 'camera' || cmd.kind === 'background') {
          this.selectedCustomLayerId = '';
          this.selectedLayer = cmd.kind;
        }
        this.pushWebStudioState();
      } else if (c === 'update_speaker') {
        if (typeof cmd.name === 'string') this.speakerName = cmd.name;
        if (typeof cmd.title === 'string') this.speakerTitle = cmd.title;
        if (typeof cmd.accentIdx === 'number') {
          this.cardAccentIdx = Math.max(0, Math.min(AppConstants.ACCENT_SWATCHES.length - 1, Math.round(cmd.accentIdx)));
        }
        if (typeof cmd.scale === 'number') {
          this.cardScale = Math.max(0.65, Math.min(1.5, cmd.scale));
        }
        if (typeof cmd.showCard === 'boolean') this.showSpeakerCard = cmd.showCard;
        if (typeof cmd.showLive === 'boolean') this.showLiveBadge = cmd.showLive;
        this.selectedCustomLayerId = '';
        this.selectedLayer = 'card';
        this.rebuildOverlayLayer();
      } else if (c === 'set_watermark') {
        if (typeof cmd.enabled === 'boolean') {
          if (cmd.enabled || this.isPro) {
            this.setShowWatermark(cmd.enabled);
          }
        }
      } else if (c === 'update_sticker') {
        if (typeof cmd.idx === 'number') {
          this.stickerIdx = Math.max(0, Math.min(AppConstants.CANVAS_STICKERS.length - 1, Math.round(cmd.idx)));
        }
        if (typeof cmd.scale === 'number') {
          this.stickerScale = Math.max(0.55, Math.min(2.2, cmd.scale));
        }
        if (typeof cmd.show === 'boolean') this.showSticker = cmd.show;
        this.selectedCustomLayerId = '';
        this.selectedLayer = 'sticker';
        this.rebuildOverlayLayer();
      } else if (c === 'update_logo') {
        if (typeof cmd.scale === 'number') {
          this.logoScale = Math.max(0.5, Math.min(2.2, cmd.scale));
        }
        if (typeof cmd.opacity === 'number') {
          this.logoOpacityPct = Math.max(15, Math.min(100, Math.round(cmd.opacity)));
        }
        if (typeof cmd.show === 'boolean' && this.logoAssetReady) {
          this.hasCustomLogo = cmd.show;
        }
        this.selectedCustomLayerId = '';
        this.selectedLayer = 'logo';
        this.rebuildOverlayLayer();
      } else if (c === 'add_custom_layer') {
        if (cmd.kind === 'sticker') {
          this.addCustomStickerLayer();
        } else {
          this.addCustomTextLayer();
        }
      } else if (c === 'update_custom_layer' && cmd.id) {
        const found = this.customLayers.find((l): boolean => l.id === cmd.id);
        if (found) {
          const next = this.cloneCustomLayer(found);
          if (typeof cmd.text === 'string') next.text = cmd.text;
          if (typeof cmd.subtext === 'string') next.subtext = cmd.subtext;
          if (typeof cmd.accentIdx === 'number') {
            next.accentIdx = Math.max(0, Math.min(AppConstants.ACCENT_SWATCHES.length - 1, Math.round(cmd.accentIdx)));
          }
          if (typeof cmd.emojiIdx === 'number') {
            next.emojiIdx = Math.max(0, Math.min(AppConstants.CANVAS_STICKERS.length - 1, Math.round(cmd.emojiIdx)));
          }
          if (typeof cmd.scale === 'number') {
            next.scale = Math.max(0.55, Math.min(2.2, cmd.scale));
          }
          if (typeof cmd.visible === 'boolean') next.visible = cmd.visible;
          this.selectedCustomLayerId = next.id;
          this.replaceCustomLayer(next);
          this.rebuildOverlayLayer();
        }
      } else if (c === 'toggle_custom_layer' && cmd.id) {
        this.toggleCustomLayerVisibility(cmd.id);
      } else if (c === 'delete_custom_layer' && cmd.id) {
        this.deleteCustomLayer(cmd.id);
      } else if (c === 'set_layer_pos') {
        if (typeof cmd.x === 'number' && typeof cmd.y === 'number') {
          this.setLayerPosition(cmd.id || '', cmd.kind || '', cmd.x, cmd.y);
        }
      } else if (c === 'cam_layout') {
        const mode = String(cmd.value ?? '');
        if (mode === 'full') {
          this.camX = 0; this.camY = 0; this.camW = 1; this.camH = 1;
          this.cornerRadiusPx = 0; this.borderWidthPx = 0;
        } else if (mode === 'frame') {
          this.camX = 0.04; this.camY = 0.04; this.camW = 0.92; this.camH = 0.92;
          this.cornerRadiusPx = 32; this.borderWidthPx = 4;
        } else if (mode === 'pip') {
          this.camX = 0.54; this.camY = 0.56; this.camW = 0.40; this.camH = 0.36;
          this.cornerRadiusPx = 28; this.borderWidthPx = 4;
        }
        this.syncGpuParams();
      } else if (c === 'reset_framing') {
        this.resetFraming();
      } else if (c === 'reset_color') {
        this.resetColorAdjustments();
      } else if (c === 'reset_all') {
        this.resetAllStudioEffects();
      } else if (c === 'set_param' && cmd.key) {
        const k = cmd.key;
        const v = Number(cmd.value);
        if (k === 'zoom') this.zoomRatio = Math.max(1.0, Math.min(3.0, v));
        else if (k === 'bgMode') this.bgMode = v;
        else if (k === 'bgOutline') this.bgOutlinePct = Math.max(0, Math.min(100, Math.round(v)));
        else if (k === 'bgOutlineColorIdx') this.bgOutlineColorIdx = Math.max(0, Math.min(AppConstants.ACCENT_SWATCHES.length - 1, Math.round(v)));
        else if (k === 'spotlight') this.spotlightPct = v;
        else if (k === 'retouch') this.retouchPct = v;
        else if (k === 'beautyWhiten') this.beautyWhitenPct = Math.max(0, Math.min(100, Math.round(v)));
        else if (k === 'beautySlim') this.beautySlimPct = Math.max(0, Math.min(100, Math.round(v)));
        else if (k === 'beautyEye') this.beautyEyePct = Math.max(0, Math.min(100, Math.round(v)));
        else if (k === 'hairColorId') this.hairColorId = Math.max(0, Math.min(AppConstants.HAIR_COLOR_PRESETS.length - 1, Math.round(v)));
        else if (k === 'hairIntensity') this.hairIntensityPct = Math.max(0, Math.min(100, Math.round(v)));
        else if (k === 'effectId') {
          this.effectId = v;
          if (v === 2) this.rebuildFaceSticker();
        } else if (k === 'emojiFaceIdx') {
          this.selectEmojiFace(Math.round(v));
          return;
        } else if (k === 'lutPreset') {
          this.lutPreset = v;
          if (v >= 0) {
            this.activeLutAssetId = '';
            this.customLutTitle = '';
          }
        }
        else if (k === 'lutIntensity') this.lutIntensityPct = v;
        else if (k === 'exposureEv') this.exposureEv = v;
        else if (k === 'wbTemp') this.wbTempPct = v;
        else if (k === 'wbTint') this.wbTintPct = v;
        else if (k === 'brightness') this.brightnessPct = v;
        else if (k === 'hueDeg') this.hueDeg = v;
        else if (k === 'saturation') this.saturationPct = v;
        else if (k === 'vibrance') this.vibrancePct = v;
        else if (k === 'contrast') this.contrastPct = v;
        else if (k === 'gamma') this.gammaPct = v;
        else if (k === 'sharpness') this.sharpnessPct = v;
        else if (k === 'cornerRadiusPx') this.cornerRadiusPx = v;
        else if (k === 'borderWidthPx') this.borderWidthPx = v;
        else if (k === 'borderColorIdx') this.borderColorIdx = Math.max(0, Math.min(AppConstants.ACCENT_SWATCHES.length - 1, Math.round(v)));
        else if (k === 'camOpacityPct') this.camOpacityPct = Math.max(20, Math.min(100, Math.round(v)));
        else if (k === 'canvasBgStyle') this.canvasBgStyle = Math.round(v);
        else if (k === 'studioBgIdx') this.studioBgIdx = Math.max(0, Math.min(AppConstants.STUDIO_BG_SWATCHES.length - 1, Math.round(v)));
        this.syncGpuParams();
      }
    } catch (_e) {}
  }

  private clearDimTimer(): void {
    if (this.dimTimer >= 0) {
      clearTimeout(this.dimTimer);
      this.dimTimer = -1;
    }
  }

  private applyWindowBrightness(value: number): void {
    if (!this.abilityCtx) {
      return;
    }
    window.getLastWindow(this.abilityCtx).then((win: window.Window) => {
      win.setWindowBrightness(value).catch((): void => {});
    }).catch((): void => {});
  }

  private applyScreenDim(dim: boolean): void {
    if (this.screenDimmed === dim) {
      return;
    }
    this.screenDimmed = dim;
    this.applyWindowBrightness(dim ? 0.2 : -1.0);
  }

  refreshDimSchedule(): void {
    this.clearDimTimer();
    if (this.previewBlackout) {
      return;
    }
    const shouldDim = this.dimAfterStream && this.obsClients > 0 && this.navStack.size() === 0 &&
      this.activeModal === 'none';
    if (!shouldDim) {
      this.applyScreenDim(false);
      return;
    }
    const delay = Math.max(5, Math.min(600, Math.round(this.dimDelaySec)));
    this.dimTimer = setTimeout(() => {
      this.dimTimer = -1;
      if (this.dimAfterStream && this.obsClients > 0 && this.navStack.size() === 0 &&
        this.activeModal === 'none') {
        this.applyScreenDim(true);
      }
    }, delay * 1000);
  }

  noteScreenInteraction(): void {
    if (this.previewBlackout) {
      return;
    }
    if (this.screenDimmed) {
      this.applyScreenDim(false);
    }
    this.refreshDimSchedule();
  }

  setDimAfterStream(enabled: boolean): void {
    this.dimAfterStream = enabled;
    this.savePrefs();
    this.refreshDimSchedule();
  }

  setDimDelay(seconds: number): void {
    this.dimDelaySec = Math.max(5, Math.min(600, Math.round(seconds)));
    this.savePrefs();
    this.refreshDimSchedule();
  }

  syncStatusBarForRoute(onRootCamera: boolean): void {
    if (!this.abilityCtx) {
      return;
    }
    const paths = this.navStack.getAllPathName();
    const topPath = paths.length > 0 ? paths[paths.length - 1] : '';
    const isDarkCanvas = onRootCamera || topPath === 'obs_scan';
    const isSystemLight = this.abilityCtx.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    const contentColor = (!isDarkCanvas && isSystemLight) ? Colors.studioBg : Colors.white;
    window.getLastWindow(this.abilityCtx).then((win: window.Window) => {
      try {
        win.setWindowSystemBarProperties({
          statusBarColor: Colors.transparent,
          statusBarContentColor: contentColor
        });
      } catch (_e) {}
    }).catch((): void => {});
  }

  pushPage(name: string): void {
    this.closeModal();
    this.navStack.pushPath({ name: name });
    // 扫码页为全屏深色相机背景，保持白色状态栏文字图标清晰可见
    this.syncStatusBarForRoute(name === 'obs_scan');
    this.refreshDimSchedule();
  }

  updateWindowLayout(widthVp: number, safeTopVp: number, safeBottomVp: number): void {
    const wasStudioWide = Layout.isStudioThreeColumn(this.breakpoint);
    this.breakpoint = Layout.resolveBreakpoint(widthVp, this.breakpoint);
    if (wasStudioWide && !Layout.isStudioThreeColumn(this.breakpoint) && this.studioOutputStopped &&
      !this.pausedForScanner) {
      this.resumeStudioOutput();
    }
    this.safeTopVp = Math.max(0, Math.round(safeTopVp));
    this.safeBottomVp = Math.max(8, Math.round(safeBottomVp));
  }

  getContext(): common.UIAbilityContext | undefined {
    return this.abilityCtx;
  }

  async shutdown(): Promise<void> {
    if (this.previewBlackout) {
      this.exitPreviewBlackout();
    }
    if (this.blackoutDimTimer >= 0) {
      clearTimeout(this.blackoutDimTimer);
      this.blackoutDimTimer = -1;
    }
    this.clearDimTimer();
    this.applyScreenDim(false);
    clearInterval(this.telemetryTimer);
    await this.cameraService.stopPipeline(true);
  }
}
