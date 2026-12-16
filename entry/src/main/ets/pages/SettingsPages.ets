import { util } from '@kit.ArkTS';
import { Colors } from '../common/Colors';
import { AppConstants, StreamPresetSpec } from '../common/Constants';
import { RecentComputer } from '../common/Types';
import { LutAssetItem } from '../common/Constants';
import { SysIcons } from '../common/SysIcons';
import { NativeListRow } from '../components/NativeRows';
import { CamStore } from '../services/CamStore';

interface LegalBlockItem {
  kind: 'h1' | 'h2' | 'h3' | 'p' | 'li' | 'hr';
  text: string;
}

/**
 * 二级页：设置中心（免费版，含品牌卡、输出与采集、取景、素材与连接、系统、协议与合规）
 */
@ComponentV2
export struct SettingsPage {
  @Local store: CamStore = CamStore.get();

  private gridLabel(): string {
    return this.store.guideLabel;
  }

  private audioLabel(): string {
    if (!this.store.audioEnabled) return '麦克风已关闭';
    return '麦克风已开启';
  }

  private connectionLabel(): string {
    if (this.store.recentComputers.length > 0) {
      return `${this.store.recentComputers.length} 台电脑`;
    }
    if (this.store.obsClients > 0) return '已连接';
    return this.store.obsHost.length > 0 ? '已保存' : '未配置';
  }

  private lutLibraryLabel(): string {
    const custom = this.store.lutPreset < 0 && this.store.activeLutAssetId.length === 0 &&
      this.store.customLutTitle.length > 0 ? 1 : 0;
    return `${AppConstants.LUT_ASSETS.length + custom} 个 LUT`;
  }

  @Builder
  private groupHeading(text: string) {
    Text(text)
      .fontSize(11)
      .fontWeight(FontWeight.Bold)
      .fontColor($r('app.color.text_muted'))
      .padding({ left: 4, top: 8 })
      .width('100%')
  }

  @Builder
  private brandCard() {
    Row({ space: 14 }) {
      Image($r('app.media.ic_brand_cam'))
        .width(44)
        .height(44)
        .borderRadius(11)
        .objectFit(ImageFit.Cover)

      Column({ space: 2 }) {
        Text(AppConstants.APP_NAME)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        Text(`版本 ${AppConstants.APP_VERSION}`)
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 14, right: 16, top: 12, bottom: 12 })
    .backgroundColor($r('app.color.bg_secondary'))
    .borderRadius(16)
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
  }

  build() {
    NavDestination() {
      List({ space: 10 }) {
        ListItem() {
          this.brandCard()
        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            NativeListRow({
              icon: this.store.isPro ? SysIcons.CHECK_CIRCLE : SysIcons.PRO_CROWN,
              iconColor: this.store.isPro ? Colors.tallyLiveDot : Colors.proGoldBright,
              title: '棱镜相机 Pro',
              value: this.store.isPro ? '已解锁' : '去除画面水印',
              onTap: () => {
                this.store.pushPage('pro_upgrade');
              }
            })
          }
        }
        .margin({ left: 0, right: 0 })

        ListItem() {
          this.groupHeading('输出与采集')
        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            NativeListRow({
              icon: SysIcons.DUAL_ASPECT,
              iconColor: $r('app.color.text_secondary'),
              title: '视频输出',
              value: this.store.activePreset.shortLabel.replace('P', 'p'),
              onTap: () => {
                this.store.pushPage('stream_quality');
              }
            })
          }

          ListItem() {
            NativeListRow({
              icon: this.store.audioEnabled ? SysIcons.MIC_ON : SysIcons.MIC_OFF,
              iconColor: $r('app.color.text_secondary'),
              title: '音频',
              value: this.audioLabel(),
              onTap: () => {
                this.store.pushPage('audio_station');
              }
            })
          }
        }
        .margin({ left: 0, right: 0 })
        .divider({ strokeWidth: 0.5, color: $r('app.color.border_subtle'), startMargin: 48, endMargin: 16 })

        ListItem() {
          this.groupHeading('取景')
        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            NativeListRow({
              icon: SysIcons.GRID_GUIDE,
              iconColor: $r('app.color.text_secondary'),
              title: '取景器与手势',
              value: this.gridLabel(),
              onTap: () => {
                this.store.pushPage('viewfinder_prefs');
              }
            })
          }
        }
        .margin({ left: 0, right: 0 })

        ListItem() {
          this.groupHeading('素材与连接')
        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            NativeListRow({
              icon: SysIcons.FOLDER,
              iconColor: $r('app.color.text_secondary'),
              title: 'LUT 与素材库',
              value: this.lutLibraryLabel(),
              onTap: () => {
                this.store.pushPage('assets_library');
              }
            })
          }

