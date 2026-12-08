import { relationalStore } from '@kit.ArkData';
import { MusicSongInfo } from '../model/MusicSongInfo';
import { MusicDatabase } from './MusicDatabase';
import { MusicLogger } from '../common/MusicLogger';

export class MusicSongDao {
  private static mapRow(rs: relationalStore.ResultSet): MusicSongInfo {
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
    return song;
  }

  private static async collect(rs: relationalStore.ResultSet): Promise<MusicSongInfo[]> {
    const list: MusicSongInfo[] = [];
    while (rs.goToNextRow()) {
      list.push(MusicSongDao.mapRow(rs));
    }
    rs.close();
    return list;
  }

  static async queryAll(): Promise<MusicSongInfo[]> {
    const store = await MusicDatabase.ensureReady();
    const rs = await store.querySql('SELECT * FROM songs ORDER BY title COLLATE NOCASE ASC');
    return await MusicSongDao.collect(rs);
  }

  static async search(keyword: string): Promise<MusicSongInfo[]> {
    const store = await MusicDatabase.ensureReady();
    const like = '%' + keyword + '%';
    const rs = await store.querySql(
      'SELECT * FROM songs WHERE title LIKE ? OR artist LIKE ? OR album LIKE ? ORDER BY title COLLATE NOCASE ASC',
      [like, like, like]
    );
    return await MusicSongDao.collect(rs);
  }

  static async getById(id: number): Promise<MusicSongInfo | undefined> {
    const store = await MusicDatabase.ensureReady();
    const rs = await store.querySql('SELECT * FROM songs WHERE id = ? LIMIT 1', [id]);
    const list = await MusicSongDao.collect(rs);
    return list.length > 0 ? list[0] : undefined;
  }

  static async getByIds(ids: number[]): Promise<MusicSongInfo[]> {
    if (ids.length === 0) {
      return [];
    }
    const result: MusicSongInfo[] = [];
    for (let i = 0; i < ids.length; i++) {
      const song = await MusicSongDao.getById(ids[i]);
      if (song !== undefined) {
        result.push(song);
      }
    }
    return result;
  }

  static async getFavorites(): Promise<MusicSongInfo[]> {
    const store = await MusicDatabase.ensureReady();
    const rs = await store.querySql('SELECT * FROM songs WHERE favorite = 1 ORDER BY last_played_at DESC');
    return await MusicSongDao.collect(rs);
  }

  static async findByUri(uri: string): Promise<MusicSongInfo | undefined> {
    const store = await MusicDatabase.ensureReady();
    const rs = await store.querySql('SELECT * FROM songs WHERE uri = ? LIMIT 1', [uri]);
    const list = await MusicSongDao.collect(rs);
    return list.length > 0 ? list[0] : undefined;
  }

  static async upsert(song: MusicSongInfo): Promise<number> {
    const existing = await MusicSongDao.findByUri(song.uri);
    if (existing !== undefined) {
      return existing.id;
    }
    const store = await MusicDatabase.ensureReady();
    const values: relationalStore.ValuesBucket = {
      'uri': song.uri,
      'title': song.title,
      'artist': song.artist,
      'album': song.album,
      'duration': song.duration,
      'file_name': song.fileName,
      'file_size': song.fileSize,
      'mime_type': song.mimeType,
      'added_at': song.addedAt,
      'play_count': song.playCount,
      'last_played_at': song.lastPlayedAt,
      'favorite': song.favorite ? 1 : 0
    };
    const id = await store.insert('songs', values);
    MusicLogger.info('MusicSongDao', 'inserted song id=' + id);
    return id;
  }

  static async updateAddedAt(uri: string, addedAt: number): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    await store.executeSql('UPDATE songs SET added_at = ? WHERE uri = ?', [addedAt, uri]);
  }

  static async updateMeta(id: number, title: string, artist: string, album: string): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    await store.executeSql('UPDATE songs SET title = ?, artist = ?, album = ? WHERE id = ?',
      [title, artist, album, id]);
  }

  static async setFavorite(id: number, favorite: boolean): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    await store.executeSql('UPDATE songs SET favorite = ? WHERE id = ?', [favorite ? 1 : 0, id]);
  }

  static async incrementPlay(id: number): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    const now = Date.now();
    await store.executeSql('UPDATE songs SET play_count = play_count + 1, last_played_at = ? WHERE id = ?',
      [now, id]);
  }

  static async deleteByUriPrefix(prefix: string): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    const like = prefix + '%';
    await store.executeSql('DELETE FROM playlist_songs WHERE song_id IN (SELECT id FROM songs WHERE uri LIKE ?)', [like]);
    await store.executeSql('DELETE FROM play_history WHERE song_id IN (SELECT id FROM songs WHERE uri LIKE ?)', [like]);
    await store.executeSql('DELETE FROM lyrics WHERE song_id IN (SELECT id FROM songs WHERE uri LIKE ?)', [like]);
    await store.executeSql('DELETE FROM songs WHERE uri LIKE ?', [like]);
  }

  static async deleteById(id: number): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    await store.executeSql('DELETE FROM playlist_songs WHERE song_id = ?', [id]);
    await store.executeSql('DELETE FROM play_history WHERE song_id = ?', [id]);
    await store.executeSql('DELETE FROM lyrics WHERE song_id = ?', [id]);
    await store.executeSql('DELETE FROM songs WHERE id = ?', [id]);
  }

  static async count(): Promise<number> {
    const store = await MusicDatabase.ensureReady();
    const rs = await store.querySql('SELECT COUNT(*) AS c FROM songs');
    let value = 0;
    if (rs.goToFirstRow()) {
      value = rs.getLong(rs.getColumnIndex('c'));
    }
    rs.close();
    return value;
  }
}
