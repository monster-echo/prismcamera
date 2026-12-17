import { Colors } from '../common/Colors';
import {
  AccentColorSwatch,
  AppConstants,
  BgModeItem,
  ColorWheelDef,
  CustomCanvasLayer,
  EffectPresetItem,
  HairColorPreset,
  LutAssetItem,
  LutPresetItem,
  SceneTemplateItem,
  StreamPresetSpec,
  StudioBgSwatch
} from '../common/Constants';
import { SysIcons } from '../common/SysIcons';
import { ActiveModalKind, CanvasLayerKind, LensSlot } from '../common/Types';
import { CamStore } from '../services/CamStore';

/**
 * 二级菜单页签。独立成组件，保证 active 随状态变化刷新。
 */
@ComponentV2
struct StudioTabItem {
  @Param label: string = '';
  @Param active: boolean = false;
  @Param onSelect: () => void = () => {};

  build() {
    Text(this.label)
      .fontSize(12.5)
      .fontWeight(this.active ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.active ? Colors.white : Colors.studioSub)
      .height(40)
      .padding({ left: 1, right: 1, top: 10, bottom: 8 })
      .border({ width: { bottom: this.active ? 2 : 0 }, color: Colors.accent })
      .onClick(() => {
        this.onSelect();
      })
  }
}

/**
 * 棱镜相机半透明底部实时调节 Modal 集合：
 * - 全部操作所见即所得，保留上方 65%~74% 完整实时相机取景画布！
 * - 严格遵守零字面量 hex、全部使用系统原生 SymbolGlyph 图标。
 */
@ComponentV2
export struct StudioBottomModalHost {
  @Param embedded: boolean = false;
  @Param forcedKind: ActiveModalKind = 'none';
  @Local store: CamStore = CamStore.get();
  @Local portraitTab: number = 0; // 0=AI背景与描边, 1=美颜塑形, 2=AI染发, 3=人脸特效
  @Local beautyIdx: number = 0;   // 0=磨皮, 1=美白, 2=瘦脸, 3=大眼
  @Local colorTab: number = 0;    // 0=3D LUT, 1=色彩微调轮盘
  @Local colorWheelIdx: number = 0;
  @Local outputAspect: string = '9:16';
  @Local layersTab: number = 0;   // 0=场景预设, 1=画布图层
  @Local editingCardText: boolean = false;
  @Local sceneNameDraft: string = '';
  @Local renamingScene: boolean = false;
  @Local confirmDeleteScene: boolean = false;

  aboutToAppear(): void {
    this.outputAspect = this.store.activePreset.aspect;
  }

  private wheelIconFor(key: string): Resource {
    if (key === 'exposureEv') return SysIcons.EXPOSURE;
    if (key === 'wbTempPct') return SysIcons.COLOR_TEMP;
    if (key === 'wbTintPct') return SysIcons.PAINT_BRUSH;
    if (key === 'brightnessPct') return SysIcons.BRIGHTNESS;
    if (key === 'contrastPct') return SysIcons.CONTRAST;
    if (key === 'saturationPct') return SysIcons.SATURATION;
    if (key === 'vibrancePct') return SysIcons.EFFECTS_WAND;
    if (key === 'hueDeg') return SysIcons.HUE_WHEEL;
    if (key === 'gammaPct') return SysIcons.SUN_MAX;
    return SysIcons.SLIDER_PREFS;
  }

  private formatWheelValue(item: ColorWheelDef, rawVal: number): string {
    if (item.key === 'exposureEv') {
      const ev = rawVal / 10;
      return `${ev >= 0 ? '+' : ''}${ev.toFixed(1)} ${item.unit}`;
    }
    return `${rawVal > 0 && item.min < 0 ? '+' : ''}${rawVal}${item.unit}`;
  }

  private currentKind(): ActiveModalKind {
    return this.forcedKind !== 'none' ? this.forcedKind : this.store.activeModal;
  }