          ListItem() {
            NativeListRow({
              icon: SysIcons.WIFI,
              iconColor: $r('app.color.text_secondary'),
              title: '连接与网络',
              value: this.connectionLabel(),
              onTap: () => {
                this.store.pushPage('obs_network');
              }
            })
          }
        }
        .margin({ left: 0, right: 0 })
        .divider({ strokeWidth: 0.5, color: $r('app.color.border_subtle'), startMargin: 48, endMargin: 16 })

        ListItem() {
          this.groupHeading('系统')
        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            NativeListRow({
              icon: SysIcons.LAYERS_3D,
              iconColor: $r('app.color.text_secondary'),
              title: '硬件与诊断',
              value: this.store.aiSegAvailable ? 'AI 就绪' : '基础模式',
              onTap: () => {
                this.store.pushPage('hardware_diag');
              }
            })
          }
        }
        .margin({ left: 0, right: 0 })

        ListItem() {
          this.groupHeading('关于与协议')
        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            NativeListRow({
              icon: SysIcons.PRIVACY_SHIELD,
              iconColor: $r('app.color.text_secondary'),
              title: '隐私政策',
              value: '',
              onTap: () => {
                this.store.pushPage('legal_privacy');
              }
            })
          }

          ListItem() {
            NativeListRow({
              icon: SysIcons.LEGAL_DOC,
              iconColor: $r('app.color.text_secondary'),
              title: '用户协议',
              value: '',
              onTap: () => {
                this.store.pushPage('legal_terms');
              }
            })
          }

          ListItem() {
            NativeListRow({
              icon: SysIcons.MAIL,
              iconColor: $r('app.color.text_secondary'),
              title: '联系我们',
              value: AppConstants.SUPPORT_EMAIL,
              onTap: () => {
                this.store.copyToClipboard(AppConstants.SUPPORT_EMAIL, '联系邮箱');
              }
            })
          }
        }
        .margin({ left: 0, right: 0 })
        .divider({ strokeWidth: 0.5, color: $r('app.color.border_subtle'), startMargin: 48, endMargin: 16 })
      }
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 20 })
      .scrollBar(BarState.Off)
    }
    .title('设置')
    .backgroundColor($r('app.color.bg_primary'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}

/**
 * 三级页：独立音频与麦克风工作站。
 */
@ComponentV2
export struct AudioStationPage {
  @Local store: CamStore = CamStore.get();

  private audioDbLabel(): string {
    const db = this.store.audioLevel <= 0 ? -48
      : Math.max(-48, Math.min(0, this.store.audioLevel / 100 * 50 - 52));
    const rounded = Math.round(db);
    return rounded <= 0 ? `${rounded} dB` : `+${rounded} dB`;
  }

  aboutToAppear(): void {
    this.store.refreshAudioInputLabel();
  }

  private async openAudioInputPicker(): Promise<void> {
    const devices = await this.store.listAudioInputDevices();
    if (devices.length === 0) {
      this.store.showToast('未发现可用麦克风');
      return;
    }
    const buttons: AlertDialogButtonOptions[] = [];
    for (let i = 0; i < devices.length; i++) {
      const device = devices[i];
      buttons.push({
        value: this.store.audioInputLabel(device),
        action: () => {
          this.store.selectAudioInput(device);
        }
      });
    }
    buttons.push({
      value: '取消',
      action: () => {}
    });
    this.getUIContext().showAlertDialog({
      title: '输入源',
      message: '选择麦克风',
      buttons: buttons
    });
  }

  build() {
    NavDestination() {
      List({ space: 10 }) {
        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            Row({ space: 12 }) {
              SymbolGlyph(this.store.audioEnabled ? SysIcons.MIC_ON : SysIcons.MIC_OFF)
                .fontSize(20)
                .fontColor([this.store.audioEnabled ? $r('app.color.tally_live') : $r('app.color.text_secondary')])
              Text('输出麦克风声音')
                .fontSize(15)
                .fontColor($r('app.color.text_primary'))
                .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.store.audioEnabled })
                .selectedColor($r('app.color.accent_solid'))
                .onChange((isOn: boolean) => {
                  if (isOn !== this.store.audioEnabled) {
                    this.store.toggleAudioOutput(isOn);
                  }
                })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 12, bottom: 12 })
          }

          if (this.store.audioEnabled) {
            ListItem() {
              Column({ space: 6 }) {
                Row() {
                  Text('电平')
                    .fontSize(13)
                    .fontColor($r('app.color.text_secondary'))
                  Blank()
                  Text(this.audioDbLabel())
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.text_primary'))
                    .fontFeature('"tnum"')
                }
                .width('100%')

                Progress({ value: this.store.audioLevel, total: 100, type: ProgressType.Linear })
                  .width('100%')
                  .height(8)
                  .color(this.store.audioLevel > 82 ? Colors.tallyRec : Colors.tallyLiveDot)
                  .backgroundColor($r('app.color.bg_secondary'))

                Row() {
                  Text('−48').fontSize(10).fontColor($r('app.color.text_muted'))
                  Text('−24').fontSize(10).fontColor($r('app.color.text_muted'))
                  Text('−12').fontSize(10).fontColor($r('app.color.text_muted'))
                  Text('−6').fontSize(10).fontColor($r('app.color.text_muted'))
                  Text('0').fontSize(10).fontColor($r('app.color.text_muted'))
                }
                .width('100%')
                .justifyContent(FlexAlign.SpaceBetween)
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 4, bottom: 16 })
            }
          }
        }
        .margin({ left: 0, right: 0 })

        ListItem() {
          Text('输入')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_muted'))
            .padding({ left: 4, top: 8 })
            .width('100%')
        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            NativeListRow({
              icon: SysIcons.MIC_ON,
              iconColor: $r('app.color.text_secondary'),
              title: '输入源',
              value: this.store.audioInputName,
              onTap: () => {
                this.openAudioInputPicker();
              }
            })
          }

          ListItem() {
            Row({ space: 10 }) {
              Text('增益')
                .fontSize(14)
                .fontColor($r('app.color.text_primary'))
                .width(52)
              Slider({ value: this.store.audioGainPct, min: 0, max: 200, step: 5 })
                .layoutWeight(1)
                .selectedColor($r('app.color.accent_solid'))
                .onChange((v: number) => {
                  this.store.updateAudioGain(v);
                  this.store.hapticTick();
                })
              Text(`${this.store.audioGainPct}%`)
                .fontSize(13)
                .fontColor($r('app.color.text_secondary'))
                .width(42)
                .textAlign(TextAlign.End)
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          }

          ListItem() {
            Row({ space: 12 }) {
              Text('环境降噪')
                .fontSize(15)
                .fontColor($r('app.color.text_primary'))
                .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.store.audioNoiseReduction })
                .selectedColor($r('app.color.accent_solid'))
                .onChange((isOn: boolean) => {
                  this.store.setAudioNoiseReduction(isOn);
                })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 12, bottom: 12 })
          }
        }
        .margin({ left: 0, right: 0 })
        .divider({ strokeWidth: 0.5, color: $r('app.color.border_subtle'), startMargin: 16, endMargin: 16 })
      }
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 16 })
      .scrollBar(BarState.Off)
    }
    .title('音频')
    .backgroundColor($r('app.color.bg_primary'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}

/**
 * 三级页：独立视频输出画质与协议专页。
 */
@ComponentV2
export struct StreamQualityPage {
  @Local store: CamStore = CamStore.get();
  @Local qualityAspect: string = '9:16';

  aboutToAppear(): void {
    this.qualityAspect = this.store.activePreset.aspect;
  }

  private optionLabel(spec: StreamPresetSpec): string {
    const shortSide = Math.min(spec.width, spec.height);
    if (shortSide >= 2160) {
      return `4K${spec.fps}`;
    }
    const res = shortSide >= 1080 ? '1080p' : (shortSide >= 720 ? '720p' : `${shortSide}p`);
    return `${res}${spec.fps}`;
  }

  private optionSubtitle(spec: StreamPresetSpec): string {
    const mbps = (spec.bitrate / 1000000).toFixed(1).replace('.0', '');
    return `${spec.width}×${spec.height} · ${spec.fps} fps · ${mbps} Mbps`;
  }

  @Builder
  private aspectTab(aspect: string) {
    Text(aspect)
      .fontSize(12)
      .fontWeight(this.qualityAspect === aspect ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.qualityAspect === aspect ? Colors.white : Colors.studioSub)
      .height(32)
      .padding({ left: 14, right: 14 })
      .borderRadius(9)
      .backgroundColor(this.qualityAspect === aspect ? Colors.studioElevated : Colors.transparent)
      .onClick(() => {
        this.qualityAspect = aspect;
      })
  }

  @Builder
  private specRow(spec: StreamPresetSpec) {
    Row() {
      Column({ space: 2 }) {
        Text(this.optionLabel(spec))
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text(this.optionSubtitle(spec))
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.store.presetId === spec.id) {
        SymbolGlyph(SysIcons.CHECKMARK)
          .fontSize(18)
          .fontColor([Colors.accent])
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 58 })
    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
    .onClick(() => {
      this.store.selectPreset(spec);
    })
  }

  build() {
    NavDestination() {
      List({ space: 10 }) {
        ListItem() {
          Text('画幅')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_muted'))
            .padding({ left: 4, top: 8 })
            .width('100%')
        }
        ListItem() {
          Row({ space: 2 }) {
            this.aspectTab('9:16')
            this.aspectTab('16:9')
            this.aspectTab('4:3')
          }
          .padding(3)
          .backgroundColor(Colors.modalCard)
          .borderRadius(12)
          .border({ width: 1, color: Colors.modalBorder })
        }

        ListItem() {
          Text('输出规格')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_muted'))
            .padding({ left: 4, top: 8 })
            .width('100%')
        }
        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ForEach(AppConstants.STREAM_PRESETS.filter((p): boolean => p.aspect === this.qualityAspect),
            (spec: StreamPresetSpec) => {
              ListItem() {
                this.specRow(spec)
              }
            }, (spec: StreamPresetSpec) => spec.id)
        }
        .margin({ left: 0, right: 0 })
        .divider({ strokeWidth: 0.5, color: $r('app.color.border_subtle'), startMargin: 16, endMargin: 16 })

        ListItem() {
          Text('画面水印')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_muted'))
            .padding({ left: 4, top: 8 })
            .width('100%')
        }
        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            Row({ space: 12 }) {
              SymbolGlyph(SysIcons.PICTURE_LAYER)
                .fontSize(20)
                .fontColor([this.store.showWatermark ? Colors.accent : $r('app.color.text_secondary')])
              Column({ space: 2 }) {
                Row({ space: 6 }) {
                  Text('棱镜角标水印')
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.text_primary'))
                  if (!this.store.isPro) {
                    Text('Pro')
                      .fontSize(10)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Colors.proGoldBright)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(6)
                      .backgroundColor(Colors.proGoldSoftBg)
                  }
                }
                Text(this.store.isPro
                  ? '推流画面右下角显示半透明品牌角标'
                  : '升级 Pro 后可关闭推流画面右下角品牌水印')
                  .fontSize(12)
                  .fontColor($r('app.color.text_secondary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              if (this.store.isPro) {
                Toggle({ type: ToggleType.Switch, isOn: this.store.showWatermark })
                  .selectedColor(Colors.accent)
                  .onChange((isOn: boolean) => {
                    this.store.setShowWatermark(isOn);
                  })
              } else {
                Row({ space: 4 }) {
                  Text('去水印')
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Colors.proGoldBright)
                  SymbolGlyph(SysIcons.CHEVRON_RIGHT)
                    .fontSize(14)
                    .fontColor([Colors.proGoldBright])
                }
              }
            }
            .width('100%')
            .constraintSize({ minHeight: 58 })
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
            .onClick(() => {
              if (!this.store.isPro) {
                this.store.pushPage('pro_upgrade');
              }
            })
          }
        }
        .margin({ left: 0, right: 0 })

        ListItem() {
          Text('编码与传输')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_muted'))
            .padding({ left: 4, top: 8 })
            .width('100%')
        }
        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            NativeListRow({
              icon: SysIcons.CABLE,
              iconColor: $r('app.color.text_secondary'),
              title: '协议',
              value: 'FLV · 局域网',
              showArrow: false
            })
          }
          ListItem() {
            NativeListRow({
              icon: SysIcons.DUAL_ASPECT,
              iconColor: $r('app.color.text_secondary'),
              title: '编码',
              value: 'H.264 · 硬件加速',
              showArrow: false
            })
          }
          ListItem() {
            Row({ space: 10 }) {
              Text('码率上限')
                .fontSize(14)
                .fontColor($r('app.color.text_primary'))
                .width(64)
              Slider({
                value: this.store.bitrateCapMbps > 0 ? this.store.bitrateCapMbps : this.store.activePreset.bitrate / 1000000,
                min: 2,
                max: 60,
                step: 1
              })
                .layoutWeight(1)
                .selectedColor($r('app.color.accent_solid'))
                .onChange((v: number) => {
                  this.store.setBitrateCapMbps(v);
                  this.store.hapticTick();
                })
              Text(`${this.store.effectiveBitrateMbps.toFixed(1).replace('.0', '')} Mbps`)
                .fontSize(13)
                .fontColor($r('app.color.text_secondary'))
                .width(64)
                .textAlign(TextAlign.End)
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          }
        }
        .margin({ left: 0, right: 0 })
        .divider({ strokeWidth: 0.5, color: $r('app.color.border_subtle'), startMargin: 48, endMargin: 16 })
      }
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 16 })
      .scrollBar(BarState.Off)
    }
    .title('视频输出')
    .backgroundColor($r('app.color.bg_primary'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}

/**
 * 三级页：取景器构图参考线与触控手势设置。
 */
@ComponentV2
export struct ViewfinderPrefsPage {
  @Local store: CamStore = CamStore.get();


  build() {
    NavDestination() {
      List({ space: 10 }) {
        ListItem() {
          Text('取景')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_muted'))
            .padding({ left: 4, top: 8 })
            .width('100%')
        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            NativeListRow({
              icon: SysIcons.GRID_GUIDE,
              iconColor: $r('app.color.text_secondary'),
              title: '参考线',
              value: this.store.guideLabel,
              onTap: () => {
                this.store.openFramingGuides();
              }
            })
          }
        }
        .margin({ left: 0, right: 0 })

        ListItem() {
          Text('手势')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_muted'))
            .padding({ left: 4, top: 8 })
            .width('100%')
        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            Row() {
              Column({ space: 2 }) {
                Text('双击画面')
                  .fontSize(16)
                  .fontColor($r('app.color.text_primary'))
                Text('翻转前后镜头')
                  .fontSize(12)
                  .fontColor($r('app.color.text_secondary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.store.doubleTapFlip })
                .selectedColor($r('app.color.accent_solid'))
                .onChange((isOn: boolean) => {
                  this.store.doubleTapFlip = isOn;
                  this.store.savePrefs();
                })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 12, bottom: 12 })
          }

          ListItem() {
            NativeListRow({
              icon: SysIcons.LOCK_CLOSED,
              iconColor: $r('app.color.text_secondary'),
              title: '长按画面',
              value: '锁定 AE/AF',
              showArrow: false
            })
          }
        }
        .margin({ left: 0, right: 0 })

        ListItem() {
          Text('屏幕')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_muted'))
            .padding({ left: 4, top: 8 })
            .width('100%')
        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            Row() {
              Column({ space: 2 }) {
                Text('自动隐藏控件')
                  .fontSize(16)
                  .fontColor($r('app.color.text_primary'))
                Text('点按画面重新呼出')
                  .fontSize(12)
                  .fontColor($r('app.color.text_secondary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.store.autoHideControls })
                .selectedColor($r('app.color.accent_solid'))
                .onChange((isOn: boolean) => {
                  this.store.autoHideControls = isOn;
                  if (!isOn) this.store.hudVisible = true;
                  this.store.savePrefs();
                })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 12, bottom: 12 })
          }

          ListItem() {
            Row() {
              Text('推流后降低亮度')
                .fontSize(15)
                .fontColor($r('app.color.text_primary'))
                .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.store.dimAfterStream })
                .selectedColor($r('app.color.accent_solid'))
                .onChange((isOn: boolean) => {
                  this.store.setDimAfterStream(isOn);
                })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 12, bottom: 12 })
          }

          ListItem() {
            Row() {
              Text('降亮等待')
                .fontSize(15)
                .fontColor($r('app.color.text_primary'))
                .layoutWeight(1)
              Select([
                { value: '30 秒' },
                { value: '60 秒' },
                { value: '120 秒' }
              ])
                .selected(this.store.dimDelaySec === 30 ? 0 : (this.store.dimDelaySec === 120 ? 2 : 1))
                .value(`${this.store.dimDelaySec} 秒`)
                .font({ size: 13, weight: FontWeight.Medium })
                .fontColor($r('app.color.text_secondary'))
                .backgroundColor(Color.Transparent)
                .onSelect((index: number) => {
                  this.store.setDimDelay(index === 0 ? 30 : (index === 2 ? 120 : 60));
                })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          }
        }
        .margin({ left: 0, right: 0 })
        .divider({ strokeWidth: 0.5, color: $r('app.color.border_subtle'), startMargin: 16, endMargin: 16 })
      }
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 16 })
      .scrollBar(BarState.Off)
    }
    .title('取景器与手势')
    .backgroundColor($r('app.color.bg_primary'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }

}

