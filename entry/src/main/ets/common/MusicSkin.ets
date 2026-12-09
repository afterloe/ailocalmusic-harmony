import { MusicSettingsStore } from '../service/MusicSettingsStore';

export class MusicSkinPalette {
  name: string = '';
  note: string = '';
  accent: string = '';
  bright: string = '';
  tint: string = '';
  tintDark: string = '';
  onDeep: string = '';
  page1: string = '';
  page2: string = '';
  pageDark1: string = '';
  pageDark2: string = '';
  heroTop: string = '';
  heroMid: string = '';
  vinyl1: string = '';
  vinyl2: string = '';
  vinyl3: string = '';
  playA: string = '';
  playB: string = '';

  constructor(name: string, note: string, accent: string, bright: string, tint: string, tintDark: string,
    onDeep: string, page1: string, page2: string, pageDark1: string, pageDark2: string,
    heroTop: string, heroMid: string, vinyl1: string, vinyl2: string, vinyl3: string,
    playA: string, playB: string) {
    this.name = name;
    this.note = note;
    this.accent = accent;
    this.bright = bright;
    this.tint = tint;
    this.tintDark = tintDark;
    this.onDeep = onDeep;
    this.page1 = page1;
    this.page2 = page2;
    this.pageDark1 = pageDark1;
    this.pageDark2 = pageDark2;
    this.heroTop = heroTop;
    this.heroMid = heroMid;
    this.vinyl1 = vinyl1;
    this.vinyl2 = vinyl2;
    this.vinyl3 = vinyl3;
    this.playA = playA;
    this.playB = playB;
  }
}

export class MusicSkin {
  static readonly KEY: string = 'app_skin';
  private static cache: MusicSkinPalette[] | undefined = undefined;

  static list(): MusicSkinPalette[] {
    if (MusicSkin.cache === undefined) {
      MusicSkin.cache = [
        new MusicSkinPalette('纯白', '默认', '#5A6270', '#8D95A3', '#F1F2F4', '#22252A',
          '#FFFFFF', '#FFFFFF', '#FAFAFC', '#0E0F11', '#141619',
          '#22252B', '#5A6270', '#0B0C0E', '#2A2D33', '#050607', '#3A3F47', '#22252A'),
        new MusicSkinPalette('青碧', '5元', '#0E8C7D', '#4FC3B0', '#E7F5F1', '#1B2E2A',
          '#DFF6F0', '#EAF6F2', '#F3F8F6', '#0C1614', '#111E1B',
          '#073530', '#0C7A6E', '#041F1C', '#0D4A43', '#031715', '#1FA694', '#096A5F'),
        new MusicSkinPalette('墨蓝', '10元', '#2C4A72', '#5C82B4', '#E8EEF6', '#1D2735',
          '#E3ECF8', '#EAF0F7', '#F3F6FA', '#0C121B', '#111A26',
          '#0B1A2E', '#24466F', '#0A1526', '#16304F', '#070F1C', '#3F6FA8', '#1C3A5E'),
        new MusicSkinPalette('赭棕', '20元', '#8A5A2B', '#B9895A', '#F5EDE3', '#2E241B',
          '#F8EEDC', '#F7F1E8', '#FAF6F0', '#17120C', '#221B12',
          '#3A2412', '#6E4A26', '#1F140A', '#3E2A17', '#140D06', '#A9743F', '#6B4522'),
        new MusicSkinPalette('绯红', '100元', '#B03A46', '#D7747D', '#F8EAEC', '#332226',
          '#FBE9EB', '#F9EEEF', '#FBF4F4', '#1B0E10', '#241417',
          '#3A1119', '#8A2C38', '#200A0E', '#451620', '#160709', '#C4525E', '#7C2733')
      ];
    }
    return MusicSkin.cache;
  }

  static palette(index: number): MusicSkinPalette {
    const all = MusicSkin.list();
    if (index >= 0 && index < all.length) {
      return all[index];
    }
    return all[0];
  }

  static alphaAccent(index: number, alphaHex: string): string {
    return '#' + alphaHex + MusicSkin.palette(index).accent.substring(1);
  }

  static alphaBright(index: number, alphaHex: string): string {
    return '#' + alphaHex + MusicSkin.palette(index).bright.substring(1);
  }

  static page(index: number, dark: boolean, slot: number): string {
    const palette = MusicSkin.palette(index);
    if (dark) {
      return slot === 0 ? palette.pageDark1 : palette.pageDark2;
    }
    return slot === 0 ? palette.page1 : palette.page2;
  }

  static async setSkin(index: number): Promise<void> {
    AppStorage.setOrCreate(MusicSkin.KEY, index);
    try {
      await MusicSettingsStore.setNumber(MusicSkin.KEY, index);
    } catch (error) {
      // ignore persist failure
    }
  }
}
