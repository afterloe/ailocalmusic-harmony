import { relationalStore } from '@kit.ArkData';
import { MusicPlaylist } from '../model/MusicPlaylist';
import { MusicSongInfo } from '../model/MusicSongInfo';
import { MusicDatabase } from './MusicDatabase';
import { MusicLogger } from '../common/MusicLogger';

export class MusicPlaylistDao {
  static async create(name: string): Promise<number> {
    const store = await MusicDatabase.ensureReady();
    const values: relationalStore.ValuesBucket = {
      'name': name,
      'cover_uri': '',
      'created_at': Date.now()
    };
    const id = await store.insert('playlists', values);
    MusicLogger.info('MusicPlaylistDao', 'created playlist id=' + id);
    return id;
  }

  static async queryAll(): Promise<MusicPlaylist[]> {
    const store = await MusicDatabase.ensureReady();
    // 不用关联子查询与列名查下标：按 SELECT 顺序读取，避免个别版本取不到列导致整个列表查询失败
    // 排序规则：优先用户拖拽的 sort_order，未排过序（同为 0）时保持新建在前
    const rs = await store.querySql(
      'SELECT id, name, cover_uri, created_at FROM playlists ORDER BY sort_order ASC, created_at DESC');
    const list: MusicPlaylist[] = [];
    while (rs.goToNextRow()) {
      const item = new MusicPlaylist();
      item.id = rs.getLong(0);
      item.name = rs.getString(1);
      item.coverUri = rs.isColumnNull(2) ? '' : rs.getString(2);
      item.createdAt = rs.getLong(3);
      list.push(item);
    }
    rs.close();
    const counts = await MusicPlaylistDao.countSongsByPlaylist();
    for (let i = 0; i < list.length; i++) {
      const count = counts.get(list[i].id);
      list[i].songCount = count === undefined ? 0 : count;
    }
    return list;
  }

  /** 每个歌单的歌曲数：单独聚合，供列表/详情复用 */
  private static async countSongsByPlaylist(): Promise<Map<number, number>> {
    const store = await MusicDatabase.ensureReady();
    const rs = await store.querySql('SELECT playlist_id, COUNT(*) FROM playlist_songs GROUP BY playlist_id');
    const counts: Map<number, number> = new Map<number, number>();
    while (rs.goToNextRow()) {
      counts.set(rs.getLong(0), rs.getLong(1));
    }
    rs.close();
    return counts;
  }

