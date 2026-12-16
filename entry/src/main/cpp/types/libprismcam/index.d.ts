export interface GpuPipelineSurfaces {
  videoSurfaceId: string;
  drainSurfaceId: string;
}

export interface GpuStudioParamsInput {
  mirror?: boolean;
  rotateStep?: number;
  zoom?: number;
  panX?: number;
  panY?: number;
  bgMode?: number;
  bgOutline?: number;
  outlineR?: number;
  outlineG?: number;
  outlineB?: number;
  spotlight?: number;
  retouch?: number;
  beautyWhiten?: number;
  beautySlim?: number;
  beautyEye?: number;
  hairColorId?: number;
  hairIntensity?: number;
  hairR?: number;
  hairG?: number;
  hairB?: number;
  hairBleach?: number;
  lutPreset?: number;
  lutIntensity?: number;
  effectId?: number;
  exposureEv?: number;
  wbTemp?: number;
  wbTint?: number;
  brightness?: number;
  hueDeg?: number;
  saturation?: number;
  vibrance?: number;
  contrast?: number;
  gamma?: number;
  sharpness?: number;
  camX?: number;
  camY?: number;
  camW?: number;
  camH?: number;
  camOpacity?: number;
  cornerRadiusPx?: number;
  borderWidthPx?: number;
  borderR?: number;
  borderG?: number;
  borderB?: number;
  canvasBgStyle?: number;
  bgColorAR?: number;
  bgColorAG?: number;
  bgColorAB?: number;
  bgColorBR?: number;
  bgColorBG?: number;
  bgColorBB?: number;
}

export interface StreamStats {
  streaming: boolean;
  clients: number;
  fps: number;
  kbps: number;
  sentBytes: number;
  audioRunning: boolean;
  audioLevel: number;
  customLutTitle: string;
  gpuAvailable: boolean;
  gpuRenderer: string;
  aiSegAvailable: boolean;
  hairSegAvailable: boolean;
}

export const initGpuPipeline: (
  previewSurfaceId: string,
  sensorW: number,
  sensorH: number,
  drainW: number,
  drainH: number,
  outW: number,
  outH: number,
  fps: number,
  bitrate: number,
  sensorRotDeg: number,
  isFront: boolean
) => GpuPipelineSurfaces;

export const initEncoder: (width: number, height: number, fps: number, bitrate: number) => string;
export const updateStudioParams: (params: GpuStudioParamsInput) => void;
export const updateSensorOrientation: (rotDeg: number, isFront: boolean) => void;
export const loadCubeLut: (cubeText: string) => string;
export const setOverlayRgba: (width: number, height: number, rgba: ArrayBuffer | Uint8Array | null) => void;
export const loadAiSegModel: (modelBytes: ArrayBuffer | Uint8Array) => boolean;
export const loadHairSegModel: (modelBytes: ArrayBuffer | Uint8Array) => boolean;
export const loadFaceLandmarkModel: (
  paramBytes: ArrayBuffer | Uint8Array,
  binBytes: ArrayBuffer | Uint8Array
) => boolean;
export const setFaceRect: (hasFace: boolean, cx: number, cy: number, rw: number, rh: number) => void;
export const setFaceEyes: (
  hasEyes: boolean,
  lx: number,
  ly: number,
  rx: number,
  ry: number,
  lw: number,
  lh: number,
  rw: number,
  rh: number
) => void;
export const setPreviewEnabled: (enabled: boolean) => void;
export const setFaceStickerRgba: (width: number, height: number, rgba: ArrayBuffer | Uint8Array | null) => void;
export const setCustomBgRgba: (width: number, height: number, rgba: ArrayBuffer | Uint8Array | null) => void;
export const setBrandLogoPng: (pngBytes: ArrayBuffer | Uint8Array | null) => void;
export const setStudioStateJson: (json: string) => void;
export const setAudioEnabled: (enabled: boolean) => boolean;
export const setAudioGain: (gain: number) => void;
export const setAudioNoiseReduction: (enabled: boolean) => void;
export const startStream: (port: number) => boolean;
export const stopEncoder: () => void;
export const stopStream: () => void;
export const requestIdr: () => void;
export const setFreezeFrame: (frozen: boolean) => void;
export const updateBitrate: (bitrate: number) => void;
export const getStreamStats: () => StreamStats;
export const drainRemoteCommands: () => Array<string>;