/**
 * 三级页：调色文件与图片素材库管理。
 */
@ComponentV2
export struct AssetsLibraryPage {
  @Local store: CamStore = CamStore.get();

  @Builder
  private lutAssetRow(asset: LutAssetItem) {
    Row({ space: 10 }) {
      Image($rawfile(asset.thumbPath))
        .width(26)
        .height(26)
        .borderRadius(8)
        .objectFit(ImageFit.Cover)
        .border({ width: 1, color: $r('app.color.border_subtle') })
      Text(asset.name)
        .fontSize(15)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
      if (this.store.defaultLutAssetId === asset.id) {
        Text('默认')
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
      }
      SymbolGlyph(this.store.activeLutAssetId === asset.id ? SysIcons.CHECKMARK : SysIcons.EYE_ON)
        .fontSize(16)
        .fontColor([this.store.activeLutAssetId === asset.id ? Colors.accent : $r('app.color.text_secondary')])
        .onClick(() => {
          this.store.loadLutAssetById(asset.id);
        })
      SymbolGlyph(SysIcons.MORE)
        .fontSize(16)
        .fontColor([$r('app.color.text_secondary')])
        .onClick(() => {
          this.openLutManage(asset);
        })
    }
    .width('100%')
    .height(52)
    .padding({ left: 16, right: 12 })
  }

