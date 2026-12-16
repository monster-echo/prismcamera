import { SysIcons } from '../common/SysIcons';
import { CamStore } from '../services/CamStore';

/**
 * 原生设置与子页面标准单行组件：
 * 行高 54vp，左侧 SymbolGlyph 严格 20vp，右侧箭头严格 16vp。
 */
@ComponentV2
export struct NativeListRow {
  @Param @Require icon: Resource;
  @Param iconColor: ResourceColor = $r('app.color.accent_blue');
  @Param @Require title: string;
  @Param subtitle: string = '';
  @Param value: string = '';
  @Param showArrow: boolean = true;
  @Param checked: boolean = false;
  @Param onTap?: () => void = undefined;

  build() {
    Row({ space: 12 }) {
      SymbolGlyph(this.icon)
        .fontSize(20)
        .fontColor([this.iconColor])

      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(12)
            .fontColor($r('app.color.text_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.value.length > 0) {
        Text(this.value)
          .fontSize(14)
          .fontColor($r('app.color.text_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      if (this.checked) {
        SymbolGlyph(SysIcons.CHECKMARK)
          .fontSize(18)
          .fontColor([$r('app.color.accent_blue')])
      } else if (this.showArrow) {
        SymbolGlyph(SysIcons.CHEVRON_RIGHT)
          .fontSize(16)
          .fontColor([$r('app.color.text_muted')])
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 54 })
    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
    .onClick(() => {
      if (this.onTap) {
        this.onTap();
      }
    })
  }
}

/**
 * 原生标准参数滑杆行组件（遵循三系列统一卡片行规范）。
 */
@ComponentV2
export struct NativeSliderRow {
  @Param @Require label: string;
  @Param @Require valueText: string;
  @Param @Require value: number;
  @Param @Require min: number;
  @Param @Require max: number;
  @Param step: number = 1;
  @Param onSlide?: (v: number) => void = undefined;

  build() {
    Row({ space: 10 }) {
      Text(this.label)
        .fontSize(15)
        .width(72)
        .fontColor($r('app.color.text_primary'))

      Slider({
        value: this.value,
        min: this.min,
        max: this.max,
        step: this.step,
        style: SliderStyle.OutSet
      })
        .layoutWeight(1)
        .selectedColor($r('app.color.accent_solid'))
        .onChange((v: number) => {
          CamStore.get().hapticTick();
          if (this.onSlide) {
            this.onSlide(v);
          }
        })

      Text(this.valueText)
        .fontSize(13)
        .width(48)
        .textAlign(TextAlign.End)
        .fontColor($r('app.color.text_muted'))
        .fontFeature('"tnum"')
    }
    .width('100%')
    .height(52)
    .padding({ left: 16, right: 16 })
  }
}