  @Builder
  private modalHeader(title: string, rightText?: string, onRightTap?: () => void) {
    if (!this.embedded) {
      Row({ space: 8 }) {
        Text(title)
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(Colors.white)

        Blank()

        if (rightText && onRightTap) {
          Text(rightText)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(Colors.studioSub)
            .padding({ left: 6, right: 6, top: 4, bottom: 4 })
            .onClick(() => {
              onRightTap();
            })
        }

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph(SysIcons.CLOSE_X)
            .fontSize(15)
            .fontColor([Colors.studioSub])
        }
        .width(26)
        .height(26)
        .backgroundColor(Colors.transparent)
        .accessibilityText('关闭面板')
        .onClick(() => {
          this.editingCardText = false;
          this.store.closeModal();
        })
      }
      .width('100%')
      .height(30)
    }
  }

  @Builder
  private tabBtn(label: string, isActive: () => boolean, onSelect: () => void) {
    Text(label)
      .fontSize(13)
      .fontWeight(isActive() ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(isActive() ? Colors.black : Colors.studioInk)
      .padding({ left: 14, right: 14, top: 6, bottom: 6 })
      .borderRadius(999)
      .backgroundColor(isActive() ? Colors.white : Colors.transparent)
      .onClick(() => {
        onSelect();
      })
  }

  @Builder
  private lensChip(slot: LensSlot, label: string) {
    Text(label)
      .fontSize(12)
      .fontWeight(this.store.lensSlot === slot ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.store.lensSlot === slot ? Colors.white : Colors.studioSub)
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .borderRadius(999)
      .backgroundColor(this.store.lensSlot === slot ? Colors.accentSoftBg : Colors.modalCard)
      .border({ width: 1, color: this.store.lensSlot === slot ? Colors.accent : Colors.modalBorder })
      .onClick(() => {
        this.store.switchLens(slot);
        this.store.hapticTick();
      })
  }

  @Builder
  private framingChip(icon: Resource, label: () => string, isActive: () => boolean, isEnabled: () => boolean, onTap: () => void) {
    Column({ space: 6 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(icon)
          .fontSize(20)
          .fontColor([isActive() ? Colors.black : Colors.white])
      }
      .width(44)
      .height(44)
      .borderRadius(22)
      .backgroundColor(isActive() ? Colors.white : Colors.modalCard)

      Text(label())
        .fontSize(11)
        .fontColor(isActive() ? Colors.white : Colors.studioSub)
        .maxLines(1)
    }
    .opacity(isEnabled() ? 1.0 : 0.34)
    .enabled(isEnabled())
    .onClick(() => {
      onTap();
    })
  }

  // ==================== 1. 输出规格浮窗 ====================
  private presetOptionLabel(spec: StreamPresetSpec): string {
    if (spec.height >= 2160) {
      return `4K${spec.fps}`;
    }
    const res = spec.height >= 1080 ? '1080p' : (spec.height >= 720 ? '720p' : `${spec.height}p`);
    return `${res}${spec.fps}`;
  }

  @Builder
  private outputRatioTab(aspect: string) {
    Row({ space: 7 }) {
      Row()
        .width(aspect === '9:16' ? 9 : (aspect === '16:9' ? 16 : 14))
        .height(aspect === '9:16' ? 16 : (aspect === '16:9' ? 9 : 11))
        .border({ width: 1.5, color: aspect === this.outputAspect ? Colors.accent : Colors.studioSub })
        .borderRadius(2)
      Text(aspect)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(aspect === this.outputAspect ? Colors.white : Colors.studioSub)
    }
    .layoutWeight(1)
    .height(44)
    .justifyContent(FlexAlign.Center)
    .borderRadius(12)
    .backgroundColor(aspect === this.outputAspect ? Colors.accentSoftBg : Colors.modalCard)
    .border({ width: 1, color: aspect === this.outputAspect ? Colors.accent : Colors.modalBorder })
    .onClick(() => {
      this.outputAspect = aspect;
    })
  }

  @Builder
  private outputModal() {
    Column({ space: 12 }) {
      this.modalHeader('输出规格')

      Row({ space: 8 }) {
        this.outputRatioTab('9:16')
        this.outputRatioTab('16:9')
        this.outputRatioTab('4:3')
      }
      .width('100%')

      Grid() {
        ForEach(AppConstants.STREAM_PRESETS.filter((p): boolean => p.aspect === this.outputAspect),
          (spec: StreamPresetSpec) => {
            GridItem() {
              Row({ space: 8 }) {
                Text(this.presetOptionLabel(spec))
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
                this.store.closeModal();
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
  }

  // ==================== 2. 构图浮窗 ====================
  @Builder
  private framingModal() {
    Column({ space: 14 }) {
      this.modalHeader('构图', '复位', () => {
        if (this.store.framingTab === 1) {
          this.store.resetGuides();
        } else {
          this.store.resetFraming();
        }
      })

      Row({ space: 22 }) {
        StudioTabItem({
          label: '镜头',
          active: this.store.framingTab === 0,
          onSelect: () => { this.store.framingTab = 0; }
        })
        StudioTabItem({
          label: '参考线',
          active: this.store.framingTab === 1,
          onSelect: () => { this.store.framingTab = 1; }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
      .border({ width: { bottom: 1 }, color: Colors.modalDivider })

      if (this.store.framingTab === 0) {
        Row({ space: 8 }) {
          this.lensChip('ultra', '0.6×')
        this.lensChip('wide', '1×')
        this.lensChip('macro', '3.5× 微距')
        this.lensChip('front', '自拍')
      }
      .width('100%')

      Row() {
        this.framingChip(SysIcons.HORIZONTAL_FLIP, () => '左右镜像', () => this.store.mirror, () => true, () => {
          this.store.toggleMirror();
        })
        this.framingChip(SysIcons.ROTATE_90, () => `${this.store.rotateStep * 90}°`, () => this.store.rotateStep > 0, () => true, () => {
          this.store.rotate90();
        })
        this.framingChip(
          SysIcons.FREEZE_FRAME,
          () => this.store.isFrozen ? '恢复画面' : '定格画面',
          () => this.store.isFrozen,
          () => true,
          () => {
            this.store.toggleFreeze();
          }
        )
        this.framingChip(
          SysIcons.LOCK_CLOSED,
          () => this.store.aeAfLocked ? '已锁曝光' : '锁曝光',
          () => this.store.aeAfLocked,
          () => true,
          () => {
            this.store.toggleAeAfLock();
          }
        )
        this.framingChip(
          SysIcons.FOCUS_RULER,
          () => this.store.focusMode === 'mf' ? '手动对焦' : '自动对焦',
          () => this.store.focusMode === 'mf',
          () => this.store.cameraService.caps.hasManualFocus,
          () => {
            this.store.focusMode = this.store.focusMode === 'af' ? 'mf' : 'af';
            this.store.cameraService.setFocusMode(this.store.focusMode, this.store.focusNorm);
          }
        )
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)

      // 画面数字裁切缩放（或手动对焦标尺）
      if (this.store.focusMode === 'mf') {
        Row({ space: 10 }) {
          Text('对焦距离')
            .fontSize(12)
            .fontColor(Colors.studioSub)
            .width(56)
          Slider({ value: Math.round(this.store.focusNorm * 100), min: 0, max: 100, step: 1 })
            .layoutWeight(1)
            .selectedColor(Colors.white)
            .trackColor(Colors.modalCard)
            .onChange((v: number) => {
              this.store.focusNorm = v / 100;
              this.store.cameraService.setFocusMode('mf', this.store.focusNorm);
              this.store.hapticTick();
            })
          Text(`${Math.round(this.store.focusNorm * 100)}%`)
            .fontSize(12)
            .fontColor(Colors.white)
            .width(38)
            .textAlign(TextAlign.End)
        }
        .width('100%')
      } else {
        Row({ space: 10 }) {
          Text('画布裁切')
            .fontSize(12)
            .fontColor(Colors.studioSub)
            .width(56)
          Slider({ value: Math.round(this.store.zoomRatio * 100), min: 100, max: 300, step: 5 })
            .layoutWeight(1)
            .selectedColor(Colors.white)
            .trackColor(Colors.modalCard)
            .onChange((v: number) => {
              this.store.zoomRatio = v / 100;
              this.store.syncGpuParams();
              this.store.hapticTick();
            })
          Text(`${this.store.zoomRatio.toFixed(1)}×`)
            .fontSize(12)
            .fontColor(Colors.white)
            .width(38)
            .textAlign(TextAlign.End)
        }
        .width('100%')
      }
      } else {
        Column({ space: 0 }) {
          Row({ space: 10 }) {
            SymbolGlyph(SysIcons.GRID_GUIDE)
              .fontSize(19)
              .fontColor([Colors.studioSub])
            Text('九宫格')
              .fontSize(13)
              .fontColor(Colors.white)
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.store.gridGuideGrid })
              .selectedColor(Colors.accent)
              .onChange((isOn: boolean) => {
                this.store.gridGuideGrid = isOn;
                this.store.savePrefs();
              })
          }
          .width('100%')
          .height(52)
          .border({ width: { bottom: 1 }, color: Colors.modalDivider })

          Row({ space: 10 }) {
            Text('2.35:1 电影线')
              .fontSize(13)
              .fontColor(Colors.white)
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.store.gridGuideFilm })
              .selectedColor(Colors.accent)
              .onChange((isOn: boolean) => {
                this.store.gridGuideFilm = isOn;
                this.store.savePrefs();
              })
          }
          .width('100%')
          .height(52)
          .border({ width: { bottom: 1 }, color: Colors.modalDivider })

          Row({ space: 10 }) {
            Text('中心十字')
              .fontSize(13)
              .fontColor(Colors.white)
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.store.gridGuideCross })
              .selectedColor(Colors.accent)
              .onChange((isOn: boolean) => {
                this.store.gridGuideCross = isOn;
                this.store.savePrefs();
              })
          }
          .width('100%')
          .height(52)
        }
        .width('100%')
        .padding({ left: 14, right: 14 })
        .backgroundColor(Colors.modalCard)
        .borderRadius(16)
        .border({ width: 1, color: Colors.modalBorder })

        Text('仅本机可见，不进入 OBS')
          .fontSize(11)
          .fontColor(Colors.studioSub)
          .alignSelf(ItemAlign.Center)
      }
    }
  }

  private getBeautyValue(idx: number): number {
    if (idx === 0) return this.store.retouchPct;
    if (idx === 1) return this.store.beautyWhitenPct;
    if (idx === 2) return this.store.beautySlimPct;
    return this.store.beautyEyePct;
  }

  private setBeautyValue(idx: number, val: number): void {
    const v = Math.max(0, Math.min(100, Math.round(val)));
    if (idx === 0) this.store.retouchPct = v;
    else if (idx === 1) this.store.beautyWhitenPct = v;
    else if (idx === 2) this.store.beautySlimPct = v;
    else this.store.beautyEyePct = v;
    this.store.syncGpuParams();
  }

  private beautyLabel(idx: number): string {
    if (idx === 0) return '磨皮';
    if (idx === 1) return '美白';
    if (idx === 2) return '瘦脸';
    return '大眼';
  }

  private beautyIcon(idx: number): Resource {
    if (idx === 0) return SysIcons.FACE_SCULPT;
    if (idx === 1) return SysIcons.BRIGHTNESS;
    if (idx === 2) return SysIcons.FACE;
    return SysIcons.EYE_ON;
  }

  // ==================== 3. 人像背景/描边、美颜塑形、AI 染发与人脸特效浮窗 ====================
  @Builder
  private portraitModal() {
    Column({ space: 12 }) {
      this.modalHeader('人像', this.portraitTab <= 2 ? '复位' : '', () => {
        if (this.portraitTab === 0) {
          this.store.resetPortraitBackground();
        } else if (this.portraitTab === 1) {
          this.store.retouchPct = 0;
          this.store.beautyWhitenPct = 0;
          this.store.beautySlimPct = 0;
          this.store.beautyEyePct = 0;
          this.store.syncGpuParams();
        } else if (this.portraitTab === 2) {
          this.store.hairColorId = 0;
          this.store.hairIntensityPct = 82;
          this.store.syncGpuParams();
        }
      })

      Row({ space: 18 }) {
        StudioTabItem({
          label: 'AI 背景',
          active: this.portraitTab === 0,
          onSelect: () => { this.portraitTab = 0; }
        })
        StudioTabItem({
          label: '美颜',
          active: this.portraitTab === 1,
          onSelect: () => { this.portraitTab = 1; }
        })
        StudioTabItem({
          label: 'AI 染发',
          active: this.portraitTab === 2,
          onSelect: () => { this.portraitTab = 2; }
        })
        StudioTabItem({
          label: '人脸特效',
          active: this.portraitTab === 3,
          onSelect: () => { this.portraitTab = 3; }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
      .border({ width: { bottom: 1 }, color: Colors.modalDivider })

      Text('端侧 AI 生成合成处理 · 开启效果后画面将显示显式标识')
        .fontSize(11)
        .fontColor(Colors.studioSub)
        .width('100%')

      if (this.portraitTab === 0) {
        // AI 人像背景 5 模式
        Scroll() {
          Row({ space: 10 }) {
            ForEach(AppConstants.BG_MODES, (bm: BgModeItem) => {
              Text(bm.name)
                .fontSize(13)
                .fontWeight(this.store.bgMode === bm.id ? FontWeight.Medium : FontWeight.Regular)
                .fontColor(this.store.bgMode === bm.id ? Colors.black : Colors.white)
                .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                .borderRadius(999)
                .backgroundColor(this.store.bgMode === bm.id ? Colors.white : Colors.modalCard)
                .opacity((bm.id === 0 || this.store.aiSegAvailable) ? 1.0 : 0.35)
                .enabled(bm.id === 0 || this.store.aiSegAvailable)
                .onClick(() => {
                  this.store.bgMode = bm.id;
                  this.store.syncGpuParams();
                })
            }, (bm: BgModeItem) => String(bm.id))
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')

        // 人物边缘描边（虚化 / 绿幕 / 棚拍背景开启时可调描边粗细与颜色！）
        if (this.store.bgMode > 0 && this.store.aiSegAvailable) {
          Column({ space: 8 }) {
            Row({ space: 10 }) {
              Text('人物描边')
                .fontSize(12)
                .fontColor(Colors.studioSub)
                .width(52)
              Slider({ value: this.store.bgOutlinePct, min: 0, max: 100, step: 2 })
                .layoutWeight(1)
                .selectedColor(Colors.white)
                .trackColor(Colors.modalCard)
                .onChange((v: number) => {
                  this.store.bgOutlinePct = Math.round(v);
                  this.store.syncGpuParams();
                  this.store.hapticTick();
                })
              Text(`${this.store.bgOutlinePct}%`)
                .fontSize(12)
                .fontColor(Colors.white)
                .width(34)
                .textAlign(TextAlign.End)
            }
            .width('100%')

            if (this.store.bgOutlinePct > 0) {
              Row({ space: 12 }) {
                Text('描边色')
                  .fontSize(12)
                  .fontColor(Colors.studioSub)
                  .width(44)
                ForEach(AppConstants.ACCENT_SWATCHES, (sw: AccentColorSwatch, idx: number) => {
                  Row()
                    .width(24)
                    .height(24)
                    .borderRadius(12)
                    .backgroundColor(sw.hex)
                    .border({
                      width: this.store.bgOutlineColorIdx === idx ? 2 : 0,
                      color: Colors.white
                    })
                    .onClick(() => {
                      this.store.bgOutlineColorIdx = idx;
                      this.store.syncGpuParams();
                    })
                }, (sw: AccentColorSwatch) => sw.id)
              }
              .width('100%')
            }
          }
          .width('100%')
        }

        // 聚光灯
        Row({ space: 10 }) {
          SymbolGlyph(SysIcons.SPOTLIGHT)
            .fontSize(16)
            .fontColor([Colors.white])
          Text('聚光灯')
            .fontSize(12)
            .fontColor(Colors.studioSub)
            .width(44)
          Slider({ value: this.store.spotlightPct, min: 0, max: 100, step: 2 })
            .layoutWeight(1)
            .enabled(this.store.aiSegAvailable)
            .selectedColor(Colors.white)
            .trackColor(Colors.modalCard)
            .onChange((v: number) => {
              this.store.spotlightPct = Math.round(v);
              this.store.syncGpuParams();
              this.store.hapticTick();
            })
          Text(`${this.store.spotlightPct}%`)
            .fontSize(12)
            .fontColor(Colors.white)
            .width(34)
            .textAlign(TextAlign.End)
        }
        .width('100%')
        .opacity(this.store.aiSegAvailable ? 1.0 : 0.35)
      } else if (this.portraitTab === 1) {
        // 美颜塑形：磨皮 / 美白 / 瘦脸 / 大眼（单条精细滑杆，保留上方完整人脸实时看效！）
        Row() {
          ForEach([0, 1, 2, 3], (idx: number) => {
            Column({ space: 4 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph(this.beautyIcon(idx))
                  .fontSize(20)
                  .fontColor([this.beautyIdx === idx ? Colors.black : Colors.white])
              }
              .width(42)
              .height(42)
              .borderRadius(21)
              .backgroundColor(this.beautyIdx === idx ? Colors.white : Colors.modalCard)

              Text(this.beautyLabel(idx))
                .fontSize(11)
                .fontColor(this.beautyIdx === idx ? Colors.white : Colors.studioSub)

              Row()
                .width(4)
                .height(4)
                .borderRadius(2)
                .backgroundColor(this.getBeautyValue(idx) > 0 ? Colors.focusReticle : Colors.transparent)
            }
            .onClick(() => {
              this.beautyIdx = idx;
            })
          })
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceEvenly)

        Row({ space: 10 }) {
          Text(this.beautyLabel(this.beautyIdx))
            .fontSize(12)
            .fontColor(Colors.white)
            .width(40)
          Slider({ value: this.getBeautyValue(this.beautyIdx), min: 0, max: 100, step: 2 })
            .layoutWeight(1)
            .selectedColor(Colors.focusReticle)
            .trackColor(Colors.modalCard)
            .onChange((v: number) => {
              this.setBeautyValue(this.beautyIdx, v);
              this.store.hapticTick();
            })
          Text(`${this.getBeautyValue(this.beautyIdx)}%`)
            .fontSize(12)
            .fontColor(Colors.focusReticle)
            .width(38)
            .textAlign(TextAlign.End)
            .fontFeature('"tnum"')
        }
        .width('100%')
      } else if (this.portraitTab === 2) {
        // 纯 GPU 神经网络 AI 实时染发（金发 / 亮黄 / 银灰 / 潮色）
        Scroll() {
          Row({ space: 12 }) {
            ForEach(AppConstants.HAIR_COLOR_PRESETS, (hc: HairColorPreset) => {
              Column({ space: 5 }) {
                Stack({ alignContent: Alignment.Center }) {
                  if (hc.id === 0) {
                    SymbolGlyph(SysIcons.CLOSE_X)
                      .fontSize(16)
                      .fontColor([this.store.hairColorId === 0 ? Colors.white : Colors.studioSub])
                  }
                }
                .width(38)
                .height(38)
                .borderRadius(19)
                .backgroundColor(hc.hex)
                .border({
                  width: this.store.hairColorId === hc.id ? 2.2 : 1,
                  color: this.store.hairColorId === hc.id ? Colors.white : Colors.modalBorder
                })

                Text(hc.name)
                  .fontSize(11)
                  .fontWeight(this.store.hairColorId === hc.id ? FontWeight.Medium : FontWeight.Regular)
                  .fontColor(this.store.hairColorId === hc.id ? Colors.white : Colors.studioSub)
                  .maxLines(1)
              }
              .opacity((hc.id === 0 || this.store.hairSegAvailable) ? 1.0 : 0.35)
              .enabled(hc.id === 0 || this.store.hairSegAvailable)
              .onClick(() => {
                this.store.hairColorId = hc.id;
                this.store.syncGpuParams();
                this.store.hapticTick();
              })
            }, (hc: HairColorPreset) => String(hc.id))
          }
          .padding({ left: 2, right: 2 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')

        if (this.store.hairColorId > 0 && this.store.hairSegAvailable) {
          Row({ space: 10 }) {
            Text('染发强度')
              .fontSize(12)
              .fontColor(Colors.studioSub)
              .width(52)
            Slider({ value: this.store.hairIntensityPct, min: 0, max: 100, step: 2 })
              .layoutWeight(1)
              .selectedColor(Colors.focusReticle)
              .trackColor(Colors.modalCard)
              .onChange((v: number) => {
                this.store.hairIntensityPct = Math.round(v);
                this.store.syncGpuParams();
                this.store.hapticTick();
              })
            Text(`${this.store.hairIntensityPct}%`)
              .fontSize(12)
              .fontColor(Colors.focusReticle)
              .width(38)
              .textAlign(TextAlign.End)
              .fontFeature('"tnum"')
          }
          .width('100%')
        }
      } else {
        // 人脸与主体创意特效
        Scroll() {
          Row({ space: 10 }) {
            ForEach(AppConstants.EFFECT_PRESETS, (ef: EffectPresetItem) => {
              Text(ef.name)
                .fontSize(13)
                .fontWeight(this.store.effectId === ef.id ? FontWeight.Medium : FontWeight.Regular)
                .fontColor(this.store.effectId === ef.id ? Colors.black : Colors.white)
                .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                .borderRadius(999)
                .backgroundColor(this.store.effectId === ef.id ? Colors.white : Colors.modalCard)
                .opacity((!ef.needsAi || this.store.aiSegAvailable) ? 1.0 : 0.35)
                .enabled(!ef.needsAi || this.store.aiSegAvailable)
                .onClick(() => {
                  this.store.effectId = ef.id;
                  if (ef.id === 2) {
                    this.store.rebuildFaceSticker();
                  }
                  this.store.syncGpuParams();
                })
            }, (ef: EffectPresetItem) => String(ef.id))
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')

        if (this.store.effectId === 2) {
          Row({ space: 10 }) {
            ForEach(AppConstants.EMOJI_FACES, (em: string, idx: number) => {
              Text(em)
                .fontSize(24)
                .width(42)
                .height(42)
                .textAlign(TextAlign.Center)
                .borderRadius(21)
                .backgroundColor(this.store.emojiFaceIdx === idx ? Colors.modalCardActive : Colors.modalCard)
                .border({
                  width: this.store.emojiFaceIdx === idx ? 1.5 : 0,
                  color: Colors.white
                })
                .onClick(() => {
                  this.store.selectEmojiFace(idx);
                })
            })
          }
          .width('100%')
          .justifyContent(FlexAlign.SpaceBetween)
        }
      }
    }
  }

  // ==================== 4. 调色与 .cube 浮窗（苹果相机风格单轮盘！） ====================
  @Builder
  private colorModal() {
    Column({ space: 12 }) {
      this.modalHeader('调色与 LUT', '复位', () => {
        if (this.colorTab === 0) {
          this.store.resetLutToDefault();
        } else {
          this.store.resetColorAdjustments();
        }
      })

      Row({ space: 22 }) {
        StudioTabItem({
          label: 'LUT',
          active: this.colorTab === 0,
          onSelect: () => { this.colorTab = 0; }
        })
        StudioTabItem({
          label: '微调',
          active: this.colorTab === 1,
          onSelect: () => { this.colorTab = 1; }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
      .border({ width: { bottom: 1 }, color: Colors.modalDivider })

      if (this.colorTab === 0) {
        // 横向滤镜库：原片 + 3D LUT 资产 + 内置风格
        Scroll() {
          Row({ space: 10 }) {
            Column({ space: 4 }) {
              Column()
                .width(52)
                .height(52)
                .borderRadius(12)
                .linearGradient({
                  direction: GradientDirection.RightBottom,
                  colors: [[Colors.lutNoneA, 0.0], [Colors.lutNoneB, 1.0]]
                })
                .border({
                  width: this.store.lutPreset === 0 ? 2 : 0,
                  color: Colors.white
                })

              Text('原片')
                .fontSize(11)
                .fontColor(this.store.lutPreset === 0 ? Colors.white : Colors.studioSub)
                .maxLines(1)
                .width(54)
                .textAlign(TextAlign.Center)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .onClick(() => {
              this.store.lutPreset = 0;
              this.store.activeLutAssetId = '';
              this.store.syncGpuParams();
            })

            ForEach(AppConstants.LUT_ASSETS, (asset: LutAssetItem) => {
              Column({ space: 4 }) {
                Image($rawfile(asset.thumbPath))
                  .width(52)
                  .height(52)
                  .borderRadius(12)
                  .objectFit(ImageFit.Cover)
                  .border({
                    width: this.store.lutPreset < 0 && this.store.activeLutAssetId === asset.id ? 2 : 0,
                    color: Colors.white
                  })

                Text(asset.name)
                  .fontSize(11)
                  .fontColor(this.store.lutPreset < 0 && this.store.activeLutAssetId === asset.id
                    ? Colors.white : Colors.studioSub)
                  .maxLines(1)
                  .width(54)
                  .textAlign(TextAlign.Center)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .onClick(() => {
                this.store.loadLutAssetById(asset.id, false);
              })
            }, (asset: LutAssetItem) => asset.id)

            if (this.store.lutPreset < 0 && this.store.activeLutAssetId.length === 0 &&
              this.store.customLutTitle.length > 0) {
              Column({ space: 4 }) {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph(SysIcons.FILTER_LUT)
                    .fontSize(20)
                    .fontColor([Colors.white])
                }
                .width(52)
                .height(52)
                .borderRadius(12)
                .linearGradient({
                  direction: GradientDirection.RightBottom,
                  colors: [[Colors.lutWarmA, 0.0], [Colors.lutCinemaA, 1.0]]
                })
                .border({ width: 2, color: Colors.white })

                Text(this.store.customLutTitle)
                  .fontSize(11)
                  .fontColor(Colors.white)
                  .maxLines(1)
                  .width(54)
                  .textAlign(TextAlign.Center)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
            }

            ForEach(AppConstants.LUT_PRESETS.filter((lut): boolean => lut.id > 0), (lut: LutPresetItem) => {
              Column({ space: 4 }) {
                Column()
                  .width(52)
                  .height(52)
                  .borderRadius(12)
                  .linearGradient({
                    direction: GradientDirection.RightBottom,
                    colors: [[lut.colorA, 0.0], [lut.colorB, 1.0]]
                  })
                  .border({
                    width: this.store.lutPreset === lut.id ? 2 : 0,
                    color: Colors.white
                  })

                Text(lut.name)
                  .fontSize(11)
                  .fontColor(this.store.lutPreset === lut.id ? Colors.white : Colors.studioSub)
                  .maxLines(1)
              }
              .onClick(() => {
                this.store.lutPreset = lut.id;
                this.store.activeLutAssetId = '';
                this.store.syncGpuParams();
              })
            }, (lut: LutPresetItem) => String(lut.id))
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')

        if (this.store.lutPreset !== 0) {
          Row({ space: 10 }) {
            Text('滤镜强度')
              .fontSize(12)
              .fontColor(Colors.studioSub)
              .width(52)
            Slider({ value: this.store.lutIntensityPct, min: 0, max: 100, step: 1 })
              .layoutWeight(1)
              .selectedColor(Colors.white)
              .trackColor(Colors.modalCard)
              .onChange((v: number) => {
                this.store.lutIntensityPct = Math.round(v);
                this.store.syncGpuParams();
                this.store.hapticTick();
              })
            Text(`${this.store.lutIntensityPct}%`)
              .fontSize(12)
              .fontColor(Colors.white)
              .width(36)
              .textAlign(TextAlign.End)
          }
          .width('100%')
        }
      } else {
        // 苹果相机风格：横向图标轮盘 + 底部单条精密刻度滑杆（保留上方 72% 完整实时画面！）
        Scroll() {
          Row({ space: 14 }) {
            ForEach(AppConstants.COLOR_WHEEL_ITEMS, (item: ColorWheelDef, idx: number) => {
              Column({ space: 4 }) {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph(this.wheelIconFor(item.key))
                    .fontSize(20)
                    .fontColor([this.colorWheelIdx === idx ? Colors.black : Colors.white])
                }
                .width(42)
                .height(42)
                .borderRadius(21)
                .backgroundColor(this.colorWheelIdx === idx ? Colors.white : Colors.modalCard)

                Text(item.label)
                  .fontSize(11)
                  .fontColor(this.colorWheelIdx === idx ? Colors.white : Colors.studioSub)

                Row()
                  .width(4)
                  .height(4)
                  .borderRadius(2)
                  .backgroundColor(
                    this.store.getColorWheelValue(item.key) !== item.defVal
                      ? Colors.focusReticle : Colors.transparent
                  )
              }
              .onClick(() => {
                this.colorWheelIdx = idx;
              })
            }, (item: ColorWheelDef) => item.key)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')

        // 当前选中项的单条精密刻度滑杆
        Row({ space: 10 }) {
          Text(AppConstants.COLOR_WHEEL_ITEMS[this.colorWheelIdx].label)
            .fontSize(12)
            .fontColor(Colors.white)
            .width(48)

          Slider({
            value: this.store.getColorWheelValue(AppConstants.COLOR_WHEEL_ITEMS[this.colorWheelIdx].key),
            min: AppConstants.COLOR_WHEEL_ITEMS[this.colorWheelIdx].min,
            max: AppConstants.COLOR_WHEEL_ITEMS[this.colorWheelIdx].max,
            step: AppConstants.COLOR_WHEEL_ITEMS[this.colorWheelIdx].step
          })
            .layoutWeight(1)
            .selectedColor(Colors.focusReticle)
            .trackColor(Colors.modalCard)
            .onChange((v: number) => {
              this.store.setColorWheelValue(AppConstants.COLOR_WHEEL_ITEMS[this.colorWheelIdx].key, v);
              this.store.hapticTick();
            })

          Text(this.formatWheelValue(
            AppConstants.COLOR_WHEEL_ITEMS[this.colorWheelIdx],
            this.store.getColorWheelValue(AppConstants.COLOR_WHEEL_ITEMS[this.colorWheelIdx].key)
          ))
            .fontSize(12)
            .fontColor(Colors.focusReticle)
            .width(54)
            .textAlign(TextAlign.End)
            .fontFeature('"tnum"')
        }
        .width('100%')
      }
    }
  }

  private isLayerActiveOn(kind: CanvasLayerKind): boolean {
    if (kind === 'card') return this.store.showSpeakerCard || this.store.showLiveBadge;
    if (kind === 'sticker') return this.store.showSticker;
    if (kind === 'logo') return this.store.hasCustomLogo;
    if (kind === 'camera') return this.store.cornerRadiusPx > 0 || this.store.camW < 0.99;
    return this.store.bgMode === 4 || this.store.camW < 0.99;
  }

  @Builder
  private sceneCard(tpl: SceneTemplateItem) {
    Column({ space: 5 }) {
      Stack() {
        if (tpl.showBackgroundLayer === false) {
          Row()
            .width('100%')
            .height('100%')
            .backgroundColor(Colors.black)
        } else {
          Row()
            .width('100%')
            .height('100%')
            .linearGradient({
              direction: GradientDirection.RightBottom,
              colors: [[tpl.thumbA, 0.0], [tpl.thumbB, 1.0]]
            })
        }

        if (tpl.showCameraLayer !== false) {
          Image($rawfile('scene_thumb.jpg'))
            .width(96 * tpl.camW)
            .height(142 * tpl.camH)
            .position({ x: 96 * tpl.camX, y: 142 * tpl.camY })
            .objectFit(ImageFit.Cover)
            .borderRadius(tpl.cornerRadiusPx > 0 ? 7 : 0)
            .border({ width: tpl.borderWidthPx > 0 ? 1 : 0, color: Colors.thumbCamBorder })
            .opacity(tpl.camOpacityPct !== undefined ? tpl.camOpacityPct / 100 : 1)
        }

        if (tpl.showLiveBadge === true) {
          Text('LIVE')
            .fontSize(8)
            .fontWeight(FontWeight.Bold)
            .fontColor(Colors.white)
            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
            .borderRadius(99)
            .backgroundColor(Colors.tallyRecSolid)
            .position({ x: 4, y: 4 })
        }

        if (tpl.showSpeakerCard === true) {
          Row() {
            Row()
              .width(9)
              .height(2)
              .borderRadius(1)
              .backgroundColor(Colors.thumbDarkPill)
          }
          .width(32 * (tpl.cardScale !== undefined ? tpl.cardScale : 1))
          .height(7)
          .padding({ left: 3 })
          .backgroundColor(Colors.thumbCardBg)
          .borderRadius(2)
          .position({
            x: (tpl.cardX !== undefined ? tpl.cardX : 0.06) * 96,
            y: (tpl.cardY !== undefined ? tpl.cardY : 0.66) * 142
          })
        }

        if (tpl.showSticker === true) {
          Text(AppConstants.CANVAS_STICKERS[tpl.stickerIdx !== undefined ? tpl.stickerIdx : 0])
            .fontSize(13 * (tpl.stickerScale !== undefined ? tpl.stickerScale : 1))
            .position({
              x: (tpl.stickerX !== undefined ? tpl.stickerX : 0.78) * 96 - 8,
              y: (tpl.stickerY !== undefined ? tpl.stickerY : 0.16) * 142 - 8
            })
        }

        if (tpl.hasCustomLogo === true) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph(SysIcons.PICTURE_LAYER)
              .fontSize(10)
              .fontColor([Colors.white])
          }
          .width(18)
          .height(18)
          .borderRadius(5)
          .backgroundColor(Colors.thumbDarkPill)
          .position({
            x: (tpl.logoX !== undefined ? tpl.logoX : 0.06) * 96,
            y: (tpl.logoY !== undefined ? tpl.logoY : 0.05) * 142
          })
        }

        if (tpl.isCustom === true && tpl.customLayers !== undefined) {
          ForEach(tpl.customLayers.filter((l: CustomCanvasLayer): boolean => l.visible), (layer: CustomCanvasLayer) => {
            if (layer.kind === 'sticker') {
              Text(AppConstants.CANVAS_STICKERS[layer.emojiIdx >= 0 && layer.emojiIdx < AppConstants.CANVAS_STICKERS.length ? layer.emojiIdx : 0])
                .fontSize(11)
                .position({ x: layer.x * 96 - 7, y: layer.y * 142 - 7 })
            } else {
              Row()
                .width(22)
                .height(5)
                .borderRadius(2)
                .backgroundColor(Colors.thumbCustomLayer)
                .position({ x: layer.x * 96, y: layer.y * 142 })
            }
          }, (layer: CustomCanvasLayer) => layer.id)
        }
      }
      .width(96)
      .height(142)
      .borderRadius(12)
      .clip(true)
      .border({
        width: this.store.activeSceneId === tpl.id ? 2 : 1,
        color: this.store.activeSceneId === tpl.id ? Colors.accent : Colors.modalBorder
      })

      Text(tpl.name)
        .fontSize(11)
        .fontColor(this.store.activeSceneId === tpl.id ? Colors.white : Colors.studioSub)
        .maxLines(1)
    }
    .onClick(() => {
      this.store.applySceneTemplate(tpl);
      this.sceneNameDraft = tpl.isCustom ? tpl.name : '';
      this.renamingScene = false;
      this.confirmDeleteScene = false;
    })
  }

  @Builder
  private sceneSaveCard() {
    Column({ space: 4 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(SysIcons.PLUS)
          .fontSize(22)
          .fontColor([Colors.white])
      }
      .width(96)
      .height(142)
      .borderRadius(12)
      .backgroundColor(Colors.modalCard)
      .border({ width: 1, color: Colors.modalBorder, style: BorderStyle.Dashed })

      Text('保存当前')
        .fontSize(11)
        .fontColor(Colors.studioSub)
        .maxLines(1)
    }
    .onClick(() => {
      const title = `自定义场景 ${this.store.customScenes.length + 1}`;
      this.store.saveCurrentAsScene(title);
      this.sceneNameDraft = title;
      this.renamingScene = false;
      this.confirmDeleteScene = false;
    })
  }

  // ==================== 5. Canvas 场景与自由图层浮窗 ====================
  @Builder
  private layerPill(kind: CanvasLayerKind, icon: Resource, label: string) {
    Row({ space: 5 }) {
      SymbolGlyph(icon)
        .fontSize(14)
        .fontColor([this.store.selectedLayer === kind ? Colors.black : Colors.white])
      Text(label)
        .fontSize(12)
        .fontWeight(this.store.selectedLayer === kind ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.store.selectedLayer === kind ? Colors.black : Colors.white)
      if (this.isLayerActiveOn(kind)) {
        Row()
          .width(5)
          .height(5)
          .borderRadius(3)
          .backgroundColor(this.store.selectedLayer === kind ? Colors.prismBlue : Colors.tallyLiveDot)
      }
    }
    .padding({ left: 11, right: 11, top: 7, bottom: 7 })
    .borderRadius(999)
    .backgroundColor(this.store.selectedLayer === kind ? Colors.white : Colors.modalCard)
    .onClick(() => {
      this.store.selectedLayer = kind;
      this.store.selectedCustomLayerId = '';
      this.editingCardText = false;
    })
  }

  @Builder
  private customLayerPill(layer: CustomCanvasLayer) {
    Row({ space: 5 }) {
      SymbolGlyph(layer.kind === 'text' ? SysIcons.TEXT_LAYER : SysIcons.STICKER_LAYER)
        .fontSize(14)
        .fontColor([this.store.selectedCustomLayerId === layer.id ? Colors.black : Colors.white])
      Text(layer.kind === 'text' ? (layer.text.length > 0 ? layer.text : '文字') :
        (AppConstants.CANVAS_STICKERS[layer.emojiIdx] || '贴纸'))
        .fontSize(12)
        .fontWeight(this.store.selectedCustomLayerId === layer.id ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.store.selectedCustomLayerId === layer.id ? Colors.black : Colors.white)
        .maxLines(1)
        .constraintSize({ maxWidth: 96 })
      if (layer.visible) {
        Row()
          .width(5)
          .height(5)
          .borderRadius(3)
          .backgroundColor(this.store.selectedCustomLayerId === layer.id ? Colors.prismBlue : Colors.tallyLiveDot)
      }
    }
    .padding({ left: 11, right: 11, top: 7, bottom: 7 })
    .borderRadius(999)
    .backgroundColor(this.store.selectedCustomLayerId === layer.id ? Colors.white : Colors.modalCard)
    .opacity(layer.visible ? 1.0 : 0.45)
    .onClick(() => {
      this.store.selectedCustomLayerId = layer.id;
      this.editingCardText = false;
    })
  }

  private isFixedLayerVisible(kind: CanvasLayerKind): boolean {
    if (kind === 'card') return this.store.showSpeakerCard || this.store.showLiveBadge;
    if (kind === 'sticker') return this.store.showSticker;
    if (kind === 'logo') return this.store.hasCustomLogo;
    if (kind === 'camera') return this.store.showCameraLayer;
    return this.store.showBackgroundLayer;
  }

  private canToggleFixedLayer(kind: CanvasLayerKind): boolean {
    if (kind === 'logo') return this.store.logoAssetReady;
    return true;
  }

  @Builder
  private fixedLayerRow(kind: CanvasLayerKind, icon: Resource, title: string, kindLabel: string) {
    Row({ space: 10 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(icon)
          .fontSize(16)
          .fontColor([this.store.selectedCustomLayerId.length === 0 && this.store.selectedLayer === kind
            ? Colors.white : Colors.studioSub])
      }
      .width(28)
      .height(28)
      .borderRadius(8)
      .backgroundColor(Colors.modalCard)

      Text(title)
        .fontSize(13.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.isFixedLayerVisible(kind) ? Colors.white : Colors.studioSub)
        .maxLines(1)
        .layoutWeight(1)

      Text(kindLabel)
        .fontSize(11)
        .fontColor(Colors.studioSub)

      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(this.isFixedLayerVisible(kind) ? SysIcons.EYE_ON : SysIcons.EYE_OFF)
          .fontSize(17)
          .fontColor([this.isFixedLayerVisible(kind) ? Colors.white : Colors.studioSub])
      }
      .width(36)
      .height(36)
      .borderRadius(18)
      .opacity(this.canToggleFixedLayer(kind) ? 1.0 : 0.35)
      .onClick(() => {
        if (this.canToggleFixedLayer(kind)) {
          this.store.toggleFixedLayerVisibility(kind);
          this.store.hapticTick();
        }
      })
    }
    .width('100%')
    .height(46)
    .padding({ left: 8, right: 4 })
    .backgroundColor(this.store.selectedCustomLayerId.length === 0 && this.store.selectedLayer === kind
      ? Colors.modalCardActive : Colors.transparent)
    .border({ width: { bottom: 1 }, color: Colors.modalDivider })
    .onClick(() => {
      this.store.selectedLayer = kind;
      this.store.selectedCustomLayerId = '';
      this.editingCardText = false;
    })
  }

  @Builder
  private customLayerRow(layer: CustomCanvasLayer) {
    Row({ space: 10 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(layer.kind === 'text' ? SysIcons.TEXT_LAYER : SysIcons.STICKER_LAYER)
          .fontSize(16)
          .fontColor([this.store.selectedCustomLayerId === layer.id ? Colors.white : Colors.studioSub])
      }
      .width(28)
      .height(28)
      .borderRadius(8)
      .backgroundColor(Colors.modalCard)

      Text(layer.kind === 'text' ? (layer.text.length > 0 ? layer.text : '文字') :
        `${AppConstants.CANVAS_STICKERS[layer.emojiIdx] || '✨'} 贴纸`)
        .fontSize(13.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(layer.visible ? Colors.white : Colors.studioSub)
        .maxLines(1)
        .layoutWeight(1)

      Text(layer.kind === 'text' ? '文本' : '贴纸')
        .fontSize(11)
        .fontColor(Colors.studioSub)

      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(layer.visible ? SysIcons.EYE_ON : SysIcons.EYE_OFF)
          .fontSize(17)
          .fontColor([layer.visible ? Colors.white : Colors.studioSub])
      }
      .width(36)
      .height(36)
      .borderRadius(18)
      .onClick(() => {
        this.store.toggleCustomLayerVisibility(layer.id);
        this.store.hapticTick();
      })
    }
    .width('100%')
    .height(46)
    .padding({ left: 8, right: 4 })
    .backgroundColor(this.store.selectedCustomLayerId === layer.id ? Colors.modalCardActive : Colors.transparent)
    .border({ width: { bottom: 1 }, color: Colors.modalDivider })
    .onClick(() => {
      this.store.selectedCustomLayerId = layer.id;
      this.editingCardText = false;
    })
  }

  @Builder
  private addLayerButton(label: string, onTap: () => void) {
    Row({ space: 4 }) {
      SymbolGlyph(SysIcons.PLUS)
        .fontSize(13)
        .fontColor([Colors.studioSub])
      Text(label)
        .fontSize(12)
        .fontColor(Colors.studioSub)
    }
    .padding({ left: 10, right: 10, top: 7, bottom: 7 })
    .borderRadius(999)
    .border({ width: 1, color: Colors.modalBorder, style: BorderStyle.Dashed })
    .onClick(() => {
      onTap();
    })
  }

  @Builder
  private customLayerEditor() {
    if (this.store.selectedCustomLayer && this.store.selectedCustomLayer.kind === 'text') {
      Column({ space: 8 }) {
        Row({ space: 8 }) {
          TextInput({ text: this.store.selectedCustomLayer.text, placeholder: '主文字' })
            .layoutWeight(1)
            .height(36)
            .fontSize(13)
            .fontColor(Colors.white)
            .placeholderColor(Colors.studioSub)
            .backgroundColor(Colors.modalCard)
            .borderRadius(10)
            .onChange((v: string) => {
              const cur = this.store.selectedCustomLayer;
              if (cur) {
                this.store.updateCustomTextContent(cur.id, v, cur.subtext);
              }
            })
          TextInput({ text: this.store.selectedCustomLayer.subtext, placeholder: '副文字' })
            .layoutWeight(1)
            .height(36)
            .fontSize(13)
            .fontColor(Colors.white)
            .placeholderColor(Colors.studioSub)
            .backgroundColor(Colors.modalCard)
            .borderRadius(10)
            .onChange((v: string) => {
              const cur = this.store.selectedCustomLayer;
              if (cur) {
                this.store.updateCustomTextContent(cur.id, cur.text, v);
              }
            })
        }

        Row({ space: 10 }) {
          ForEach(AppConstants.ACCENT_SWATCHES, (sw: AccentColorSwatch, idx: number) => {
            Row()
              .width(24)
              .height(24)
              .borderRadius(12)
              .backgroundColor(sw.hex)
              .border({
                width: (this.store.selectedCustomLayer?.accentIdx ?? -1) === idx ? 2 : 0,
                color: Colors.white
              })
              .onClick(() => {
                const cur = this.store.selectedCustomLayer;
                if (cur) {
                  this.store.updateCustomTextLayer(cur.id, cur.text, cur.subtext, idx);
                }
              })
          }, (sw: AccentColorSwatch) => sw.id)
          Blank()
          Text(this.store.selectedCustomLayer.visible ? '隐藏' : '显示')
            .fontSize(12)
            .fontColor(Colors.peakingCyan)
            .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .onClick(() => {
              const cur = this.store.selectedCustomLayer;
              if (cur) {
                this.store.toggleCustomLayerVisibility(cur.id);
              }
            })
          Text('删除')
            .fontSize(12)
            .fontColor(Colors.tallyRecText)
            .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .onClick(() => {
              const cur = this.store.selectedCustomLayer;
              if (cur) {
                this.store.deleteCustomLayer(cur.id);
              }
            })
        }
        .width('100%')
      }
    } else if (this.store.selectedCustomLayer) {
      Column({ space: 8 }) {
        Scroll() {
          Row({ space: 8 }) {
            ForEach(AppConstants.CANVAS_STICKERS, (em: string, idx: number) => {
              Text(em)
                .fontSize(22)
                .width(38)
                .height(38)
                .textAlign(TextAlign.Center)
                .borderRadius(19)
                .backgroundColor((this.store.selectedCustomLayer?.emojiIdx ?? -1) === idx ? Colors.modalCardActive : Colors.modalCard)
                .border({
                  width: (this.store.selectedCustomLayer?.emojiIdx ?? -1) === idx ? 1.5 : 0,
                  color: Colors.white
                })
                .onClick(() => {
                  const cur = this.store.selectedCustomLayer;
                  if (cur) {
                    this.store.updateCustomStickerLayer(cur.id, idx);
                  }
                })
            })
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)

        Row({ space: 10 }) {
          Text('大小')
            .fontSize(12)
            .fontColor(Colors.studioSub)
          Slider({ value: Math.round((this.store.selectedCustomLayer?.scale ?? 1.0) * 100), min: 55, max: 200, step: 5 })
            .layoutWeight(1)
            .selectedColor(Colors.white)
            .trackColor(Colors.modalCard)
            .onChange((v: number) => {
              const cur = this.store.selectedCustomLayer;
              if (cur) {
                this.store.setCustomLayerScale(cur.id, v / 100);
                this.store.hapticTick();
              }
            })
          Text(`${Math.round((this.store.selectedCustomLayer?.scale ?? 1.0) * 100)}%`)
            .fontSize(12)
            .fontColor(Colors.white)
            .width(38)
            .textAlign(TextAlign.End)
          Text(this.store.selectedCustomLayer.visible ? '隐藏' : '显示')
            .fontSize(12)
            .fontColor(Colors.peakingCyan)
            .onClick(() => {
              const cur = this.store.selectedCustomLayer;
              if (cur) {
                this.store.toggleCustomLayerVisibility(cur.id);
              }
            })
          Text('删除')
            .fontSize(12)
            .fontColor(Colors.tallyRecText)
            .onClick(() => {
              const cur = this.store.selectedCustomLayer;
              if (cur) {
                this.store.deleteCustomLayer(cur.id);
              }
            })
        }
      }
    }
  }

  @Builder
  private layersModal() {
    Column({ space: 12 }) {
      this.modalHeader('场景与图层', '复位', () => {
        this.store.applySceneTemplate(AppConstants.SCENE_TEMPLATES[0]);
        this.renamingScene = false;
        this.confirmDeleteScene = false;
      })

      Row({ space: 22 }) {
        StudioTabItem({
          label: '场景',
          active: this.layersTab === 0,
          onSelect: () => {
            this.layersTab = 0;
            this.editingCardText = false;
          }
        })
        StudioTabItem({
          label: '图层',
          active: this.layersTab === 1,
          onSelect: () => {
            this.layersTab = 1;
            this.editingCardText = false;
          }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
      .border({ width: { bottom: 1 }, color: Colors.modalDivider })

      if (this.layersTab === 0) {
        // 可视化场景缩略图卡片（内置 + 用户自定义）
        Scroll() {
          Row({ space: 10 }) {
            ForEach(AppConstants.SCENE_TEMPLATES, (tpl: SceneTemplateItem) => {
              this.sceneCard(tpl)
            }, (tpl: SceneTemplateItem) => tpl.id)
            ForEach(this.store.customScenes, (tpl: SceneTemplateItem) => {
              this.sceneCard(tpl)
            }, (tpl: SceneTemplateItem) => tpl.id)
            this.sceneSaveCard()
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')

        if (this.store.activeCustomSceneName.length > 0) {
          Row({ space: 10 }) {
            Text('更新布局')
              .fontSize(12)
              .fontColor(Colors.peakingCyan)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .borderRadius(999)
              .backgroundColor(Colors.modalCard)
              .onClick(() => {
                this.store.updateCustomScene(this.store.activeSceneId);
                this.renamingScene = false;
                this.confirmDeleteScene = false;
              })
            Text('重命名')
              .fontSize(12)
              .fontColor(Colors.peakingCyan)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .borderRadius(999)
              .backgroundColor(Colors.modalCard)
              .onClick(() => {
                this.sceneNameDraft = this.store.activeCustomSceneName;
                this.renamingScene = true;
                this.confirmDeleteScene = false;
              })
            if (this.confirmDeleteScene) {
              Text('确认删除')
                .fontSize(12)
                .fontColor(Colors.white)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(999)
                .backgroundColor(Colors.tallyRecSolid)
                .onClick(() => {
                  this.store.deleteCustomScene(this.store.activeSceneId);
                  this.sceneNameDraft = '';
                  this.renamingScene = false;
                  this.confirmDeleteScene = false;
                })
            } else {
              Text('删除')
                .fontSize(12)
                .fontColor(Colors.tallyRecText)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(999)
                .backgroundColor(Colors.modalCard)
                .onClick(() => {
                  this.confirmDeleteScene = true;
                })
            }
            if (this.confirmDeleteScene) {
              Text('取消')
                .fontSize(12)
                .fontColor(Colors.studioSub)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .onClick(() => {
                  this.confirmDeleteScene = false;
                })
            }
            Blank()
          }
          .width('100%')
        }

        if (this.renamingScene) {
          Row({ space: 8 }) {
            TextInput({ text: this.sceneNameDraft, placeholder: '场景名称' })
              .layoutWeight(1)
              .height(36)
              .fontSize(13)
              .fontColor(Colors.white)
              .placeholderColor(Colors.studioSub)
              .backgroundColor(Colors.modalCard)
              .borderRadius(10)
              .onChange((v: string) => {
                this.sceneNameDraft = v;
              })
            Text('保存')
              .fontSize(13)
              .fontColor(Colors.black)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .borderRadius(999)
              .backgroundColor(Colors.white)
              .onClick(() => {
                this.store.renameCustomScene(this.store.activeSceneId, this.sceneNameDraft);
                this.renamingScene = false;
              })
            Text('取消')
              .fontSize(13)
              .fontColor(Colors.studioSub)
              .padding({ left: 8, right: 8, top: 7, bottom: 7 })
              .onClick(() => {
                this.renamingScene = false;
              })
          }
          .width('100%')
        }
      } else {
        // Canvas 图层堆叠：纵向列表
        Scroll() {
          Column() {
            this.fixedLayerRow('card', SysIcons.TEXT_LAYER, '主讲人名片', '文本')
            this.fixedLayerRow('sticker', SysIcons.STICKER_LAYER, '贴纸', '贴纸')
            this.fixedLayerRow('logo', SysIcons.PICTURE_LAYER, 'Logo', '图片')
            this.fixedLayerRow('camera', SysIcons.AI_PERSON, '人物', '视频')
            this.fixedLayerRow('background', SysIcons.PAINT_BRUSH, '画布背景', '背景')
            ForEach(this.store.customLayers, (layer: CustomCanvasLayer) => {
              this.customLayerRow(layer)
            }, (layer: CustomCanvasLayer) => `${layer.id}_${layer.visible ? 1 : 0}_${layer.kind}_${layer.text}_${layer.emojiIdx}`)
          }
        }
        .scrollable(ScrollDirection.Vertical)
        .scrollBar(BarState.Off)
        .width('100%')
        .constraintSize({ maxHeight: 256 })
        .backgroundColor(Colors.modalCard)
        .borderRadius(14)
        .border({ width: 1, color: Colors.modalBorder })

        Row({ space: 8 }) {
          this.addLayerButton('添加文字', () => {
            this.store.addCustomTextLayer();
          })
          this.addLayerButton('添加贴纸', () => {
            this.store.addCustomStickerLayer();
          })
        }
        .width('100%')

        // 当前选中图层的上下文编辑栏
        if (this.store.selectedCustomLayerId.length > 0 && this.store.selectedCustomLayer) {
          this.customLayerEditor()
        } else if (this.store.selectedLayer === 'card') {
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              Text(this.store.showSpeakerCard ? '名片：开' : '名片：关')
                .fontSize(12)
                .fontColor(this.store.showSpeakerCard ? Colors.black : Colors.white)
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .borderRadius(999)
                .backgroundColor(this.store.showSpeakerCard ? Colors.white : Colors.modalCard)
                .onClick(() => {
                  this.store.showSpeakerCard = !this.store.showSpeakerCard;
                  this.store.scheduleOverlayLayer();
                })

              Text(this.store.showLiveBadge ? 'LIVE标：开' : 'LIVE标：关')
                .fontSize(12)
                .fontColor(this.store.showLiveBadge ? Colors.white : Colors.studioSub)
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .borderRadius(999)
                .backgroundColor(this.store.showLiveBadge ? Colors.tallyRecSolid : Colors.modalCard)
                .onClick(() => {
                  this.store.showLiveBadge = !this.store.showLiveBadge;
                  this.store.scheduleOverlayLayer();
                })

              Text(this.editingCardText ? '完成' : '改文字')
                .fontSize(12)
                .fontColor(Colors.peakingCyan)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(999)
                .backgroundColor(Colors.modalCard)
                .onClick(() => {
                  this.editingCardText = !this.editingCardText;
                  if (!this.editingCardText) {
                    this.store.savePrefs();
                  }
                })

              Blank()
            }

            if (this.editingCardText) {
              Row({ space: 8 }) {
                TextInput({ text: this.store.speakerName, placeholder: '主标题' })
                  .layoutWeight(1)
                  .height(36)
                  .fontSize(13)
                  .fontColor(Colors.white)
                  .placeholderColor(Colors.studioSub)
                  .backgroundColor(Colors.modalCard)
                  .borderRadius(10)
                  .onChange((v: string) => {
                    this.store.speakerName = v;
                    this.store.showSpeakerCard = true;
                    this.store.scheduleOverlayLayer();
                  })

                TextInput({ text: this.store.speakerTitle, placeholder: '副标题' })
                  .layoutWeight(1)
                  .height(36)
                  .fontSize(13)
                  .fontColor(Colors.white)
                  .placeholderColor(Colors.studioSub)
                  .backgroundColor(Colors.modalCard)
                  .borderRadius(10)
                  .onChange((v: string) => {
                    this.store.speakerTitle = v;
                    this.store.showSpeakerCard = true;
                    this.store.scheduleOverlayLayer();
                  })
              }
            } else {
              // 主题色点 + 拖拽提示
              Row({ space: 10 }) {
                ForEach(AppConstants.ACCENT_SWATCHES, (sw: AccentColorSwatch, idx: number) => {
                  Row()
                    .width(24)
                    .height(24)
                    .borderRadius(12)
                    .backgroundColor(sw.hex)
                    .border({
                      width: this.store.cardAccentIdx === idx ? 2 : 0,
                      color: Colors.white
                    })
                    .onClick(() => {
                      this.store.cardAccentIdx = idx;
                      this.store.showSpeakerCard = true;
                      this.store.scheduleOverlayLayer();
                    })
                }, (sw: AccentColorSwatch) => sw.id)

                Blank()
                Text('上方画布可拖动')
                  .fontSize(11)
                  .fontColor(Colors.studioSub)
              }
              .width('100%')
            }
          }
        } else if (this.store.selectedLayer === 'sticker') {
          Column({ space: 8 }) {
            Scroll() {
              Row({ space: 8 }) {
                Text('关')
                  .fontSize(12)
                  .fontColor(!this.store.showSticker ? Colors.black : Colors.white)
                  .width(38)
                  .height(38)
                  .textAlign(TextAlign.Center)
                  .borderRadius(19)
                  .backgroundColor(!this.store.showSticker ? Colors.white : Colors.modalCard)
                  .onClick(() => {
                    this.store.showSticker = false;
                    this.store.scheduleOverlayLayer();
                  })

                ForEach(AppConstants.CANVAS_STICKERS, (em: string, idx: number) => {
                  Text(em)
                    .fontSize(22)
                    .width(38)
                    .height(38)
                    .textAlign(TextAlign.Center)
                    .borderRadius(19)
                    .backgroundColor(this.store.showSticker && this.store.stickerIdx === idx
                      ? Colors.modalCardActive : Colors.modalCard)
                    .border({
                      width: this.store.showSticker && this.store.stickerIdx === idx ? 1.5 : 0,
                      color: Colors.white
                    })
                    .onClick(() => {
                      this.store.showSticker = true;
                      this.store.stickerIdx = idx;
                      this.store.scheduleOverlayLayer();
                    })
                })
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)

            Row({ space: 10 }) {
              Text('大小')
                .fontSize(12)
                .fontColor(Colors.studioSub)
              Slider({ value: Math.round(this.store.stickerScale * 100), min: 60, max: 200, step: 5 })
                .layoutWeight(1)
                .selectedColor(Colors.white)
                .trackColor(Colors.modalCard)
                .onChange((v: number) => {
                  this.store.stickerScale = v / 100;
                  this.store.scheduleOverlayLayer();
                  this.store.hapticTick();
                })
              Text('画布可拖动')
                .fontSize(11)
                .fontColor(Colors.studioSub)
            }
          }
        } else if (this.store.selectedLayer === 'logo') {
          Column({ space: 8 }) {
            Row({ space: 10 }) {
              Text(this.store.logoAssetReady ? '更换 PNG Logo' : '选择 PNG Logo')
                .fontSize(13)
                .fontColor(Colors.black)
                .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                .borderRadius(999)
                .backgroundColor(Colors.white)
                .onClick(() => {
                  this.store.importLogoLayerImage();
                })

              if (this.store.logoAssetReady) {
                Text('移除')
                  .fontSize(13)
                  .fontColor(Colors.tallyRecText)
                  .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                  .borderRadius(999)
                  .backgroundColor(Colors.modalCard)
                  .onClick(() => {
                    this.store.clearLogoLayer();
                  })
              }
            }

            if (this.store.logoAssetReady) {
              Row({ space: 10 }) {
                Text('透明度')
                  .fontSize(12)
                  .fontColor(Colors.studioSub)
                Slider({ value: this.store.logoOpacityPct, min: 20, max: 100, step: 5 })
                  .layoutWeight(1)
                  .selectedColor(Colors.white)
                  .trackColor(Colors.modalCard)
                  .onChange((v: number) => {
                    this.store.logoOpacityPct = Math.round(v);
                    this.store.scheduleOverlayLayer();
                    this.store.hapticTick();
                  })
                Text(`${this.store.logoOpacityPct}%`)
                  .fontSize(12)
                  .fontColor(Colors.white)
                  .width(34)
              }
            }
          }
        } else if (this.store.selectedLayer === 'camera') {
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              Text('满幅')
                .fontSize(12)
                .fontColor(this.store.camW >= 0.99 ? Colors.black : Colors.white)
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .borderRadius(999)
                .backgroundColor(this.store.camW >= 0.99 ? Colors.white : Colors.modalCard)
                .onClick(() => {
                  this.store.camX = 0; this.store.camY = 0; this.store.camW = 1; this.store.camH = 1;
                  this.store.cornerRadiusPx = 0; this.store.borderWidthPx = 0;
                  this.store.syncGpuParams();
                })

              Text('卡片画框')
                .fontSize(12)
                .fontColor(this.store.camW < 0.99 && this.store.camW > 0.6 ? Colors.black : Colors.white)
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .borderRadius(999)
                .backgroundColor(this.store.camW < 0.99 && this.store.camW > 0.6 ? Colors.white : Colors.modalCard)
                .onClick(() => {
                  this.store.camX = 0.04; this.store.camY = 0.06; this.store.camW = 0.92; this.store.camH = 0.88;
                  this.store.cornerRadiusPx = 36; this.store.borderWidthPx = 4;
                  this.store.syncGpuParams();
                })

              Text('画中画窗')
                .fontSize(12)
                .fontColor(this.store.camW <= 0.6 ? Colors.black : Colors.white)
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .borderRadius(999)
                .backgroundColor(this.store.camW <= 0.6 ? Colors.white : Colors.modalCard)
                .onClick(() => {
                  this.store.camX = 0.54; this.store.camY = 0.56; this.store.camW = 0.40; this.store.camH = 0.36;
                  this.store.cornerRadiusPx = 32; this.store.borderWidthPx = 4;
                  this.store.syncGpuParams();
                })

              Blank()
              // 边框颜色色点
              ForEach(AppConstants.ACCENT_SWATCHES.slice(0, 4), (sw: AccentColorSwatch, idx: number) => {
                Row()
                  .width(20)
                  .height(20)
                  .borderRadius(10)
                  .backgroundColor(sw.hex)
                  .border({ width: this.store.borderColorIdx === idx ? 2 : 0, color: Colors.white })
                  .onClick(() => {
                    this.store.borderColorIdx = idx;
                    if (this.store.borderWidthPx < 2) this.store.borderWidthPx = 4;
                    this.store.syncGpuParams();
                  })
              })
            }

            Row({ space: 10 }) {
              Text('圆角')
                .fontSize(12)
                .fontColor(Colors.studioSub)
              Slider({ value: this.store.cornerRadiusPx, min: 0, max: 72, step: 2 })
                .layoutWeight(1)
                .selectedColor(Colors.white)
                .trackColor(Colors.modalCard)
                .onChange((v: number) => {
                  this.store.cornerRadiusPx = Math.round(v);
                  if (v > 0 && this.store.camW >= 0.99) {
                    this.store.camX = 0.03; this.store.camY = 0.03; this.store.camW = 0.94; this.store.camH = 0.94;
                  }
                  this.store.syncGpuParams();
                  this.store.hapticTick();
                })
              Text('描边')
                .fontSize(12)
                .fontColor(Colors.studioSub)
              Slider({ value: this.store.borderWidthPx, min: 0, max: 14, step: 1 })
                .layoutWeight(1)
                .selectedColor(Colors.white)
                .trackColor(Colors.modalCard)
                .onChange((v: number) => {
                  this.store.borderWidthPx = Math.round(v);
                  if (v > 0 && this.store.camW >= 0.99) {
                    this.store.camX = 0.03; this.store.camY = 0.03; this.store.camW = 0.94; this.store.camH = 0.94;
                  }
                  this.store.syncGpuParams();
                  this.store.hapticTick();
                })
            }
          }
        } else {
          // 背景色 / 棚拍渐变 / 自定义背景图片
          Column({ space: 10 }) {
            Row({ space: 10 }) {
              ForEach(AppConstants.STUDIO_BG_SWATCHES, (sw: StudioBgSwatch, idx: number) => {
                Column()
                  .width(32)
                  .height(32)
                  .borderRadius(16)
                  .linearGradient({
                    direction: GradientDirection.RightBottom,
                    colors: [[sw.colorA, 0.0], [sw.colorB, 1.0]]
                  })
                  .border({
                    width: (this.store.canvasBgStyle === 1 && this.store.studioBgIdx === idx) ? 2 : 1,
                    color: (this.store.canvasBgStyle === 1 && this.store.studioBgIdx === idx)
                      ? Colors.white : Colors.modalBorder
                  })
                  .onClick(() => {
                    this.store.studioBgIdx = idx;
                    this.store.canvasBgStyle = 1;
                    if (this.store.aiSegAvailable && this.store.camW >= 0.99) {
                      this.store.bgMode = 4;
                    }
                    this.store.syncGpuParams();
                  })
              }, (sw: StudioBgSwatch) => sw.id)

              Blank()
              Text('选图片')
                .fontSize(12)
                .fontColor(Colors.black)
                .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                .borderRadius(999)
                .backgroundColor(Colors.white)
                .onClick(() => {
                  this.store.importCustomBgImage();
                })
            }
            .width('100%')
          }
        }
      }
    }
  }

  build() {
    Column() {
      if (!this.embedded) {
        Row()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor(Colors.modalCardActive)
          .margin({ bottom: 11 })
          .alignSelf(ItemAlign.Center)
      }
      if (this.currentKind() === 'output') {
        this.outputModal()
      } else if (this.currentKind() === 'framing') {
        this.framingModal()
      } else if (this.currentKind() === 'portrait') {
        this.portraitModal()
      } else if (this.currentKind() === 'color') {
        this.colorModal()
      } else if (this.currentKind() === 'layers') {
        this.layersModal()
      }
    }
    .width('100%')
    .padding(this.embedded ? { left: 0, right: 0, top: 0, bottom: 0 } : { left: 16, right: 16, top: 14, bottom: 18 })
    .backgroundColor(this.embedded ? Colors.transparent : Colors.modalGlass)
    .backdropBlur(this.embedded ? 0 : 28)
    .borderRadius(this.embedded ? 0 : { topLeft: 24, topRight: 24 })
    .border({ width: { top: this.embedded ? 0 : 0.8 }, color: Colors.modalBorder })
    .onClick(() => {})
  }
}