  @Builder
  private customLutRow() {
    Row({ space: 10 }) {
      Row()
        .width(26)
        .height(26)
        .borderRadius(8)
        .backgroundColor(Colors.customLutChip)
        .border({ width: 1, color: $r('app.color.border_subtle') })
      Text(this.store.customLutTitle || '自定义 LUT')
        .fontSize(15)
        .fontColor($r('app.color.text_primary'))
        .maxLines(1)
        .layoutWeight(1)
      SymbolGlyph(SysIcons.CHECKMARK)
        .fontSize(16)
        .fontColor([Colors.accent])
      SymbolGlyph(SysIcons.MORE)
        .fontSize(16)
        .fontColor([$r('app.color.text_secondary')])
        .onClick(() => {
          this.openCustomLutManage();
        })
    }
    .width('100%')
    .height(52)
    .padding({ left: 16, right: 12 })
  }

  private openCustomLutManage(): void {
    this.getUIContext().showAlertDialog({
      title: this.store.customLutTitle || '自定义 LUT',
      message: '移除已导入的 .cube？',
      primaryButton: {
        value: '移除',
        action: () => {
          this.store.clearCustomLutAsset();
        }
      },
      secondaryButton: {
        value: '取消',
        action: () => {}
      }
    });
  }

  private openLutManage(asset: LutAssetItem): void {
    this.getUIContext().showAlertDialog({
      title: asset.name,
      message: '设为默认 LUT？',
      primaryButton: {
        value: '设为默认',
        action: () => {
          this.store.setDefaultLutAsset(asset.id);
        }
      },
      secondaryButton: {
        value: '取消',
        action: () => {}
      }
    });
  }

