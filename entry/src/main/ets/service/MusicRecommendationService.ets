import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { MusicSongInfo } from '../model/MusicSongInfo';
import { MusicRecommendationResult, MusicRecommendationItem, MusicArtistStat, MusicRecommendOptions } from '../model/MusicRecommendation';
import { MusicHistoryEntry } from '../model/MusicHistoryEntry';
import { MusicSongDao } from '../db/MusicSongDao';
import { MusicHistoryDao } from '../db/MusicHistoryDao';
import { MusicPlaylistDao } from '../db/MusicPlaylistDao';
import { MusicRecommendResultDao } from '../db/MusicRecommendResultDao';
import { MusicSettingsStore } from './MusicSettingsStore';
import { MusicConstants } from '../common/MusicConstants';
import { MusicLogger } from '../common/MusicLogger';
import { LLM_STALL_FLAG, LLM_STALL_TIMEOUT_MS, MusicLlmGuard } from './MusicLlmGuard';

interface MusicDeepSeekRequestMessage {
  role: string;
  content: string;
}

interface MusicDeepSeekResponseFormat {
  type: string;
}

interface MusicDeepSeekThinking {
  type: string;
}

interface MusicDeepSeekRequestBody {
  model: string;
  messages: MusicDeepSeekRequestMessage[];
  temperature: number;
  max_tokens: number;
  response_format?: MusicDeepSeekResponseFormat;
  stream: boolean;
  stream_options?: MusicStreamOptions;
  thinking?: MusicDeepSeekThinking;
  reasoning_effort?: string;
}

interface MusicStreamOptions {
  include_usage: boolean;
}

interface MusicTokenUsage {
  prompt_tokens: number;
  completion_tokens: number;
  total_tokens: number;
}

interface MusicStreamDelta {
  content?: string;
  reasoning_content?: string;
}

interface MusicStreamChoice {
  delta?: MusicStreamDelta;
  finish_reason?: string;
}

interface MusicStreamPayload {
  choices?: MusicStreamChoice[];
  usage?: MusicTokenUsage;
}

class MusicChatResult {
  content: string = '';
  reasoning: string = '';
  finishReason: string = '';
  promptTokens: number = 0;
  completionTokens: number = 0;
  totalTokens: number = 0;
}

class MusicStreamState {
  pending: string = '';
  raw: string = '';
  reasoning: string = '';
  content: string = '';
  finishReason: string = '';
  promptTokens: number = 0;
  completionTokens: number = 0;
  totalTokens: number = 0;
}

/** 用对象承接异步闭包里的请求结果，避免局部变量被 ArkTS 控制流误判为 never */
class MusicHttpOutcome {
  response: http.HttpResponse | undefined = undefined;
  error: Error | undefined = undefined;
}

class MusicStreamOutcome {
  code: number = -1;
  error: Error | undefined = undefined;
}

class MusicScoredSong {
  song: MusicSongInfo = new MusicSongInfo();
  score: number = 0;
}

class MusicHistoryAgg {
  title: string = '';
  artist: string = '';
  count: number = 0;
}

interface MusicDeepSeekMessage {
  role: string;
  content: string;
  reasoning_content?: string;
}

interface MusicDeepSeekChoice {
  message: MusicDeepSeekMessage;
  finish_reason?: string;
}

interface MusicDeepSeekResponse {
  choices: MusicDeepSeekChoice[];
  usage?: MusicTokenUsage;
}

interface MusicDeepSeekItem {
  id?: number | string;
  songId?: number | string;
  index?: number;
  title?: string;
  artist?: string;
  reason?: string;
}

interface MusicDeepSeekPayload {
  summary?: string;
  items?: MusicDeepSeekItem[];
  songs?: MusicDeepSeekItem[];
  recommendations?: MusicDeepSeekItem[];
}

interface MusicErrorPayload {
  message?: string;
  code?: number;
}

const RECOMMEND_TAG: string = 'MusicRecommendationService';
const RECOMMEND_TARGET: number = 30;
const HISTORY_ATTACHMENT_DAYS: number = 7;
/** 发给模型的历史聚合条数：只保留最近最常听的少量记录，避免历史本身占用大量 token */
const HISTORY_PROMPT_LIMIT: number = 80;
/** 本地预筛候选池：按推荐数量放大，但限制上限，避免把整个曲库塞进提示词 */
const CANDIDATE_POOL_MIN: number = 120;
const CANDIDATE_POOL_MAX: number = 400;
const CANDIDATE_PER_ARTIST: number = 3;
const RECOMMEND_MAX_TOKENS: number = 16384;
const RECOMMEND_REASONING_EFFORT: string = 'low';

/** 一份可直接作为附件发送的完整本地曲库文件 */
export class MusicLibraryFile {
  text: string = '';
  count: number = 0;
}

export class MusicRecommendationService {
  /** 把底层网络错误转换为简短、可读的提示，避免把原始诊断 JSON 展示给用户 */
  private static friendlyError(error: Error): string {
    let raw = error.message;
    if (raw.length === 0) {
      try {
        raw = JSON.stringify(error);
      } catch (jsonError) {
        raw = '';
      }
    }
    const trimmed = raw.trim();
    if (trimmed.startsWith('{')) {
      try {
        const payload = JSON.parse(trimmed) as MusicErrorPayload;
        if (payload.message !== undefined && payload.message.length > 0) {
          raw = payload.message;
        }
      } catch (jsonError) {
        // keep raw
      }
    }
    if (raw.indexOf(LLM_STALL_FLAG) >= 0) {
      return '模型 10 秒无响应';
    }
    const lower = raw.toLowerCase();
    if (lower.indexOf('timeout') >= 0) {
      return '网络超时，请检查网络后重试';
    }
    if (lower.indexOf('network') >= 0 || lower.indexOf('connect') >= 0 || lower.indexOf('dns') >= 0) {
      return '网络连接失败，请检查网络';
    }
    if (raw.length > 120) {
      return raw.substring(0, 120) + '…';
    }
    return raw.length > 0 ? raw : '未知错误';
  }

  private static isStallError(error: Error): boolean {
    return error.message.indexOf(LLM_STALL_FLAG) >= 0;
  }

  static async recommend(options?: MusicRecommendOptions,
    onProgress?: (text: string) => void): Promise<MusicRecommendationResult> {
    const allSongs: MusicSongInfo[] = await MusicSongDao.queryAll();
    if (allSongs.length === 0) {
      throw new Error('本地暂无歌曲，请先导入歌曲');
    }
    // 听歌历史只保留最近 7 天，超过的自动删除
    await MusicHistoryDao.purgeOlderThan(HISTORY_ATTACHMENT_DAYS);
    const opts = options !== undefined ? options : new MusicRecommendOptions();
    let count = Math.round(opts.count);
    if (count < 1) {
      count = RECOMMEND_TARGET;
    }
    if (count > 100) {
      count = 100;
    }
    const theme = opts.theme.trim();
    const songs = await MusicRecommendationService.applyExclusions(allSongs, opts.excludePlaylistIds, count);
    if (songs.length === 0) {
      throw new Error('排除后没有可推荐的歌曲，请调整排除的歌单');
    }
    const provider = await MusicSettingsStore.getAiProvider();
    if (provider !== 'deepseek') {
      if (onProgress !== undefined) {
        onProgress('正在使用本机智能引擎生成推荐…');
      }
      return await MusicRecommendationService.localFallback(
        songs, '小艺 · 已根据你的本机听歌偏好生成推荐', '小艺', count);
    }
    const apiKey = await MusicSettingsStore.getApiKey();
    if (apiKey.length === 0) {
      if (onProgress !== undefined) {
        onProgress('未配置 DeepSeek API Key，正在使用本机智能引擎…');
      }
      return await MusicRecommendationService.localFallback(
        songs, '未配置 DeepSeek API Key，已使用本机智能推荐', '本机智能', count);
    }
    try {
      const result = await MusicRecommendationService.callDeepSeek(songs, apiKey, count, theme, onProgress);
      if (result.items.length === 0) {
        return await MusicRecommendationService.localFallback(
          songs, 'DeepSeek 未返回有效推荐，已使用本机智能推荐', '本机智能', count);
      }
      return result;
    } catch (error) {
      const normalized = error instanceof Error ? error : new Error('' + error);
      if (MusicRecommendationService.isStallError(normalized)) {
        MusicLogger.warn(RECOMMEND_TAG, 'deepseek stalled, fallback local');
        return await MusicRecommendationService.localFallback(
          songs, 'DeepSeek 10 秒无响应，已使用本机智能推荐', '本机智能', count);
      }
      const message = MusicRecommendationService.friendlyError(normalized);
      MusicLogger.error(RECOMMEND_TAG, 'deepseek failed: ' + message);
      return await MusicRecommendationService.localFallback(
        songs, 'DeepSeek 调用失败，已使用本机智能推荐（' + message + '）', '本机智能', count);
    }
  }

