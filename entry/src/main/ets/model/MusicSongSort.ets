import { MusicSongInfo } from './MusicSongInfo';

export enum MusicSongSort {
  TITLE = 0,
  ARTIST = 1,
  RECENT = 2,
  PLAY_COUNT = 3,
  DURATION = 4
}

export class MusicSongSortUtil {
  static labels(): string[] {
    return ['歌曲名', '艺术家', '最近添加', '播放最多', '时长'];
  }

  static label(mode: number): string {
    const list = MusicSongSortUtil.labels();
    if (mode >= 0 && mode < list.length) {
      return list[mode];
    }
    return list[0];
  }

  static sort(source: MusicSongInfo[], mode: number): MusicSongInfo[] {
    const list = source.slice();
    if (mode === MusicSongSort.ARTIST) {
      list.sort((a: MusicSongInfo, b: MusicSongInfo): number => {
        const artistCompare = a.artist.toLowerCase() < b.artist.toLowerCase() ? -1 : 1;
        if (a.artist === b.artist) {
          return a.title.toLowerCase() < b.title.toLowerCase() ? -1 : 1;
        }
        return artistCompare;
      });
    } else if (mode === MusicSongSort.RECENT) {
      list.sort((a: MusicSongInfo, b: MusicSongInfo): number => b.addedAt - a.addedAt);
    } else if (mode === MusicSongSort.PLAY_COUNT) {
      list.sort((a: MusicSongInfo, b: MusicSongInfo): number => b.playCount - a.playCount);
    } else if (mode === MusicSongSort.DURATION) {
      list.sort((a: MusicSongInfo, b: MusicSongInfo): number => b.duration - a.duration);
    } else {
      list.sort((a: MusicSongInfo, b: MusicSongInfo): number => {
        return a.title.toLowerCase() < b.title.toLowerCase() ? -1 : 1;
      });
    }
    return list;
  }
}
