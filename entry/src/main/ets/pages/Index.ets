import { deviceInfo } from '@kit.BasicServicesKit';
import { Colors } from '../common/Colors';
import { SysIcons } from '../common/SysIcons';
import { ActiveModalKind, LensSlot } from '../common/Types';
import { AppConstants, CustomCanvasLayer, StreamPresetSpec } from '../common/Constants';
import { Layout } from '../common/Layout';
import { StudioBottomModalHost } from '../components/StudioModals';
import { CamStore } from '../services/CamStore';
import { ObsManualPage, ObsScanPage, UsbGuidePage, VcamGuidePage } from './ObsPages';
import { ProUpgradePage } from './ProPage';
import {
  AudioStationPage,
  AssetsLibraryPage,
  HardwareDiagPage,
  LegalDocPage,
  ObsNetworkPage,
  SettingsPage,
  StreamQualityPage,
  ViewfinderPrefsPage
} from './SettingsPages';

const IDLE_HIDE_MS: number = 6500;

@Entry
@ComponentV2
struct Index {
  @Local store: CamStore = CamStore.get();
  @Local flipBounceTrigger: number = 0;
  @Local studioTab: ActiveModalKind = 'portrait';
  @Local studioSpecOpen: boolean = false;
  @Local studioSpecAspect: string = '9:16';
  @Local privacyBoxChecked: boolean = false;

  // 画布手势状态：点按对焦框 + 曝光拖动 + 双指缩放指示
  @Local focusVisible: boolean = false;
  @Local focusPxX: number = 180;
  @Local focusPxY: number = 300;
  @Local zoomBadgeText: string = '';
  @Local canvasW: number = 360;
  @Local canvasH: number = 780;
  @Local previewX: number = 0;
  @Local previewY: number = 0;
  @Local previewW: number = 360;
  @Local previewH: number = 780;

  private xController: XComponentController = new XComponentController();
  private idleTimer: number = -1;
  private focusTimer: number = -1;
  private zoomTimer: number = -1;
  private pinchStartZoom: number = 1.0;
  private lastPanX: number = 0;
  private lastPanY: number = 0;
  private lastPinchScale: number = 1.0;
  private layerDragX: number = 0;
  private layerDragY: number = 0;
  private layerDragAppliedAt: number = 0;

  aboutToAppear(): void {
    this.wakeHud();
  }

  onBackPress(): boolean {
    if (this.store.previewBlackout) {
      this.store.exitPreviewBlackout();
      this.wakeHud();
      return true;
    }
    if (this.store.activeModal !== 'none') {
      this.store.closeModal();
      this.scheduleAutoHide();
      return true;
    }
    return false;
  }

  aboutToDisappear(): void {
    clearTimeout(this.idleTimer);
    clearTimeout(this.focusTimer);
    clearTimeout(this.zoomTimer);
  }

  private wakeHud(): void {
    if (!this.store.hudVisible) {
      this.getUIContext().animateTo({ duration: 220, curve: Curve.FastOutSlowIn }, () => {
        this.store.hudVisible = true;
      });
    }
    this.scheduleAutoHide();
  }

  private hideHudNow(): void {
    if (this.store.activeModal !== 'none') {
      return;
    }
    clearTimeout(this.idleTimer);
    this.getUIContext().animateTo({ duration: 240, curve: Curve.EaseOut }, () => {
      this.store.hudVisible = false;
    });
  }

  private scheduleAutoHide(): void {
    clearTimeout(this.idleTimer);
    if (!this.store.autoHideControls || this.store.activeModal !== 'none') {
      return;
    }
    this.idleTimer = setTimeout(() => {
      if (this.store.privacyAccepted && this.store.hasCameraPermission &&
        this.store.activeModal === 'none' && this.store.autoHideControls) {
        this.getUIContext().animateTo({ duration: 280, curve: Curve.EaseOut }, () => {
          this.store.hudVisible = false;
        });
      }
    }, IDLE_HIDE_MS);
  }

  private triggerFocusReticle(localX: number, localY: number): void {
    this.focusPxX = Math.max(40, Math.min(this.canvasW - 40, localX));
    this.focusPxY = Math.max(80, Math.min(this.canvasH - 120, localY));
    this.focusVisible = true;
    this.store.focusAt(localX / Math.max(1, this.canvasW), localY / Math.max(1, this.canvasH));
    clearTimeout(this.focusTimer);
    this.focusTimer = setTimeout(() => {
      if (!this.store.aeAfLocked) {
        this.focusVisible = false;
      }
    }, 3200);
  }

  private showZoomBadge(val: number): void {
    this.zoomBadgeText = `${val.toFixed(1)}×`;
    clearTimeout(this.zoomTimer);
    this.zoomTimer = setTimeout(() => {
      this.zoomBadgeText = '';
    }, 1100);
  }

  private applyPendingLayerDrag(): void {
    if (Math.abs(this.layerDragX) < 0.000001 && Math.abs(this.layerDragY) < 0.000001) {
      return;
    }
    const dx = this.layerDragX;
    const dy = this.layerDragY;
    this.layerDragX = 0;
    this.layerDragY = 0;
    this.store.dragSelectedLayer(dx, dy);
  }

  private finishLayerDrag(): void {
    if (this.store.activeModal !== 'layers') {
      return;
    }
    this.applyPendingLayerDrag();
    this.store.flushOverlayLayer();
    this.layerDragAppliedAt = 0;
  }

  @Builder
  private routeMap(name: string) {
    if (name === 'obs_scan') {
      ObsScanPage()
    } else if (name === 'obs_manual') {
      ObsManualPage()
    } else if (name === 'vcam_guide') {
      VcamGuidePage()
    } else if (name === 'usb_guide') {
      UsbGuidePage()
    } else if (name === 'settings') {
      SettingsPage()
    } else if (name === 'audio_station') {
      AudioStationPage()
    } else if (name === 'stream_quality') {
      StreamQualityPage()
    } else if (name === 'viewfinder_prefs') {
      ViewfinderPrefsPage()
    } else if (name === 'assets_library') {
      AssetsLibraryPage()
    } else if (name === 'obs_network') {
      ObsNetworkPage()
    } else if (name === 'hardware_diag') {
      HardwareDiagPage()
    } else if (name === 'legal_privacy') {
      LegalDocPage({ docType: 'privacy' })
    } else if (name === 'legal_terms') {
      LegalDocPage({ docType: 'terms' })
    } else if (name === 'pro_upgrade') {
      ProUpgradePage()
    }
  }

