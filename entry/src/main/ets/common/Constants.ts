import { Colors } from './Colors';

export type BreakpointType = 'sm' | 'md' | 'lg' | 'xl';

export interface StreamPresetSpec {
  id: string;
  title: string;
  shortLabel: string;
  subtitle: string;
  aspect: '9:16' | '16:9' | '4:3';
  width: number;
  height: number;
  fps: number;
  bitrate: number;
  sensorW: number;
  sensorH: number;
}

export interface LutAssetItem {
  id: string;
  name: string;
  rawPath: string;
  swatch: string;
  thumbPath: string;
}

export interface LutPresetItem {
  id: number;
  name: string;
  tag: string;
  colorA: string;
  colorB: string;
}

export interface BgModeItem {
  id: number;
  name: string;
}

export interface EffectPresetItem {
  id: number;
  name: string;
  needsFace?: boolean;
  needsAi?: boolean;
}

export interface HairColorPreset {
  id: number;
  name: string;
  hex: string;
  r: number;
  g: number;
  b: number;
  bleach: number;
}

export interface StudioBgSwatch {
  id: string;
  name: string;
  colorA: string;
  colorB: string;
  rA: number;
  gA: number;
  bA: number;
  rB: number;
  gB: number;
  bB: number;
}

export interface AccentColorSwatch {
  id: string;
  hex: string;
  r: number;
  g: number;
  b: number;
}

export interface CustomCanvasLayer {
  id: string;
  kind: 'text' | 'sticker';
  visible: boolean;
  x: number;
  y: number;
  scale: number;
  text: string;
  subtext: string;
  accentIdx: number;
  emojiIdx: number;
}

export interface SceneTemplateItem {
  id: string;
  name: string;
  subtitle: string;
  thumbA: string;
  thumbB: string;
  isCustom?: boolean;
  camX: number;
  camY: number;
  camW: number;
  camH: number;
  camOpacityPct?: number;
  cornerRadiusPx: number;
  borderWidthPx: number;
  borderColorIdx?: number;
  canvasBgStyle: number;
  studioBgIdx?: number;
  showLiveBadge?: boolean;
  showSpeakerCard?: boolean;
  speakerName?: string;
  speakerTitle?: string;
  cardX?: number;
  cardY?: number;
  cardScale?: number;
  cardAccentIdx?: number;
  showSticker?: boolean;
  stickerIdx?: number;
  stickerX?: number;
  stickerY?: number;
  stickerScale?: number;
  hasCustomLogo?: boolean;
  logoX?: number;
  logoY?: number;
  logoScale?: number;
  logoOpacityPct?: number;
  hasCustomBg?: boolean;
  showCameraLayer?: boolean;
  showBackgroundLayer?: boolean;
  customLayers?: CustomCanvasLayer[];
}

export interface ColorWheelDef {
  key: string;
  label: string;
  min: number;
  max: number;
  step: number;
  defVal: number;
  unit: string;
}

export class AppConstants {
  static readonly APP_NAME: string = '棱镜相机';
  static readonly APP_VERSION: string = '1.0.0';
  static readonly IAP_PRO: string = 'prismcamera_pro_lifetime';
  static readonly PRO_PRICE_TEXT: string = '¥18';
  static readonly SUPPORT_EMAIL: string = 'hello@zhongbei.tech';
  static readonly POLICY_UPDATED_DATE: string = '2026年12月16日';
  static readonly PRIVACY_URL: string = 'https://auth.zhongbei.tech/legal/prismcamera/privacy';
  static readonly TERMS_URL: string = 'https://auth.zhongbei.tech/legal/prismcamera/terms';
  static readonly DEFAULT_STREAM_PORT: number = 9000;
  static readonly DEFAULT_OBS_WS_PORT: number = 4455;
  static readonly PREFS_NAME: string = 'prism_camera_prefs_v3';

