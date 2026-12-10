import { relationalStore } from '@kit.ArkData';
import { MusicDatabase } from './MusicDatabase';
import { MusicArtistStat, MusicListenedSong } from '../model/MusicRecommendation';
import { MusicHistoryEntry } from '../model/MusicHistoryEntry';

export class MusicHistoryDao {
  static async insert(songId: number): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    const values: relationalStore.ValuesBucket = {
      'song_id': songId,
      'played_at': Date.now()
    };
    await store.insert('play_history', values);
  }

  static async insertAt(songId: number, playedAt: number): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    const values: relationalStore.ValuesBucket = {
      'song_id': songId,
      'played_at': playedAt
    };
    await store.insert('play_history', values);
  }

  static async topArtists(limit: number): Promise<MusicArtistStat[]> {
    const store = await MusicDatabase.ensureReady();
    const rs = await store.querySql(
      'SELECT s.artist AS artist, COUNT(h.id) AS play_count ' +
      'FROM play_history h INNER JOIN songs s ON h.song_id = s.id ' +
      'WHERE s.artist <> \'\' GROUP BY s.artist ORDER BY play_count DESC LIMIT ?', [limit]);
    const list: MusicArtistStat[] = [];
    while (rs.goToNextRow()) {
      const stat = new MusicArtistStat();
      stat.artist = rs.getString(rs.getColumnIndex('artist'));
      stat.playCount = rs.getLong(rs.getColumnIndex('play_count'));
      list.push(stat);
    }
    rs.close();
    return list;
  }

  /** 指定天数内播放次数最多的歌手：用于「常听」标签，避免历史累计让同一位歌手永远霸榜 */
  static async topArtistsSince(days: number, limit: number): Promise<MusicArtistStat[]> {
    const store = await MusicDatabase.ensureReady();
    const cutoff = Date.now() - days * 24 * 3600 * 1000;
    const rs = await store.querySql(
      'SELECT s.artist AS artist, COUNT(h.id) AS play_count ' +
      'FROM play_history h INNER JOIN songs s ON h.song_id = s.id ' +
      'WHERE s.artist <> \'\' AND h.played_at >= ? ' +
      'GROUP BY s.artist ORDER BY play_count DESC LIMIT ?', [cutoff, limit]);
    const list: MusicArtistStat[] = [];
    while (rs.goToNextRow()) {
      const stat = new MusicArtistStat();
      stat.artist = rs.getString(rs.getColumnIndex('artist'));
      stat.playCount = rs.getLong(rs.getColumnIndex('play_count'));
      list.push(stat);
    }
    rs.close();
    return list;
  }

  static async recentSongs(limit: number): Promise<MusicListenedSong[]> {
    const store = await MusicDatabase.ensureReady();
    const rs = await store.querySql(
      'SELECT s.id AS id, s.title AS title, s.artist AS artist ' +
      'FROM play_history h INNER JOIN songs s ON h.song_id = s.id ' +
      'GROUP BY s.id ORDER BY MAX(h.played_at) DESC LIMIT ?', [limit]);
    const list: MusicListenedSong[] = [];
    while (rs.goToNextRow()) {
      const item = new MusicListenedSong();
      item.id = rs.getLong(rs.getColumnIndex('id'));
      item.title = rs.getString(rs.getColumnIndex('title'));
      item.artist = rs.getString(rs.getColumnIndex('artist'));
      list.push(item);
    }
    rs.close();
    return list;
  }

  static async totalPlays(): Promise<number> {
    const store = await MusicDatabase.ensureReady();
    // 聚合列是按位置读取：按列名查 c 在部分版本取不到下标，会让已听次数一直显示 0
    const rs = await store.querySql('SELECT COUNT(*) FROM play_history');
    let value = 0;
    if (rs.goToFirstRow()) {
      value = rs.getLong(0);
    }
    rs.close();
    return value;
  }

  /** 最近一条播放时间（毫秒）；用于判断听歌历史相对上次标签生成是否变化 */
  static async latestPlayedAt(): Promise<number> {
    const store = await MusicDatabase.ensureReady();
    const rs = await store.querySql('SELECT MAX(played_at) FROM play_history');
    let value = 0;
    if (rs.goToFirstRow() && !rs.isColumnNull(0)) {
      value = rs.getLong(0);
    }
    rs.close();
    return value;
  }

  static async purgeOlderThan(days: number): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    const cutoff = Date.now() - days * 24 * 3600 * 1000;
    await store.executeSql('DELETE FROM play_history WHERE played_at < ?', [cutoff]);
  }

  static async recentEntries(limit: number): Promise<MusicHistoryEntry[]> {
    const store = await MusicDatabase.ensureReady();
    const rs = await store.querySql(
      'SELECT h.played_at AS played_at, s.id AS id, s.title AS title, s.artist AS artist, s.album AS album ' +
      'FROM play_history h INNER JOIN songs s ON h.song_id = s.id ORDER BY h.played_at DESC LIMIT ?', [limit]);
    const list: MusicHistoryEntry[] = [];
    while (rs.goToNextRow()) {
      const entry = new MusicHistoryEntry();
      entry.songId = rs.getLong(rs.getColumnIndex('id'));
      entry.title = rs.getString(rs.getColumnIndex('title'));
      entry.artist = rs.getString(rs.getColumnIndex('artist'));
      entry.album = rs.getString(rs.getColumnIndex('album'));
      entry.playedAt = rs.getLong(rs.getColumnIndex('played_at'));
      list.push(entry);
    }
    rs.close();
    return list;
  }
}