  @Builder
  private logoAssetRow() {
    Row({ space: 10 }) {
      if (this.store.logoPreview !== null) {
        Image(this.store.logoPreview)
          .width(26)
          .height(26)
          .borderRadius(8)
          .objectFit(ImageFit.Cover)
          .border({ width: 1, color: $r('app.color.border_subtle') })
      } else {
        Image($r('app.media.ic_brand_cam'))
          .width(26)
          .height(26)
          .borderRadius(8)
          .objectFit(ImageFit.Cover)
          .border({ width: 1, color: $r('app.color.border_subtle') })
      }
      Text('品牌 Logo')
        .fontSize(15)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
      Text('PNG')
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
      SymbolGlyph(this.store.hasCustomLogo && this.store.logoAssetReady ? SysIcons.EYE_ON : SysIcons.EYE_OFF)
        .fontSize(16)
        .fontColor([this.store.hasCustomLogo && this.store.logoAssetReady ? Colors.accent : $r('app.color.text_secondary')])
        .onClick(() => {
          if (this.store.logoAssetReady) {
            this.store.toggleFixedLayerVisibility('logo');
          } else {
            this.store.importLogoLayerImage();
          }
        })
      SymbolGlyph(SysIcons.MORE)
        .fontSize(16)
        .fontColor([$r('app.color.text_secondary')])
        .onClick(() => {
          this.openLogoManage();
        })
    }
    .width('100%')
    .height(52)
    .padding({ left: 16, right: 12 })
  }

