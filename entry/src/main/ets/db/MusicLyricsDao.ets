import { relationalStore } from '@kit.ArkData';
import { MusicDatabase } from './MusicDatabase';

export class MusicLyricsDao {
  static async save(songId: number, content: string, offsetMs: number): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    await store.executeSql('DELETE FROM lyrics WHERE song_id = ?', [songId]);
    const values: relationalStore.ValuesBucket = {
      'song_id': songId,
      'content': content,
      'offset_ms': offsetMs,
      'updated_at': Date.now()
    };
    await store.insert('lyrics', values);
  }

  static async getContent(songId: number): Promise<string> {
    const store = await MusicDatabase.ensureReady();
    const rs = await store.querySql('SELECT content FROM lyrics WHERE song_id = ? LIMIT 1', [songId]);
    let content = '';
    if (rs.goToFirstRow()) {
      content = rs.getString(rs.getColumnIndex('content'));
    }
    rs.close();
    return content;
  }

  static async getOffset(songId: number): Promise<number> {
    const store = await MusicDatabase.ensureReady();
    const rs = await store.querySql('SELECT offset_ms FROM lyrics WHERE song_id = ? LIMIT 1', [songId]);
    let offset = 0;
    if (rs.goToFirstRow()) {
      offset = rs.getLong(rs.getColumnIndex('offset_ms'));
    }
    rs.close();
    return offset;
  }

  static async delete(songId: number): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    await store.executeSql('DELETE FROM lyrics WHERE song_id = ?', [songId]);
  }
}
