import { customScan, detectBarcode, scanBarcode, scanCore } from '@kit.ScanKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Colors } from '../common/Colors';
import { AppConstants } from '../common/Constants';
import { SysIcons } from '../common/SysIcons';
import { ObsWsConfig, RecentComputer } from '../common/Types';
import { NativeListRow } from '../components/NativeRows';
import { CamStore } from '../services/CamStore';
import { ObsWebSocketClient } from '../services/ObsWebSocketClient';

/**
 * 二级页：直达实时摄像头扫码页（进入即开摄像头扫码，底部集成手动输入 / 推流地址 / 网页控台）。
 */
@ComponentV2
export struct ObsScanPage {
  @Local store: CamStore = CamStore.get();
  @Local flashOn: boolean = false;
  @Local busy: boolean = false;
  @Local scanReady: boolean = false;
  @Local viewW: number = 360;
  @Local viewH: number = 780;

  private xController: XComponentController = new XComponentController();
  private surfaceId: string = '';
  private cameraPausedPromise?: Promise<void>;
  private scanActive: boolean = false;
  private leaving: boolean = false;

  aboutToAppear(): void {
    this.leaving = false;
    this.cameraPausedPromise = this.store.pauseCameraForScanner();
  }

  aboutToDisappear(): void {
    this.leaving = true;
    this.stopScannerAndResumeStream();
  }