  @Builder
  private backgroundAssetRow() {
    Row({ space: 10 }) {
      if (this.store.backgroundPreview !== null) {
        Image(this.store.backgroundPreview)
          .width(26)
          .height(26)
          .borderRadius(8)
          .objectFit(ImageFit.Cover)
          .border({ width: 1, color: $r('app.color.border_subtle') })
      } else {
        Image($rawfile('studio_bg.jpg'))
          .width(26)
          .height(26)
          .borderRadius(8)
          .objectFit(ImageFit.Cover)
          .border({ width: 1, color: $r('app.color.border_subtle') })
      }
      Text('直播背景')
        .fontSize(15)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
      Text('JPG')
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
      SymbolGlyph(this.store.hasCustomBg && this.store.showBackgroundLayer ? SysIcons.EYE_ON : SysIcons.EYE_OFF)
        .fontSize(16)
        .fontColor([this.store.hasCustomBg && this.store.showBackgroundLayer ? Colors.accent : $r('app.color.text_secondary')])
        .onClick(() => {
          if (this.store.hasCustomBg) {
            this.store.toggleFixedLayerVisibility('background');
          } else {
            this.store.importCustomBgImage();
          }
        })
      SymbolGlyph(SysIcons.MORE)
        .fontSize(16)
        .fontColor([$r('app.color.text_secondary')])
        .onClick(() => {
          this.openBackgroundManage();
        })
    }
    .width('100%')
    .height(52)
    .padding({ left: 16, right: 12 })
  }

  private openLogoManage(): void {
    const has = this.store.logoAssetReady;
    this.getUIContext().showAlertDialog({
      title: '品牌 Logo',
      message: has ? '更换或移除 Logo 图片' : '选择 PNG Logo 图片',
      primaryButton: {
        value: has ? '更换图片' : '选择图片',
        action: () => {
          this.store.importLogoLayerImage();
        }
      },
      secondaryButton: {
        value: has ? '移除' : '取消',
        action: () => {
          if (has) {
            this.store.clearLogoLayer();
          }
        }
      }
    });
  }

  private openBackgroundManage(): void {
    const has = this.store.hasCustomBg;
    this.getUIContext().showAlertDialog({
      title: '直播背景',
      message: has ? '更换或移除背景图片' : '选择直播背景图片',
      primaryButton: {
        value: has ? '更换图片' : '选择图片',
        action: () => {
          this.store.importCustomBgImage();
        }
      },
      secondaryButton: {
        value: has ? '移除' : '取消',
        action: () => {
          if (has) {
            this.store.clearCustomBgImage();
          }
        }
      }
    });
  }

  private openAddAsset(): void {
    this.getUIContext().showAlertDialog({
      title: '添加素材',
      message: '选择要添加的素材类型',
      buttons: [
        {
          value: '品牌 Logo',
          action: () => {
            this.store.importLogoLayerImage();
          }
        },
        {
          value: '直播背景',
          action: () => {
            this.store.importCustomBgImage();
          }
        },
        {
          value: '取消',
          action: () => {}
        }
      ]
    });
  }