  static readonly STREAM_PRESETS: StreamPresetSpec[] = [
    {
      id: 'v_1080p60',
      title: '竖屏 60帧',
      shortLabel: '9:16 · 1080P60',
      subtitle: '1080p 9:16 · 60 fps',
      aspect: '9:16',
      width: 1080,
      height: 1920,
      fps: 60,
      bitrate: 16000000,
      sensorW: 1920,
      sensorH: 1080
    },
    {
      id: 'v_1080p30',
      title: '竖屏高清',
      shortLabel: '9:16 · 1080P',
      subtitle: '1080p 9:16 · 30 fps',
      aspect: '9:16',
      width: 1080,
      height: 1920,
      fps: 30,
      bitrate: 12500000,
      sensorW: 1920,
      sensorH: 1080
    },
    {
      id: 'v_720p30',
      title: '竖屏省流',
      shortLabel: '9:16 · 720P',
      subtitle: '720p 9:16 · 30 fps',
      aspect: '9:16',
      width: 720,
      height: 1280,
      fps: 30,
      bitrate: 7500000,
      sensorW: 1280,
      sensorH: 720
    },
    {
      id: 'h_1080p60',
      title: '横屏直播',
      shortLabel: '16:9 · 1080P60',
      subtitle: '1080p 16:9 · 60 fps',
      aspect: '16:9',
      width: 1920,
      height: 1080,
      fps: 60,
      bitrate: 16000000,
      sensorW: 1920,
      sensorH: 1080
    },
    {
      id: 'h_1080p30',
      title: '横屏会议',
      shortLabel: '16:9 · 1080P',
      subtitle: '1080p 16:9 · 30 fps',
      aspect: '16:9',
      width: 1920,
      height: 1080,
      fps: 30,
      bitrate: 12500000,
      sensorW: 1920,
      sensorH: 1080
    },
    {
      id: 'h_720p30',
      title: '横屏省流',
      shortLabel: '16:9 · 720P',
      subtitle: '720p 16:9 · 30 fps',
      aspect: '16:9',
      width: 1280,
      height: 720,
      fps: 30,
      bitrate: 7500000,
      sensorW: 1280,
      sensorH: 720
    },
    {
      id: 'h_4k30',
      title: '4K 超清',
      shortLabel: '16:9 · 4K',
      subtitle: '4K 16:9 · 30 fps',
      aspect: '16:9',
      width: 3840,
      height: 2160,
      fps: 30,
      bitrate: 28000000,
      sensorW: 3840,
      sensorH: 2160
    },
    {
      id: 'q_1080p60',
      title: '4:3 高清 60帧',
      shortLabel: '4:3 · 1080P60',
      subtitle: '1080p 4:3 · 60 fps',
      aspect: '4:3',
      width: 1440,
      height: 1080,
      fps: 60,
      bitrate: 14000000,
      sensorW: 1440,
      sensorH: 1080
    },
    {
      id: 'q_1080p30',
      title: '4:3 高清',
      shortLabel: '4:3 · 1080P',
      subtitle: '1080p 4:3 · 30 fps',
      aspect: '4:3',
      width: 1440,
      height: 1080,
      fps: 30,
      bitrate: 10500000,
      sensorW: 1440,
      sensorH: 1080
    },
    {
      id: 'q_720p30',
      title: '4:3 省流',
      shortLabel: '4:3 · 720P',
      subtitle: '720p 4:3 · 30 fps',
      aspect: '4:3',
      width: 960,
      height: 720,
      fps: 30,
      bitrate: 6500000,
      sensorW: 960,
      sensorH: 720
    }
  ];

  // 真 GPU 神经网络人像分割背景模式
  static readonly BG_MODES: BgModeItem[] = [
    { id: 0, name: '原背景' },
    { id: 1, name: '浅景深' },
    { id: 2, name: '隐私虚化' },
    { id: 3, name: '虚拟绿幕' },
    { id: 4, name: '棚拍背景' }
  ];

  // 对标 Camo 对象映射：人脸与主体特效
  static readonly EFFECT_PRESETS: EffectPresetItem[] = [
    { id: 0, name: '原画' },
    { id: 1, name: '人脸跟随', needsFace: true },
    { id: 2, name: 'Emoji遮脸', needsFace: true },
    { id: 3, name: '大头趣味', needsFace: true },
    { id: 4, name: '背景黑白', needsAi: true },
    { id: 5, name: '8-Bit' },
    { id: 6, name: '手绘素描' }
  ];

