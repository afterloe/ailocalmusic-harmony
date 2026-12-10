import { MusicSongInfo } from './MusicSongInfo';

export class MusicRecommendationItem {
  songId: number = -1;
  title: string = '';
  artist: string = '';
  album: string = '';
  reason: string = '';
}

export class MusicRecommendOptions {
  count: number = 30;
  theme: string = '';
  excludePlaylistIds: number[] = [];
}

export class MusicRecommendationResult {
  summary: string = '';
  fromLocal: boolean = false;
  provider: string = '';
  model: string = '';
  /** AI 推荐时顺带总结的听歌口味标签，随结果一并持久化 */
  tags: string[] = [];
  promptTokens: number = 0;
  completionTokens: number = 0;
  totalTokens: number = 0;
  reasoning: string = '';
  items: MusicRecommendationItem[] = [];
}

export class MusicArtistStat {
  artist: string = '';
  playCount: number = 0;
}

export class MusicListenedSong {
  id: number = -1;
  title: string = '';
  artist: string = '';
}

export class MusicRecommendedSong {
  song: MusicSongInfo = new MusicSongInfo();
  reason: string = '';
}