  build() {
    NavDestination() {
      List({ space: 16 }) {
        ListItem() {
          Text('3D LUT')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_muted'))
            .padding({ left: 4, top: 8 })
            .width('100%')
        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ForEach(AppConstants.LUT_ASSETS, (asset: LutAssetItem) => {
            ListItem() {
              this.lutAssetRow(asset)
            }
          }, (asset: LutAssetItem) => asset.id)

          if (this.store.lutPreset < 0 && this.store.activeLutAssetId.length === 0 &&
            this.store.customLutTitle.length > 0) {
            ListItem() {
              this.customLutRow()
            }
          }

          ListItem() {
            NativeListRow({
              icon: SysIcons.UPLOAD,
              iconColor: $r('app.color.text_secondary'),
              title: '导入 .cube',
              showArrow: false,
              onTap: () => {
                this.store.importExternalCubeFile();
              }
            })
          }
        }
        .margin({ left: 0, right: 0 })
        .divider({ strokeWidth: 0.5, color: $r('app.color.border_subtle'), startMargin: 48, endMargin: 16 })

        ListItem() {
          Text('图片素材')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_muted'))
            .padding({ left: 4, top: 8 })
            .width('100%')
        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            this.logoAssetRow()
          }

          ListItem() {
            this.backgroundAssetRow()
          }

          ListItem() {
            NativeListRow({
              icon: SysIcons.PLUS,
              iconColor: $r('app.color.text_secondary'),
              title: '添加素材',
              showArrow: false,
              onTap: () => {
                this.openAddAsset();
              }
            })
          }
        }
        .margin({ left: 0, right: 0 })
        .divider({ strokeWidth: 0.5, color: $r('app.color.border_subtle'), startMargin: 48, endMargin: 16 })
      }
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 16 })
      .scrollBar(BarState.Off)
    }
    .title('LUT 与素材库')
    .backgroundColor($r('app.color.bg_primary'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}

/**
 * 三级页：连接与 OBS 中心（扫码、手动、桌面网页控制台、虚拟摄像头）。
 */
@ComponentV2
export struct ObsNetworkPage {
  @Local store: CamStore = CamStore.get();

  build() {
    NavDestination() {
      List({ space: 10 }) {
        ListItem() {
          Text('局域网')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_muted'))
            .padding({ left: 4, top: 8 })
            .width('100%')
        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            NativeListRow({
              icon: SysIcons.WIFI,
              iconColor: $r('app.color.text_secondary'),
              title: '本机地址',
              subtitle: `${this.store.lanIp}:${this.store.streamPort}`,
              value: '复制',
              showArrow: false,
              onTap: () => {
                this.store.copyToClipboard(this.store.flvStreamUrl, '推流地址');
              }
            })
          }
          ListItem() {
            NativeListRow({
              icon: SysIcons.SLIDER_PREFS,
              iconColor: $r('app.color.text_secondary'),
              title: 'Web 控台',
              value: '/studio',
              showArrow: false,
              onTap: () => {
                this.store.copyToClipboard(this.store.webStudioUrl, '浏览器控台地址');
              }
            })
          }
        }
        .margin({ left: 0, right: 0 })
        .divider({ strokeWidth: 0.5, color: $r('app.color.border_subtle'), startMargin: 48, endMargin: 16 })

        ListItem() {
          Text('常用电脑')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_muted'))
            .padding({ left: 4, top: 8 })
            .width('100%')
        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ForEach(this.store.recentComputers, (item: RecentComputer, idx: number) => {
            ListItem() {
              NativeListRow({
                icon: SysIcons.MONITOR,
                iconColor: $r('app.color.text_secondary'),
                title: item.host,
                subtitle: `端口 ${item.port}`,
                value: idx === 0 ? '上次使用' : '已保存',
                onTap: () => {
                  if (this.store.obsHost !== item.host || this.store.obsPort !== item.port) {
                    this.store.obsPassword = '';
                  }
                  this.store.obsHost = item.host;
                  this.store.obsPort = item.port;
                  this.store.pushPage('obs_manual');
                }
              })
            }
          }, (item: RecentComputer) => `${item.host}:${item.port}`)
          ListItem() {
            NativeListRow({
              icon: SysIcons.PLUS,
              iconColor: $r('app.color.text_secondary'),
              title: '添加电脑',
              showArrow: false,
              onTap: () => {
                this.store.pushPage('obs_scan');
              }
            })
          }
        }
        .margin({ left: 0, right: 0 })
        .divider({ strokeWidth: 0.5, color: $r('app.color.border_subtle'), startMargin: 48, endMargin: 16 })

        ListItem() {
          Text('高级')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_muted'))
            .padding({ left: 4, top: 8 })
            .width('100%')
        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            NativeListRow({
              icon: SysIcons.CABLE,
              iconColor: $r('app.color.text_secondary'),
              title: 'USB 有线',
              value: '开发者模式',
              onTap: () => {
                this.store.pushPage('usb_guide');
              }
            })
          }
          ListItem() {
            NativeListRow({
              icon: SysIcons.CAMERA_WIRELESS,
              iconColor: $r('app.color.text_secondary'),
              title: '虚拟摄像头',
              value: 'OBS Virtual Camera',
              onTap: () => {
                this.store.pushPage('vcam_guide');
              }
            })
          }
        }
        .margin({ left: 0, right: 0 })
      }
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 16 })
      .scrollBar(BarState.Off)
    }
    .title('连接与网络')
    .backgroundColor($r('app.color.bg_primary'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}

/**
 * 三级页：硬件 GPU / AI 神经网络与推流实时诊断。
 */
@ComponentV2
export struct HardwareDiagPage {
  @Local store: CamStore = CamStore.get();

  private currentOutputLabel(): string {
    const p = this.store.activePreset;
    const shortSide = Math.min(p.width, p.height);
    if (shortSide >= 2160) {
      return `4K${p.fps}`;
    }
    const res = shortSide >= 1080 ? '1080p' : (shortSide >= 720 ? '720p' : `${shortSide}p`);
    return `${res}${p.fps}`;
  }

  private currentFpsLabel(): string {
    return `${this.store.liveFps > 0 ? this.store.liveFps : this.store.activePreset.fps} fps`;
  }

  private currentBitrateLabel(): string {
    const mbps = this.store.liveKbps > 0 ? this.store.liveKbps / 1000 : this.store.effectiveBitrateMbps;
    return `${mbps.toFixed(1).replace('.0', '')} Mbps`;
  }

  build() {
    NavDestination() {
      List({ space: 10 }) {
        ListItem() {
          Text('AI 引擎')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_muted'))
            .padding({ left: 4, top: 8 })
            .width('100%')
        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            NativeListRow({
              icon: SysIcons.AI_PERSON,
              title: '人像分割',
              value: this.store.aiSegAvailable ? '就绪' : '不可用',
              showArrow: false
            })
          }
          ListItem() {
            NativeListRow({
              icon: SysIcons.PAINT_BRUSH,
              title: 'AI 染发',
              value: this.store.hairSegAvailable ? '就绪' : '不可用',
              showArrow: false
            })
          }
          ListItem() {
            NativeListRow({
              icon: SysIcons.FACE,
              title: '人脸追踪',
              value: this.store.hasFaceDetection ? '已开启' : '未检测到',
              showArrow: false
            })
          }
        }
        .margin({ left: 0, right: 0 })
        .divider({ strokeWidth: 0.5, color: $r('app.color.border_subtle'), startMargin: 48, endMargin: 16 })

        ListItem() {
          Text('输出')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_muted'))
            .padding({ left: 4, top: 8 })
            .width('100%')
        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            NativeListRow({
              icon: SysIcons.LAYERS_3D,
              title: 'GPU',
              value: this.store.gpuAvailable ? (this.store.gpuRenderer || '已启用') : '不可用',
              showArrow: false
            })
          }
          ListItem() {
            NativeListRow({
              icon: SysIcons.DUAL_ASPECT,
              title: '当前输出',
              value: this.currentOutputLabel(),
              showArrow: false
            })
          }
          ListItem() {
            NativeListRow({
              icon: SysIcons.PLAY,
              title: '帧率',
              value: this.currentFpsLabel(),
              showArrow: false
            })
          }
          ListItem() {
            NativeListRow({
              icon: SysIcons.SLIDER_PREFS,
              title: '码率',
              value: this.currentBitrateLabel(),
              showArrow: false
            })
          }
        }
        .margin({ left: 0, right: 0 })
        .divider({ strokeWidth: 0.5, color: $r('app.color.border_subtle'), startMargin: 48, endMargin: 16 })

        ListItem() {
          Text('维护')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_muted'))
            .padding({ left: 4, top: 8 })
            .width('100%')
        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            NativeListRow({
              icon: SysIcons.RESET_UNDO,
              iconColor: $r('app.color.danger'),
              title: '重置全部画面效果',
              showArrow: false,
              onTap: () => {
                this.store.resetAllStudioEffects();
              }
            })
          }
        }
        .margin({ left: 0, right: 0 })
      }
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 16 })
      .scrollBar(BarState.Off)
    }
    .title('硬件与诊断')
    .backgroundColor($r('app.color.bg_primary'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}

/**
 * 三级页：隐私政策 / 用户协议全文（与 https://auth.zhongbei.tech/legal/prismcamera/{privacy,terms} 同源）。
 */
@ComponentV2
export struct LegalDocPage {
  @Param docType: string = 'privacy';
  @Local store: CamStore = CamStore.get();
  @Local blocks: LegalBlockItem[] = [];

  aboutToAppear(): void {
    this.blocks = this.loadLegalBlocks();
  }

  private isTerms(): boolean {
    return this.docType === 'terms';
  }

  private pageTitle(): string {
    return this.isTerms() ? '用户协议' : '隐私政策';
  }

  private onlineUrl(): string {
    return this.isTerms() ? AppConstants.TERMS_URL : AppConstants.PRIVACY_URL;
  }

  private stripInlineMarkdown(raw: string): string {
    return raw
      .replace(/\*\*([^*]+)\*\*/g, '$1')
      .replace(/`([^`]+)`/g, '$1')
      .replace(/\[([^\]]+)\]\((https?:[^)]+)\)/g, '$1 ($2)');
  }

  private loadLegalBlocks(): LegalBlockItem[] {
    const fileName = this.isTerms() ? 'legal/terms.md' : 'legal/privacy.md';
    try {
      const ctx = this.store.getContext();
      if (!ctx) {
        return [{ kind: 'p', text: `请访问在线文档：${this.onlineUrl()}` }];
      }
      const rawBytes = ctx.resourceManager.getRawFileContentSync(fileName);
      const md = util.TextDecoder.create('utf-8').decodeToString(rawBytes);
      const lines = md.split('\n');
      const out: LegalBlockItem[] = [];
      for (let i = 0; i < lines.length; i++) {
        const line = lines[i].trim();
        if (line.length === 0) {
          continue;
        }
        if (line === '---') {
          out.push({ kind: 'hr', text: '' });
        } else if (line.startsWith('### ')) {
          out.push({ kind: 'h3', text: this.stripInlineMarkdown(line.substring(4)) });
        } else if (line.startsWith('## ')) {
          out.push({ kind: 'h2', text: this.stripInlineMarkdown(line.substring(3)) });
        } else if (line.startsWith('# ')) {
          out.push({ kind: 'h1', text: this.stripInlineMarkdown(line.substring(2)) });
        } else if (line.startsWith('- ') || line.startsWith('* ')) {
          out.push({ kind: 'li', text: this.stripInlineMarkdown(line.substring(2)) });
        } else {
          out.push({ kind: 'p', text: this.stripInlineMarkdown(line) });
        }
      }
      return out;
    } catch (_e) {
      return [{ kind: 'p', text: `请访问在线文档：${this.onlineUrl()}` }];
    }
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 10 }) {
          ForEach(this.blocks, (blk: LegalBlockItem, idx: number) => {
            if (blk.kind === 'hr') {
              Divider()
                .color($r('app.color.border_subtle'))
                .margin({ top: 6, bottom: 6 })
            } else if (blk.kind === 'h1') {
              Text(blk.text)
                .fontSize(20)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.text_primary'))
                .width('100%')
                .margin({ bottom: 2 })
            } else if (blk.kind === 'h2') {
              Text(blk.text)
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.text_primary'))
                .width('100%')
                .margin({ top: 10, bottom: 2 })
            } else if (blk.kind === 'h3') {
              Text(blk.text)
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_primary'))
                .width('100%')
                .margin({ top: 6 })
            } else if (blk.kind === 'li') {
              Row({ space: 8 }) {
                Text('•')
                  .fontSize(14)
                  .fontColor(Colors.accent)
                Text(blk.text)
                  .fontSize(13.5)
                  .lineHeight(22)
                  .fontColor($r('app.color.text_secondary'))
                  .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)
            } else {
              Text(blk.text)
                .fontSize(13.5)
                .lineHeight(22)
                .fontColor($r('app.color.text_secondary'))
                .width('100%')
            }
          }, (blk: LegalBlockItem, idx: number) => `${idx}_${blk.kind}`)
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 8, bottom: 36 })
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .title(this.pageTitle())
    .backgroundColor($r('app.color.bg_primary'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
