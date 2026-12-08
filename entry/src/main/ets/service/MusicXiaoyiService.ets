import { common } from '@kit.AbilityKit';
import { AgentController } from '@kit.AgentFrameworkKit';
import { MusicHistoryDao } from '../db/MusicHistoryDao';
import { MusicSongDao } from '../db/MusicSongDao';
import { MusicArtistStat, MusicListenedSong } from '../model/MusicRecommendation';
import { MusicSongInfo } from '../model/MusicSongInfo';
import { MusicLogger } from '../common/MusicLogger';

export class MusicXiaoyiService {
  static async isSupported(context: common.UIAbilityContext, agentId: string): Promise<boolean> {
    if (agentId.length === 0) {
      return false;
    }
    const controller = new AgentController();
    return await controller.isAgentSupport(context, agentId);
  }

  static async buildQuery(): Promise<string> {
    const topArtists: MusicArtistStat[] = await MusicHistoryDao.topArtists(6);
    const recent: MusicListenedSong[] = await MusicHistoryDao.recentSongs(10);
    const favorites: MusicSongInfo[] = await MusicSongDao.getFavorites();
    const total = await MusicSongDao.count();

    let artistText = '';
    for (let i = 0; i < topArtists.length; i++) {
      artistText = artistText + topArtists[i].artist + '(' + topArtists[i].playCount + ') ';
    }
    let recentText = '';
    for (let i = 0; i < recent.length; i++) {
      recentText = recentText + recent[i].title + '-' + recent[i].artist + '；';
    }
    let favoriteText = '';
    const favoriteLimit = favorites.length < 8 ? favorites.length : 8;
    for (let i = 0; i < favoriteLimit; i++) {
      favoriteText = favoriteText + favorites[i].title + '；';
    }

    let query = '请根据我的听歌偏好，为我推荐一些我本地歌单里的歌曲。';
    query = query + '本地歌曲共 ' + total + ' 首。';
    if (artistText.length > 0) {
      query = query + '我常听的艺术家：' + artistText + '。';
    }
    if (recentText.length > 0) {
      query = query + '最近播放：' + recentText;
    }
    if (favoriteText.length > 0) {
      query = query + '我收藏的歌曲：' + favoriteText;
    }
    query = query + '请推荐 10 到 15 首，并说明推荐理由。';
    MusicLogger.info('MusicXiaoyiService', 'query built, length=' + query.length);
    return query;
  }
}
