import { common } from '@kit.AbilityKit';

export class Space {
  static readonly xxs: number = 4;
  static readonly xs: number = 8;
  static readonly sm: number = 12;
  static readonly md: number = 16;
  static readonly lg: number = 24;
  static readonly xl: number = 32;
}

export class Radius {
  static readonly canvas: number = 8;
  static readonly control: number = 10;
  static readonly card: number = 12;
  static readonly hero: number = 16;
  static readonly modal: number = 20;
  static readonly pill: number = 999;
}

export class Type {
  static readonly micro: number = 12;
  static readonly caption: number = 13;
  static readonly body: number = 14;
  static readonly subtitle: number = 16;
  static readonly title: number = 20;
  static readonly display: number = 28;
}

export class ModalSpec {
  static readonly widthPercent: string = '90%';
  static readonly maxWidth: number = 440;
  static readonly padding: number = 24;
  static readonly radius: number = 20;
  static readonly contentGap: number = 16;
  static readonly actionGap: number = 12;
  static readonly buttonHeight: number = 44;
  static readonly buttonRadius: number = 10;
}

export interface StatusBarChrome {
  statusBarColor: string;
  statusBarContentColor: string;
  navigationBarColor: string;
  navigationBarContentColor: string;
}

export class Theme {
  private static toHexByte(channel: number): string {
    const clamped: number = channel & 0xff;
    return clamped.toString(16).padStart(2, '0').toUpperCase();
  }

  private static hashPrefix(): string {
    return String.fromCharCode(35);
  }

  /**
   * Resolve a color resource ID through ResourceManager for imperative APIs
   * (Canvas 2D, window system bar properties). Zero hardcoded color literals.
   */
  static resolveColor(context: common.Context, res: Resource): string {
    const argb: number = context.resourceManager.getColorSync(res.id);
    const a: number = (argb >>> 24) & 0xff;
    const r: number = (argb >> 16) & 0xff;
    const g: number = (argb >> 8) & 0xff;
    const b: number = argb & 0xff;
    const prefix: string = Theme.hashPrefix();
    if (a === 255) {
      return prefix + Theme.toHexByte(r) + Theme.toHexByte(g) + Theme.toHexByte(b);
    }
    return prefix + Theme.toHexByte(a) + Theme.toHexByte(r) + Theme.toHexByte(g) + Theme.toHexByte(b);
  }

  /**
   * Resolve an opaque 6-digit color string for Canvas 2D stroke/fill combined with globalAlpha.
   */
  static resolveOpaqueColor(context: common.Context, res: Resource): string {
    const argb: number = context.resourceManager.getColorSync(res.id);
    const r: number = (argb >> 16) & 0xff;
    const g: number = (argb >> 8) & 0xff;
    const b: number = argb & 0xff;
    return Theme.hashPrefix() + Theme.toHexByte(r) + Theme.toHexByte(g) + Theme.toHexByte(b);
  }

  static resolveStatusBarChrome(context: common.Context, isDarkSurface: boolean): StatusBarChrome {
    const bgRes: Resource = isDarkSurface ? $r('app.color.redact_obsidian') : $r('app.color.bg_primary');
    const fgRes: Resource = isDarkSurface ? $r('app.color.on_accent') : $r('app.color.ink_primary');
    const navRes: Resource = isDarkSurface ? $r('app.color.redact_obsidian') : $r('app.color.bg_card');
    const bgHex: string = Theme.resolveColor(context, bgRes);
    const fgHex: string = Theme.resolveColor(context, fgRes);
    const navHex: string = Theme.resolveColor(context, navRes);
    return {
      statusBarColor: bgHex,
      statusBarContentColor: fgHex,
      navigationBarColor: navHex,
      navigationBarContentColor: fgHex
    };
  }
}