  /** 按传入顺序写入歌单排序（拖拽排序后调用），索引即 sort_order */
  static async saveOrder(playlists: MusicPlaylist[]): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    store.beginTransaction();
    try {
      for (let i = 0; i < playlists.length; i++) {
        await store.executeSql('UPDATE playlists SET sort_order = ? WHERE id = ?', [i, playlists[i].id]);
      }
      store.commit();
    } catch (error) {
      store.rollBack();
      // ArkTS 限制：只能 throw Error 类型（arkts-limited-throw），不能直接抛 catch 到的任意值
      const message = error instanceof Error ? error.message : JSON.stringify(error);
      throw new Error(message);
    }
  }

  static async getById(id: number): Promise<MusicPlaylist | undefined> {
    const store = await MusicDatabase.ensureReady();
    const rs = await store.querySql(
      'SELECT id, name, cover_uri, created_at FROM playlists WHERE id = ? LIMIT 1', [id]);
    let result: MusicPlaylist | undefined = undefined;
    if (rs.goToNextRow()) {
      const item = new MusicPlaylist();
      item.id = rs.getLong(0);
      item.name = rs.getString(1);
      item.coverUri = rs.isColumnNull(2) ? '' : rs.getString(2);
      item.createdAt = rs.getLong(3);
      result = item;
    }
    rs.close();
    if (result !== undefined) {
      const countRs = await store.querySql('SELECT COUNT(*) FROM playlist_songs WHERE playlist_id = ?', [id]);
      if (countRs.goToFirstRow()) {
        result.songCount = countRs.getLong(0);
      }
      countRs.close();
    }
    return result;
  }

  static async rename(id: number, name: string): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    await store.executeSql('UPDATE playlists SET name = ? WHERE id = ?', [name, id]);
  }

  static async getByName(name: string): Promise<MusicPlaylist | undefined> {
    const store = await MusicDatabase.ensureReady();
    const rs = await store.querySql('SELECT * FROM playlists WHERE name = ? LIMIT 1', [name]);
    let result: MusicPlaylist | undefined = undefined;
    if (rs.goToFirstRow()) {
      result = new MusicPlaylist();
      result.id = rs.getLong(rs.getColumnIndex('id'));
      result.name = rs.getString(rs.getColumnIndex('name'));
      result.coverUri = rs.getString(rs.getColumnIndex('cover_uri'));
      result.createdAt = rs.getLong(rs.getColumnIndex('created_at'));
    }
    rs.close();
    return result;
  }

  static async clearSongs(playlistId: number): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    await store.executeSql('DELETE FROM playlist_songs WHERE playlist_id = ?', [playlistId]);
  }

  static async deleteByName(name: string): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    await store.executeSql('DELETE FROM playlist_songs WHERE playlist_id IN (SELECT id FROM playlists WHERE name = ?)', [name]);
    await store.executeSql('DELETE FROM playlists WHERE name = ?', [name]);
  }

  static async deleteById(id: number): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    await store.executeSql('DELETE FROM playlist_songs WHERE playlist_id = ?', [id]);
    await store.executeSql('DELETE FROM playlists WHERE id = ?', [id]);
  }

  static async addSong(playlistId: number, songId: number): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    const existing = await store.querySql(
      'SELECT COUNT(*) FROM playlist_songs WHERE playlist_id = ? AND song_id = ?',
      [playlistId, songId]);
    let count = 0;
    if (existing.goToFirstRow()) {
      count = existing.getLong(0);
    }
    existing.close();
    if (count > 0) {
      return;
    }
    const maxRs = await store.querySql(
      'SELECT COALESCE(MAX(sort_order), 0) FROM playlist_songs WHERE playlist_id = ?', [playlistId]);
    let maxOrder = 0;
    if (maxRs.goToFirstRow()) {
      maxOrder = maxRs.getLong(0);
    }
    maxRs.close();
    const values: relationalStore.ValuesBucket = {
      'playlist_id': playlistId,
      'song_id': songId,
      'sort_order': maxOrder + 1
    };
    await store.insert('playlist_songs', values);
  }

  static async removeSong(playlistId: number, songId: number): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    await store.executeSql('DELETE FROM playlist_songs WHERE playlist_id = ? AND song_id = ?',
      [playlistId, songId]);
  }

  /** 批量添加歌曲到歌单，返回实际新增数量（已在歌单中的自动跳过） */
  static async addSongs(playlistId: number, songIds: number[]): Promise<number> {
    if (songIds.length === 0) {
      return 0;
    }
    const store = await MusicDatabase.ensureReady();
    const orderRs = await store.querySql(
      'SELECT COALESCE(MAX(sort_order), 0) FROM playlist_songs WHERE playlist_id = ?', [playlistId]);
    let maxOrder = 0;
    if (orderRs.goToFirstRow()) {
      maxOrder = orderRs.getLong(0);
    }
    orderRs.close();
    const existsRs = await store.querySql('SELECT song_id FROM playlist_songs WHERE playlist_id = ?', [playlistId]);
    const existing: Set<number> = new Set<number>();
    while (existsRs.goToNextRow()) {
      existing.add(existsRs.getLong(existsRs.getColumnIndex('song_id')));
    }
    existsRs.close();
    let added = 0;
    for (let i = 0; i < songIds.length; i++) {
      const songId = songIds[i];
      if (existing.has(songId)) {
        continue;
      }
      const values: relationalStore.ValuesBucket = {
        'playlist_id': playlistId,
        'song_id': songId,
        'sort_order': maxOrder + 1
      };
      await store.insert('playlist_songs', values);
      existing.add(songId);
      maxOrder = maxOrder + 1;
      added = added + 1;
    }
    return added;
  }

  /** 批量从歌单移除歌曲（不删除曲库歌曲） */
  static async removeSongs(playlistId: number, songIds: number[]): Promise<void> {
    if (songIds.length === 0) {
      return;
    }
    const store = await MusicDatabase.ensureReady();
    for (let i = 0; i < songIds.length; i++) {
      await store.executeSql('DELETE FROM playlist_songs WHERE playlist_id = ? AND song_id = ?',
        [playlistId, songIds[i]]);
    }
  }

  static async getSongs(playlistId: number): Promise<MusicSongInfo[]> {
    const store = await MusicDatabase.ensureReady();
    const rs = await store.querySql(
      'SELECT s.* FROM songs s INNER JOIN playlist_songs ps ON s.id = ps.song_id ' +
      'WHERE ps.playlist_id = ? ORDER BY ps.sort_order ASC', [playlistId]);
    const list: MusicSongInfo[] = [];
    while (rs.goToNextRow()) {
      const song = new MusicSongInfo();
      song.id = rs.getLong(rs.getColumnIndex('id'));
      song.uri = rs.getString(rs.getColumnIndex('uri'));
      song.title = rs.getString(rs.getColumnIndex('title'));
      song.artist = rs.getString(rs.getColumnIndex('artist'));
      song.album = rs.getString(rs.getColumnIndex('album'));
      song.duration = rs.getLong(rs.getColumnIndex('duration'));
      song.fileName = rs.getString(rs.getColumnIndex('file_name'));
      song.fileSize = rs.getLong(rs.getColumnIndex('file_size'));
      song.mimeType = rs.getString(rs.getColumnIndex('mime_type'));
      song.addedAt = rs.getLong(rs.getColumnIndex('added_at'));
      song.playCount = rs.getLong(rs.getColumnIndex('play_count'));
      song.lastPlayedAt = rs.getLong(rs.getColumnIndex('last_played_at'));
      song.favorite = rs.getLong(rs.getColumnIndex('favorite')) === 1;
      list.push(song);
    }
    rs.close();
    return list;
  }

  static async moveSong(playlistId: number, songId: number, moveUp: boolean): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    const rs = await store.querySql(
      'SELECT song_id, sort_order FROM playlist_songs WHERE playlist_id = ? ORDER BY sort_order ASC',
      [playlistId]);
    const ids: number[] = [];
    const orders: number[] = [];
    while (rs.goToNextRow()) {
      ids.push(rs.getLong(rs.getColumnIndex('song_id')));
      orders.push(rs.getLong(rs.getColumnIndex('sort_order')));
    }
    rs.close();
    const currentIndex = ids.indexOf(songId);
    if (currentIndex < 0) {
      return;
    }
    const targetIndex = moveUp ? currentIndex - 1 : currentIndex + 1;
    if (targetIndex < 0 || targetIndex >= ids.length) {
      return;
    }
    const currentOrder = orders[currentIndex];
    const targetOrder = orders[targetIndex];
    await store.executeSql('UPDATE playlist_songs SET sort_order = ? WHERE playlist_id = ? AND song_id = ?',
      [targetOrder, playlistId, songId]);
    await store.executeSql('UPDATE playlist_songs SET sort_order = ? WHERE playlist_id = ? AND song_id = ?',
      [currentOrder, playlistId, ids[targetIndex]]);
  }
}
