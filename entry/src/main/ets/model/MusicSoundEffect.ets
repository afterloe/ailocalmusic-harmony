export enum MusicSoundPreset {
  OFF = 0,
  SYSTEM = 1,
  KIRIN = 2,
  SPATIAL = 3
}

export class MusicSoundPresetInfo {
  id: number = 0;
  name: string = '';
  desc: string = '';
  bands: number[] = [0, 0, 0, 0, 0];

  constructor(id: number, name: string, desc: string, bands: number[]) {
    this.id = id;
    this.name = name;
    this.desc = desc;
    this.bands = bands;
  }
}

export class MusicSoundEffectUtil {
  static presets(): MusicSoundPresetInfo[] {
    return [
      new MusicSoundPresetInfo(MusicSoundPreset.OFF, '关闭', '不使用音效', [0, 0, 0, 0, 0]),
      new MusicSoundPresetInfo(MusicSoundPreset.KIRIN, '人声增强', '人声更清晰，低频更饱满', [0, 0, 0, 0, 0]),
      new MusicSoundPresetInfo(MusicSoundPreset.SPATIAL, '环绕声场', '拓宽声场，增强空间包围感', [0, 0, 0, 0, 0]),
      new MusicSoundPresetInfo(MusicSoundPreset.SYSTEM, '系统', '跟随系统音频处理', [0, 0, 0, 0, 0])
    ];
  }

  static nameOf(id: number): string {
    const presets = MusicSoundEffectUtil.presets();
    for (let i = 0; i < presets.length; i++) {
      if (presets[i].id === id) {
        return presets[i].name;
      }
    }
    return '关闭';
  }

  static descOf(id: number): string {
    const presets = MusicSoundEffectUtil.presets();
    for (let i = 0; i < presets.length; i++) {
      if (presets[i].id === id) {
        return presets[i].desc;
      }
    }
    return '';
  }

  static normalize(id: number): number {
    if (id === MusicSoundPreset.SYSTEM || id === MusicSoundPreset.KIRIN || id === MusicSoundPreset.SPATIAL) {
      return id;
    }
    return MusicSoundPreset.OFF;
  }
}
