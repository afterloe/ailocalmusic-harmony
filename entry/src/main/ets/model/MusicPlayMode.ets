export enum MusicPlayMode {
  SEQUENCE = 0,
  SHUFFLE = 1,
  SINGLE_LOOP = 2
}

export class MusicPlayModeUtil {
  static label(mode: MusicPlayMode): string {
    if (mode === MusicPlayMode.SHUFFLE) {
      return '随机播放';
    }
    if (mode === MusicPlayMode.SINGLE_LOOP) {
      return '单曲循环';
    }
    return '顺序播放';
  }

  static fromNumber(value: number): MusicPlayMode {
    if (value === 1) {
      return MusicPlayMode.SHUFFLE;
    }
    if (value === 2) {
      return MusicPlayMode.SINGLE_LOOP;
    }
    return MusicPlayMode.SEQUENCE;
  }

  static nextMode(mode: MusicPlayMode): MusicPlayMode {
    if (mode === MusicPlayMode.SEQUENCE) {
      return MusicPlayMode.SHUFFLE;
    }
    if (mode === MusicPlayMode.SHUFFLE) {
      return MusicPlayMode.SINGLE_LOOP;
    }
    return MusicPlayMode.SEQUENCE;
  }
}
