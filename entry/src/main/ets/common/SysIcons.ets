/**
 * 棱镜密扫 (Prism Redact) 统一图标表：
 * - 所有 $r('sys.symbol.*') 均已核对 HarmonyOS API 26 SDK sysResource.js 存在
 * - 严禁使用 chevron_* SymbolGlyph，统一改用填充多边形 SVG ($r('app.media.ic_*'))
 */
export class SysIcons {
  // 品牌与填充多边形 SVG 导航图标
  static readonly BRAND_PRISM: Resource = $r('app.media.ic_brand_prism');
  static readonly CHEVRON_RIGHT: Resource = $r('app.media.ic_chevron_right');
  static readonly CHEVRON_LEFT: Resource = $r('app.media.ic_chevron_left');
  static readonly BACK: Resource = $r('app.media.ic_back');
  static readonly CLOSE: Resource = $r('app.media.ic_close');

  // 根导航 Tabs 与顶栏
  static readonly TAB_WORKBENCH: Resource = $r('sys.symbol.checkmark_shield_fill');
  static readonly TAB_INVOICE: Resource = $r('sys.symbol.doc_text_fill');
  static readonly SETTINGS: Resource = $r('sys.symbol.gearshape');
  static readonly SETTINGS_FILL: Resource = $r('sys.symbol.gearshape_fill');

  // 安全与脱敏核心图标
  static readonly PRIVACY_SHIELD: Resource = $r('sys.symbol.checkmark_shield');
  static readonly PRIVACY_SHIELD_FILL: Resource = $r('sys.symbol.checkmark_shield_fill');
  static readonly LOCK_CLOSED: Resource = $r('sys.symbol.lock_fill');
  static readonly LOCK_OPEN: Resource = $r('sys.symbol.lock_open');
  static readonly TOUCH_ID: Resource = $r('sys.symbol.touchid');
  static readonly KEY: Resource = $r('sys.symbol.key_fill');
  static readonly EYE_ON: Resource = $r('sys.symbol.eye');
  static readonly EYE_OFF: Resource = $r('sys.symbol.eye_slash');

  // 文档、扫描与相册
  static readonly CAMERA: Resource = $r('sys.symbol.camera');
  static readonly CAMERA_FILL: Resource = $r('sys.symbol.camera_fill');
  static readonly PICTURE: Resource = $r('sys.symbol.picture');
  static readonly PICTURE_FILL: Resource = $r('sys.symbol.picture_fill');
  static readonly VIEWFINDER: Resource = $r('sys.symbol.line_viewfinder');
  static readonly DOC: Resource = $r('sys.symbol.doc');
  static readonly DOC_TEXT: Resource = $r('sys.symbol.doc_text');
  static readonly LEGAL_DOC: Resource = $r('sys.symbol.doc_plaintext');
  static readonly FOLDER: Resource = $r('sys.symbol.folder');
  static readonly ARCHIVE: Resource = $r('sys.symbol.archivebox');
  static readonly STACK_3D: Resource = $r('sys.symbol.square_stack_3d');
  static readonly GRID_2X2: Resource = $r('sys.symbol.square_grid_2x2');

  // 脱敏编辑器与水印工具
  static readonly WAND: Resource = $r('sys.symbol.wand_and_stars');
  static readonly HAND_DRAW: Resource = $r('sys.symbol.hand_draw');
  static readonly PAINT_BRUSH: Resource = $r('sys.symbol.paintbrush');
  static readonly TEXTFORMAT: Resource = $r('sys.symbol.textformat');
  static readonly SLIDERS: Resource = $r('sys.symbol.slider_horizontal_2');
  static readonly CROP_ROTATE: Resource = $r('sys.symbol.crop_rotate');
  static readonly FACE: Resource = $r('sys.symbol.face');
  static readonly UNDO: Resource = $r('sys.symbol.arrow_counterclockwise');
  static readonly REDO: Resource = $r('sys.symbol.arrow_clockwise');

  // 通用操作与状态
  static readonly PLUS: Resource = $r('sys.symbol.plus');
  static readonly PLUS_CIRCLE: Resource = $r('sys.symbol.plus_circle');
  static readonly TRASH: Resource = $r('sys.symbol.trash');
  static readonly CLOSE_X: Resource = $r('sys.symbol.xmark');
  static readonly CLOSE_CIRCLE: Resource = $r('sys.symbol.xmark_circle');
  static readonly CHECKMARK: Resource = $r('sys.symbol.checkmark');
  static readonly CHECK_CIRCLE: Resource = $r('sys.symbol.checkmark_circle_fill');
  static readonly CHECK_CIRCLE_OUTLINE: Resource = $r('sys.symbol.checkmark_circle');
  static readonly WARNING: Resource = $r('sys.symbol.exclamationmark_triangle');
  static readonly INFO: Resource = $r('sys.symbol.info_circle');
  static readonly HELP: Resource = $r('sys.symbol.questionmark_circle');
  static readonly EDIT_PEN: Resource = $r('sys.symbol.square_and_pencil');
  static readonly COPY: Resource = $r('sys.symbol.rectangle_on_rectangle');
  static readonly SHARE: Resource = $r('sys.symbol.share');
  static readonly DOWNLOAD: Resource = $r('sys.symbol.download');
  static readonly UPLOAD: Resource = $r('sys.symbol.upload');
  static readonly SEARCH: Resource = $r('sys.symbol.magnifyingglass');
  static readonly LIST_BULLET: Resource = $r('sys.symbol.list_bullet');
  static readonly LIST_SQUARE: Resource = $r('sys.symbol.list_square');
  static readonly ARROW_UP: Resource = $r('sys.symbol.arrow_up');
  static readonly ARROW_DOWN: Resource = $r('sys.symbol.arrow_down');
  static readonly ARROW_LEFT: Resource = $r('sys.symbol.arrow_left');
  static readonly ARROW_RIGHT: Resource = $r('sys.symbol.arrow_right');

  // Pro、时间与联系
  static readonly PRO_CROWN: Resource = $r('sys.symbol.crown_fill');
  static readonly CROWN: Resource = $r('sys.symbol.crown');
  static readonly STAR_FILL: Resource = $r('sys.symbol.star_fill');
  static readonly BOLT: Resource = $r('sys.symbol.bolt');
  static readonly CALENDAR: Resource = $r('sys.symbol.calendar');
  static readonly CLOCK: Resource = $r('sys.symbol.clock');
  static readonly MAIL: Resource = $r('sys.symbol.envelope');
  static readonly LINK: Resource = $r('sys.symbol.link');
  static readonly MORE: Resource = $r('sys.symbol.more');
}
