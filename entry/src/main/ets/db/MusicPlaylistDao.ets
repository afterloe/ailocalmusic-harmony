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
    const rs = await store.querySql(
      'SELECT p.id AS id, p.name AS name, p.cover_uri AS cover_uri, p.created_at AS created_at, ' +
      '(SELECT COUNT(*) FROM playlist_songs ps WHERE ps.playlist_id = p.id) AS song_count ' +
      'FROM playlists p ORDER BY p.created_at DESC'
    );
    const list: MusicPlaylist[] = [];
    while (rs.goToNextRow()) {
      const item = new MusicPlaylist();
      item.id = rs.getLong(rs.getColumnIndex('id'));
      item.name = rs.getString(rs.getColumnIndex('name'));
      item.coverUri = rs.getString(rs.getColumnIndex('cover_uri'));
      item.createdAt = rs.getLong(rs.getColumnIndex('created_at'));
      item.songCount = rs.getLong(rs.getColumnIndex('song_count'));
      list.push(item);
    }
    rs.close();
    return list;
  }

  static async getById(id: number): Promise<MusicPlaylist | undefined> {
    const store = await MusicDatabase.ensureReady();
    const rs = await store.querySql(
      'SELECT p.id AS id, p.name AS name, p.cover_uri AS cover_uri, p.created_at AS created_at, ' +
      '(SELECT COUNT(*) FROM playlist_songs ps WHERE ps.playlist_id = p.id) AS song_count ' +
      'FROM playlists p WHERE p.id = ? LIMIT 1', [id]);
    let result: MusicPlaylist | undefined = undefined;
    if (rs.goToNextRow()) {
      const item = new MusicPlaylist();
      item.id = rs.getLong(rs.getColumnIndex('id'));
      item.name = rs.getString(rs.getColumnIndex('name'));
      item.coverUri = rs.getString(rs.getColumnIndex('cover_uri'));
      item.createdAt = rs.getLong(rs.getColumnIndex('created_at'));
      item.songCount = rs.getLong(rs.getColumnIndex('song_count'));
      result = item;
    }
    rs.close();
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
      'SELECT COUNT(*) AS c FROM playlist_songs WHERE playlist_id = ? AND song_id = ?',
      [playlistId, songId]);
    let count = 0;
    if (existing.goToFirstRow()) {
      count = existing.getLong(existing.getColumnIndex('c'));
    }
    existing.close();
    if (count > 0) {
      return;
    }
    const maxRs = await store.querySql(
      'SELECT COALESCE(MAX(sort_order), 0) AS m FROM playlist_songs WHERE playlist_id = ?', [playlistId]);
    let maxOrder = 0;
    if (maxRs.goToFirstRow()) {
      maxOrder = maxRs.getLong(maxRs.getColumnIndex('m'));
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
      'SELECT COALESCE(MAX(sort_order), 0) AS m FROM playlist_songs WHERE playlist_id = ?', [playlistId]);
    let maxOrder = 0;
    if (orderRs.goToFirstRow()) {
      maxOrder = orderRs.getLong(orderRs.getColumnIndex('m'));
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