  // 原生相机风格光学焦段圆点（0.6 / 1× / 3.5，零重启零卡顿丝滑切换！）
  @Builder
  private lensDot(slot: LensSlot, label: string) {
    Button({ type: ButtonType.Circle }) {
      Text(label)
        .fontSize(12)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.store.lensSlot === slot ? Colors.black : Colors.white)
        .fontFeature('"tnum"')
    }
    .width(this.store.lensSlot === slot ? 38 : 34)
    .height(this.store.lensSlot === slot ? 38 : 34)
    .backgroundColor(this.store.lensSlot === slot ? Colors.white : Colors.transparent)
    .animation({ duration: 180, curve: Curve.FastOutSlowIn })
    .accessibilityText(`切换焦段 ${label}`)
    .onClick(() => {
      this.wakeHud();
      this.store.switchLens(slot);
    })
  }

  private isDockModified(kind: ActiveModalKind): boolean {
    if (kind === 'framing') return this.store.framingModified;
    if (kind === 'portrait') return this.store.portraitModified;
    if (kind === 'color') return this.store.colorModified;
    if (kind === 'layers') return this.store.layersModified;
    return false;
  }

  // 底栏：四枚入口 + 文本 + 激活圆点，匹配 prism-cam-v2.html
  @Builder
  private dockToolBtn(kind: ActiveModalKind, icon: Resource, label: string) {
    Column({ space: 2 }) {
      SymbolGlyph(icon)
        .fontSize(21)
        .fontColor([this.isDockModified(kind) ? Colors.white : Colors.studioSub])
      Text(label)
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.isDockModified(kind) ? Colors.white : Colors.studioSub)
      Row()
        .width(4)
        .height(4)
        .borderRadius(2)
        .margin({ top: 3 })
        .backgroundColor(this.store.gpuAvailable && this.isDockModified(kind) ? Colors.white : Colors.transparent)
    }
    .layoutWeight(1)
    .height(56)
    .justifyContent(FlexAlign.Center)
    .enabled(this.store.gpuAvailable)
    .opacity(this.store.gpuAvailable ? 1.0 : 0.30)
    .accessibilityText(label)
    .onClick(() => {
      this.wakeHud();
      this.store.openModal(kind);
    })
  }

  private studioWideMode(): boolean {
    return Layout.isStudioThreeColumn(this.store.breakpoint);
  }

  private studioPreviewFrameWidth(): number {
    const p = this.store.activePreset;
    const ratio = p.width / Math.max(1, p.height);
    const availW = Math.max(120, this.canvasW - 360 - 48);
    const availH = Math.max(120, this.canvasH - 64 - 48);
    let w = availW;
    let h = w / ratio;
    if (h > availH) {
      h = availH;
      w = h * ratio;
    }
    return Math.max(1, Math.round(w));
  }

  private studioPreviewFrameHeight(): number {
    const p = this.store.activePreset;
    const ratio = p.width / Math.max(1, p.height);
    const availW = Math.max(120, this.canvasW - 360 - 48);
    const availH = Math.max(120, this.canvasH - 64 - 48);
    let w = availW;
    let h = w / ratio;
    if (h > availH) {
      h = availH;
      w = h * ratio;
    }
    return Math.max(1, Math.round(h));
  }

  private studioPreviewX(): number {
    const availW = Math.max(1, this.canvasW - 360 - 48);
    return Math.round(24 + (availW - this.studioPreviewFrameWidth()) / 2);
  }

  private studioPreviewY(): number {
    const availH = Math.max(1, this.canvasH - 64 - 48);
    return Math.round(64 + 24 + (availH - this.studioPreviewFrameHeight()) / 2);
  }

  /**
   * 当前取景 XComponent 内真实显示的输出画面矩形（精确对齐 XComponent 自身坐标与宽高，消除 expandSafeArea 偏移）。
   */
  private previewContentRect(): number[] {
    const p = this.store.activePreset;
    const outAspect = p.width / Math.max(1, p.height);
    const pw = this.previewW > 0 ? this.previewW : this.canvasW;
    const ph = this.previewH > 0 ? this.previewH : this.canvasH;
    const winAspect = pw / Math.max(1, ph);
    let x = this.previewX;
    let y = this.previewY;
    let w = pw;
    let h = ph;
    if (winAspect > outAspect) {
      w = ph * outAspect;
      x = this.previewX + (pw - w) / 2;
    } else {
      h = pw / outAspect;
      y = this.previewY + (ph - h) / 2;
    }
    return [x, y, w, h];
  }

  /**
   * 贴纸选中框紧密贴合真实 Emoji 字形中心与大小。
   */
  private stickerGuideRect(x: number, y: number, rawScale: number): number[] {
    const rect = this.previewContentRect();
    const ov = this.store.overlayRenderSize;
    const ui = Math.min(ov[0], ov[1]) / 540;
    const scale = Math.max(0.55, Math.min(2.2, rawScale));
    const toVp = rect[2] / Math.max(1, ov[0]);
    const fontVp = 68 * scale * ui * toVp;
    const side = Math.max(44 * scale, fontVp * 1.16 + 14);
    return [
      rect[0] + x * rect[2] - side / 2,
      rect[1] + y * rect[3] - side / 2,
      side,
      side
    ];
  }

  /**
   * 在图层编辑态直接点击画布上的某图层时自动切换选中它，所点即所拖。
   */
  private hitTestAndSelectLayer(localX: number, localY: number): boolean {
    const hit = (r: number[]): boolean =>
      localX >= r[0] - 12 && localX <= r[0] + r[2] + 12 &&
      localY >= r[1] - 12 && localY <= r[1] + r[3] + 12;

    for (let i = this.store.customLayers.length - 1; i >= 0; i--) {
      const layer = this.store.customLayers[i];
      if (layer.visible && hit(this.customLayerGuideRect(layer))) {
        this.store.selectedCustomLayerId = layer.id;
        return true;
      }
    }
    if (this.store.showSpeakerCard && hit(this.cardGuideRect())) {
      this.store.selectedCustomLayerId = '';
      this.store.selectedLayer = 'card';
      return true;
    }
    if (this.store.showSticker && hit(this.stickerGuideRect(this.store.stickerX, this.store.stickerY, this.store.stickerScale))) {
      this.store.selectedCustomLayerId = '';
      this.store.selectedLayer = 'sticker';
      return true;
    }
    if (this.store.hasCustomLogo && hit(this.logoGuideRect())) {
      this.store.selectedCustomLayerId = '';
      this.store.selectedLayer = 'logo';
      return true;
    }
    if ((this.store.camW < 0.99 || this.store.camH < 0.99) && hit(this.cameraGuideRect())) {
      this.store.selectedCustomLayerId = '';
      this.store.selectedLayer = 'camera';
      return true;
    }
    return false;
  }

  private customLayerGuideRect(layer: CustomCanvasLayer): number[] {
    if (layer.kind === 'sticker') {
      return this.stickerGuideRect(layer.x, layer.y, layer.scale);
    }
    const rect = this.previewContentRect();
    const ov = this.store.overlayRenderSize;
    const ui = Math.min(ov[0], ov[1]) / 540;
    const toVp = rect[2] / Math.max(1, ov[0]);
    const s = Math.max(0.55, Math.min(2.2, layer.scale)) * ui;
    const padEdge = Math.round(12 * ui);
    const cardW = Math.round(Math.min(ov[0] - padEdge * 2, 320 * s));
    const cardH = Math.round(70 * s);
    const cx = Math.round(Math.min(ov[0] - cardW - padEdge, Math.max(padEdge, layer.x * ov[0])));
    const cy = Math.round(Math.min(ov[1] - cardH - padEdge, Math.max(padEdge, layer.y * ov[1])));
    return [rect[0] + cx * toVp, rect[1] + cy * toVp, cardW * toVp, cardH * toVp];
  }

  private cardGuideRect(): number[] {
    const rect = this.previewContentRect();
    const ov = this.store.overlayRenderSize;
    const ui = Math.min(ov[0], ov[1]) / 540;
    const toVp = rect[2] / Math.max(1, ov[0]);
    const sc = this.store.cardScale * ui;
    const padEdge = Math.round(12 * ui);
    const cardW = Math.round(Math.min(ov[0] - padEdge * 2, 376 * sc));
    const cardH = Math.round(80 * sc);
    const cx = Math.round(Math.min(ov[0] - cardW - padEdge, Math.max(padEdge, this.store.cardX * ov[0])));
    const cy = Math.round(Math.min(ov[1] - cardH - padEdge, Math.max(padEdge, this.store.cardY * ov[1])));
    return [rect[0] + cx * toVp, rect[1] + cy * toVp, cardW * toVp, cardH * toVp];
  }

  private logoGuideRect(): number[] {
    const rect = this.previewContentRect();
    const ov = this.store.overlayRenderSize;
    const ui = Math.min(ov[0], ov[1]) / 540;
    const toVp = rect[2] / Math.max(1, ov[0]);
    const size = Math.round(80 * this.store.logoScale * ui);
    const lx = Math.round(this.store.logoX * ov[0]);
    const ly = Math.round(this.store.logoY * ov[1]);
    return [rect[0] + lx * toVp, rect[1] + ly * toVp, size * toVp, size * toVp];
  }

  private cameraGuideRect(): number[] {
    const rect = this.previewContentRect();
    return [
      rect[0] + this.store.camX * rect[2],
      rect[1] + this.store.camY * rect[3],
      this.store.camW * rect[2],
      this.store.camH * rect[3]
    ];
  }

  private studioSpecLabel(): string {
    return this.store.activePreset.shortLabel.replace('P', 'p');
  }

  private deviceLabel(): string {
    return deviceInfo.marketName && deviceInfo.marketName.length > 0 ? deviceInfo.marketName : deviceInfo.productModel;
  }

  private studioTabTitle(): string {
    if (this.studioTab === 'framing') return '机位';
    if (this.studioTab === 'portrait') return '人像';
    if (this.studioTab === 'color') return '调色';
    return '场景与图层';
  }

  private studioReset(): void {
    if (this.studioTab === 'framing') {
      this.store.resetFraming();
      this.store.resetGuides();
    } else if (this.studioTab === 'portrait') {
      this.store.resetPortraitBackground();
      this.store.retouchPct = 0;
      this.store.beautyWhitenPct = 0;
      this.store.beautySlimPct = 0;
      this.store.beautyEyePct = 0;
      this.store.hairColorId = 0;
      this.store.hairIntensityPct = 82;
      this.store.effectId = 0;
      this.store.emojiFaceIdx = 0;
      this.store.syncGpuParams();
    } else if (this.studioTab === 'color') {
      this.store.resetLutToDefault();
      this.store.resetColorAdjustments();
    } else if (this.studioTab === 'layers') {
      this.store.applySceneTemplate(AppConstants.SCENE_TEMPLATES[0]);
    }
    this.store.hapticTick();
  }

  private studioPresetLabel(spec: StreamPresetSpec): string {
    const shortSide = Math.min(spec.width, spec.height);
    if (shortSide >= 2160) {
      return `4K${spec.fps}`;
    }
    const res = shortSide >= 1080 ? '1080p' : (shortSide >= 720 ? '720p' : `${shortSide}p`);
    return `${res}${spec.fps}`;
  }

  @Builder
  private studioSpecTab(aspect: string) {
    Row({ space: 7 }) {
      Row()
        .width(aspect === '9:16' ? 9 : (aspect === '16:9' ? 16 : 14))
        .height(aspect === '9:16' ? 16 : (aspect === '16:9' ? 9 : 11))
        .border({ width: 1.5, color: this.studioSpecAspect === aspect ? Colors.accent : Colors.studioSub })
        .borderRadius(2)
      Text(aspect)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.studioSpecAspect === aspect ? Colors.white : Colors.studioSub)
    }
    .layoutWeight(1)
    .height(40)
    .justifyContent(FlexAlign.Center)
    .borderRadius(12)
    .backgroundColor(this.studioSpecAspect === aspect ? Colors.accentSoftBg : Colors.modalCard)
    .border({ width: 1, color: this.studioSpecAspect === aspect ? Colors.accent : Colors.modalBorder })
    .onClick(() => {
      this.studioSpecAspect = aspect;
    })
  }

  @Builder
  private studioOutputPanel() {
    Column({ space: 12 }) {
      Row() {
        Text('输出规格')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(Colors.white)
        Blank()
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph(SysIcons.CLOSE_X)
            .fontSize(14)
            .fontColor([Colors.studioSub])
        }
        .width(26)
        .height(26)
        .backgroundColor(Colors.transparent)
        .accessibilityText('关闭输出规格')
        .onClick(() => {
          this.studioSpecOpen = false;
        })
      }
      .width('100%')
      .height(28)

      Row({ space: 8 }) {
        this.studioSpecTab('9:16')
        this.studioSpecTab('16:9')
        this.studioSpecTab('4:3')
      }
      .width('100%')

      Grid() {
        ForEach(AppConstants.STREAM_PRESETS.filter((p): boolean => p.aspect === this.studioSpecAspect),
          (spec: StreamPresetSpec) => {
            GridItem() {
              Row({ space: 8 }) {
                Text(this.studioPresetLabel(spec))
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Colors.white)
                Blank()
                if (this.store.presetId === spec.id) {
                  SymbolGlyph(SysIcons.CHECKMARK)
                    .fontSize(16)
                    .fontColor([Colors.accent])
                }
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 12 })
              .borderRadius(14)
              .backgroundColor(Colors.modalCard)
              .border({
                width: this.store.presetId === spec.id ? 1.5 : 1,
                color: this.store.presetId === spec.id ? Colors.accent : Colors.modalBorder
              })
              .onClick(() => {
                this.store.selectPreset(spec);
                this.studioSpecOpen = false;
                this.store.hapticTick();
              })
            }
          }, (spec: StreamPresetSpec) => spec.id)
      }
      .columnsTemplate('1fr 1fr')
      .columnsGap(8)
      .rowsGap(8)
      .width('100%')
      .height(132)
    }
    .width(340)
    .padding({ left: 16, right: 16, top: 14, bottom: 16 })
    .backgroundColor(Colors.modalGlass)
    .backdropBlur(28)
    .borderRadius(18)
    .border({ width: 1, color: Colors.modalBorder })
    .margin({ top: 72, right: 24 })
  }

  @Builder
  private studioTabButton(kind: ActiveModalKind, label: string) {
    Column({ space: 4 }) {
      Text(label)
        .fontSize(12.5)
        .fontWeight(this.studioTab === kind ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.studioTab === kind ? Colors.white : Colors.studioSub)
      Row()
        .width('100%')
        .height(2)
        .borderRadius(1)
        .backgroundColor(this.studioTab === kind ? Colors.accent : Colors.transparent)
    }
    .onClick(() => {
      this.studioTab = kind;
      this.store.hapticTick();
    })
  }

  @Builder
  private studioSidePanel() {
    Column() {
      Row() {
        Text(this.studioTabTitle())
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(Colors.white)
        Blank()
        Text('复位')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(Colors.studioSub)
          .padding({ left: 6, right: 6, top: 4, bottom: 4 })
          .onClick(() => {
            this.studioReset();
          })
      }
      .width('100%')
      .height(30)

      Row({ space: 22 }) {
        this.studioTabButton('framing', '机位')
        this.studioTabButton('portrait', '人像')
        this.studioTabButton('color', '调色')
        this.studioTabButton('layers', '场景')
      }
      .width('100%')
      .height(38)
      .alignItems(VerticalAlign.Bottom)
      .border({ width: { bottom: 1 }, color: Colors.modalDivider })

      Scroll() {
        StudioBottomModalHost({ embedded: true, forcedKind: this.studioTab })
      }
      .layoutWeight(1)
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
    }
    .width(360)
    .height('100%')
    .padding({ left: 20, right: 20, top: 18, bottom: 24 })
    .backgroundColor(Colors.studioBg)
    .border({ width: { left: 1 }, color: Colors.modalDivider })
  }

  @Builder
  private studioTopBar() {
    Row({ space: 12 }) {
      Image($r('app.media.ic_brand_cam'))
        .width(28)
        .height(28)
        .borderRadius(8)
      Text('棱镜相机')
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(Colors.white)
      Text('Studio')
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(Colors.studioSub)
        .padding({ left: 8, right: 8, top: 3, bottom: 3 })
        .backgroundColor(Colors.modalCard)
        .borderRadius(999)

      Blank()

      Row({ space: 8 }) {
        Row()
          .width(7)
          .height(7)
          .borderRadius(4)
          .backgroundColor(this.store.isStreaming && !this.store.studioOutputStopped ? Colors.tallyLiveDot : Colors.studioSub)
        Text(this.deviceLabel())
          .fontSize(12)
          .fontColor(Colors.white)
          .maxLines(1)
        Text('·')
          .fontSize(12)
          .fontColor(Colors.studioSub)
        Text(this.store.lanIp !== '127.0.0.1' ? 'Wi-Fi' : '离线')
          .fontSize(12)
          .fontColor(Colors.studioSub)
      }

      Blank()

      Row({ space: 10 }) {
        Row({ space: 5 }) {
          Text(this.studioSpecLabel())
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(Colors.white)
          SymbolGlyph(SysIcons.CHEVRON_DOWN)
            .fontSize(12)
            .fontColor([Colors.studioSub])
        }
        .height(34)
        .padding({ left: 12, right: 10 })
        .backgroundColor(this.studioSpecOpen ? Colors.accentSoftBg : Colors.modalCard)
        .borderRadius(999)
        .border({ width: 0.8, color: this.studioSpecOpen ? Colors.accent : Colors.modalBorder })
        .onClick(() => {
          this.studioSpecAspect = this.store.activePreset.aspect;
          this.studioSpecOpen = !this.studioSpecOpen;
          this.store.hapticTick();
        })

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph(this.store.audioEnabled ? SysIcons.MIC_ON : SysIcons.MIC_OFF)
            .fontSize(17)
            .fontColor([this.store.audioEnabled ? Colors.tallyLiveDot : Colors.studioSub])
        }
        .width(36)
        .height(36)
        .backgroundColor(Colors.studioElevated)
        .border({ width: 0.8, color: Colors.modalBorder })
        .accessibilityText('麦克风')
        .onClick(() => {
          this.store.toggleAudioOutput(!this.store.audioEnabled);
        })

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph(SysIcons.FREEZE_FRAME)
            .fontSize(17)
            .fontColor([this.store.isFrozen ? Colors.accent : Colors.studioSub])
        }
        .width(36)
        .height(36)
        .backgroundColor(Colors.studioElevated)
        .border({ width: 0.8, color: Colors.modalBorder })
        .accessibilityText('定格')
        .onClick(() => {
          this.store.toggleFreeze();
        })

        Button({ type: ButtonType.Capsule }) {
          Row({ space: 6 }) {
            SymbolGlyph(this.store.studioOutputStopped ? SysIcons.PLAY : SysIcons.STOP_CIRCLE)
              .fontSize(14)
              .fontColor([this.store.studioOutputStopped ? Colors.black : Colors.white])
            Text(this.store.studioOutputStopped ? '开始输出' : '停止输出')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.store.studioOutputStopped ? Colors.black : Colors.white)
          }
        }
        .height(36)
        .padding({ left: 12, right: 12 })
        .backgroundColor(this.store.studioOutputStopped ? Colors.accent : Colors.tallyRecSolid)
        .onClick(() => {
          if (this.store.studioOutputStopped) {
            this.store.resumeStudioOutput();
          } else {
            this.store.pauseStudioOutput();
          }
        })

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph(SysIcons.SETTINGS)
            .fontSize(18)
            .fontColor([Colors.white])
        }
        .width(36)
        .height(36)
        .backgroundColor(Colors.studioElevated)
        .border({ width: 0.8, color: Colors.modalBorder })
        .accessibilityText('设置')
        .onClick(() => {
          this.store.pushPage('settings');
        })
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph(SysIcons.EYE_OFF)
            .fontSize(17)
            .fontColor([Colors.white])
        }
        .width(36)
        .height(36)
        .backgroundColor(Colors.studioElevated)
        .border({ width: 0.8, color: Colors.modalBorder })
        .accessibilityText('关闭预览并保持推流')
        .onClick(() => {
          this.store.enterPreviewBlackout();
        })
      }
    }
    .width('100%')
    .height(64)
    .padding({ left: 24, right: 24 })
    .backgroundColor(Colors.studioBg)
    .border({ width: { bottom: 1 }, color: Colors.modalDivider })
  }

  @Builder
  private studioOverlay() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Column() {
        this.studioTopBar()
        Row() {
          if (this.store.studioOutputStopped) {
            Column({ space: 8 }) {
              Text('输出已停止')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(Colors.white)
              Text('点击右上角「开始输出」恢复')
                .fontSize(12)
                .fontColor(Colors.studioSub)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Center)
            .justifyContent(FlexAlign.Center)
          } else {
            Blank()
              .layoutWeight(1)
          }
          this.studioSidePanel()
        }
        .width('100%')
        .layoutWeight(1)
      }
      .width('100%')
      .height('100%')

      if (this.studioSpecOpen) {
        Row()
          .width('100%')
          .height('100%')
          .onClick(() => {
            this.studioSpecOpen = false;
          })
        this.studioOutputPanel()
      }
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Default)
  }

  // 仅本机可见的构图参考线（绝不进入 OBS 推流！）
  @Builder
  private compositionGuidesOverlay() {
    if (this.store.gridGuideGrid) {
      Stack() {
        Row()
          .width('100%').height(0.7).backgroundColor(Colors.guideLine)
          .position({ x: 0, y: '33.3%' })
        Row()
          .width('100%').height(0.7).backgroundColor(Colors.guideLine)
          .position({ x: 0, y: '66.6%' })
        Column()
          .width(0.7).height('100%').backgroundColor(Colors.guideLine)
          .position({ x: '33.3%', y: 0 })
        Column()
          .width(0.7).height('100%').backgroundColor(Colors.guideLine)
          .position({ x: '66.6%', y: 0 })
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.None)
    }
    if (this.store.gridGuideFilm) {
      Stack() {
        Row()
          .width('100%').height(0.8).backgroundColor(Colors.guideLine)
          .position({ x: 0, y: '18%' })
        Row()
          .width('100%').height(0.8).backgroundColor(Colors.guideLine)
          .position({ x: 0, y: '82%' })
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.None)
    }
    if (this.store.gridGuideCross) {
      Stack({ alignContent: Alignment.Center }) {
        Row().width(36).height(1).backgroundColor(Colors.guideLine)
        Column().width(1).height(36).backgroundColor(Colors.guideLine)
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.None)
    }
  }

  // Canvas 图层编辑态的可视化选中边框（直接响应 @Trace 坐标，拖拽自定义/内置图层实时紧贴不漂移！）
  @Builder
  private canvasLayerSelectionGuide() {
    if (this.store.activeModal === 'layers') {
      if (this.store.selectedCustomLayerId.length > 0) {
        if (this.store.selectedCustomLayer && this.store.selectedCustomLayer.visible) {
          Row()
            .width(this.customLayerGuideRect(this.store.selectedCustomLayer)[2])
            .height(this.customLayerGuideRect(this.store.selectedCustomLayer)[3])
            .border({ width: 1.5, color: Colors.canvasSelectBorder, style: BorderStyle.Dashed })
            .borderRadius(12)
            .position({
              x: this.customLayerGuideRect(this.store.selectedCustomLayer)[0],
              y: this.customLayerGuideRect(this.store.selectedCustomLayer)[1]
            })
            .hitTestBehavior(HitTestMode.None)
        }
      } else if (this.store.selectedLayer === 'card' && this.store.showSpeakerCard) {
        Row()
          .width(this.cardGuideRect()[2])
          .height(this.cardGuideRect()[3])
          .border({ width: 1.5, color: Colors.canvasSelectBorder, style: BorderStyle.Dashed })
          .borderRadius(12)
          .position({
            x: this.cardGuideRect()[0],
            y: this.cardGuideRect()[1]
          })
          .hitTestBehavior(HitTestMode.None)
      } else if (this.store.selectedLayer === 'sticker' && this.store.showSticker) {
        Row()
          .width(this.stickerGuideRect(this.store.stickerX, this.store.stickerY, this.store.stickerScale)[2])
          .height(this.stickerGuideRect(this.store.stickerX, this.store.stickerY, this.store.stickerScale)[3])
          .border({ width: 1.5, color: Colors.canvasSelectBorder, style: BorderStyle.Dashed })
          .borderRadius(12)
          .position({
            x: this.stickerGuideRect(this.store.stickerX, this.store.stickerY, this.store.stickerScale)[0],
            y: this.stickerGuideRect(this.store.stickerX, this.store.stickerY, this.store.stickerScale)[1]
          })
          .hitTestBehavior(HitTestMode.None)
      } else if (this.store.selectedLayer === 'logo' && this.store.hasCustomLogo) {
        Row()
          .width(this.logoGuideRect()[2])
          .height(this.logoGuideRect()[3])
          .border({ width: 1.5, color: Colors.canvasSelectBorder, style: BorderStyle.Dashed })
          .borderRadius(10)
          .position({
            x: this.logoGuideRect()[0],
            y: this.logoGuideRect()[1]
          })
          .hitTestBehavior(HitTestMode.None)
      } else if (this.store.selectedLayer === 'camera' && (this.store.camW < 0.99 || this.store.camH < 0.99)) {
        Row()
          .width(this.cameraGuideRect()[2])
          .height(this.cameraGuideRect()[3])
          .border({ width: 1.5, color: Colors.canvasSelectBorder, style: BorderStyle.Dashed })
          .borderRadius(16)
          .position({
            x: this.cameraGuideRect()[0],
            y: this.cameraGuideRect()[1]
          })
          .hitTestBehavior(HitTestMode.None)
      }
    }
  }

  build() {
    Navigation(this.store.navStack) {
      Stack() {
        // 1. 全屏实时 GPU 取景与手势交互画布
        Stack({ alignContent: Alignment.Center }) {
          XComponent({
            id: 'prismCamPreviewSurface',
            type: XComponentType.SURFACE,
            controller: this.xController
          })
            .onLoad(() => {
              const surfaceId = this.xController.getXComponentSurfaceId();
              this.store.onXComponentReady(surfaceId);
            })
            .onAreaChange((_oldVal: Area, newVal: Area) => {
              this.previewX = Number(newVal.position.x) || 0;
              this.previewY = Number(newVal.position.y) || 0;
              this.previewW = Number(newVal.width) || this.canvasW;
              this.previewH = Number(newVal.height) || this.canvasH;
            })
            .width(this.studioWideMode() ? this.studioPreviewFrameWidth() : '100%')
            .height(this.studioWideMode() ? this.studioPreviewFrameHeight() : '100%')
            .position({
              x: this.studioWideMode() ? this.studioPreviewX() : 0,
              y: this.studioWideMode() ? this.studioPreviewY() : 0
            })
            .borderRadius(this.studioWideMode() ? 18 : 0)
            .border({ width: this.studioWideMode() ? 1 : 0, color: Colors.modalBorder })
            .clip(this.studioWideMode())

          if (this.store.privacyAccepted && this.store.hasCameraPermission &&
            this.store.isSimulatorPreview && !this.studioWideMode()) {
            Image($rawfile('sprites/viewfinder_macro_pcb.webp'))
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Cover)
              .hitTestBehavior(HitTestMode.None)
          }

          if (!this.studioWideMode()) {
            this.compositionGuidesOverlay()
            this.canvasLayerSelectionGuide()
          }
        }
        .width('100%')
        .height('100%')
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .onAreaChange((_oldVal: Area, newVal: Area) => {
          this.canvasW = Number(newVal.width) || 360;
          this.canvasH = Number(newVal.height) || 780;
        })
        .gesture(
          GestureGroup(GestureMode.Exclusive,
            // 双击画面：快捷翻转前后镜头
            TapGesture({ count: 2 })
              .onAction(() => {
                if (this.store.privacyAccepted && this.store.hasCameraPermission &&
                  this.store.doubleTapFlip && this.store.activeModal === 'none') {
                  this.wakeHud();
                  this.flipBounceTrigger++;
                  this.store.switchLens(this.store.lensSlot === 'front' ? 'wide' : 'front');
                }
              }),

            // 单击画面：若控栏隐藏则呼出；若打开 Modal 则轻点空白收起；否则点按对焦 + 测光！
            TapGesture({ count: 1 })
              .onAction((ev: GestureEvent) => {
                if (!this.store.privacyAccepted || !this.store.hasCameraPermission) {
                  return;
                }
                if (this.store.activeModal !== 'none') {
                  if (this.store.activeModal === 'layers') {
                    if (ev.fingerList && ev.fingerList.length > 0) {
                      this.hitTestAndSelectLayer(ev.fingerList[0].localX, ev.fingerList[0].localY);
                    }
                  } else {
                    this.store.closeModal();
                    this.scheduleAutoHide();
                  }
                  return;
                }
                if (!this.store.hudVisible) {
                  this.wakeHud();
                  return;
                }
                this.wakeHud();
                if (ev.fingerList && ev.fingerList.length > 0) {
                  this.triggerFocusReticle(ev.fingerList[0].localX, ev.fingerList[0].localY);
                }
              }),

            // 双指捏合：图层编辑态缩放选中图层；取景态丝滑光学变焦（0.6x..10x）！
            PinchGesture({ fingers: 2 })
              .onActionStart(() => {
                this.lastPinchScale = 1.0;
                this.pinchStartZoom = this.store.lensSlot === 'front'
                  ? this.store.zoomRatio : this.store.opticalZoom;
              })
              .onActionUpdate((ev: GestureEvent) => {
                if (!this.store.privacyAccepted || !this.store.hasCameraPermission) {
                  return;
                }
                if (this.store.activeModal === 'layers') {
                  const delta = ev.scale / Math.max(0.05, this.lastPinchScale);
                  this.lastPinchScale = ev.scale;
                  this.store.scaleSelectedLayer(delta);
                  return;
                }
                const target = this.pinchStartZoom * ev.scale;
                this.store.setPinchOpticalZoom(target);
                this.showZoomBadge(this.store.lensSlot === 'front' ? this.store.zoomRatio : this.store.opticalZoom);
              }),

            // 单指滑动：图层编辑态拖动图层；对焦框激活时上下滑动调曝光；下滑隐藏控栏！
            PanGesture({ distance: 4 })
              .onActionStart((ev: GestureEvent) => {
                this.lastPanX = 0;
                this.lastPanY = 0;
                this.layerDragX = 0;
                this.layerDragY = 0;
                this.layerDragAppliedAt = 0;
                if (this.store.activeModal === 'layers' && ev.fingerList && ev.fingerList.length > 0) {
                  this.hitTestAndSelectLayer(ev.fingerList[0].localX, ev.fingerList[0].localY);
                }
              })
              .onActionUpdate((ev: GestureEvent) => {
                if (!this.store.privacyAccepted || !this.store.hasCameraPermission) {
                  return;
                }
                const dx = ev.offsetX - this.lastPanX;
                const dy = ev.offsetY - this.lastPanY;
                this.lastPanX = ev.offsetX;
                this.lastPanY = ev.offsetY;

                if (this.store.activeModal === 'layers') {
                  const content = this.previewContentRect();
                  this.layerDragX += dx / Math.max(1, content[2]);
                  this.layerDragY += dy / Math.max(1, content[3]);
                  const now = Date.now();
                  if (this.layerDragAppliedAt === 0 || now - this.layerDragAppliedAt >= 33) {
                    this.applyPendingLayerDrag();
                    this.layerDragAppliedAt = now;
                  }
                  return;
                }
                if (this.focusVisible && Math.abs(dy) > Math.abs(dx) * 0.7) {
                  // 上滑提亮、下滑压暗硬件曝光补偿
                  const nextEv = this.store.hwEvBias - dy * 0.025;
                  this.store.adjustHardwareEv(nextEv);
                  return;
                }
                if (this.store.activeModal === 'none' && this.store.hudVisible && ev.offsetY > 70 && Math.abs(ev.offsetX) < 50) {
                  this.hideHudNow();
                } else if (this.store.activeModal === 'none' && !this.store.hudVisible && ev.offsetY < -50) {
                  this.wakeHud();
                }
              })
              .onActionEnd(() => {
                this.finishLayerDrag();
              })
              .onActionCancel(() => {
                this.finishLayerDrag();
              })
          )
        )
        .parallelGesture(
          // 长按画面：仅非 Modal 取景态锁定/解锁曝光与焦点，绝不抢占图层拖拽手势
          LongPressGesture({ duration: 480 })
            .onAction((ev: GestureEvent) => {
              if (!this.store.privacyAccepted || !this.store.hasCameraPermission || this.store.activeModal !== 'none') {
                return;
              }
              this.wakeHud();
              if (ev.fingerList && ev.fingerList.length > 0) {
                this.focusPxX = Math.max(40, Math.min(this.canvasW - 40, ev.fingerList[0].localX));
                this.focusPxY = Math.max(80, Math.min(this.canvasH - 120, ev.fingerList[0].localY));
                this.focusVisible = true;
              }
              this.store.toggleAeAfLock();
            })
        )

        // 对焦框 + 曝光太阳指示（随手势实时反馈，绝不入 OBS！）
        if (this.focusVisible && this.store.privacyAccepted && this.store.hasCameraPermission && !this.studioWideMode()) {
          Column({ space: 4 }) {
            Row({ space: 6 }) {
              Stack({ alignContent: Alignment.Center }) {
                Row()
                  .width(62)
                  .height(62)
                  .border({ width: 1.5, color: Colors.focusReticle })
                  .borderRadius(8)
              }

              Column({ space: 2 }) {
                SymbolGlyph(SysIcons.SUN_MAX)
                  .fontSize(16)
                  .fontColor([Colors.focusReticle])
                Text(`${this.store.hwEvBias >= 0 ? '+' : ''}${this.store.hwEvBias.toFixed(1)}`)
                  .fontSize(10)
                  .fontColor(Colors.focusReticle)
                  .fontFeature('"tnum"')
              }
            }
            if (this.store.aeAfLocked) {
              Text('AE/AF 锁定')
                .fontSize(10)
                .fontWeight(FontWeight.Medium)
                .fontColor(Colors.black)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .borderRadius(999)
                .backgroundColor(Colors.focusReticle)
            }
          }
          .position({ x: this.focusPxX - 31, y: this.focusPxY - 31 })
          .hitTestBehavior(HitTestMode.None)
        }

        // 双指变焦浮动倍率胶囊
        if (this.zoomBadgeText.length > 0 && !this.studioWideMode()) {
          Text(this.zoomBadgeText)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(Colors.white)
            .fontFeature('"tnum"')
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
            .backgroundColor(Colors.scrimDark)
            .backdropBlur(16)
            .borderRadius(999)
            .position({ top: 76 })
            .alignSelf(ItemAlign.Center)
            .hitTestBehavior(HitTestMode.None)
        }

        // 2A. 首次启动隐私明示同意门禁（未勾选同意前绝不申请任何权限或读取联网/购买状态）
        if (this.store.privacyChecked && !this.store.privacyAccepted) {
          Column() {
            Column({ space: 16 }) {
              Image($r('app.media.ic_brand_cam'))
                .width(64)
                .height(64)
                .borderRadius(16)
                .objectFit(ImageFit.Cover)

              Text('欢迎使用棱镜相机')
                .fontSize(20)
                .fontWeight(FontWeight.Bold)
                .fontColor(Colors.white)

              Text('棱镜相机是一款本地优先的局域网 OBS 专业机位工具。相机画面、麦克风声音（默认关闭）及端侧 AI 人像与美颜处理均在本机实时完成，不会上传至运营者服务器。我们仅在你明确同意后申请相机等必要权限，并可按需使用华为应用内购买服务校验 Pro 权益。')
                .fontSize(13)
                .lineHeight(20)
                .fontColor(Colors.studioInk)
                .width('100%')

              Row({ space: 10 }) {
                Checkbox({ name: 'privacy_consent', group: 'privacy' })
                  .select(this.privacyBoxChecked)
                  .selectedColor(Colors.prismBlue)
                  .unselectedColor(Colors.studioSub)
                  .width(20)
                  .height(20)
                  .onChange((checked: boolean) => {
                    this.privacyBoxChecked = checked;
                  })

                Text() {
                  Span('我已阅读并同意 ')
                    .fontColor(Colors.studioInk)
                  Span('《隐私政策》')
                    .fontColor(Colors.accent)
                    .onClick(() => {
                      this.store.pushPage('legal_privacy');
                    })
                  Span(' 与 ')
                    .fontColor(Colors.studioInk)
                  Span('《用户协议》')
                    .fontColor(Colors.accent)
                    .onClick(() => {
                      this.store.pushPage('legal_terms');
                    })
                }
                .fontSize(13)
                .lineHeight(20)
                .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)

              Row({ space: 12 }) {
                Button('不同意', { type: ButtonType.Capsule })
                  .layoutWeight(1)
                  .height(46)
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Colors.white)
                  .backgroundColor(Colors.studioElevated)
                  .border({ width: 1, color: Colors.studioLine })
                  .onClick(() => {
                    this.store.declinePrivacy();
                  })

                Button('同意并继续', { type: ButtonType.Capsule })
                  .layoutWeight(1)
                  .height(46)
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Colors.white)
                  .backgroundColor(Colors.prismBlue)
                  .onClick(() => {
                    if (!this.privacyBoxChecked) {
                      this.store.showToast('请先勾选同意《隐私政策》与《用户协议》');
                      return;
                    }
                    void this.store.acceptPrivacy();
                  })
              }
              .width('100%')
            }
            .width('100%')
            .constraintSize({ maxWidth: 380 })
            .padding(24)
            .backgroundColor(Colors.studioPanel)
            .borderRadius(24)
            .border({ width: 1, color: Colors.studioLine })
            .alignItems(HorizontalAlign.Center)
          }
          .width('100%')
          .height('100%')
          .padding({ left: 24, right: 24 })
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .backgroundColor(Colors.studioBg)
          .hitTestBehavior(HitTestMode.Default)
        } else if (this.store.privacyAccepted && this.store.permissionChecked && !this.store.hasCameraPermission) {
          // 2B. 已同意隐私政策后的相机权限引导
          Column({ space: 18 }) {
            Image($r('app.media.ic_brand_cam'))
              .width(88)
              .height(88)
              .borderRadius(22)
              .objectFit(ImageFit.Cover)

            Text('需要相机权限')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(Colors.white)

            Text('棱镜相机需要相机权限，用于实时取景、光学变焦与本地 OBS 推流')
              .fontSize(13)
              .lineHeight(20)
              .fontColor(Colors.studioSub)
              .textAlign(TextAlign.Center)
              .constraintSize({ maxWidth: 280 })

            Button('开启相机', { type: ButtonType.Capsule })
              .height(48)
              .padding({ left: 32, right: 32 })
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(Colors.white)
              .backgroundColor(Colors.prismBlue)
              .onClick(() => {
                this.store.requestCameraAndStart();
              })

            Row({ space: 16 }) {
              Text('《隐私政策》')
                .fontSize(12)
                .fontColor(Colors.accent)
                .onClick(() => {
                  this.store.pushPage('legal_privacy');
                })
              Text('《用户协议》')
                .fontSize(12)
                .fontColor(Colors.accent)
                .onClick(() => {
                  this.store.pushPage('legal_terms');
                })
            }
          }
          .padding({ left: 24, right: 24 })
        }

        // 3. 极简可隐藏悬浮控栏（顶栏仅 3 个高价值元素；麦克风已收进设置；无 Modal 时可下滑隐藏、点击呼出）
        if (this.store.privacyAccepted && this.store.hasCameraPermission) {
          Column() {
            // 顶栏（Stack 保证中间输出规格胶囊严格像素级居中）：左 [连 OBS] · 中 [输出胶囊] · 右 [设置]
            Stack({ alignContent: Alignment.Center }) {
              Row() {
                // 1. OBS 连接状态胶囊
                Row({ space: 6 }) {
                  if (this.store.obsClients > 0) {
                    Row()
                      .width(7)
                      .height(7)
                      .borderRadius(4)
                      .backgroundColor(Colors.tallyLiveDot)
                  } else {
                    SymbolGlyph(SysIcons.WIFI)
                      .fontSize(16)
                      .fontColor([Colors.white])
                  }
                  Text(this.store.obsClients > 0 ? 'OBS 已连接' : '连接 OBS')
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Colors.white)
                }
                .height(40)
                .padding({ left: 12, right: 12 })
                .backgroundColor(Colors.studioElevated)
                .backdropBlur(18)
                .borderRadius(999)
                .border({ width: 0.8, color: Colors.modalBorder })
                .accessibilityText('扫码连接电脑 OBS')
                .onClick(() => {
                  this.wakeHud();
                  this.store.pushPage('obs_scan');
                })

                Blank()

                // 关闭预览但保持推流
                Button({ type: ButtonType.Circle }) {
                  SymbolGlyph(SysIcons.EYE_OFF)
                    .fontSize(20)
                    .fontColor([Colors.white])
                }
                .width(44)
                .height(44)
                .border({ width: 0.8, color: Colors.modalBorder })
                .backdropBlur(18)
                .backgroundColor(Colors.studioElevated)
                .accessibilityText('关闭预览并保持推流')
                .margin({ right: 8 })
                .onClick(() => {
                  this.wakeHud();
                  this.store.enterPreviewBlackout();
                })

                // 3. 设置中心
                Button({ type: ButtonType.Circle }) {
                  SymbolGlyph(SysIcons.SETTINGS)
                    .fontSize(20)
                    .fontColor([Colors.white])
                }
                .width(44)
                .height(44)
                .backgroundColor(Colors.studioElevated)
                .backdropBlur(18)
                .border({ width: 0.8, color: Colors.modalBorder })
                .accessibilityText('设置')
                .onClick(() => {
                  this.wakeHud();
                  this.store.pushPage('settings');
                })
              }
              .width('100%')

              // 2. 严格居中：输出画幅规格胶囊（点击就地弹半透明选择浮窗）
              Row({ space: 4 }) {
                Text(this.store.hudSpecLabel)
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Colors.white)
                  .fontFeature('"tnum"')
                SymbolGlyph(SysIcons.CHEVRON_DOWN)
                  .fontSize(12)
                  .fontColor([Colors.studioSub])
              }
              .height(40)
              .padding({ left: 12, right: 10 })
              .backgroundColor(this.store.activeModal === 'output' ? Colors.modalCardActive : Colors.studioElevated)
              .backdropBlur(18)
              .borderRadius(999)
              .border({ width: 0.8, color: Colors.modalBorder })
              .accessibilityText('切换输出分辨率与画幅')
              .onClick(() => {
                this.wakeHud();
                this.store.openModal('output');
              })
            }
            .width('100%')
            .height(44)
            .padding({ left: 16, right: 16, top: 8 })
            .opacity(this.store.hudVisible || this.store.activeModal !== 'none' ? 1.0 : 0.0)
            .translate({ y: this.store.hudVisible || this.store.activeModal !== 'none' ? 0 : -48 })
            .hitTestBehavior(
              this.store.hudVisible || this.store.activeModal !== 'none' ? HitTestMode.Default : HitTestMode.None
            )

            Blank()

            // 底部：打开 Modal 时展示半透明实时调节浮窗；否则展示极简可隐藏底栏
            if (this.store.activeModal !== 'none') {
              StudioBottomModalHost()
                .transition(TransitionEffect.move(TransitionEdge.BOTTOM).animation({ duration: 220, curve: Curve.FastOutSlowIn }))
            } else {
              Column() {
                Row() {
                  this.dockToolBtn('framing', SysIcons.FRAMING_CROP, '构图')
                  this.dockToolBtn('portrait', SysIcons.BG_CUTOUT, '人像')
                  this.dockToolBtn('color', SysIcons.FILTER_LUT, '调色')
                  this.dockToolBtn('layers', SysIcons.LAYERS_3D, '场景')
                }
                .width('100%')
                .height(66)
                .padding({ left: 6, right: 6 })
                .backgroundColor(Colors.scrimDark)
                .backdropBlur(24)
                .borderRadius(33)
                .border({ width: 0.8, color: Colors.modalBorder })
              }
              .width('100%')
              .padding({ left: 16, right: 16, bottom: 30 })
              .alignItems(HorizontalAlign.Center)
              .opacity(this.store.hudVisible ? 1.0 : 0.0)
              .translate({ y: this.store.hudVisible ? 0 : 120 })
              .hitTestBehavior(this.store.hudVisible ? HitTestMode.Default : HitTestMode.None)
            }
          }
          .width('100%')
          .height('100%')
          .visibility(this.studioWideMode() ? Visibility.None : Visibility.Visible)
          .hitTestBehavior(HitTestMode.Transparent)
        }

        if (this.store.privacyAccepted && this.store.hasCameraPermission && this.studioWideMode()) {
          this.studioOverlay()
        }

        // 直播中且控栏隐藏时的极简状态胶囊
        if (this.store.privacyAccepted && this.store.hasCameraPermission && this.store.obsClients > 0 &&
          !this.store.hudVisible && this.store.activeModal === 'none' && !this.studioWideMode()) {
          Row({ space: 8 }) {
            Row()
              .width(7)
              .height(7)
              .borderRadius(4)
              .backgroundColor(Colors.tallyLiveDot)
            Text('LIVE')
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor(Colors.white)
          }
          .height(32)
          .padding({ left: 11, right: 11 })
          .backgroundColor(Colors.scrimDark)
          .backdropBlur(18)
          .borderRadius(999)
          .border({ width: 0.8, color: Colors.modalBorder })
          .position({ left: 16, top: 58 })
          .hitTestBehavior(HitTestMode.None)
        }

        // 人工智能生成合成显式标识（开启人像/美颜/染发/人脸合成特效时固定展示于取景画布左上角）
        if (this.store.privacyAccepted && this.store.hasCameraPermission && this.store.isAiSynthesisActive) {
          Row({ space: 6 }) {
            Row()
              .width(6)
              .height(6)
              .borderRadius(3)
              .backgroundColor(Colors.accent)
            Text('AI生成')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(Colors.white)
          }
          .height(26)
          .padding({ left: 10, right: 10 })
          .backgroundColor(Colors.scrimDark)
          .backdropBlur(16)
          .borderRadius(999)
          .border({ width: 0.8, color: Colors.modalBorder })
          .position({
            left: this.studioWideMode() ? this.studioPreviewX() + 14 : 16,
            top: this.studioWideMode()
              ? this.studioPreviewY() + 14
              : ((!this.store.hudVisible && this.store.activeModal === 'none' && this.store.obsClients > 0) ? 98 : 62)
          })
          .hitTestBehavior(HitTestMode.None)
        }

        // 关闭预览模式：保持相机与推流，只遮住本机画面并在后台停止预览绘制
        if (this.store.previewBlackout) {
          Row()
            .width('100%')
            .height('100%')
            .backgroundColor(Colors.black)
            .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
            .hitTestBehavior(HitTestMode.Block)
            .accessibilityText('轻触屏幕恢复预览')
            .onClick(() => {
              this.store.exitPreviewBlackout();
              this.wakeHud();
            })
        }

        // 4. 轻提示胶囊
        if (this.store.toastMessage.length > 0) {
          Text(this.store.toastMessage)
            .fontSize(13)
            .fontColor(Colors.white)
            .padding({ left: 16, right: 16, top: 9, bottom: 9 })
            .backgroundColor(Colors.scrimDark)
            .backdropBlur(16)
            .borderRadius(999)
            .position({ top: 58 })
            .alignSelf(ItemAlign.Center)
            .hitTestBehavior(HitTestMode.None)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Colors.black)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) {
          this.store.noteScreenInteraction();
        }
      })
    }
    .hideTitleBar(true)
    .mode(NavigationMode.Stack)
    .navDestination(this.routeMap)
    .onNavBarStateChange((isVisible: boolean) => {
      this.store.syncStatusBarForRoute(isVisible);
      this.store.refreshDimSchedule();
    })
  }
}
