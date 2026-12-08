import { MusicSongInfo } from '../model/MusicSongInfo';
import { MusicRecommendationResult } from '../model/MusicRecommendation';
import { MusicSongDao } from '../db/MusicSongDao';
import { MusicPlaylistDao } from '../db/MusicPlaylistDao';
import { MusicRecommendResultDao } from '../db/MusicRecommendResultDao';
import { MusicLogger } from '../common/MusicLogger';

export class MusicAiPlaylistService {
  static readonly AI_PLAYLIST_NAME: string = 'AI 歌单';

  /** 用生成的歌曲覆盖「AI 歌单」并返回歌单 id */
  static async saveAiPlaylist(songs: MusicSongInfo[]): Promise<number> {
    let playlistId = -1;
    const existing = await MusicPlaylistDao.getByName(MusicAiPlaylistService.AI_PLAYLIST_NAME);
    if (existing !== undefined) {
      playlistId = existing.id;
      await MusicPlaylistDao.clearSongs(playlistId);
    } else {
      playlistId = await MusicPlaylistDao.create(MusicAiPlaylistService.AI_PLAYLIST_NAME);
    }
    for (let i = 0; i < songs.length; i++) {
      await MusicPlaylistDao.addSong(playlistId, songs[i].id);
    }
    return playlistId;
  }

  /** 把最近一次 AI 推荐另存为普通歌单 */
  static async saveLastRecommendationAs(name: string): Promise<boolean> {
    try {
      const stored = await MusicRecommendResultDao.load();
      if (stored === undefined || stored.payload.length === 0) {
        return false;
      }
      const parsed = JSON.parse(stored.payload) as MusicRecommendationResult;
      if (parsed.items === undefined || parsed.items.length === 0) {
        return false;
      }
      const ids: number[] = parsed.items.map((item): number => item.songId);
      const songs = await MusicSongDao.getByIds(ids);
      if (songs.length === 0) {
        return false;
      }
      const playlistId = await MusicPlaylistDao.create(name);
      for (let i = 0; i < songs.length; i++) {
        await MusicPlaylistDao.addSong(playlistId, songs[i].id);
      }
      return true;
    } catch (error) {
      MusicLogger.warn('MusicAiPlaylistService', 'save recommendation failed');
      return false;
    }
  }
}
