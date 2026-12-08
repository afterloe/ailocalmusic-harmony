import { relationalStore } from '@kit.ArkData';
import { MusicDatabase } from './MusicDatabase';
import { MusicRecommendStoreData } from '../model/MusicRecommendStore';

export class MusicRecommendResultDao {
  static async save(data: MusicRecommendStoreData): Promise<void> {
    const store = await MusicDatabase.ensureReady();
    const values: relationalStore.ValuesBucket = {
      'id': 1,
      'payload': data.payload,
      'provider': data.provider,
      'prompt_tokens': data.promptTokens,
      'completion_tokens': data.completionTokens,
      'total_tokens': data.totalTokens,
      'updated_at': data.updatedAt
    };
    await store.insert('recommend_result', values, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  static async load(): Promise<MusicRecommendStoreData | undefined> {
    const store = await MusicDatabase.ensureReady();
    const rs = await store.querySql('SELECT * FROM recommend_result WHERE id = 1');
    let data: MusicRecommendStoreData | undefined = undefined;
    if (rs.goToFirstRow()) {
      data = new MusicRecommendStoreData();
      data.payload = rs.getString(rs.getColumnIndex('payload'));
      data.provider = rs.getString(rs.getColumnIndex('provider'));
      data.promptTokens = rs.getLong(rs.getColumnIndex('prompt_tokens'));
      data.completionTokens = rs.getLong(rs.getColumnIndex('completion_tokens'));
      data.totalTokens = rs.getLong(rs.getColumnIndex('total_tokens'));
      data.updatedAt = rs.getLong(rs.getColumnIndex('updated_at'));
    }
    rs.close();
    return data;
  }
}