  // 纯 GPU 神经网络 AI 实时染发色板（MediaPipe Hair Segmenter 384×384 FP16）
  static readonly HAIR_COLOR_PRESETS: HairColorPreset[] = [
    { id: 0, name: '原发', hex: Colors.modalCard, r: 0.0, g: 0.0, b: 0.0, bleach: 0.0 },
    { id: 1, name: '金发', hex: Colors.hairBlonde, r: 0.941, g: 0.722, b: 0.318, bleach: 0.78 },
    { id: 2, name: '亮黄', hex: Colors.hairYellow, r: 0.980, g: 0.839, b: 0.361, bleach: 0.86 },
    { id: 3, name: '银灰', hex: Colors.hairSilver, r: 0.820, g: 0.859, b: 0.929, bleach: 0.88 },
    { id: 4, name: '亚麻棕', hex: Colors.hairLinen, r: 0.780, g: 0.541, b: 0.341, bleach: 0.54 },
    { id: 5, name: '酒红', hex: Colors.hairWine, r: 0.784, g: 0.176, b: 0.322, bleach: 0.50 },
    { id: 6, name: '雾霾蓝', hex: Colors.hairBlue, r: 0.380, g: 0.631, b: 0.953, bleach: 0.72 },
    { id: 7, name: '樱花粉', hex: Colors.hairPink, r: 0.973, g: 0.561, b: 0.725, bleach: 0.82 },
    { id: 8, name: '极光紫', hex: Colors.hairPurple, r: 0.678, g: 0.439, b: 0.949, bleach: 0.74 }
  ];

  static readonly EMOJI_FACES: string[] = ['😎', '🤖', '🐱', '🦊', '🎭', '👽'];
  static readonly CANVAS_STICKERS: string[] = ['✨', '🔥', '🎙️', '🎬', '💡', '🚀', '❤️', '👏'];

  static readonly LUT_ASSETS: LutAssetItem[] = [
    { id: 'kodak', name: 'Kodak 2383', rawPath: 'luts/YouTube_Podcast_Kodak2383.cube', swatch: Colors.lutKodak, thumbPath: 'luts/thumbs/kodak.jpg' },
    { id: 'portra', name: 'Portra 400', rawPath: 'luts/Portra_400.cube', swatch: Colors.lutPortra, thumbPath: 'luts/thumbs/portra.jpg' },
    { id: 'neutral', name: 'Neutral', rawPath: 'luts/Neutral.cube', swatch: Colors.lutNeutral, thumbPath: 'luts/thumbs/neutral.jpg' },
    { id: 'vivid', name: '清透', rawPath: 'luts/vivid.cube', swatch: Colors.lutVivid, thumbPath: 'luts/thumbs/vivid.jpg' },
    { id: 'warm_film', name: '暖影', rawPath: 'luts/warm_film.cube', swatch: Colors.lutWarmFilm, thumbPath: 'luts/thumbs/warm_film.jpg' },
    { id: 'cool_cinema', name: '冷影', rawPath: 'luts/cool_cinema.cube', swatch: Colors.lutCoolCinema, thumbPath: 'luts/thumbs/cool_cinema.jpg' },
    { id: 'golden', name: '暖食', rawPath: 'luts/golden.cube', swatch: Colors.lutGolden, thumbPath: 'luts/thumbs/golden.jpg' },
    { id: 'moody', name: '雾气', rawPath: 'luts/moody.cube', swatch: Colors.lutMoody, thumbPath: 'luts/thumbs/moody.jpg' },
    { id: 'cream', name: '奶油', rawPath: 'luts/cream.cube', swatch: Colors.lutCream, thumbPath: 'luts/thumbs/cream.jpg' },
    { id: 'fresh', name: '清晨', rawPath: 'luts/fresh.cube', swatch: Colors.lutFresh, thumbPath: 'luts/thumbs/fresh.jpg' },
    { id: 'night', name: '夜色', rawPath: 'luts/night.cube', swatch: Colors.lutNight, thumbPath: 'luts/thumbs/night.jpg' }
  ];

