import { Colors } from '../common/Colors';
import { SysIcons } from '../common/SysIcons';
import { CamStore } from '../services/CamStore';
import { IapActionResult, IapCatalog, IapService } from '../services/IapService';

/**
 * 棱镜相机 Pro 买断页（一次买断 · 永久使用）。
 * 仅在用户主动点击「棱镜相机 Pro」或尝试关闭水印时进入，不做启动弹窗。
 */
@ComponentV2
export struct ProUpgradePage {
  @Local store: CamStore = CamStore.get();
  @Local catalog: IapCatalog | null = null;
  @Local loading: boolean = true;
  @Local buying: boolean = false;

  aboutToAppear(): void {
    this.load();
  }

  private async load(): Promise<void> {
    const ctx = this.store.getAbilityContext();
    if (!ctx) {
      this.loading = false;
      return;
    }
    this.loading = true;
    const catalog = await IapService.queryProducts(ctx);
    this.catalog = catalog;
    this.loading = false;
    if (!this.store.isPro && IapService.isSupported()) {
      const silentRestore = await IapService.restorePurchases(ctx);
      if (silentRestore.success) {
        await this.store.setProActive(true);
      }
    }
  }

  private price(): string {
    return this.catalog && this.catalog.fromStore ? this.catalog.item.priceText : '';
  }

  private iapSupported(): boolean {
    return IapService.isSupported();
  }

  private canBuy(): boolean {
    return this.iapSupported() && !this.loading && !this.buying;
  }

  private buyLabel(): string {
    if (this.buying) return '处理中…';
    if (this.loading) return '加载中…';
    return this.price() ? `立即解锁 ${this.price()}` : '立即解锁';
  }

  private async buy(): Promise<void> {
    if (!this.canBuy()) return;
    const ctx = this.store.getAbilityContext();
    if (!ctx) return;
    this.buying = true;
    const res: IapActionResult = await IapService.purchase(ctx);
    this.buying = false;
    if (res.success) {
      await this.store.setProActive(true);
      this.store.showToast('已解锁棱镜相机 Pro');
    } else if (res.alreadyOwned) {
      await this.restore();
    } else if (res.message) {
      this.store.showToast(res.message);
    }
  }

  private async restore(): Promise<void> {
    if (this.buying || !this.iapSupported()) return;
    const ctx = this.store.getAbilityContext();
    if (!ctx) return;
    this.buying = true;
    const res = await IapService.restorePurchases(ctx);
    this.buying = false;
    if (res.success) {
      await this.store.setProActive(true);
      this.store.showToast('已恢复 Pro 权益');
    } else if (res.message) {
      this.store.showToast(res.message);
    }
  }

  @Builder
  private heroCard() {
    Column({ space: 10 }) {
      Image($r('app.media.ic_brand_cam'))
        .width(56)
        .height(56)
        .borderRadius(14)
        .objectFit(ImageFit.Cover)

      Row({ space: 6 }) {
        SymbolGlyph(this.store.isPro ? SysIcons.CHECK_CIRCLE : SysIcons.PRO_CROWN)
          .fontSize(18)
          .fontColor([Colors.proGoldBright])
        Text(this.store.isPro ? '已解锁棱镜相机 Pro' : '棱镜相机 Pro')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(Colors.white)
      }

      Text(this.store.isPro ? '已解锁无水印纯净输出' : '一次买断 · 永久使用')
        .fontSize(13)
        .fontColor(Colors.prismBluePale)
    }
    .width('100%')
    .padding({ top: 24, bottom: 24, left: 16, right: 16 })
    .borderRadius(20)
    .linearGradient({
      angle: 145,
      colors: [[Colors.proHeroStart, 0.0], [Colors.studioElevated, 1.0]]
    })
    .border({ width: 1, color: Colors.proGoldSoftBg })
  }

  @Builder
  private benefitCard() {
    Row({ space: 14 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(SysIcons.PICTURE_LAYER)
          .fontSize(22)
          .fontColor([$r('app.color.pro_gold_text')])
      }
      .width(44)
      .height(44)
      .borderRadius(12)
      .backgroundColor($r('app.color.pro_gold_soft_bg'))

      Column({ space: 4 }) {
        Text('去除推流画面水印')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text('OBS 推流输出纯净画面，无额外水印')
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding(16)
    .backgroundColor($r('app.color.bg_secondary'))
    .borderRadius(20)
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 16 }) {
          this.heroCard()
          this.benefitCard()

          if (!this.store.isPro) {
            Button(this.buyLabel())
              .width('100%')
              .height(50)
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(Colors.white)
              .backgroundColor($r('app.color.pro_gold_solid'))
              .borderRadius(16)
              .opacity(this.canBuy() ? 1.0 : 0.45)
              .enabled(this.canBuy())
              .onClick(() => {
                this.buy();
              })

            if (this.iapSupported()) {
              Text('恢复购买')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.accent_blue'))
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 8, bottom: 8 })
                .onClick(() => {
                  this.restore();
                })
            }
          } else {
            Button('返回')
              .width('100%')
              .height(50)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(Colors.white)
              .backgroundColor($r('app.color.accent_solid'))
              .borderRadius(16)
              .onClick(() => {
                this.store.navStack.pop();
              })
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 24 })
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
    }
    .title('棱镜相机 Pro')
    .backgroundColor($r('app.color.bg_primary'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