  private async startEmbeddedScan(): Promise<void> {
    if (this.leaving || !this.surfaceId || this.scanActive) {
      return;
    }
    if (this.cameraPausedPromise) {
      await this.cameraPausedPromise;
    }
    if (this.leaving) {
      return;
    }
    if (!canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')) {
      return;
    }
    try {
      const opts: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.QR_CODE],
        enableMultiMode: false,
        enableAlbum: false
      };
      customScan.init(opts);
      const vc: customScan.ViewControl = {
        width: Math.max(320, Math.round(this.viewW)),
        height: Math.max(480, Math.round(this.viewH)),
        surfaceId: this.surfaceId
      };
      this.scanActive = true;
      this.scanReady = true;
      customScan.start(vc, (err: BusinessError, results: Array<scanBarcode.ScanResult>) => {
        if (err || !results || results.length === 0 || this.busy || this.leaving) {
          return;
        }
        const raw = results[0]?.originalValue ?? '';
        const parsed = ObsWebSocketClient.parseObsQr(raw);
        if (!parsed) {
          this.store.showToast('未识别到 OBS WebSocket 二维码');
          setTimeout(() => {
            if (this.scanActive && !this.leaving) {
              try { customScan.rescan(); } catch (_e) {}
            }
          }, 1200);
          return;
        }
        this.handleQrMatched(parsed);
      });
    } catch (_e) {
      this.scanActive = false;
      this.scanReady = false;
    }
  }

  private async handleQrMatched(cfg: ObsWsConfig): Promise<void> {
    this.busy = true;
    await this.releaseScannerOnly();
    const res = await this.store.pairWithObsConfig(cfg);
    this.busy = false;
    if (res.ok) {
      this.store.navStack.pop();
    } else if (!this.leaving) {
      this.startEmbeddedScan();
    }
  }

  private async pickQrFromAlbum(): Promise<void> {
    if (this.busy) {
      return;
    }
    try {
      const photoPicker = new photoAccessHelper.PhotoViewPicker();
      const selOpts = new photoAccessHelper.PhotoSelectOptions();
      selOpts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      selOpts.maxSelectNumber = 1;
      const res = await photoPicker.select(selOpts);
      if (!res || !res.photoUris || res.photoUris.length === 0) {
        return;
      }
      const inputImage: detectBarcode.InputImage = { uri: res.photoUris[0] };
      const opts: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.QR_CODE],
        enableMultiMode: false,
        enableAlbum: false
      };
      const results = await detectBarcode.decode(inputImage, opts);
      if (!results || results.length === 0) {
        this.store.showToast('相册图片中未识别到二维码');
        return;
      }
      const parsed = ObsWebSocketClient.parseObsQr(results[0]?.originalValue ?? '');
      if (!parsed) {
        this.store.showToast('该二维码不是 OBS WebSocket 配对码');
        return;
      }
      await this.handleQrMatched(parsed);
    } catch (_e) {
      this.store.showToast('未选择或无法解析二维码图片');
    }
  }

  private toggleFlash(): void {
    if (!this.scanActive) {
      return;
    }
    try {
      if (this.flashOn) {
        customScan.closeFlashLight();
        this.flashOn = false;
      } else {
        customScan.openFlashLight();
        this.flashOn = true;
      }
    } catch (_e) {}
  }

  private async releaseScannerOnly(): Promise<void> {
    if (!this.scanActive) {
      return;
    }
    this.scanActive = false;
    this.flashOn = false;
    try { await customScan.stop(); } catch (_e) {}
    try { await customScan.release(); } catch (_e) {}
  }

  private async stopScannerAndResumeStream(): Promise<void> {
    await this.releaseScannerOnly();
    await this.store.resumeCameraAfterScanner();
  }

  @Builder
  private bottomAction(icon: Resource, label: string, onTap: () => void) {
    Column({ space: 6 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(icon)
          .fontSize(20)
          .fontColor([Colors.white])
      }
      .width(46)
      .height(46)
      .borderRadius(23)
      .backgroundColor(Colors.modalCard)

      Text(label)
        .fontSize(12)
        .fontColor(Colors.white)
    }
    .onClick(() => {
      onTap();
    })
  }

  @Builder
  private scanCorner(top: boolean, left: boolean) {
    Row()
      .width(72)
      .height(72)
      .border({ width: { top: top ? 2 : 0, bottom: top ? 0 : 2, left: left ? 2 : 0, right: left ? 0 : 2 }, color: Colors.scanCorner })
      .borderRadius(10)
  }

  @Builder
  private scanSheetAction(icon: Resource, label: string, showChevron: boolean, onTap: () => void) {
    Row({ space: 11 }) {
      SymbolGlyph(icon)
        .fontSize(18)
        .fontColor([Colors.studioSub])
      Text(label)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(Colors.white)
        .layoutWeight(1)
      if (showChevron) {
        SymbolGlyph(SysIcons.CHEVRON_RIGHT)
          .fontSize(16)
          .fontColor([Colors.studioSub])
      }
    }
    .width('100%')
    .height(52)
    .padding({ left: 13, right: 13 })
    .onClick(() => {
      onTap();
    })
  }

  build() {
    NavDestination() {
      Stack() {
        // 1. 全屏直开实时扫码取景
        XComponent({
          id: 'prismObsScanSurface',
          type: XComponentType.SURFACE,
          controller: this.xController
        })
          .onLoad(() => {
            this.surfaceId = this.xController.getXComponentSurfaceId();
            this.startEmbeddedScan();
          })
          .width('100%')
          .height('100%')

        // 2. 取景层：顶部导航 + 配对提示 + 四角扫框 + 底部操作 sheet
        Column() {
          Column() {
            Row() {
              Button({ type: ButtonType.Circle }) {
                SymbolGlyph(SysIcons.CHEVRON_LEFT)
                  .fontSize(20)
                  .fontColor([Colors.white])
              }
              .width(40)
              .height(40)
              .backgroundColor(Colors.transparent)
              .accessibilityText('返回')
              .onClick(() => {
                this.store.navStack.pop();
              })

              Blank()

              Text('连接电脑')
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
                .fontColor(Colors.white)

              Blank()

              Button({ type: ButtonType.Circle }) {
                SymbolGlyph(this.flashOn ? SysIcons.SPOTLIGHT : SysIcons.FLASH_OFF)
                  .fontSize(18)
                  .fontColor([this.flashOn ? Colors.focusReticle : Colors.white])
              }
              .width(40)
              .height(40)
              .backgroundColor(Colors.transparent)
              .accessibilityText('开关手电筒')
              .onClick(() => {
                this.toggleFlash();
              })
            }
            .width('100%')
            .padding({ left: 8, right: 8, top: 44, bottom: 4 })

            Text('对准电脑上的配对码')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(Colors.white)
              .padding({ bottom: 12 })
          }
          .width('100%')
          .linearGradient({
            angle: 180,
            colors: [[Colors.scrimDark, 0], [Colors.transparent, 1]]
          })

          Row() {
            Stack({ alignContent: Alignment.Center }) {
              Column() {
                Row() {
                  this.scanCorner(true, true)
                  Blank()
                  this.scanCorner(true, false)
                }
                .width('100%')

                Blank()

                Row() {
                  this.scanCorner(false, true)
                  Blank()
                  this.scanCorner(false, false)
                }
                .width('100%')
              }
              .width('100%')
              .height('100%')

              if (this.busy) {
                Text('正在自动配对 OBS…')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Colors.white)
                  .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                  .borderRadius(999)
                  .backgroundColor(Colors.scrimDark)
              }
            }
            .layoutWeight(1)
            .height(354)
          }
          .width('100%')
          .padding({ left: 24, right: 24, top: 10 })

          Blank()

          Column() {
            Row()
              .width(36)
              .height(4)
              .borderRadius(2)
              .backgroundColor(Colors.sheetHandle)
              .alignSelf(ItemAlign.Center)

            Column() {
              this.scanSheetAction(SysIcons.PHONE, '手动输入 IP', true, () => {
                this.releaseScannerOnly().then(() => {
                  this.store.navStack.pushPath({ name: 'obs_manual' });
                });
              })

              Divider()
                .strokeWidth(0.5)
                .color(Colors.modalDivider)

              this.scanSheetAction(SysIcons.COPY, '复制推流地址', false, () => {
                this.store.copyToClipboard(this.store.flvStreamUrl, 'OBS 推流地址');
              })
            }
            .width('100%')
            .margin({ top: 12 })
            .backgroundColor(Colors.sheetCardBg)
            .borderRadius(14)
            .border({ width: 1, color: Colors.modalBorder })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 10, bottom: 32 })
          .backgroundColor(Colors.modalGlass)
          .backdropBlur(30)
          .borderRadius({ topLeft: 28, topRight: 28 })
        }
        .width('100%')
        .height('100%')

        if (this.store.toastMessage.length > 0) {
          Text(this.store.toastMessage)
            .fontSize(13)
            .fontColor(Colors.white)
            .padding({ left: 16, right: 16, top: 9, bottom: 9 })
            .backgroundColor(Colors.scrimDark)
            .backdropBlur(16)
            .borderRadius(999)
            .position({ top: 102 })
            .alignSelf(ItemAlign.Center)
            .hitTestBehavior(HitTestMode.None)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Colors.black)
      .onAreaChange((_oldVal: Area, newVal: Area) => {
        this.viewW = Number(newVal.width) || 360;
        this.viewH = Number(newVal.height) || 780;
      })
    }
    .hideTitleBar(true)
    .backgroundColor(Colors.black)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onShown(() => {
      if (!this.scanActive && this.surfaceId && !this.leaving) {
        this.startEmbeddedScan();
      }
    })
  }
}