  static readonly LUT_PRESETS: LutPresetItem[] = [
    { id: 0, name: '原片', tag: 'Rec.709', colorA: Colors.lutNoneA, colorB: Colors.lutNoneB },
    { id: 1, name: 'Pop', tag: '通透', colorA: Colors.lutPopA, colorB: Colors.lutPopB },
    { id: 2, name: 'Warm', tag: '暖调', colorA: Colors.lutWarmA, colorB: Colors.lutWarmB },
    { id: 3, name: 'Cool', tag: '科技', colorA: Colors.lutCoolA, colorB: Colors.lutCoolB },
    { id: 4, name: 'Sunset', tag: '胶片', colorA: Colors.lutSunA, colorB: Colors.lutSunB },
    { id: 5, name: 'Cinema', tag: '青橙', colorA: Colors.lutCinemaA, colorB: Colors.lutCinemaB },
    { id: 6, name: 'Quiet', tag: '低饱', colorA: Colors.lutQuietA, colorB: Colors.lutQuietB },
    { id: 7, name: 'B&W', tag: '黑白', colorA: Colors.lutBwA, colorB: Colors.lutBwB },
    { id: 8, name: 'Green+', tag: '绿幕', colorA: Colors.lutGreenA, colorB: Colors.lutGreenB }
  ];

  // 苹果相机风格单轮盘调色项
  static readonly COLOR_WHEEL_ITEMS: ColorWheelDef[] = [
    { key: 'exposureEv', label: '曝光', min: -20, max: 20, step: 1, defVal: 0, unit: 'EV' },
    { key: 'wbTempPct', label: '色温', min: -100, max: 100, step: 2, defVal: 0, unit: '' },
    { key: 'wbTintPct', label: '色调', min: -100, max: 100, step: 2, defVal: 0, unit: '' },
    { key: 'brightnessPct', label: '亮度', min: -40, max: 40, step: 1, defVal: 0, unit: '' },
    { key: 'contrastPct', label: '对比度', min: 50, max: 180, step: 2, defVal: 100, unit: '%' },
    { key: 'saturationPct', label: '饱和度', min: 0, max: 200, step: 2, defVal: 100, unit: '%' },
    { key: 'vibrancePct', label: '自然饱和', min: -100, max: 100, step: 2, defVal: 0, unit: '' },
    { key: 'hueDeg', label: '色相', min: -180, max: 180, step: 3, defVal: 0, unit: '°' },
    { key: 'gammaPct', label: '伽马', min: 50, max: 200, step: 2, defVal: 100, unit: '%' },
    { key: 'sharpnessPct', label: '锐化', min: 0, max: 100, step: 2, defVal: 10, unit: '%' }
  ];

  // Canvas 棚拍背景配色方案
  static readonly STUDIO_BG_SWATCHES: StudioBgSwatch[] = [
    { id: 'midnight', name: '暗夜蓝', colorA: Colors.swatchMidnightA, colorB: Colors.swatchMidnightB, rA: 0.067, gA: 0.094, bA: 0.153, rB: 0.012, gB: 0.027, bB: 0.071 },
    { id: 'cobalt', name: '深海蓝', colorA: Colors.swatchCobaltA, colorB: Colors.swatchCobaltB, rA: 0.118, gA: 0.227, bA: 0.541, rB: 0.059, gB: 0.090, bB: 0.165 },
    { id: 'sunset', name: '播客暖', colorA: Colors.swatchSunsetA, colorB: Colors.swatchSunsetB, rA: 0.486, gA: 0.176, bA: 0.071, rB: 0.118, gB: 0.106, bB: 0.294 },
    { id: 'emerald', name: '松林绿', colorA: Colors.swatchEmeraldA, colorB: Colors.swatchEmeraldB, rA: 0.024, gA: 0.306, bA: 0.231, rB: 0.008, gB: 0.173, bB: 0.133 },
    { id: 'violet', name: '电音紫', colorA: Colors.swatchVioletA, colorB: Colors.swatchVioletB, rA: 0.298, gA: 0.114, bA: 0.584, rB: 0.118, gB: 0.106, bB: 0.294 },
    { id: 'cream', name: '极简灰', colorA: Colors.swatchCreamA, colorB: Colors.swatchCreamB, rA: 0.886, gA: 0.910, bA: 0.941, rB: 0.796, gB: 0.835, bB: 0.882 }
  ];

