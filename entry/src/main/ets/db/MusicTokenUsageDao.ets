import { relationalStore } from '@kit.ArkData';
import { MusicDatabase } from './MusicDatabase';
import { MusicTokenUsageDay } from '../model/MusicTokenUsage';
import { MusicLogger } from '../common/MusicLogger';

const TOKEN_TAG: string = 'MusicTokenUsageDao';
/** token_usage 明细最多保留天数，避免表无限增长 */
const USAGE_RETENTION_DAYS: number = 30;

export class MusicTokenUsageDao {
  /** 本地日期键 YYYY-MM-DD */
  static dayKey(timestamp: number): string {
    const d = new Date(timestamp);
    const month = d.getMonth() + 1;
    const date = d.getDate();
    return d.getFullYear() + '-' + (month < 10 ? '0' : '') + month + '-' + (date < 10 ? '0' : '') + date;
  }

  /** 记录一次模型调用的 token 消耗（流式/非流式/口味标签等所有 DeepSeek 请求都走这里） */
  static async add(model: string, promptTokens: number, completionTokens: number,
    totalTokens: number): Promise<void> {
    const prompt = promptTokens > 0 ? promptTokens : 0;
    const completion = completionTokens > 0 ? completionTokens : 0;
    let total = totalTokens;
    if (total <= 0) {
      total = prompt + completion;
    }
    if (total <= 0) {
      return;
    }
    try {
      const store = await MusicDatabase.ensureReady();
      const now = Date.now();
      const values: relationalStore.ValuesBucket = {
        'day': MusicTokenUsageDao.dayKey(now),
        'model': model,
        'prompt_tokens': prompt,
        'completion_tokens': completion,
        'total_tokens': total,
        'created_at': now
      };
      await store.insert('token_usage', values);
    } catch (error) {
      MusicLogger.warn(TOKEN_TAG, 'record token usage failed');
    }
  }

  /** 近 days 天（含今天）每天的 token 消耗，按日期升序；无记录的日期补 0 */
  static async recentDays(days: number): Promise<MusicTokenUsageDay[]> {
    const result: MusicTokenUsageDay[] = [];
    const now = new Date();
    const start = new Date(now.getFullYear(), now.getMonth(), now.getDate());
    start.setDate(start.getDate() - (days - 1));
    const byDay: Map<string, MusicTokenUsageDay> = new Map<string, MusicTokenUsageDay>();
    try {
      const store = await MusicDatabase.ensureReady();
      // 顺手清理过期明细，保留期远大于展示窗口
      const cutoff = Date.now() - USAGE_RETENTION_DAYS * 24 * 3600 * 1000;
      try {
        await store.executeSql('DELETE FROM token_usage WHERE created_at < ?', [cutoff]);
      } catch (error) {
        MusicLogger.warn(TOKEN_TAG, 'purge token usage failed');
      }
      const rs = await store.querySql(
        'SELECT day, SUM(prompt_tokens) AS prompt_tokens, SUM(completion_tokens) AS completion_tokens, ' +
        'SUM(total_tokens) AS total_tokens FROM token_usage WHERE created_at >= ? GROUP BY day',
        [start.getTime()]);
      while (rs.goToNextRow()) {
        const item = new MusicTokenUsageDay();
        item.day = rs.getString(rs.getColumnIndex('day'));
        item.promptTokens = rs.getLong(rs.getColumnIndex('prompt_tokens'));
        item.completionTokens = rs.getLong(rs.getColumnIndex('completion_tokens'));
        item.totalTokens = rs.getLong(rs.getColumnIndex('total_tokens'));
        byDay.set(item.day, item);
      }
      rs.close();
    } catch (error) {
      MusicLogger.warn(TOKEN_TAG, 'load token usage failed');
    }
    for (let i = 0; i < days; i++) {
      const d = new Date(start.getFullYear(), start.getMonth(), start.getDate() + i);
      const key = MusicTokenUsageDao.dayKey(d.getTime());
      const hit = byDay.get(key);
      if (hit !== undefined) {
        result.push(hit);
      } else {
        const empty = new MusicTokenUsageDay();
        empty.day = key;
        result.push(empty);
      }
    }
    return result;
  }
}