/**
 * 三级页：手动填写电脑 OBS WebSocket（一页只做手动连接一件事）。
 */
@ComponentV2
export struct ObsManualPage {
  @Local store: CamStore = CamStore.get();
  @Local host: string = '';
  @Local port: string = '4455';
  @Local password: string = '';
  @Local passwordVisible: boolean = false;
  @Local connecting: boolean = false;

  aboutToAppear(): void {
    this.host = this.store.obsHost;
    this.port = String(this.store.obsPort || AppConstants.DEFAULT_OBS_WS_PORT);
    this.password = this.store.obsPassword;
    this.fillStoredPassword(this.host, Number(this.port) || AppConstants.DEFAULT_OBS_WS_PORT);
  }

  private fillStoredPassword(host: string, port: number): void {
    if (!host) {
      return;
    }
    this.store.loadObsPassword(host, port).then((pw: string) => {
      if (this.host === host && this.port === String(port) && this.password.length === 0) {
        this.password = pw;
      }
    });
  }

  private async submit(): Promise<void> {
    const cleanHost = this.host.trim();
    if (!cleanHost) {
      this.store.showToast('请输入电脑局域网 IP');
      return;
    }
    const cfg: ObsWsConfig = {
      host: cleanHost,
      port: Number(this.port.trim()) || AppConstants.DEFAULT_OBS_WS_PORT,
      password: this.password.trim(),
      sceneInputName: '棱镜相机'
    };
    this.connecting = true;
    const res = await this.store.pairWithObsConfig(cfg);
    this.connecting = false;
    if (res.ok) {
      this.store.navStack.clear();
    }
  }

  private chooseRecent(host: string, port: number): void {
    if (this.store.obsHost !== host || this.store.obsPort !== port) {
      this.password = '';
    }
    this.host = host;
    this.port = String(port);
    this.fillStoredPassword(host, port);
  }