  // Canvas 边框与文字主题色板
  static readonly ACCENT_SWATCHES: AccentColorSwatch[] = [
    { id: 'white', hex: Colors.accentWhite, r: 1.0, g: 1.0, b: 1.0 },
    { id: 'cyan', hex: Colors.accentCyan, r: 0.220, g: 0.741, b: 0.973 },
    { id: 'amber', hex: Colors.accentAmber, r: 0.961, g: 0.620, b: 0.043 },
    { id: 'rose', hex: Colors.accentRose, r: 0.984, g: 0.443, b: 0.522 },
    { id: 'mint', hex: Colors.accentMint, r: 0.204, g: 0.827, b: 0.600 },
    { id: 'purple', hex: Colors.accentPurple, r: 0.655, g: 0.545, b: 0.980 }
  ];

  // 热门场景与多图层预设
  static readonly SCENE_TEMPLATES: SceneTemplateItem[] = [
    {
      id: 'blank',
      name: '纯净机位',
      subtitle: '满幅无遮挡',
      thumbA: Colors.lutNoneA,
      thumbB: Colors.lutNoneB,
      camX: 0.0, camY: 0.0, camW: 1.0, camH: 1.0,
      cornerRadiusPx: 0, borderWidthPx: 0, borderColorIdx: 0, canvasBgStyle: 1, studioBgIdx: 0,
      showLiveBadge: false, showSpeakerCard: false
    },
    {
      id: 'podcast',
      name: '播客',
      subtitle: '圆角画框 + 名片',
      thumbA: Colors.swatchSunsetA,
      thumbB: Colors.swatchSunsetB,
      camX: 0.035, camY: 0.035, camW: 0.93, camH: 0.93,
      cornerRadiusPx: 36, borderWidthPx: 4, borderColorIdx: 2, canvasBgStyle: 1, studioBgIdx: 2,
      showLiveBadge: true, showSpeakerCard: true, cardX: 0.06, cardY: 0.66, cardScale: 1.0, cardAccentIdx: 2
    },
    {
      id: 'meet',
      name: '会议',
      subtitle: '满幅 + 名片',
      thumbA: Colors.lutPopA,
      thumbB: Colors.lutCoolB,
      camX: 0.0, camY: 0.0, camW: 1.0, camH: 1.0,
      cornerRadiusPx: 0, borderWidthPx: 0, borderColorIdx: 0, canvasBgStyle: 1, studioBgIdx: 0,
      showLiveBadge: false, showSpeakerCard: true, cardX: 0.05, cardY: 0.06, cardScale: 1.0, cardAccentIdx: 1
    },
    {
      id: 'presentation',
      name: '画中画',
      subtitle: '演示底板 + 圆角窗',
      thumbA: Colors.swatchCobaltA,
      thumbB: Colors.swatchCobaltB,
      camX: 0.54, camY: 0.56, camW: 0.40, camH: 0.36,
      cornerRadiusPx: 32, borderWidthPx: 4, borderColorIdx: 1, canvasBgStyle: 1, studioBgIdx: 1,
      showLiveBadge: true, showSpeakerCard: true, cardX: 0.06, cardY: 0.08, cardScale: 1.0, cardAccentIdx: 1
    },
    {
      id: 'studio_solid',
      name: '纯色棚拍',
      subtitle: '纯色底板 + 圆角机位',
      thumbA: Colors.swatchVioletA,
      thumbB: Colors.swatchVioletB,
      camX: 0.06, camY: 0.04, camW: 0.88, camH: 0.82,
      cornerRadiusPx: 28, borderWidthPx: 4, borderColorIdx: 4, canvasBgStyle: 1, studioBgIdx: 4
    },
    {
      id: 'greenscreen',
      name: '绿幕画框',
      subtitle: '绿幕底板 + 圆角机位',
      thumbA: Colors.lutGreenA,
      thumbB: Colors.lutGreenB,
      camX: 0.08, camY: 0.05, camW: 0.84, camH: 0.78,
      cornerRadiusPx: 24, borderWidthPx: 4, borderColorIdx: 4, canvasBgStyle: 3, studioBgIdx: 0
    }
  ];
}
