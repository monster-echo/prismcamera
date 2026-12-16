import { Colors } from '../common/Colors';
import { AppConstants } from '../common/Constants';
import { SysIcons } from '../common/SysIcons';
import { CamStore } from '../services/CamStore';
import { IapActionResult, IapCatalog, IapService } from '../services/IapService';

/**
 * 棱镜相机 Pro 买断页（一次买断 · 永久去除推流画面品牌角标水印）。
 * 仅在用户主动点击「棱镜相机 Pro」或尝试关闭水印时进入，不做启动弹窗。
 */
@ComponentV2
export struct ProUpgradePage {
  @Local store: CamStore = CamStore.get();
  @Local catalog: IapCatalog | null = null;
  @Local loading: boolean = true;
  @Local buying: boolean = false;
  @Local note: string = '';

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
        this.note = silentRestore.message;
        return;
      }
    }
    if (!catalog.available && catalog.error) {
      this.note = catalog.error;
    }
  }

  private price(): string {
    return this.catalog && this.catalog.fromStore ? this.catalog.item.priceText : '';
  }

  private available(): boolean {
    return this.catalog !== null && this.catalog.available;
  }

  private unsupported(): boolean {
    return !IapService.isSupported();
  }

  private buyLabel(): string {
    if (this.buying) return '处理中…';
    if (this.loading) return '正在获取商品…';
    if (!this.available()) return '暂不可用';
    return this.price() ? `立即解锁 ${this.price()}` : '立即解锁';
  }

  private async buy(): Promise<void> {
    if (this.buying) return;
    const ctx = this.store.getAbilityContext();
    if (!ctx) return;
    if (!this.available()) {
      this.note = this.catalog?.error || '商品暂不可用，请稍后重试';
      return;
    }
    this.buying = true;
    this.note = '正在拉起收银台…';
    const res: IapActionResult = await IapService.purchase(ctx);
    this.buying = false;
    this.note = res.message;
    if (res.success) {
      await this.store.setProActive(true);
      this.store.showToast('已解锁棱镜相机 Pro，角标水印已关闭');
    } else if (res.alreadyOwned) {
      await this.restore();
    }
  }

  private async restore(): Promise<void> {
    if (this.buying) return;
    const ctx = this.store.getAbilityContext();
    if (!ctx) return;
    this.buying = true;
    this.note = '正在恢复购买…';
    const res = await IapService.restorePurchases(ctx);
    this.buying = false;
    this.note = res.message;
    if (res.success) {
      await this.store.setProActive(true);
      this.store.showToast('已恢复 Pro 权益');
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

      Text(this.store.isPro
        ? '已解锁无水印纯净输出权益'
        : (this.price() ? `一次买断 ${this.price()} · 永久去除角标水印` : '一次买断 · 永久去除角标水印'))
        .fontSize(13)
        .fontColor(Colors.prismBluePale)
    }
    .width('100%')
    .padding({ top: 24, bottom: 24, left: 16, right: 16 })
    .borderRadius(18)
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
          .fontColor([Colors.proGoldBright])
      }
      .width(44)
      .height(44)
      .borderRadius(12)
      .backgroundColor(Colors.proGoldSoftBg)

      Column({ space: 4 }) {
        Text('去除推流画面品牌水印')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        Text('OBS 推流输出 100% 无水印纯净画面，解锁后可在「视频输出」中随时自由开关角标水印。')
          .fontSize(13)
          .lineHeight(19)
          .fontColor($r('app.color.text_secondary'))
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding(16)
    .backgroundColor($r('app.color.bg_secondary'))
    .borderRadius(16)
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 16 }) {
          this.heroCard()
          this.benefitCard()

          if (!this.store.isPro) {
            if (this.available()) {
              Button(this.buyLabel())
                .width('100%')
                .height(48)
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(Colors.white)
                .backgroundColor(Colors.proGoldSolid)
                .borderRadius(14)
                .enabled(!this.buying)
                .onClick(() => {
                  this.buy();
                })
            } else {
              Button(this.buyLabel())
                .width('100%')
                .height(48)
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.text_secondary'))
                .backgroundColor($r('app.color.bg_secondary'))
                .borderRadius(14)
                .enabled(false)
            }

            if (!this.unsupported() && !this.available() && !this.loading) {
              Text('重新获取商品信息')
                .fontSize(13)
                .fontColor(Colors.accent)
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 4, bottom: 4 })
                .onClick(() => {
                  this.load();
                })
            }

            if (!this.unsupported()) {
              Text('恢复购买')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(Colors.accent)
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
              .height(46)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(Colors.white)
              .backgroundColor(Colors.prismBlue)
              .borderRadius(14)
              .onClick(() => {
                this.store.navStack.pop();
              })
          }

          if (this.note) {
            Text(this.note)
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
              .textAlign(TextAlign.Center)
          }

          Text(`非消耗型一次性买断商品（${AppConstants.IAP_PRO}），绑定当前华为账号，换机或重装后可点击「恢复购买」找回权益。`)
            .fontSize(11)
            .lineHeight(17)
            .fontColor($r('app.color.text_muted'))
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 4, bottom: 16 })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 24 })
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
    }
    .title('棱镜相机 Pro')
    .backgroundColor($r('app.color.bg_primary'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