  /**
   * 生成完整本地曲库文件：内部 DeepSeek 和外部模型共用同一份内容。
   * 已按个性化设置排除歌单/上次推荐，但不再限制候选池大小。
   */
  static async buildLibraryFile(count: number, excludePlaylistIds: number[]): Promise<MusicLibraryFile> {
    const allSongs: MusicSongInfo[] = await MusicSongDao.queryAll();
    if (allSongs.length === 0) {
      throw new Error('本地暂无歌曲，请先导入歌曲');
    }
    await MusicHistoryDao.purgeOlderThan(HISTORY_ATTACHMENT_DAYS);
    let target = Math.round(count);
    if (target < 1) {
      target = RECOMMEND_TARGET;
    }
    if (target > 100) {
      target = 100;
    }
    const songs = await MusicRecommendationService.applyExclusions(allSongs, excludePlaylistIds, target);
    if (songs.length === 0) {
      throw new Error('排除后没有可推荐的歌曲，请调整排除的歌单');
    }
    const file = new MusicLibraryFile();
    file.count = songs.length;
    file.text = MusicRecommendationService.buildLibraryText(songs);
    return file;
  }

  /** 提示词与曲库文件分离：外部模型用附件，内部 DeepSeek 把同一文件内容放进请求 */
  static buildLibraryPrompt(count: number, theme: string): string {
    let target = Math.round(count);
    if (target < 1) {
      target = RECOMMEND_TARGET;
    }
    if (target > 100) {
      target = 100;
    }
    const themeText = theme.trim();
    const themeLine = themeText.length > 0
      ? '推荐主题：「' + themeText + '」，请围绕该主题挑选。'
      : '结合听歌偏好综合推荐，兼顾熟悉与新鲜，可推荐近期没听过的歌。';
    return [
      '你是一名本地音乐推荐助手。附件（或下方提供）是我的本地曲库文件，每行格式：id|歌名|歌手|专辑|总播放次数。',
      '【任务】从曲库文件中挑选 ' + target + ' 首歌曲。' + themeLine,
      '【硬性规则】',
      '1) 只能从曲库文件中挑选歌曲，输出 id 必须来自曲库文件，禁止编造曲库外的歌曲；',
      '2) 歌名、歌手保持原文，不要改写、纠错或补充；',
      '3) 推荐结果不得重复（同名视为重复）；',
      '4) 同一歌手最多推荐 2 首；当推荐数不少于 10 时，至少 40% 的歌曲来自「常听歌手」之外的歌手，兼顾熟悉与新鲜；',
      '5) 优先推荐播放次数较少、近期没怎么听过的歌，兼顾熟悉与新鲜；',
      '6) 每首歌给出一句话中文推荐理由。',
      '【输出格式】只输出 JSON，不要输出 Markdown、代码块或任何多余文字：',
      '{"summary":"总体推荐语","provider":"你的模型名称","items":[{"id":歌曲id(数字),"reason":"推荐理由"}]}'
    ].join('\n');
  }

  /** 曲库文件正文：与提示词配套，可原样保存为 TXT 附件 */
  static buildLibraryText(songs: MusicSongInfo[]): string {
    return '# AI本地音乐曲库\n# 每行：id|歌名|歌手|专辑|总播放次数\n' +
      MusicRecommendationService.buildCatalogText(songs);
  }

  /**
   * 排除逻辑：先排除勾选歌单中的歌曲；再默认排除"上次推荐"的歌曲（保证每次推荐有新鲜感）。
   * 若排除后剩余歌曲不足以生成目标数量，会自动放宽"上次推荐"排除。
   */
  private static async applyExclusions(allSongs: MusicSongInfo[], excludePlaylistIds: number[],
    count: number): Promise<MusicSongInfo[]> {
    const playlistExcluded = new Set<number>();
    for (let i = 0; i < excludePlaylistIds.length; i++) {
      try {
        const songs = await MusicPlaylistDao.getSongs(excludePlaylistIds[i]);
        for (let s = 0; s < songs.length; s++) {
          playlistExcluded.add(songs[s].id);
        }
      } catch (error) {
        MusicLogger.warn(RECOMMEND_TAG, 'load exclude playlist failed');
      }
    }
    const base: MusicSongInfo[] = [];
    for (let i = 0; i < allSongs.length; i++) {
      if (!playlistExcluded.has(allSongs[i].id)) {
        base.push(allSongs[i]);
      }
    }

    const lastExcluded = new Set<number>();
    try {
      const stored = await MusicRecommendResultDao.load();
      if (stored !== undefined && stored.payload.length > 0) {
        const last = JSON.parse(stored.payload) as MusicRecommendationResult;
        if (last.items !== undefined) {
          for (let i = 0; i < last.items.length; i++) {
            lastExcluded.add(last.items[i].songId);
          }
        }
      }
    } catch (error) {
      MusicLogger.warn(RECOMMEND_TAG, 'load last recommend failed');
    }
    let resultSongs: MusicSongInfo[] = base;
    if (lastExcluded.size > 0 && base.length - lastExcluded.size >= count) {
      const filtered: MusicSongInfo[] = [];
      for (let i = 0; i < base.length; i++) {
        if (!lastExcluded.has(base[i].id)) {
          filtered.push(base[i]);
        }
      }
      resultSongs = filtered;
    }

    // 近 7 天已听 2 次及以上的歌硬跳过（与离线引擎一致）；数量不足时自动放宽
    const recentCount: Map<number, number> = new Map<number, number>();
    try {
      const recentEntries: MusicHistoryEntry[] = await MusicHistoryDao.recentEntries(HISTORY_PROMPT_LIMIT * 8);
      const cutoff = Date.now() - HISTORY_ATTACHMENT_DAYS * 24 * 3600 * 1000;
      for (let i = 0; i < recentEntries.length; i++) {
        if (recentEntries[i].playedAt < cutoff) {
          continue;
        }
        const stored = recentCount.get(recentEntries[i].songId);
        recentCount.set(recentEntries[i].songId, (stored === undefined ? 0 : stored) + 1);
      }
    } catch (error) {
      MusicLogger.warn(RECOMMEND_TAG, 'load recent counts failed');
    }
    if (recentCount.size > 0) {
      const freshFiltered: MusicSongInfo[] = [];
      for (let i = 0; i < resultSongs.length; i++) {
        const recent = recentCount.get(resultSongs[i].id);
        if (recent === undefined || recent < 2) {
          freshFiltered.push(resultSongs[i]);
        }
      }
      if (freshFiltered.length >= count) {
        return freshFiltered;
      }
    }
    return resultSongs;
  }

  static async testConnection(): Promise<boolean> {
    const apiKey = await MusicSettingsStore.getApiKey();
    if (apiKey.length === 0) {
      throw new Error('请先填写 DeepSeek API Key');
    }
    const baseUrl = await MusicRecommendationService.getBaseUrl();
    const model = await MusicSettingsStore.getModel();
    const messages: MusicDeepSeekRequestMessage[] = [
      { role: 'user', content: '请只回复两个字：正常' }
    ];
    const chat = await MusicRecommendationService.requestChat(apiKey, baseUrl, model, messages, false, false,
      RECOMMEND_REASONING_EFFORT, 512);
    return chat.content.length > 0;
  }

  static async generatePrompt(): Promise<string> {
    const apiKey = await MusicSettingsStore.getApiKey();
    if (apiKey.length === 0) {
      throw new Error('请先填写 DeepSeek API Key');
    }
    const baseUrl = await MusicRecommendationService.getBaseUrl();
    const model = await MusicSettingsStore.getModel();
    const messages: MusicDeepSeekRequestMessage[] = [
      {
        role: 'system',
        content: '你是音乐推荐提示词生成助手。请根据用户的场景生成一段用于指导音乐推荐 AI 的中文提示词，' +
          '要求简洁、可执行、口语化，直接输出提示词正文，不要输出解释或多余文字。'
      },
      {
        role: 'user',
        content: '请生成一段音乐推荐提示词：希望推荐的歌曲贴合我近期的听歌口味，兼顾熟悉与新鲜，推荐理由自然、简短。'
      }
    ];
    const chat = await MusicRecommendationService.requestChat(apiKey, baseUrl, model, messages, false, false,
      RECOMMEND_REASONING_EFFORT, 1024);
    return chat.content.trim();
  }

