import { BreakpointType } from './Constants';

export class Layout {
  static readonly BP_MD: number = 600;
  static readonly BP_LG: number = 840;
  static readonly BP_XL: number = 1440;
  static readonly BP_HYSTERESIS: number = 16;

  static breakpointFor(widthVp: number): BreakpointType {
    if (widthVp >= Layout.BP_XL) {
      return 'xl';
    }
    if (widthVp >= Layout.BP_LG) {
      return 'lg';
    }
    if (widthVp >= Layout.BP_MD) {
      return 'md';
    }
    return 'sm';
  }

  static resolveBreakpoint(widthVp: number, current: BreakpointType): BreakpointType {
    const next = Layout.breakpointFor(widthVp);
    if (next === current) {
      return current;
    }
    const order: BreakpointType[] = ['sm', 'md', 'lg', 'xl'];
    if (Math.abs(order.indexOf(next) - order.indexOf(current)) > 1) {
      return next;
    }
    const boundary = order.indexOf(next) > order.indexOf(current)
      ? Layout.boundaryOf(next) : Layout.boundaryOf(current);
    return Math.abs(widthVp - boundary) < Layout.BP_HYSTERESIS ? current : next;
  }

  private static boundaryOf(bp: BreakpointType): number {
    if (bp === 'xl') {
      return Layout.BP_XL;
    }
    if (bp === 'lg') {
      return Layout.BP_LG;
    }
    if (bp === 'md') {
      return Layout.BP_MD;
    }
    return 0;
  }

  static isStudioThreeColumn(bp: BreakpointType): boolean {
    return bp === 'lg' || bp === 'xl';
  }
}
