/**
 * 棱镜相机 (Prism Camera) · 系统原生 SymbolGlyph 图标映射表
 * 全部图标 100% 经 HarmonyOS API 26 SDK (sysResource.js) 校验存在，零自定义 SVG 入包。
 */
export class SysIcons {
  // 1. 连接 OBS、扫码与无线推流
  static readonly QR_SCAN: Resource = $r('sys.symbol.line_viewfinder');
  static readonly QRCODE: Resource = $r('sys.symbol.qrcode');
  static readonly OBS_WIRELESS: Resource = $r('sys.symbol.dot_radiowaves_left_and_right');
  static readonly CAMERA_WIRELESS: Resource = $r('sys.symbol.camera_badge_adiowaves');
  static readonly WIFI: Resource = $r('sys.symbol.ohos_wifi');
  static readonly CABLE: Resource = $r('sys.symbol.charg_cable');
  static readonly PHONE: Resource = $r('sys.symbol.phone');
  static readonly MONITOR: Resource = $r('sys.symbol.display');
  static readonly COPY: Resource = $r('sys.symbol.rectangle_on_rectangle');

  // 2. 输出规格、麦克风声音与画面定格
  static readonly DUAL_ASPECT: Resource = $r('sys.symbol.aspect_ratio');
  static readonly MIC_ON: Resource = $r('sys.symbol.mic_fill');
  static readonly MIC_OFF: Resource = $r('sys.symbol.mic_slash');
  static readonly PLAY: Resource = $r('sys.symbol.play_fill');
  static readonly FREEZE_FRAME: Resource = $r('sys.symbol.pause_circle');
  static readonly STOP_CIRCLE: Resource = $r('sys.symbol.stop_circle');

  // 3. 镜头、构图、镜像、旋转与手势锁
  static readonly CAMERA_FLIP: Resource = $r('sys.symbol.arrow_triangle_2_circlepath_camera');
  static readonly TELEPHOTO_MACRO: Resource = $r('sys.symbol.telephoto_macro');
  static readonly FRAMING_CROP: Resource = $r('sys.symbol.crop_rotate');
  static readonly HORIZONTAL_FLIP: Resource = $r('sys.symbol.horizontal_flip');
  static readonly ROTATE_90: Resource = $r('sys.symbol.rectangle_rotate');
  static readonly CAMERA_AF: Resource = $r('sys.symbol.camera_AF');
  static readonly FOCUS_RULER: Resource = $r('sys.symbol.ruler');
  static readonly LOCK_CLOSED: Resource = $r('sys.symbol.lock_fill');
  static readonly LOCK_OPEN: Resource = $r('sys.symbol.lock_open');
  static readonly GRID_GUIDE: Resource = $r('sys.symbol.camera_assistive_grid');

  // 4. AI 背景虚化、人像与人脸特效
  static readonly BG_CUTOUT: Resource = $r('sys.symbol.person_crop_circle_dashed');
  static readonly BG_PORTRAIT: Resource = $r('sys.symbol.camera_portrait_efferts');
  static readonly BG_REMOVE: Resource = $r('sys.symbol.background_color_removal');
  static readonly AI_PERSON: Resource = $r('sys.symbol.AI_person');
  static readonly FACE: Resource = $r('sys.symbol.face');
  static readonly FACE_LAUGH: Resource = $r('sys.symbol.face_laughing');
  static readonly FACE_SCULPT: Resource = $r('sys.symbol.face_sculpt');
  static readonly SPOTLIGHT: Resource = $r('sys.symbol.flashlight_on');
  static readonly FLASH_OFF: Resource = $r('sys.symbol.flashlight_off');

  // 5. 调色轮盘与 LUT 图标
  static readonly FILTER_LUT: Resource = $r('sys.symbol.camera_filters');
  static readonly EFFECTS_WAND: Resource = $r('sys.symbol.wand_and_stars');
  static readonly SLIDER_PREFS: Resource = $r('sys.symbol.slider_horizontal_2');
  static readonly EXPOSURE: Resource = $r('sys.symbol.exposure');
  static readonly BRIGHTNESS: Resource = $r('sys.symbol.brightness');
  static readonly COLOR_TEMP: Resource = $r('sys.symbol.color_temperature');
  static readonly HUE_WHEEL: Resource = $r('sys.symbol.hue_fill');
  static readonly CONTRAST: Resource = $r('sys.symbol.contrast');
  static readonly SATURATION: Resource = $r('sys.symbol.drop');
  static readonly SUN_MAX: Resource = $r('sys.symbol.sun_max');

  // 6. Canvas 场景与图层编辑
  static readonly LAYERS_3D: Resource = $r('sys.symbol.square_stack_3d');
  static readonly SCENE_PRESETS: Resource = $r('sys.symbol.square_grid_2x2');
  static readonly TEXT_LAYER: Resource = $r('sys.symbol.textformat');
  static readonly STICKER_LAYER: Resource = $r('sys.symbol.stickers');
  static readonly PICTURE_LAYER: Resource = $r('sys.symbol.picture');
  static readonly PAINT_BRUSH: Resource = $r('sys.symbol.paintbrush');
  static readonly EYE_ON: Resource = $r('sys.symbol.eye');
  static readonly EYE_OFF: Resource = $r('sys.symbol.eye_slash');

  // 7. 设置、合规与通用导航操作
  static readonly PRIVACY_SHIELD: Resource = $r('sys.symbol.checkmark_shield');
  static readonly LEGAL_DOC: Resource = $r('sys.symbol.doc_plaintext');
  static readonly MAIL: Resource = $r('sys.symbol.envelope');
  static readonly LINK: Resource = $r('sys.symbol.link');
  static readonly SETTINGS: Resource = $r('sys.symbol.gearshape');
  static readonly FOLDER: Resource = $r('sys.symbol.folder');
  static readonly UPLOAD: Resource = $r('sys.symbol.upload');
  static readonly MORE: Resource = $r('sys.symbol.more');
  static readonly PLUS: Resource = $r('sys.symbol.plus');
  static readonly CHECKMARK: Resource = $r('sys.symbol.checkmark');
  static readonly CHECK_CIRCLE: Resource = $r('sys.symbol.checkmark_circle_fill');
  static readonly PRO_CROWN: Resource = $r('sys.symbol.crown_fill');
  static readonly CHEVRON_LEFT: Resource = $r('sys.symbol.chevron_left');
  static readonly CHEVRON_RIGHT: Resource = $r('sys.symbol.chevron_right');
  static readonly CHEVRON_DOWN: Resource = $r('sys.symbol.chevron_down');
  static readonly CHEVRON_UP: Resource = $r('sys.symbol.chevron_up');
  static readonly CLOSE_X: Resource = $r('sys.symbol.xmark');
  static readonly RESET_UNDO: Resource = $r('sys.symbol.arrow_counterclockwise');
  static readonly TRASH: Resource = $r('sys.symbol.trash');
  static readonly EDIT_PEN: Resource = $r('sys.symbol.square_and_pencil');
}