  private static normalizeBaseUrl(baseUrl: string): string {
    let value = baseUrl.trim();
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  private static async getBaseUrl(): Promise<string> {
    const raw = await MusicSettingsStore.getBaseUrl();
    const value = raw !== undefined && raw.trim().length > 0 ? raw : MusicConstants.DEFAULT_BASE_URL;
    return MusicRecommendationService.normalizeBaseUrl(value);
  }

  private static buildChatUrl(baseUrl: string): string {
    const base = MusicRecommendationService.normalizeBaseUrl(baseUrl);
    if (base.endsWith('/chat/completions')) {
      return base;
    }
    return base + '/chat/completions';
  }

  /**
   * 推荐主链路：内部 DeepSeek 与外部模型共用“提示词 + 完整曲库文件”。
   * DeepSeek 不支持附件时，把同一份曲库文件内容直接放进 user 消息。
   * 不再做 120~400 首的候选池裁剪；这是按产品要求让模型看到全部本地曲库。
   */
  private static async callDeepSeek(allSongs: MusicSongInfo[], apiKey: string, count: number,
    theme: string, onProgress?: (text: string) => void): Promise<MusicRecommendationResult> {
    const baseUrl = await MusicRecommendationService.getBaseUrl();
    const model = await MusicSettingsStore.getModel();
    const libraryText: string = MusicRecommendationService.buildLibraryText(allSongs);
    const systemPrompt: string = MusicRecommendationService.buildLibraryPrompt(count, theme);
    const customPrompt = (await MusicSettingsStore.getPrompt()).trim();
    const finalSystemPrompt = customPrompt.length > 0
      ? systemPrompt + '\n【用户额外偏好（不得违反上述多样性与曲库约束）】' + customPrompt
      : systemPrompt;
    const userPrompt: string = '【本地曲库文件】\n' + libraryText;

    const messages: MusicDeepSeekRequestMessage[] = [
      { role: 'system', content: finalSystemPrompt },
      { role: 'user', content: userPrompt }
    ];

    const guard = new MusicLlmGuard(LLM_STALL_TIMEOUT_MS, (): void => {
      MusicLogger.warn(RECOMMEND_TAG, 'llm made no progress for ' + LLM_STALL_TIMEOUT_MS +
        'ms, abort request and fallback local');
    });
    let chat = new MusicChatResult();
    let payload: MusicDeepSeekPayload | undefined = undefined;
    try {
      if (onProgress !== undefined) {
        onProgress('正在连接 ' + MusicSettingsStore.modelDisplayName(model) + '…');
        try {
          chat = await MusicRecommendationService.requestChatStream(apiKey, baseUrl, model, messages,
            onProgress, guard);
          if (chat.content.length === 0 && chat.reasoning.length === 0) {
            // 流在返回任何思考/正文前被结束，回退非流式，避免页面一直停在“正在连接”
            MusicLogger.warn(RECOMMEND_TAG, 'stream ended without content, fallback to non-stream');
            onProgress('流式连接中断，正在获取完整推荐…');
          }
        } catch (error) {
          if (guard.stalled) {
            throw new Error(LLM_STALL_FLAG);
          }
          MusicLogger.warn(RECOMMEND_TAG, 'stream request failed, fallback to non-stream');
          onProgress('流式连接失败，正在等待完整结果…');
          chat = await MusicRecommendationService.requestChatSafe(apiKey, baseUrl, model, messages,
            true, true, RECOMMEND_REASONING_EFFORT, RECOMMEND_MAX_TOKENS, guard);
        }
      } else {
        chat = await MusicRecommendationService.requestChatSafe(apiKey, baseUrl, model, messages,
          true, true, RECOMMEND_REASONING_EFFORT, RECOMMEND_MAX_TOKENS, guard);
      }
      if (guard.stalled) {
        throw new Error(LLM_STALL_FLAG);
      }
      try {
        payload = MusicRecommendationService.parsePayload(chat.content);
      } catch (error) {
        payload = undefined;
      }
      if (payload === undefined) {
        MusicLogger.warn(RECOMMEND_TAG, 'parse payload failed, retry non-stream without json mode; contentLen=' +
          chat.content.length + ' preview=' + chat.content.substring(0, 120));
        chat = await MusicRecommendationService.requestChatSafe(apiKey, baseUrl, model, messages,
          false, true, RECOMMEND_REASONING_EFFORT, RECOMMEND_MAX_TOKENS, guard);
        if (guard.stalled) {
          throw new Error(LLM_STALL_FLAG);
        }
        payload = MusicRecommendationService.parsePayload(chat.content);
      }
    } finally {
      guard.stop();
    }

    const result = new MusicRecommendationResult();
    result.summary = payload.summary !== undefined ? payload.summary : '为你推荐以下歌曲';
    result.fromLocal = false;
    result.provider = 'DeepSeek';
    result.model = model;
    result.reasoning = chat.reasoning;
    if (chat.totalTokens === 0) {
      // 流式接口未返回 usage 时的粗略估算（中文约 2 字符/token）
      result.promptTokens = Math.round((finalSystemPrompt.length + userPrompt.length) / 2);
      result.completionTokens = Math.round((chat.content.length + chat.reasoning.length) / 2);
      result.totalTokens = result.promptTokens + result.completionTokens;
    } else {
      result.promptTokens = chat.promptTokens;
      result.completionTokens = chat.completionTokens;
      result.totalTokens = chat.totalTokens;
    }
    const items: MusicRecommendationItem[] = [];
    const payloadItems: MusicDeepSeekItem[] = MusicRecommendationService.extractItems(payload);
    const usedIds: Set<number> = new Set<number>();
    for (let i = 0; i < payloadItems.length; i++) {
      const target = MusicRecommendationService.resolveItemSong(allSongs, payloadItems[i]);
      // 只接受曲库文件中的歌曲，防止模型“猜”到没看到的 id
      if (target !== undefined && !usedIds.has(target.id)) {
        usedIds.add(target.id);
        const rec = new MusicRecommendationItem();
        rec.songId = target.id;
        rec.title = target.title;
        rec.artist = target.artist;
        rec.album = target.album;
        const reason = payloadItems[i].reason;
        rec.reason = reason !== undefined ? reason : '';
        items.push(rec);
      }
    }
    result.items = MusicRecommendationService.diversifyItems(items, allSongs, count, usedIds);
    return result;
  }

  /** 按听歌偏好、主题、新鲜度和多样性，在本地筛出适中规模的候选池 */
  private static buildCandidatePool(songs: MusicSongInfo[], count: number,
    topArtists: MusicArtistStat[], recentEntries: MusicHistoryEntry[], theme: string,
    preferredArtists: Set<string>, excludeIds: Set<number>): MusicSongInfo[] {
    let poolSize = count * 5;
    if (poolSize < CANDIDATE_POOL_MIN) {
      poolSize = CANDIDATE_POOL_MIN;
    }
    if (poolSize > CANDIDATE_POOL_MAX) {
      poolSize = CANDIDATE_POOL_MAX;
    }
    const topSet: Set<string> = new Set<string>();
    for (let i = 0; i < topArtists.length; i++) {
      topSet.add(topArtists[i].artist);
    }
    const recentCount: Map<number, number> = MusicRecommendationService.collectRecentCounts(recentEntries);
    const themeTokens: string[] = MusicRecommendationService.buildThemeTokens(theme);
    const scored: MusicScoredSong[] = [];
    for (let i = 0; i < songs.length; i++) {
      const song = songs[i];
      if (excludeIds.has(song.id)) {
        continue;
      }
      const artist = song.artist.length > 0 ? song.artist : '未知';
      let value = Math.min(song.playCount, 60) * 0.3;
      if (song.favorite) {
        value += 8;
      }
      if (topSet.has(artist)) {
        value += 6;
      }
      if (preferredArtists.has(artist)) {
        value += 20;
      }
      const recent = recentCount.get(song.id);
      if (recent !== undefined) {
        value -= recent * 4;
      }
      if (themeTokens.length > 0 && MusicRecommendationService.matchesTheme(song, themeTokens)) {
        value += 25;
      }
      value += Math.random() * 6;
      const scoredSong = new MusicScoredSong();
      scoredSong.song = song;
      scoredSong.score = value;
      scored.push(scoredSong);
    }
    scored.sort((a: MusicScoredSong, b: MusicScoredSong): number => b.score - a.score);

    const selected: MusicSongInfo[] = [];
    const selectedIds: Set<number> = new Set<number>();
    const perArtist: Map<string, number> = new Map<string, number>();
    const topCap = Math.ceil(poolSize * 0.55);
    let topCount = 0;
    for (let pass = 0; pass < 3 && selected.length < poolSize; pass++) {
      for (let i = 0; i < scored.length && selected.length < poolSize; i++) {
        const song = scored[i].song;
        if (selectedIds.has(song.id)) {
          continue;
        }
        const artist = song.artist.length > 0 ? song.artist : '未知';
        const stored = perArtist.get(artist);
        const used = stored === undefined ? 0 : stored;
        if (pass === 0 && used >= 2) {
          continue;
        }
        if (pass === 1 && used >= CANDIDATE_PER_ARTIST) {
          continue;
        }
        if (pass === 2 && used >= CANDIDATE_PER_ARTIST + 1) {
          continue;
        }
        if (pass === 0 && topSet.has(artist) && topCount >= topCap) {
          continue;
        }
        selected.push(song);
        selectedIds.add(song.id);
        perArtist.set(artist, used + 1);
        if (topSet.has(artist)) {
          topCount++;
        }
      }
    }
    // 曲库艺术家极少时的兜底
    for (let i = 0; i < scored.length && selected.length < poolSize; i++) {
      const song = scored[i].song;
      if (selectedIds.has(song.id)) {
        continue;
      }
      selected.push(song);
      selectedIds.add(song.id);
    }
    MusicRecommendationService.shuffleInPlace(selected);
    return selected;
  }

  private static collectRecentCounts(entries: MusicHistoryEntry[]): Map<number, number> {
    const counts: Map<number, number> = new Map<number, number>();
    const cutoff = Date.now() - HISTORY_ATTACHMENT_DAYS * 24 * 3600 * 1000;
    for (let i = 0; i < entries.length; i++) {
      if (entries[i].playedAt < cutoff) {
        continue;
      }
      const stored = counts.get(entries[i].songId);
      counts.set(entries[i].songId, (stored === undefined ? 0 : stored) + 1);
    }
    return counts;
  }

  /** 从主题中提取英文词与中文双字词，用于本地粗筛主题相关歌曲 */
  private static buildThemeTokens(theme: string): string[] {
    const tokens: Set<string> = new Set<string>();
    const trimmed = theme.trim().toLowerCase();
    if (trimmed.length < 2) {
      return [];
    }
    const separators = ' \t\n\r,，.。;；、/\\|()（）[]【】<>《》"\'!?！？';
    let word = '';
    for (let i = 0; i < trimmed.length; i++) {
      const ch = trimmed.charAt(i);
      if (separators.indexOf(ch) >= 0) {
        if (word.length >= 2) {
          tokens.add(word);
        }
        word = '';
      } else {
        word = word + ch;
      }
    }
    if (word.length >= 2) {
      tokens.add(word);
    }
    for (let i = 0; i + 1 < trimmed.length; i++) {
      const a = trimmed.charAt(i);
      const b = trimmed.charAt(i + 1);
      if (MusicRecommendationService.isCjkChar(a) && MusicRecommendationService.isCjkChar(b)) {
        tokens.add(a + b);
      }
    }
    const list: string[] = [];
    tokens.forEach((value: string) => {
      if (list.length < 24) {
        list.push(value);
      }
    });
    return list;
  }

  private static isCjkChar(ch: string): boolean {
    const code = ch.charCodeAt(0);
    return code >= 0x4E00 && code <= 0x9FFF;
  }

  private static matchesTheme(song: MusicSongInfo, tokens: string[]): boolean {
    const title = song.title.toLowerCase();
    const artist = song.artist.toLowerCase();
    const album = song.album.toLowerCase();
    for (let i = 0; i < tokens.length; i++) {
      const token = tokens[i];
      if (title.indexOf(token) >= 0 || artist.indexOf(token) >= 0 || album.indexOf(token) >= 0) {
        return true;
      }
    }
    return false;
  }

  private static buildCatalogText(songs: MusicSongInfo[]): string {
    const lines: string[] = [];
    for (let i = 0; i < songs.length; i++) {
      const song = songs[i];
      const title = MusicRecommendationService.sanitizeCatalogField(
        song.title.length > 0 ? song.title : '未知歌曲');
      const artist = MusicRecommendationService.sanitizeCatalogField(
        song.artist.length > 0 ? song.artist : '未知艺术家');
      const album = MusicRecommendationService.sanitizeCatalogField(
        song.album.length > 0 ? song.album : '-');
      lines.push(song.id + '|' + title + '|' + artist + '|' + album + '|' + song.playCount);
    }
    return lines.join('\n');
  }

  private static sanitizeCatalogField(value: string): string {
    return value.split('\r').join(' ').split('\n').join(' ').split('|').join('/').trim();
  }

  private static buildHistoryHeader(topArtists: MusicArtistStat[], recentEntries: MusicHistoryEntry[],
    totalPlays: number): string {
    let artistText = '';
    for (let i = 0; i < topArtists.length; i++) {
      artistText = artistText + topArtists[i].artist + '(' + topArtists[i].playCount + ') ';
    }
    const historyText = MusicRecommendationService.buildHistoryAttachment(recentEntries);
    return '总播放次数：' + totalPlays + '\n' +
      '常听歌手：' + (artistText.length > 0 ? artistText : '暂无') + '\n' +
      '近 ' + HISTORY_ATTACHMENT_DAYS + ' 天播放次数（次数越多代表最近听得越多）：\n' +
      (historyText.length > 0 ? historyText : '暂无记录');
  }

  private static shuffleInPlace(songs: MusicSongInfo[]): void {
    for (let i = songs.length - 1; i > 0; i--) {
      const j = Math.floor(Math.random() * (i + 1));
      const tmp = songs[i];
      songs[i] = songs[j];
      songs[j] = tmp;
    }
  }

  private static extractItems(payload: MusicDeepSeekPayload): MusicDeepSeekItem[] {
    if (payload.items !== undefined) {
      return payload.items;
    }
    if (payload.songs !== undefined) {
      return payload.songs;
    }
    if (payload.recommendations !== undefined) {
      return payload.recommendations;
    }
    return [];
  }

  private static resolveItemSong(allSongs: MusicSongInfo[], item: MusicDeepSeekItem): MusicSongInfo | undefined {
    let raw: number | string | undefined = undefined;
    if (item.id !== undefined) {
      raw = item.id;
    } else if (item.songId !== undefined) {
      raw = item.songId;
    }
    let idNum = -1;
    if (typeof raw === 'number') {
      idNum = raw;
    } else if (typeof raw === 'string') {
      idNum = parseInt(raw, 10);
    } else if (item.index !== undefined) {
      idNum = item.index;
    }
    if (!isNaN(idNum) && idNum >= 0) {
      const byId = MusicRecommendationService.findById(allSongs, idNum);
      if (byId !== undefined) {
        return byId;
      }
    }
    if (item.title !== undefined) {
      return MusicRecommendationService.findByTitle(allSongs, item.title, item.artist);
    }
    return undefined;
  }

  private static findByTitle(songs: MusicSongInfo[], title: string, artist?: string): MusicSongInfo | undefined {
    const lowerTitle = title.trim().toLowerCase();
    if (lowerTitle.length === 0) {
      return undefined;
    }
    const hasArtist = artist !== undefined && artist.trim().length > 0;
    if (hasArtist) {
      const lowerArtist = artist !== undefined ? artist.trim().toLowerCase() : '';
      for (let i = 0; i < songs.length; i++) {
        if (songs[i].title.toLowerCase() === lowerTitle && songs[i].artist.toLowerCase() === lowerArtist) {
          return songs[i];
        }
      }
    }
    for (let i = 0; i < songs.length; i++) {
      if (songs[i].title.toLowerCase() === lowerTitle) {
        return songs[i];
      }
    }
    return undefined;
  }

  private static diversifyItems(items: MusicRecommendationItem[], allSongs: MusicSongInfo[], count: number,
    usedIds: Set<number>): MusicRecommendationItem[] {
    const perArtist: Map<string, number> = new Map<string, number>();
    const result: MusicRecommendationItem[] = [];
    for (let i = 0; i < items.length && result.length < count; i++) {
      const key = items[i].artist.length > 0 ? items[i].artist : '未知';
      const stored = perArtist.get(key);
      const used = stored === undefined ? 0 : stored;
      if (used >= 2) {
        continue;
      }
      perArtist.set(key, used + 1);
      result.push(items[i]);
      usedIds.add(items[i].songId);
    }
    if (result.length < count) {
      const pool: MusicSongInfo[] = [];
      for (let i = 0; i < allSongs.length; i++) {
        if (!usedIds.has(allSongs[i].id)) {
          pool.push(allSongs[i]);
        }
      }
      const extra = MusicRecommendationService.diversifiedPick(pool, count - result.length, perArtist);
      for (let i = 0; i < extra.length; i++) {
        const s = extra[i];
        const rec = new MusicRecommendationItem();
        rec.songId = s.id;
        rec.title = s.title;
        rec.artist = s.artist;
        rec.album = s.album;
        rec.reason = '为你补充的新鲜推荐';
        result.push(rec);
      }
    }
    return result;
  }

  private static diversifiedPick(pool: MusicSongInfo[], count: number,
    perArtist: Map<string, number>): MusicSongInfo[] {
    const shuffled = MusicRecommendationService.shuffledPick(pool, pool.length);
    const picked: MusicSongInfo[] = [];
    for (let i = 0; i < shuffled.length && picked.length < count; i++) {
      const key = shuffled[i].artist.length > 0 ? shuffled[i].artist : '未知';
      const stored = perArtist.get(key);
      const used = stored === undefined ? 0 : stored;
      if (used >= 2) {
        continue;
      }
      perArtist.set(key, used + 1);
      picked.push(shuffled[i]);
    }
    if (picked.length < count) {
      const usedSet: Set<number> = new Set<number>();
      for (let i = 0; i < picked.length; i++) {
        usedSet.add(picked[i].id);
      }
      for (let i = 0; i < shuffled.length && picked.length < count; i++) {
        if (!usedSet.has(shuffled[i].id)) {
          picked.push(shuffled[i]);
          usedSet.add(shuffled[i].id);
        }
      }
    }
    return picked;
  }

  private static dayLabel(timestamp: number): string {
    const d = new Date(timestamp);
    const now = new Date();
    const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
    const dayStart = new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
    const diff = Math.round((todayStart - dayStart) / 86400000);
    if (diff <= 0) {
      return '今天';
    }
    if (diff === 1) {
      return '昨天';
    }
    return (d.getMonth() + 1) + '月' + d.getDate() + '日';
  }

  /**
   * 构建「最近 7 天听歌记录」：按曲目聚合播放次数，只保留最常听的前 80 条。
   */
  private static buildHistoryAttachment(entries: MusicHistoryEntry[]): string {
    const cutoff = Date.now() - HISTORY_ATTACHMENT_DAYS * 24 * 3600 * 1000;
    const summary: MusicHistoryAgg[] = [];
    const indexById: Map<number, number> = new Map();
    for (let i = 0; i < entries.length; i++) {
      const entry = entries[i];
      if (entry.playedAt < cutoff) {
        continue;
      }
      const existing = indexById.get(entry.songId);
      if (existing !== undefined) {
        summary[existing].count = summary[existing].count + 1;
      } else {
        const agg = new MusicHistoryAgg();
        agg.title = entry.title;
        agg.artist = entry.artist;
        agg.count = 1;
        indexById.set(entry.songId, summary.length);
        summary.push(agg);
      }
    }
    summary.sort((a: MusicHistoryAgg, b: MusicHistoryAgg): number => b.count - a.count);
    const lines: string[] = [];
    const limit = summary.length < HISTORY_PROMPT_LIMIT ? summary.length : HISTORY_PROMPT_LIMIT;
    for (let i = 0; i < limit; i++) {
      lines.push('- ' + summary[i].title + ' - ' +
        (summary[i].artist.length > 0 ? summary[i].artist : '未知艺术家') +
        ' ×' + summary[i].count);
    }
    return lines.join('\n');
  }

  private static shuffledPick(pool: MusicSongInfo[], count: number): MusicSongInfo[] {
    const copy = pool.slice();
    for (let i = copy.length - 1; i > 0; i--) {
      const j = Math.floor(Math.random() * (i + 1));
      const tmp = copy[i];
      copy[i] = copy[j];
      copy[j] = tmp;
    }
    const limit = copy.length < count ? copy.length : count;
    return copy.slice(0, limit);
  }

  private static findById(songs: MusicSongInfo[], id: number): MusicSongInfo | undefined {
    for (let i = 0; i < songs.length; i++) {
      if (songs[i].id === id) {
        return songs[i];
      }
    }
    return undefined;
  }

  private static parsePayload(content: string): MusicDeepSeekPayload {
    let text = content.trim();
    const fence = '```';
    if (text.startsWith(fence)) {
      const firstNewline = text.indexOf('\n');
      if (firstNewline > 0) {
        text = text.substring(firstNewline + 1);
      }
      const lastFence = text.lastIndexOf(fence);
      if (lastFence >= 0) {
        text = text.substring(0, lastFence);
      }
      text = text.trim();
    }
    // 先尝试整体解析
    try {
      const direct = JSON.parse(text) as MusicDeepSeekPayload;
      if (direct.items !== undefined || direct.songs !== undefined || direct.recommendations !== undefined) {
        return direct;
      }
    } catch (error) {
      // fall through to brace scanning
    }
    // 括号配对扫描所有顶层 JSON 对象，优先取带 items 的（兼容前后有解释文字/重复输出）
    const candidates: string[] = [];
    let depth = 0;
    let start = -1;
    for (let i = 0; i < text.length; i++) {
      const ch = text.charAt(i);
      if (ch === '{') {
        if (depth === 0) {
          start = i;
        }
        depth = depth + 1;
      } else if (ch === '}') {
        if (depth > 0) {
          depth = depth - 1;
          if (depth === 0 && start >= 0) {
            candidates.push(text.substring(start, i + 1));
            start = -1;
          }
        }
      }
    }
    for (let i = candidates.length - 1; i >= 0; i--) {
      try {
        const parsed = JSON.parse(candidates[i]) as MusicDeepSeekPayload;
        if (parsed.items !== undefined || parsed.songs !== undefined || parsed.recommendations !== undefined) {
          return parsed;
        }
      } catch (error) {
        // try next candidate
      }
    }
    throw new Error('模型返回内容格式异常，请重试');
  }

  /** 根据歌单风格从曲库生成一个等量的新歌单（用于「AI 歌单」） */
  static async recommendByPlaylist(seedSongs: MusicSongInfo[]): Promise<MusicRecommendationResult> {
    if (seedSongs.length === 0) {
      throw new Error('歌单为空，无法生成 AI 歌单');
    }
    const count = seedSongs.length > 100 ? 100 : seedSongs.length;
    const allSongs: MusicSongInfo[] = await MusicSongDao.queryAll();
    if (allSongs.length === 0) {
      throw new Error('本地暂无歌曲，请先导入歌曲');
    }
    const provider = await MusicSettingsStore.getAiProvider();
    if (provider === 'deepseek') {
      const apiKey = await MusicSettingsStore.getApiKey();
      if (apiKey.length > 0) {
        try {
          const result = await MusicRecommendationService.callDeepSeekByPlaylist(allSongs, seedSongs, count, apiKey);
          if (result.items.length > 0) {
            return result;
          }
        } catch (error) {
          MusicLogger.warn(RECOMMEND_TAG, 'playlist-based ai failed, fallback local');
        }
      }
    }
    return await MusicRecommendationService.localPlaylistFallback(allSongs, seedSongs, count);
  }

  private static async callDeepSeekByPlaylist(allSongs: MusicSongInfo[], seedSongs: MusicSongInfo[],
    count: number, apiKey: string): Promise<MusicRecommendationResult> {
    const baseUrl = await MusicRecommendationService.getBaseUrl();
    const model = await MusicSettingsStore.getModel();
    const topArtists: MusicArtistStat[] = await MusicHistoryDao.topArtists(8);
    const recentEntries: MusicHistoryEntry[] = await MusicHistoryDao.recentEntries(HISTORY_PROMPT_LIMIT * 8);
    const seedIds: Set<number> = new Set<number>();
    const seedArtists: Set<string> = new Set<string>();
    for (let i = 0; i < seedSongs.length; i++) {
      seedIds.add(seedSongs[i].id);
      if (seedSongs[i].artist.length > 0) {
        seedArtists.add(seedSongs[i].artist);
      }
    }
    const candidates: MusicSongInfo[] = MusicRecommendationService.buildCandidatePool(
      allSongs, count, topArtists, recentEntries, '', seedArtists, seedIds);
    if (candidates.length === 0) {
      throw new Error('没有可用于生成歌单的候选歌曲');
    }
    const candidateIds: Set<number> = new Set<number>();
    for (let i = 0; i < candidates.length; i++) {
      candidateIds.add(candidates[i].id);
    }
    const requestCount = candidates.length < count ? candidates.length : count;
    const catalogText: string = MusicRecommendationService.buildCatalogText(candidates);
    let seedText = '';
    for (let i = 0; i < seedSongs.length && i < 120; i++) {
      seedText = seedText + '- ' + seedSongs[i].title + ' - ' +
        (seedSongs[i].artist.length > 0 ? seedSongs[i].artist : '未知艺术家') + '\n';
    }
    const systemPrompt =
      '你是一名本地音乐推荐助手。用户会给出一份候选曲库（每行：id|歌名|歌手|专辑|总播放次数）和一个参考歌单。' +
      '请从候选曲库中挑选与参考歌单歌手、风格相近的歌曲，生成一个新的 AI 歌单。\n' +
      '【要求】1) 只能使用候选曲库中的歌曲 id，禁止编造；2) 尽量不重复参考歌单中的歌曲；' +
      '3) 结果不得重复（同名视为重复）；4) 每首歌给出一句话中文推荐理由。\n' +
      '【输出】只输出 JSON：{"summary":"总体推荐语","items":[{"id":歌曲id(数字),"reason":"推荐理由"}]}，不要输出多余文字。';
    const userPrompt =
      '【候选曲库】每行：id|歌名|歌手|专辑|总播放次数，共 ' + candidates.length + ' 首：\n' + catalogText +
      '\n\n【参考歌单】\n' + seedText +
      '\n【本次要求】生成 ' + requestCount + ' 首的 AI 歌单，只输出 JSON，items 里的 id 必须来自候选曲库。';
    const messages: MusicDeepSeekRequestMessage[] = [
      { role: 'system', content: systemPrompt },
      { role: 'user', content: userPrompt }
    ];
    let chat = await MusicRecommendationService.requestChatSafe(apiKey, baseUrl, model, messages);
    let payload: MusicDeepSeekPayload | undefined = undefined;
    try {
      payload = MusicRecommendationService.parsePayload(chat.content);
    } catch (error) {
      payload = undefined;
    }
    if (payload === undefined) {
      chat = await MusicRecommendationService.requestChatSafe(apiKey, baseUrl, model, messages, false);
      payload = MusicRecommendationService.parsePayload(chat.content);
    }
    const result = new MusicRecommendationResult();
    result.summary = payload.summary !== undefined ? payload.summary : 'AI 歌单已生成';
    result.fromLocal = false;
    result.provider = 'DeepSeek';
    result.model = model;
    result.reasoning = chat.reasoning;
    result.promptTokens = chat.promptTokens;
    result.completionTokens = chat.completionTokens;
    result.totalTokens = chat.totalTokens;
    const items: MusicRecommendationItem[] = [];
    const payloadItems: MusicDeepSeekItem[] = MusicRecommendationService.extractItems(payload);
    const usedIds = new Set<number>();
    for (let i = 0; i < payloadItems.length; i++) {
      const target = MusicRecommendationService.resolveItemSong(allSongs, payloadItems[i]);
      if (target !== undefined && candidateIds.has(target.id) && !usedIds.has(target.id)) {
        usedIds.add(target.id);
        const rec = new MusicRecommendationItem();
        rec.songId = target.id;
        rec.title = target.title;
        rec.artist = target.artist;
        rec.album = target.album;
        const reason = payloadItems[i].reason;
        rec.reason = reason !== undefined ? reason : '';
        items.push(rec);
      }
    }
    result.items = items.length > count ? items.slice(0, count) : items;
    return result;
  }

  private static async localPlaylistFallback(allSongs: MusicSongInfo[], seedSongs: MusicSongInfo[],
    count: number): Promise<MusicRecommendationResult> {
    const seedIds = new Set<number>();
    const seedArtists = new Set<string>();
    for (let i = 0; i < seedSongs.length; i++) {
      seedIds.add(seedSongs[i].id);
      if (seedSongs[i].artist.length > 0) {
        seedArtists.add(seedSongs[i].artist);
      }
    }
    const ranked: MusicSongInfo[] = [];
    const rest: MusicSongInfo[] = [];
    for (let i = 0; i < allSongs.length; i++) {
      if (seedIds.has(allSongs[i].id)) {
        continue;
      }
      if (seedArtists.has(allSongs[i].artist)) {
        ranked.push(allSongs[i]);
      } else {
        rest.push(allSongs[i]);
      }
    }
    ranked.sort((a: MusicSongInfo, b: MusicSongInfo): number => b.playCount - a.playCount);
    rest.sort((a: MusicSongInfo, b: MusicSongInfo): number => b.playCount - a.playCount);
    const pool: MusicSongInfo[] = ranked.concat(rest);
    const result = new MusicRecommendationResult();
    result.summary = '本机智能 · 已按参考歌单生成相似歌单';
    result.fromLocal = true;
    result.provider = '本机智能';
    const items: MusicRecommendationItem[] = [];
    const limit = pool.length < count ? pool.length : count;
    for (let i = 0; i < limit; i++) {
      const rec = new MusicRecommendationItem();
      rec.songId = pool[i].id;
      rec.title = pool[i].title;
      rec.artist = pool[i].artist;
      rec.album = pool[i].album;
      rec.reason = seedArtists.has(pool[i].artist) ? '与参考歌单的歌手相近' : '风格相近的补充推荐';
      items.push(rec);
    }
    result.items = items;
    return result;
  }

  private static buildRequestBody(model: string, messages: MusicDeepSeekRequestMessage[], jsonMode: boolean,
    thinkingEnabled: boolean, reasoningEffort: string, maxTokens: number,
    stream: boolean): MusicDeepSeekRequestBody {
    const body: MusicDeepSeekRequestBody = {
      model: model,
      messages: messages,
      temperature: 0.7,
      max_tokens: maxTokens,
      stream: stream
    };
    if (jsonMode) {
      body.response_format = { type: 'json_object' };
    }
    if (thinkingEnabled) {
      body.thinking = { type: 'enabled' };
      body.reasoning_effort = reasoningEffort;
    } else {
      body.thinking = { type: 'disabled' };
    }
    return body;
  }

  private static asError(error: Object | Error | undefined): Error {
    if (error instanceof Error) {
      return error;
    }
    return new Error(error === undefined ? '未知错误' : JSON.stringify(error));
  }

  private static isRetriableBodyError(message: string): boolean {
    return message.indexOf('HTTP 400') >= 0 || message.indexOf('HTTP 422') >= 0;
  }

  private static async requestChatSafe(apiKey: string, baseUrl: string, model: string,
    messages: MusicDeepSeekRequestMessage[], jsonMode: boolean = true,
    thinkingEnabled: boolean = true, reasoningEffort: string = RECOMMEND_REASONING_EFFORT,
    maxTokens: number = RECOMMEND_MAX_TOKENS, guard?: MusicLlmGuard): Promise<MusicChatResult> {
    try {
      return await MusicRecommendationService.requestChat(apiKey, baseUrl, model, messages, jsonMode,
        thinkingEnabled, reasoningEffort, maxTokens, guard);
    } catch (rawError) {
      let error = MusicRecommendationService.asError(rawError as Error);
      if ((guard !== undefined && guard.stalled) || MusicRecommendationService.isStallError(error)) {
        throw new Error(LLM_STALL_FLAG);
      }
      if (!MusicRecommendationService.isRetriableBodyError(error.message)) {
        throw new Error(MusicRecommendationService.friendlyError(error));
      }
      // 部分兼容网关不支持 JSON Output，先去掉 response_format 重试
      if (jsonMode) {
        try {
          return await MusicRecommendationService.requestChat(apiKey, baseUrl, model, messages, false,
            thinkingEnabled, reasoningEffort, maxTokens, guard);
        } catch (secondRaw) {
          error = MusicRecommendationService.asError(secondRaw as Error);
          if ((guard !== undefined && guard.stalled) || MusicRecommendationService.isStallError(error)) {
            throw new Error(LLM_STALL_FLAG);
          }
          if (!MusicRecommendationService.isRetriableBodyError(error.message)) {
            throw new Error(MusicRecommendationService.friendlyError(error));
          }
        }
      }
      // 再兜底：关闭思考模式，兼容不支持 thinking 参数的网关
      if (thinkingEnabled) {
        return await MusicRecommendationService.requestChat(apiKey, baseUrl, model, messages, false,
          false, 'none', maxTokens, guard);
      }
      throw new Error(MusicRecommendationService.friendlyError(error));
    }
  }

  private static async requestChat(apiKey: string, baseUrl: string, model: string,
    messages: MusicDeepSeekRequestMessage[], jsonMode: boolean, thinkingEnabled: boolean = true,
    reasoningEffort: string = RECOMMEND_REASONING_EFFORT,
    maxTokens: number = RECOMMEND_MAX_TOKENS,
    guard?: MusicLlmGuard): Promise<MusicChatResult> {
    if (guard !== undefined && guard.stalled) {
      throw new Error(LLM_STALL_FLAG);
    }
    const url = MusicRecommendationService.buildChatUrl(baseUrl);
    const body: MusicDeepSeekRequestBody = MusicRecommendationService.buildRequestBody(
      model, messages, jsonMode, thinkingEnabled, reasoningEffort, maxTokens, false);
    const headers: Record<string, string> = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Authorization': 'Bearer ' + apiKey
    };
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.POST,
      header: headers,
      extraData: JSON.stringify(body),
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 20000,
      readTimeout: 180000
    };
    const request = http.createHttp();
    if (guard !== undefined) {
      guard.bind((): void => {
        request.destroy();
      });
    }
    try {
      const outcome = new MusicHttpOutcome();
      if (guard !== undefined) {
        const run = async (): Promise<void> => {
          try {
            outcome.response = await request.request(url, options);
          } catch (error) {
            outcome.error = error instanceof Error ? error : new Error('' + error);
          }
        };
        await Promise.race([run(), guard.stallPromise]);
        if (guard.stalled) {
          throw new Error(LLM_STALL_FLAG);
        }
        if (outcome.error !== undefined) {
          throw new Error(outcome.error.message);
        }
      } else {
        outcome.response = await request.request(url, options);
      }
      const response = outcome.response;
      if (response === undefined) {
        throw new Error('请求失败');
      }
      const code = response.responseCode;
      const raw = response.result;
      let text = '';
      if (typeof raw === 'string') {
        text = raw;
      } else {
        text = JSON.stringify(raw);
      }
      if (code !== 200) {
        throw new Error('HTTP ' + code + ': ' + text.substring(0, 500));
      }
      const parsed: MusicDeepSeekResponse = JSON.parse(text) as MusicDeepSeekResponse;
      if (parsed.choices === undefined || parsed.choices.length === 0) {
        throw new Error('返回内容为空');
      }
      if (guard !== undefined) {
        // 只有拿到有效响应体才视为“有内容返回”，HTTP 错误不延长 10 秒窗口
        guard.touch();
      }
      const choice = parsed.choices[0];
      const result = new MusicChatResult();
      result.content = typeof choice.message.content === 'string' ? choice.message.content : '';
      result.reasoning = typeof choice.message.reasoning_content === 'string'
        ? choice.message.reasoning_content : '';
      result.finishReason = typeof choice.finish_reason === 'string' ? choice.finish_reason : '';
      if (parsed.usage !== undefined) {
        result.promptTokens = parsed.usage.prompt_tokens;
        result.completionTokens = parsed.usage.completion_tokens;
        result.totalTokens = parsed.usage.total_tokens;
      }
      return result;
    } finally {
      request.destroy();
    }
  }

  private static async waitForFinishOrTimeout(promise: Promise<void>, timeoutMs: number): Promise<void> {
    let timer = -1;
    const timeout = new Promise<void>((resolve) => {
      timer = setTimeout(() => {
        resolve();
      }, timeoutMs);
    });
    await Promise.race([promise, timeout]);
    if (timer !== -1) {
      clearTimeout(timer);
    }
  }

  private static async requestChatStream(apiKey: string, baseUrl: string, model: string,
    messages: MusicDeepSeekRequestMessage[],
    onProgress: (text: string) => void,
    guard: MusicLlmGuard): Promise<MusicChatResult> {
    if (guard.stalled) {
      throw new Error(LLM_STALL_FLAG);
    }
    const url = MusicRecommendationService.buildChatUrl(baseUrl);
    // 流式下不强制 response_format：JSON 模式可能把流式内容替换为空格，
    // 导致正文解析失败后再次走非流式重试，think 也会拖到结束后才显示。
    const body: MusicDeepSeekRequestBody = MusicRecommendationService.buildRequestBody(
      model, messages, false, true, RECOMMEND_REASONING_EFFORT, RECOMMEND_MAX_TOKENS, true);
    MusicLogger.info(RECOMMEND_TAG, 'stream start url=' + url + ' model=' + model +
      ' bodyBytes=' + JSON.stringify(body).length);
    const headers: Record<string, string> = {
      'Content-Type': 'application/json',
      'Accept': 'text/event-stream',
      'Accept-Encoding': 'identity',
      'Cache-Control': 'no-cache',
      'Authorization': 'Bearer ' + apiKey
    };
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.POST,
      header: headers,
      extraData: JSON.stringify(body),
      connectTimeout: 20000,
      readTimeout: 300000,
      usingProtocol: http.HttpProtocol.HTTP1_1
    };
    const request = http.createHttp();
    guard.bind((): void => {
      request.destroy();
    });
    const streamStartedAt = Date.now();
    const state = new MusicStreamState();
    // 必须使用带 stream 的 decoder，避免中文 UTF-8 字符被网络分片截断
    const decoder = util.TextDecoder.create('utf-8');
    let lastProgressAt = 0;
    let finished = false;
    let finishResolver: (() => void) | undefined = undefined;
    const finishPromise: Promise<void> = new Promise<void>((resolve) => {
      finishResolver = (): void => {
        resolve();
      };
    });
    const markFinished = (): void => {
      if (finished) {
        return;
      }
      finished = true;
      if (finishResolver !== undefined) {
        const resolver = finishResolver;
        finishResolver = undefined;
        resolver();
      }
    };
    const emitProgress = (): void => {
      const now = Date.now();
      if (now - lastProgressAt < 80) {
        return;
      }
      lastProgressAt = now;
      // 实时框显示完整思考内容并滚动到底部；没有思考的模型才退回显示正文增量
      const contentTail = state.content.length > 2000
        ? state.content.substring(state.content.length - 2000) : state.content;
      const live = state.reasoning.length > 0 ? state.reasoning : contentTail;
      if (live.length > 0) {
        onProgress(live);
      }
    };
    const handleSseText = (chunk: string): void => {
      state.pending = state.pending + chunk;
      const blocks: string[] = state.pending.split('\n\n');
      const tail = blocks.pop();
      state.pending = tail !== undefined ? tail : '';
      for (let i = 0; i < blocks.length; i++) {
        const lines: string[] = blocks[i].split('\n');
        for (let l = 0; l < lines.length; l++) {
          const line = lines[l].trim();
          if (!line.startsWith('data:')) {
            continue;
          }
          const payloadText = line.substring(5).trim();
          if (payloadText.length === 0) {
            continue;
          }
          if (payloadText === '[DONE]') {
            markFinished();
            continue;
          }
          try {
            const payload = JSON.parse(payloadText) as MusicStreamPayload;
            if (payload.usage !== undefined) {
              state.promptTokens = payload.usage.prompt_tokens;
              state.completionTokens = payload.usage.completion_tokens;
              state.totalTokens = payload.usage.total_tokens;
            }
            if (payload.choices !== undefined && payload.choices.length > 0) {
              const choice = payload.choices[0];
              const delta = choice.delta;
              if (delta !== undefined) {
                // SSE 增量里未使用的字段经常是 null，直接拼接会得到字符串 "null"
                if (typeof delta.reasoning_content === 'string' && delta.reasoning_content.length > 0) {
                  state.reasoning = state.reasoning + delta.reasoning_content;
                  guard.touch();
                }
                if (typeof delta.content === 'string' && delta.content.length > 0) {
                  state.content = state.content + delta.content;
                  guard.touch();
                }
              }
              if (typeof choice.finish_reason === 'string' && choice.finish_reason.length > 0) {
                state.finishReason = choice.finish_reason;
              }
            }
          } catch (error) {
            // ignore malformed chunk
          }
        }
      }
    };
    const onData = (data: ArrayBuffer): void => {
      // 只要流里还有任何数据（think、正文、role/usage、心跳）就刷新活动时间；
      // 只有连续 10 秒完全收不到数据才中止，不需要因为全量曲库提示词放宽窗口。
      guard.touch();
      try {
        // stream:true 让 decoder 自己缓存被截断的多字节字符，下一次分片再拼接
        const text = decoder.decodeToString(new Uint8Array(data), { stream: true });
        const normalized = text.split('\r').join('');
        state.raw = state.raw + normalized;
        handleSseText(normalized);
        emitProgress();
      } catch (error) {
        MusicLogger.warn(RECOMMEND_TAG, 'parse stream chunk failed');
      }
    };
    const onEnd = (): void => {
      markFinished();
    };
    request.on('dataReceive', onData);
    request.on('dataEnd', onEnd);
    try {
      // requestInStream 才会在接收过程中持续触发 dataReceive；普通 request 会等整包结束
      const outcome = new MusicStreamOutcome();
      const run = async (): Promise<void> => {
        try {
          outcome.code = await request.requestInStream(url, options);
        } catch (error) {
          outcome.error = error instanceof Error ? error : new Error('' + error);
        }
      };
      await Promise.race([run(), guard.stallPromise]);
      if (guard.stalled) {
        throw new Error(LLM_STALL_FLAG);
      }
      if (outcome.error !== undefined) {
        throw new Error(outcome.error.message);
      }
      const code = outcome.code;
      MusicLogger.info(RECOMMEND_TAG, 'stream completed code=' + code +
        ' elapsed=' + (Date.now() - streamStartedAt) +
        ' reasoning=' + state.reasoning.length +
        ' content=' + state.content.length);
      if (code !== 200) {
        await MusicRecommendationService.waitForFinishOrTimeout(finishPromise, 1500);
        const detail = state.raw.length > 0 ? ': ' + state.raw.substring(0, 500) : '';
        throw new Error('HTTP ' + code + detail);
      }
      await Promise.race([finishPromise, guard.stallPromise]);
      if (guard.stalled) {
        throw new Error(LLM_STALL_FLAG);
      }
    } finally {
      request.off('dataReceive', onData);
      request.off('dataEnd', onEnd);
      request.destroy();
    }
    // 少数网关最后一帧没有以空行结尾，补一次解析，避免丢掉尾部内容
    if (state.pending.length > 0 && state.pending.indexOf('data:') >= 0) {
      handleSseText('\n\n');
    }
    lastProgressAt = 0;
    emitProgress();

    // 兜底：网关忽略 stream 参数时，整包可能是完整 SSE 文本或普通 JSON
    if (state.content.length === 0 && state.reasoning.length === 0 && state.raw.length > 0) {
      if (state.raw.indexOf('data:') >= 0) {
        MusicRecommendationService.consumeSseText(state, state.raw);
      }
      if (state.content.length === 0) {
        try {
          const parsed = JSON.parse(state.raw) as MusicDeepSeekResponse;
          if (parsed.choices !== undefined && parsed.choices.length > 0) {
            const message = parsed.choices[0].message;
            state.content = typeof message.content === 'string' ? message.content : '';
            state.reasoning = typeof message.reasoning_content === 'string'
              ? message.reasoning_content : '';
            state.finishReason = typeof parsed.choices[0].finish_reason === 'string'
              ? parsed.choices[0].finish_reason : '';
          }
        } catch (error) {
          // keep empty content, caller will retry non-stream
        }
      }
    }
    const result = new MusicChatResult();
    result.content = state.content;
    result.reasoning = state.reasoning;
    result.finishReason = state.finishReason;
    result.promptTokens = state.promptTokens;
    result.completionTokens = state.completionTokens;
    result.totalTokens = state.totalTokens;
    return result;
  }

  private static consumeSseText(state: MusicStreamState, text: string): void {
    const normalized = text.split('\r').join('');
    const blocks: string[] = normalized.split('\n\n');
    for (let i = 0; i < blocks.length; i++) {
      const lines: string[] = blocks[i].split('\n');
      for (let l = 0; l < lines.length; l++) {
        const line = lines[l].trim();
        if (!line.startsWith('data:')) {
          continue;
        }
        const payloadText = line.substring(5).trim();
        if (payloadText.length === 0 || payloadText === '[DONE]') {
          continue;
        }
        try {
          const payload = JSON.parse(payloadText) as MusicStreamPayload;
          if (payload.usage !== undefined) {
            state.promptTokens = payload.usage.prompt_tokens;
            state.completionTokens = payload.usage.completion_tokens;
            state.totalTokens = payload.usage.total_tokens;
          }
          if (payload.choices !== undefined && payload.choices.length > 0) {
            const choice = payload.choices[0];
            const delta = choice.delta;
            if (delta !== undefined) {
              if (typeof delta.reasoning_content === 'string' && delta.reasoning_content.length > 0) {
                state.reasoning = state.reasoning + delta.reasoning_content;
              }
              if (typeof delta.content === 'string' && delta.content.length > 0) {
                state.content = state.content + delta.content;
              }
            }
            if (typeof choice.finish_reason === 'string' && choice.finish_reason.length > 0) {
              state.finishReason = choice.finish_reason;
            }
          }
        } catch (error) {
          // ignore malformed chunk
        }
      }
    }
  }

  static async recommendLocal(options?: MusicRecommendOptions): Promise<MusicRecommendationResult> {
    const allSongs: MusicSongInfo[] = await MusicSongDao.queryAll();
    if (allSongs.length === 0) {
      throw new Error('本地暂无歌曲，请先导入歌曲');
    }
    const opts = options !== undefined ? options : new MusicRecommendOptions();
    return await MusicRecommendationService.localFallback(
      allSongs, '小艺 · 已根据你的本机听歌偏好生成推荐', '小艺', opts.count);
  }

  private static async localFallback(allSongs: MusicSongInfo[], notice: string,
    providerLabel: string, count: number): Promise<MusicRecommendationResult> {
    const topArtists: MusicArtistStat[] = await MusicHistoryDao.topArtists(8);
    const artistNames: string[] = [];
    for (let i = 0; i < topArtists.length; i++) {
      artistNames.push(topArtists[i].artist);
    }

    // 近 7 天播放次数：听得越多的歌越不推荐，避免腻
    const recentCount: Map<number, number> = new Map<number, number>();
    try {
      const recentEntries: MusicHistoryEntry[] = await MusicHistoryDao.recentEntries(HISTORY_PROMPT_LIMIT * 8);
      const cutoff = Date.now() - HISTORY_ATTACHMENT_DAYS * 24 * 3600 * 1000;
      for (let i = 0; i < recentEntries.length; i++) {
        if (recentEntries[i].playedAt < cutoff) {
          continue;
        }
        const stored = recentCount.get(recentEntries[i].songId);
        recentCount.set(recentEntries[i].songId, (stored === undefined ? 0 : stored) + 1);
      }
    } catch (error) {
      MusicLogger.warn(RECOMMEND_TAG, 'load recent counts failed');
    }

    const familiarPool: MusicSongInfo[] = [];
    const others: MusicSongInfo[] = [];
    for (let i = 0; i < allSongs.length; i++) {
      const s = allSongs[i];
      if (artistNames.indexOf(s.artist) >= 0) {
        familiarPool.push(s);
      } else {
        others.push(s);
      }
    }
    familiarPool.sort((a: MusicSongInfo, b: MusicSongInfo): number => {
      const countA = recentCount.get(a.id);
      const countB = recentCount.get(b.id);
      const penaltyA = (countA === undefined ? 0 : countA) * 3;
      const penaltyB = (countB === undefined ? 0 : countB) * 3;
      return (MusicRecommendationService.fallbackScore(b, artistNames) - penaltyB) -
        (MusicRecommendationService.fallbackScore(a, artistNames) - penaltyA);
    });

    const result = new MusicRecommendationResult();
    result.summary = notice;
    result.fromLocal = true;
    result.provider = providerLabel;
    result.model = '本机引擎（离线）';
    const items: MusicRecommendationItem[] = [];
    const target = allSongs.length < count ? allSongs.length : count;
    const familiarLimit = target > 0 ? Math.max(1, Math.floor(target / 2)) : 0;
    const perArtist: Map<string, number> = new Map<string, number>();
    const usedIds: Set<number> = new Set<number>();

    // 一半来自常听艺术家，但：同一艺术家最多 2 首；近 7 天已听 2 次以上的跳过
    for (let i = 0; i < familiarPool.length && items.length < familiarLimit; i++) {
      const s = familiarPool[i];
      const recent = recentCount.get(s.id);
      if (recent !== undefined && recent >= 2) {
        continue;
      }
      const key = s.artist.length > 0 ? s.artist : '未知';
      const stored = perArtist.get(key);
      const used = stored === undefined ? 0 : stored;
      if (used >= 2) {
        continue;
      }
      perArtist.set(key, used + 1);
      usedIds.add(s.id);
      const rec = new MusicRecommendationItem();
      rec.songId = s.id;
      rec.title = s.title;
      rec.artist = s.artist;
      rec.album = s.album;
      rec.reason = '你常听的艺术家 ' + s.artist;
      items.push(rec);
    }

    // 另一半从其余歌曲中随机探索，同样每个艺术家最多 2 首
    if (items.length < target) {
      const pool: MusicSongInfo[] = [];
      for (let i = 0; i < others.length; i++) {
        if (!usedIds.has(others[i].id)) {
          pool.push(others[i]);
        }
      }
      const extra = MusicRecommendationService.diversifiedPick(pool, target - items.length, perArtist);
      for (let i = 0; i < extra.length; i++) {
        const s = extra[i];
        usedIds.add(s.id);
        const rec = new MusicRecommendationItem();
        rec.songId = s.id;
        rec.title = s.title;
        rec.artist = s.artist;
        rec.album = s.album;
        rec.reason = '为你推荐的新鲜歌曲';
        items.push(rec);
      }
    }

    // 极端情况下（艺术家过少）补齐剩余数量
    if (items.length < target) {
      const remaining: MusicSongInfo[] = [];
      for (let i = 0; i < allSongs.length; i++) {
        if (!usedIds.has(allSongs[i].id)) {
          remaining.push(allSongs[i]);
        }
      }
      const extra = MusicRecommendationService.shuffledPick(remaining, target - items.length);
      for (let i = 0; i < extra.length; i++) {
        const s = extra[i];
        const rec = new MusicRecommendationItem();
        rec.songId = s.id;
        rec.title = s.title;
        rec.artist = s.artist;
        rec.album = s.album;
        rec.reason = '你可能想再听一次';
        items.push(rec);
      }
    }

    result.items = items;
    MusicLogger.info(RECOMMEND_TAG, 'local fallback with ' + items.length + ' items (diversified)');
    return result;
  }

  private static fallbackScore(song: MusicSongInfo, artistNames: string[]): number {
    if (artistNames.indexOf(song.artist) >= 0) {
      return song.playCount * 2 + 4;
    }
    return song.playCount * 2;
  }
}
