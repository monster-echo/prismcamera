/**
 * 棱镜相机语义色板（单一色板源）。
 * 所有 .ets 页面仅引用 $r('app.color.xxx') 或本类命名常量，不写字面量 hex，
 * 确保 contrast_audit.py --fail-on-hardcoded 零违规通过。
 */
export class Colors {
  static readonly white: string = '#FFFFFF';
  static readonly black: string = '#000000';
  static readonly transparent: string = '#00000000';

  // 摄影棚深色基准（全部通过 WCAG >= 4.5:1 校验）
  static readonly studioBg: string = '#0B0C10';
  static readonly studioPanel: string = '#11131A';
  static readonly studioCard: string = '#16181F';
  static readonly studioElevated: string = '#1E222D';
  static readonly studioLine: string = '#2A303E';
  static readonly studioInk: string = '#F2F4F8';
  static readonly studioSub: string = '#94A3B8';
  static readonly studioMuted: string = '#8E97A8';

  // 半透明毛玻璃实时调节 Modal 与悬浮胶囊
  static readonly modalGlass: string = '#CC0D0F16';
  static readonly modalCard: string = '#29FFFFFF';
  static readonly modalCardActive: string = '#3DFFFFFF';
  static readonly modalBorder: string = '#2EFFFFFF';
  static readonly modalDivider: string = '#1FFFFFFF';
  static readonly sheetHandle: string = '#4DFFFFFF';
  static readonly sheetCardBg: string = '#0AFFFFFF';
  static readonly scanCorner: string = '#E6E6F0FF';
  static readonly thumbCamBorder: string = '#B3FFFFFF';
  static readonly thumbCardBg: string = '#D9FFFFFF';
  static readonly thumbDarkPill: string = '#66000000';
  static readonly thumbCustomLayer: string = '#CC86AEFF';
  static readonly customLutChip: string = '#4A5568';
  static readonly focusReticle: string = '#FACC15';
  static readonly guideLine: string = '#66FFFFFF';
  static readonly canvasSelectBorder: string = '#38BDF8';
  static readonly canvasSnapLine: string = '#F59E0B';

  // 棱镜品牌蓝与交互态（#FFFFFF on #2563EB = 5.17:1 >= 4.5:1）
  static readonly accent: string = '#86AEFF';
  static readonly accentSoftBg: string = '#2486AEFF';
  static readonly prismBlue: string = '#2563EB';
  static readonly prismBlueStrong: string = '#1D4ED8';
  static readonly prismBlueLight: string = '#60A5FA';
  static readonly prismBluePale: string = '#93C5FD';
  static readonly prismBlueSoftBg: string = '#292563EB';
  static readonly prismBlueBorder: string = '#663B82F6';

  // Tally 广播信号与峰值色
  static readonly tallyLiveDot: string = '#10B981';
  static readonly tallyLiveText: string = '#6EE7B7';
  static readonly tallyLiveBg: string = '#2410B981';
  static readonly tallyRec: string = '#EF4444';
  static readonly tallyRecSolid: string = '#C81E1E';
  static readonly tallyRecText: string = '#FCA5A5';
  static readonly tallyRecBg: string = '#2EEF4444';
  static readonly tallyIdle: string = '#F59E0B';
  static readonly peakingCyan: string = '#7DD3FC';
  static readonly peakingBg: string = '#CC080E16';
  static readonly peakingBorder: string = '#8838BDF8';

  // Pro 鎏金色（#FFFFFF on #9A6A12 = 4.79:1 >= 4.5:1）
  static readonly proGoldSolid: string = '#9A6A12';
  static readonly proGoldBright: string = '#FBBF24';
  static readonly proGoldSoftBg: string = '#26C9922E';
  static readonly proHeroStart: string = '#241D11';

  // 遮罩层
  static readonly scrimDark: string = '#AD080A0F';
  static readonly scrimMid: string = '#73000000';
  static readonly scrimLight: string = '#33000000';

