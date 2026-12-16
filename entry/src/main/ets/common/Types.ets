export type LensSlot = 'ultra' | 'wide' | 'macro' | 'front';
export type FocusModeKind = 'af' | 'mf';
export type ActiveModalKind = 'none' | 'output' | 'framing' | 'portrait' | 'color' | 'layers';
export type CanvasLayerKind = 'card' | 'sticker' | 'logo' | 'camera' | 'background';
export type CustomCanvasLayerKind = 'text' | 'sticker';
export type GridGuideKind = 0 | 1 | 2 | 3; // 0=关, 1=九宫格, 2=2.35:1电影线, 3=中心十字

export interface RecentComputer {
  host: string;
  port: number;
  lastUsedAt: number;
}

export interface ObsWsConfig {
  host: string;
  port: number;
  password: string;
  sceneInputName: string;
}

export interface RemoteStudioCommand {
  cmd?: string;
  action?: string;
  value?: string | number;
  key?: string;
  slot?: string;
  presetId?: string;
  sceneId?: string;
  enabled?: boolean;
  gain?: number;
  kind?: string;
  id?: string;
  name?: string;
  title?: string;
  text?: string;
  subtext?: string;
  accentIdx?: number;
  emojiIdx?: number;
  idx?: number;
  scale?: number;
  x?: number;
  y?: number;
  dx?: number;
  dy?: number;
  showCard?: boolean;
  showLive?: boolean;
  show?: boolean;
  visible?: boolean;
  opacity?: number;
  lutAssetId?: string;
}