  build() {
    NavDestination() {
      Column() {
        Scroll() {
          Column({ space: 10 }) {
            Text('在 OBS 的「工具 → WebSocket 服务器设置」中开启服务')
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
              .padding({ left: 4 })

            Column({ space: 0 }) {
              Row({ space: 12 }) {
                Text('电脑 IP')
                  .fontSize(13)
                  .fontColor($r('app.color.text_secondary'))
                  .width(64)
                TextInput({ text: this.host, placeholder: '192.168.20.100' })
                  .layoutWeight(1)
                  .height(44)
                  .fontSize(15)
                  .fontColor($r('app.color.text_primary'))
                  .placeholderColor($r('app.color.text_muted'))
                  .backgroundColor(Colors.modalCard)
                  .borderRadius(12)
                  .padding({ left: 12, right: 12 })
                  .onChange((v: string) => {
                    this.host = v;
                  })
              }
              .width('100%')
              .padding({ top: 8, bottom: 8 })

              Row({ space: 12 }) {
                Text('端口')
                  .fontSize(13)
                  .fontColor($r('app.color.text_secondary'))
                  .width(64)
                TextInput({ text: this.port, placeholder: '4455' })
                  .type(InputType.Number)
                  .layoutWeight(1)
                  .height(44)
                  .fontSize(15)
                  .fontColor($r('app.color.text_primary'))
                  .placeholderColor($r('app.color.text_muted'))
                  .backgroundColor(Colors.modalCard)
                  .borderRadius(12)
                  .padding({ left: 12, right: 12 })
                  .onChange((v: string) => {
                    this.port = v;
                  })
              }
              .width('100%')
              .padding({ top: 8, bottom: 8 })

              Row({ space: 12 }) {
                Text('密码')
                  .fontSize(13)
                  .fontColor($r('app.color.text_secondary'))
                  .width(64)
                Row({ space: 6 }) {
                  TextInput({ text: this.password, placeholder: '未开启认证可留空' })
                    .type(this.passwordVisible ? InputType.Normal : InputType.Password)
                    .layoutWeight(1)
                    .height(44)
                    .fontSize(15)
                    .fontColor($r('app.color.text_primary'))
                    .placeholderColor($r('app.color.text_muted'))
                    .backgroundColor(Colors.transparent)
                    .onChange((v: string) => {
                      this.password = v;
                    })
                  SymbolGlyph(this.passwordVisible ? SysIcons.EYE_ON : SysIcons.EYE_OFF)
                    .fontSize(18)
                    .fontColor([$r('app.color.text_secondary')])
                    .padding(4)
                    .onClick(() => {
                      this.passwordVisible = !this.passwordVisible;
                    })
                }
                .layoutWeight(1)
                .height(44)
                .padding({ left: 4, right: 8 })
                .backgroundColor(Colors.modalCard)
                .borderRadius(12)
              }
              .width('100%')
              .padding({ top: 8, bottom: 8 })
            }
            .width('100%')
            .padding({ left: 14, right: 14 })
            .backgroundColor($r('app.color.bg_secondary'))
            .borderRadius(18)
            .border({ width: 1, color: $r('app.color.border_subtle') })

            if (this.store.recentComputers.length > 0) {
              Text('最近连接')
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.text_muted'))
                .padding({ left: 4, top: 10 })
                .width('100%')

              Column() {
                ForEach(this.store.recentComputers, (item: RecentComputer, idx: number) => {
                  NativeListRow({
                    icon: SysIcons.MONITOR,
                    iconColor: $r('app.color.text_secondary'),
                    title: item.host,
                    subtitle: `端口 ${item.port}`,
                    value: idx === 0 ? '上次使用' : '已保存',
                    onTap: () => {
                      this.chooseRecent(item.host, item.port);
                    }
                  })
                }, (item: RecentComputer) => `${item.host}:${item.port}`)
              }
              .width('100%')
              .backgroundColor($r('app.color.bg_secondary'))
              .borderRadius(18)
              .border({ width: 1, color: $r('app.color.border_subtle') })
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 8, bottom: 12 })
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)

        Column({ space: 12 }) {
          Button(this.connecting ? '正在连接…' : '连接并创建来源', { type: ButtonType.Capsule })
            .width('100%')
            .height(48)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(Colors.white)
            .backgroundColor($r('app.color.accent_solid'))
            .enabled(!this.connecting)
            .onClick(() => {
              this.submit();
            })

          Button('复制推流地址', { type: ButtonType.Capsule })
            .width('100%')
            .height(44)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(Colors.white)
            .backgroundColor(Colors.transparent)
            .border({ width: 1, color: Colors.modalBorder })
            .onClick(() => {
              this.store.copyToClipboard(this.store.flvStreamUrl, '推流地址');
            })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 16 })
      }
      .width('100%')
      .height('100%')
    }
    .title('手动连接')
    .backgroundColor($r('app.color.bg_primary'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}

/**
 * 三级页：虚拟摄像头桥接图示页（用于腾讯会议 / 飞书 / 直播伴侣）。
 */
@ComponentV2
export struct VcamGuidePage {
  @Builder
  private stepItem(icon: Resource, text: string) {
    Row({ space: 14 }) {
      SymbolGlyph(icon)
        .fontSize(22)
        .fontColor([$r('app.color.accent_blue')])
      Text(text)
        .fontSize(16)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
    }
    .width('100%')
    .height(56)
    .padding({ left: 16, right: 16 })
  }

  build() {
    NavDestination() {
      List({ space: 20 }) {
        ListItem() {
          Column() {
            Image($rawfile('sprites/sp_vcam_bridge.webp'))
              .width(164)
              .height(164)
              .objectFit(ImageFit.Contain)
          }
          .width('100%')
          .padding({ top: 12 })
          .alignItems(HorizontalAlign.Center)
        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() { this.stepItem(SysIcons.QR_SCAN, '1. 扫码将画面接入电脑 OBS') }
          ListItem() { this.stepItem(SysIcons.PLAY, '2. 点击 OBS「启动虚拟摄像机」') }
          ListItem() { this.stepItem(SysIcons.CAMERA_WIRELESS, '3. 会议或直播软件选择 OBS Virtual Camera') }
        }
        .margin({ left: 0, right: 0 })
        .divider({ strokeWidth: 0.5, color: $r('app.color.border_subtle'), startMargin: 52, endMargin: 16 })
      }
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16 })
    }
    .title('虚拟摄像头')
    .backgroundColor($r('app.color.bg_primary'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}

/**
 * 三级页：USB 有线推流指引。
 */
@ComponentV2
export struct UsbGuidePage {
  @Local store: CamStore = CamStore.get();

  private hdcCommand(): string {
    return `hdc fport tcp:19000 tcp:${this.store.streamPort}`;
  }

  private usbFlvUrl(): string {
    return 'http://127.0.0.1:19000/live.flv';
  }

  private usbStudioUrl(): string {
    return 'http://127.0.0.1:19000/studio';
  }

  build() {
    NavDestination() {
      List({ space: 12 }) {
        ListItem() {
          Text('USB 有线需要电脑安装 hdc，并在手机开启开发者模式与 USB 调试。')
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .padding({ left: 4, right: 4 })

        }

        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ListItem() {
            NativeListRow({
              icon: SysIcons.CABLE,
              iconColor: $r('app.color.text_secondary'),
              title: '1. 开发者模式',
              subtitle: '开发者选项 → USB 调试',
              showArrow: false
            })
          }
          ListItem() {
            NativeListRow({
              icon: SysIcons.EDIT_PEN,
              iconColor: $r('app.color.text_secondary'),
              title: '2. 端口转发',
              subtitle: this.hdcCommand(),
              value: '复制',
              showArrow: false,
              onTap: () => {
                this.store.copyToClipboard(this.hdcCommand(), 'USB 端口转发命令');
              }
            })
          }
          ListItem() {
            NativeListRow({
              icon: SysIcons.MONITOR,
              iconColor: $r('app.color.text_secondary'),
              title: '3. OBS 拉流地址',
              subtitle: this.usbFlvUrl(),
              value: '复制',
              showArrow: false,
              onTap: () => {
                this.store.copyToClipboard(this.usbFlvUrl(), 'USB OBS 拉流地址');
              }
            })
          }
          ListItem() {
            NativeListRow({
              icon: SysIcons.SETTINGS,
              iconColor: $r('app.color.text_secondary'),
              title: '4. 浏览器控台',
              subtitle: this.usbStudioUrl(),
              value: '复制',
              showArrow: false,
              onTap: () => {
                this.store.copyToClipboard(this.usbStudioUrl(), 'USB 浏览器控台地址');
              }
            })
          }
        }
        .margin({ left: 0, right: 0 })
        .divider({ strokeWidth: 0.5, color: $r('app.color.border_subtle'), startMargin: 48, endMargin: 16 })

        ListItem() {
          Text('OBS 中的媒体源请使用上面的 3 号地址；浏览器控台请使用 4 号地址。')
            .fontSize(12)
            .fontColor($r('app.color.text_muted'))
            .width('100%')
            .padding({ left: 4, right: 4 })
        }
      }
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 16 })
      .scrollBar(BarState.Off)
    }
    .title('USB 有线')
    .backgroundColor($r('app.color.bg_primary'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