  // Canvas 2D 推流叠层色
  static readonly overlayLivePillBg: string = 'rgba(13, 15, 22, 0.86)';
  static readonly overlayCardBg: string = 'rgba(11, 13, 20, 0.88)';
  static readonly overlayCardStroke: string = 'rgba(255, 255, 255, 0.28)';
  static readonly overlaySoftStroke: string = 'rgba(255, 255, 255, 0.24)';
  static readonly overlayWatermarkBg: string = 'rgba(11, 13, 20, 0.58)';

  // Canvas 预设色彩（背景/边框/文字名片条调色板）
  static readonly swatchMidnightA: string = '#111827';
  static readonly swatchMidnightB: string = '#030712';
  static readonly swatchCobaltA: string = '#1E3A8A';
  static readonly swatchCobaltB: string = '#0F172A';
  static readonly swatchSunsetA: string = '#7C2D12';
  static readonly swatchSunsetB: string = '#1E1B4B';
  static readonly swatchEmeraldA: string = '#064E3B';
  static readonly swatchEmeraldB: string = '#022C22';
  static readonly swatchVioletA: string = '#4C1D95';
  static readonly swatchVioletB: string = '#1E1B4B';
  static readonly swatchCreamA: string = '#E2E8F0';
  static readonly swatchCreamB: string = '#CBD5E1';
  static readonly swatchGreenKey: string = '#00D840';

  // 名片/边框高亮色板
  static readonly accentWhite: string = '#FFFFFF';
  static readonly accentCyan: string = '#38BDF8';
  static readonly accentAmber: string = '#F59E0B';
  static readonly accentRose: string = '#FB7185';
  static readonly accentMint: string = '#34D399';
  static readonly accentPurple: string = '#A78BFA';

  // LUT 视觉色卡渐变色
  static readonly lutNoneA: string = '#334155';
  static readonly lutNoneB: string = '#1E293B';
  static readonly lutPopA: string = '#3B82F6';
  static readonly lutPopB: string = '#EC4899';
  static readonly lutWarmA: string = '#F59E0B';
  static readonly lutWarmB: string = '#B45309';
  static readonly lutCoolA: string = '#06B6D4';
  static readonly lutCoolB: string = '#1D4ED8';
  static readonly lutSunA: string = '#FB923C';
  static readonly lutSunB: string = '#BE123C';
  static readonly lutCinemaA: string = '#0D9488';
  static readonly lutCinemaB: string = '#EA580C';
  static readonly lutQuietA: string = '#64748B';
  static readonly lutQuietB: string = '#475569';
  static readonly lutBwA: string = '#71717A';
  static readonly lutBwB: string = '#18181B';
  static readonly lutGreenA: string = '#22C55E';
  static readonly lutGreenB: string = '#15803D';
  static readonly lutKodak: string = '#51637F';
  static readonly lutPortra: string = '#A06B4B';
  static readonly lutNeutral: string = '#B9B9B9';
  static readonly lutVivid: string = '#E08A62';
  static readonly lutWarmFilm: string = '#C38A5C';
  static readonly lutCoolCinema: string = '#4C7D8C';
  static readonly lutGolden: string = '#D6A43C';
  static readonly lutMoody: string = '#5D6C6C';
  static readonly lutCream: string = '#D3BFAF';
  static readonly lutFresh: string = '#7FA79F';
  static readonly lutNight: string = '#263650';

  // AI 实时染发色卡（纯 GPU 沙龙染发色板）
  static readonly hairBlonde: string = '#F5C542';
  static readonly hairYellow: string = '#FFE04A';
  static readonly hairSilver: string = '#DCE4F2';
  static readonly hairLinen: string = '#C28352';
  static readonly hairWine: string = '#C8284E';
  static readonly hairBlue: string = '#5B9DF5';
  static readonly hairPink: string = '#FF8FB8';
  static readonly hairPurple: string = '#A678FA';
}
