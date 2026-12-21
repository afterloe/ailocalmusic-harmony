import { common, Want, AgentExtensionAbility } from '@kit.AbilityKit';
import {
  RequestContext,
  createA2AServer,
  Server,
  TaskState,
  Role,
  OnDataCallback,
  Part,
  Message,
  TaskStatus,
  TaskArtifactParam
} from '@kit.AgentFrameworkKit';
import { MusicExtensionContextHolder } from '../common/MusicExtensionContextHolder';
import { MusicConstants } from '../common/MusicConstants';
import { MusicLogger } from '../common/MusicLogger';
import { MusicSongDao } from '../db/MusicSongDao';
import { MusicRecommendResultDao } from '../db/MusicRecommendResultDao';
import { MusicRecommendStoreData } from '../model/MusicRecommendStore';
import {
  MusicRecommendationItem,
  MusicRecommendationResult,
  MusicRecommendOptions
} from '../model/MusicRecommendation';
import { MusicSongInfo } from '../model/MusicSongInfo';
import { MusicRecommendationService } from '../service/MusicRecommendationService';

const AGENT_TAG: string = 'MusicAgentAbility';
const DEFAULT_RECOMMEND_COUNT: number = 20;
const MAX_RECOMMEND_COUNT: number = 50;

class AgentSongItem {
  id: number = 0;
  title: string = '';
  artist: string = '';
  album: string = '';
  duration: number = 0;
  favorite: boolean = false;
  playCount: number = 0;
}

class AgentLocalSongsPayload {
  total: number = 0;
  items: AgentSongItem[] = [];
}

class AgentRecommendItem {
  songId: number = -1;
  title: string = '';
  artist: string = '';
  album: string = '';
  reason: string = '';
}

class AgentRecommendPayload {
  summary: string = '';
  provider: string = '';
  items: AgentRecommendItem[] = [];
}

class AgentChipItem {
  text: string = '';
  reply: string = '';
}

class AgentChipsPayload {
  suggestionCandidates: AgentChipItem[] = [];
}

class AgentRawItem {
  id?: number;
  songId?: number;
  title?: string;
  artist?: string;
  album?: string;
  reason?: string;
}

class AgentRawPayload {
  summary?: string;
  provider?: string;
  tags?: string[];
  items?: AgentRawItem[];
}

export default class MusicAgentAbility extends AgentExtensionAbility {
  private server: Server | null = null;

  onCreate(want: Want): void {
    let context: common.Context | undefined = this.context;
    if (context === undefined) {
      context = getContext(this);
    }
    MusicLogger.info(AGENT_TAG, 'onCreate, context=' + (context === undefined ? 'undefined' : 'ok'));
    if (context !== undefined) {
      MusicExtensionContextHolder.setContext(context);
    }
    MusicLogger.info(AGENT_TAG, 'holder=' + (MusicExtensionContextHolder.hasContext() ? 'ok' : 'empty'));
    if (this.context !== undefined) {
      try {
        const card = this.context.agentCard;
        MusicLogger.info(AGENT_TAG, 'agentCard=' + (card === undefined ? 'undefined' : 'ok'));
        this.server = createA2AServer(card, this.agentOnData, want);
        MusicLogger.info(AGENT_TAG, 'A2A server created');
      } catch (error) {
        const message = error instanceof Error ? error.message : String(error);
        MusicLogger.error(AGENT_TAG, 'create A2A server failed: ' + message);
      }
    } else {
      MusicLogger.warn(AGENT_TAG, 'agent context unavailable, A2A server not created');
    }
    if (MusicExtensionContextHolder.hasContext()) {
      MusicSongDao.count().then((count: number) => {
        MusicLogger.info(AGENT_TAG, 'agent db ready, songs=' + count);
      }).catch((error: Error) => {
        MusicLogger.error(AGENT_TAG, 'agent db failed: ' + error.message);
      });
    }
  }

  onConnect(want: Want, proxy: common.AgentHostProxy): void {
    if (this.context !== undefined) {
      MusicExtensionContextHolder.setContext(this.context);
      if (this.server === null) {
        try {
          this.server = createA2AServer(this.context.agentCard, this.agentOnData, want);
          MusicLogger.info(AGENT_TAG, 'A2A server created on connect');
        } catch (error) {
          const message = error instanceof Error ? error.message : String(error);
          MusicLogger.error(AGENT_TAG, 'create A2A server on connect failed: ' + message);
        }
      }
    }
    this.server?.start();
  }

  onData(proxy: common.AgentHostProxy, data: string): void {
    this.server?.onMessage(data, (response: string) => {
      try {
        proxy.sendData(response);
      } catch (error) {
        MusicLogger.warn(AGENT_TAG, 'send A2A response failed: ' + JSON.stringify(error));
      }
    });
  }

  onDisconnect(want: Want, proxy: common.AgentHostProxy): void {
    this.server?.stop();
  }

  onDestroy(): void {
    this.server?.stop();
  }

  private agentOnData: OnDataCallback = (method: string, context: RequestContext): void => {
    const taskId = context.getTaskId();
    if (taskId === undefined || taskId.length === 0) {
      MusicLogger.warn(AGENT_TAG, 'task id missing');
      return;
    }
    if (method === 'Cancel') {
      this.updateStatus(taskId, TaskState.CANCELED, '已取消');
      return;
    }
    if (method === 'PerceptionSuggest') {
      this.handlePerceptionSuggest(taskId);
      return;
    }
    if (method !== 'Execute') {
      MusicLogger.warn(AGENT_TAG, 'unsupported method: ' + method);
      return;
    }
    this.handleExecute(taskId, context).catch((error: Error) => {
      MusicLogger.error(AGENT_TAG, 'execute failed: ' + error.message);
      this.updateStatus(taskId, TaskState.FAILED, '处理失败：' + error.message);
    });
  };

  private async handleExecute(taskId: string, context: RequestContext): Promise<void> {
    const userInput: string = this.extractInput(context);
    const metadataText: string = JSON.stringify(context.getMetadata());
    MusicLogger.info(AGENT_TAG, 'execute input=' + userInput + ' meta=' + metadataText);
    this.updateStatus(taskId, TaskState.WORKING, '正在读取本地音乐库…');
    const intent = this.detectIntent(userInput, metadataText);
    if (intent === 'save') {
      await this.saveRecommendations(taskId, userInput);
      return;
    }
    if (intent === 'songs') {
      await this.sendLocalSongs(taskId);
      return;
    }
    await this.recommend(taskId, userInput);
  }

  private extractInput(context: RequestContext): string {
    let input = context.getUserInput();
    const message = context.getMessage();
    if (message === undefined || message.parts.length === 0) {
      return input;
    }
    for (let i = 0; i < message.parts.length; i++) {
      const part = message.parts[i];
      if (part.text !== undefined && part.text.length > 0) {
        input = input + '\n' + part.text;
      }
      if (part.raw !== undefined && part.raw.length > 0) {
        input = input + '\n' + part.raw;
      }
      if (typeof part.data === 'string') {
        input = input + '\n' + part.data;
      } else if (typeof part.data === 'object' && part.data !== null) {
        input = input + '\n' + JSON.stringify(part.data);
      }
    }
    return input;
  }

  private detectIntent(userInput: string, metadataText: string): string {
    const input = userInput.trim();
    const meta = metadataText.toLowerCase();
    if (meta.includes('save_recommendations') || input.includes('保存') ||
      input.includes('写入') || input.includes('存到')) {
      return 'save';
    }
    if (input.startsWith('{') && input.includes('"items"')) {
      return 'save';
    }
    if (meta.includes('recommend_songs') || input.includes('推荐') ||
      input.includes('来点') || input.includes('听什么') || input.includes('换一批') ||
      input.includes('挑几首')) {
      return 'recommend';
    }
    if (meta.includes('local_songs') || input.includes('本地') ||
      input.includes('歌单') || input.includes('歌曲列表') || input.includes('有哪些歌') ||
      input.includes('列一下') || input.includes('读取')) {
      return 'songs';
    }
    return 'recommend';
  }

  private async sendLocalSongs(taskId: string): Promise<void> {
    const songs: MusicSongInfo[] = await MusicSongDao.queryAll();
    const payload = new AgentLocalSongsPayload();
    payload.total = songs.length;
    const items: AgentSongItem[] = [];
    for (let i = 0; i < songs.length; i++) {
      const song = songs[i];
      const item = new AgentSongItem();
      item.id = song.id;
      item.title = song.title;
      item.artist = song.artist;
      item.album = song.album;
      item.duration = song.duration;
      item.favorite = song.favorite;
      item.playCount = song.playCount;
      items.push(item);
    }
    payload.items = items;
    this.addJsonArtifact(taskId, 'local-songs', payload);
    this.updateStatus(taskId, TaskState.COMPLETED, '已获取本地歌曲 ' + songs.length + ' 首');
  }

  private async recommend(taskId: string, userInput: string): Promise<void> {
    const options = new MusicRecommendOptions();
    options.count = this.parseCount(userInput);
    options.theme = this.parseTheme(userInput);
    let result = new MusicRecommendationResult();
    try {
      result = await MusicRecommendationService.recommendLocal(options);
    } catch (error) {
      MusicLogger.warn(AGENT_TAG, 'local recommend failed');
      result = await MusicRecommendationService.recommend(options);
    }
    result.provider = '小艺';
    if (result.summary.length === 0) {
      result.summary = '小艺根据你的听歌偏好挑选了这些本地歌曲';
    }
    await this.persistRecommendation(result);

    const payload = new AgentRecommendPayload();
    payload.summary = result.summary;
    payload.provider = result.provider;
    const items: AgentRecommendItem[] = [];
    for (let i = 0; i < result.items.length; i++) {
      const source = result.items[i];
      const item = new AgentRecommendItem();
      item.songId = source.songId;
      item.title = source.title;
      item.artist = source.artist;
      item.album = source.album;
      item.reason = source.reason;
      items.push(item);
    }
    payload.items = items;
    this.addJsonArtifact(taskId, 'recommendations', payload);
    this.updateStatus(taskId, TaskState.COMPLETED,
      '已生成并写入 AI 推荐，共 ' + result.items.length + ' 首');
  }

  private async saveRecommendations(taskId: string, userInput: string): Promise<void> {
    const jsonText = this.extractJson(userInput);
    if (jsonText.length === 0) {
      this.updateStatus(taskId, TaskState.FAILED, '未找到推荐 JSON，无法写入 AI 推荐');
      return;
    }
    const raw = JSON.parse(jsonText) as AgentRawPayload;
    const rawItems = raw.items;
    if (rawItems === undefined || rawItems.length === 0) {
      this.updateStatus(taskId, TaskState.FAILED, '推荐 JSON 中没有 items');
      return;
    }
    const result = new MusicRecommendationResult();
    result.provider = raw.provider !== undefined ? raw.provider : '小艺';
    result.summary = raw.summary !== undefined ? raw.summary : '小艺为你保存的推荐';
    // 小艺按同一套提示词返回 tags，保存时一并带上
    result.tags = MusicRecommendationService.sanitizeTags(raw.tags);
    const items: MusicRecommendationItem[] = [];
    const used: Set<number> = new Set<number>();
    for (let i = 0; i < rawItems.length; i++) {
      const rawItem = rawItems[i];
      const song = await this.resolveSong(rawItem);
      if (song === undefined || used.has(song.id)) {
        continue;
      }
      used.add(song.id);
      const item = new MusicRecommendationItem();
      item.songId = song.id;
      item.title = song.title;
      item.artist = song.artist;
      item.album = song.album;
      item.reason = rawItem.reason !== undefined ? rawItem.reason : '小艺推荐';
      items.push(item);
    }
    if (items.length === 0) {
      this.updateStatus(taskId, TaskState.FAILED, '推荐中的歌曲均不在本地音乐库');
      return;
    }
    result.items = MusicRecommendationService.spreadByArtist(items);
    await this.persistRecommendation(result);
    this.updateStatus(taskId, TaskState.COMPLETED,
      '已写入 AI 推荐，共 ' + items.length + ' 首');
  }

  private async resolveSong(rawItem: AgentRawItem): Promise<MusicSongInfo | undefined> {
    let id = -1;
    if (rawItem.songId !== undefined && typeof rawItem.songId === 'number') {
      id = rawItem.songId;
    } else if (rawItem.id !== undefined && typeof rawItem.id === 'number') {
      id = rawItem.id;
    }
    if (id >= 0) {
      const song = await MusicSongDao.getById(id);
      if (song !== undefined) {
        return song;
      }
    }
    const title = rawItem.title;
    if (title === undefined || title.length === 0) {
      return undefined;
    }
    const artist = rawItem.artist;
    const candidates = await MusicSongDao.search(title);
    for (let i = 0; i < candidates.length; i++) {
      const candidate = candidates[i];
      if (candidate.title !== title) {
        continue;
      }
      if (artist !== undefined && artist.length > 0 && candidate.artist !== artist) {
        continue;
      }
      return candidate;
    }
    return candidates.length > 0 ? candidates[0] : undefined;
  }

  private async persistRecommendation(result: MusicRecommendationResult): Promise<void> {
    const data = new MusicRecommendStoreData();
    data.payload = JSON.stringify(result);
    data.provider = result.provider;
    data.promptTokens = result.promptTokens;
    data.completionTokens = result.completionTokens;
    data.totalTokens = result.totalTokens;
    data.updatedAt = Date.now();
    await MusicRecommendResultDao.save(data);
    try {
      const current = AppStorage.get<number>(MusicConstants.KEY_RECOMMEND_VERSION);
      AppStorage.setOrCreate(MusicConstants.KEY_RECOMMEND_VERSION,
        (current === undefined ? 0 : current) + 1);
    } catch (error) {
      MusicLogger.warn(AGENT_TAG, 'bump recommend version failed');
    }
  }

  private handlePerceptionSuggest(taskId: string): void {
    const payload = new AgentChipsPayload();
    const first = new AgentChipItem();
    first.text = '推荐 20 首歌';
    first.reply = '根据我的听歌偏好推荐20首歌';
    const second = new AgentChipItem();
    second.text = '我的本地歌曲';
    second.reply = '列出我的本地歌曲';
    const third = new AgentChipItem();
    third.text = '换一批新鲜推荐';
    third.reply = '推荐一些我最近没怎么听过的歌';
    payload.suggestionCandidates = [first, second, third];
    this.addJsonArtifact(taskId, 'chips', payload);
    this.updateStatus(taskId, TaskState.COMPLETED,
      '你可以这样问我：推荐20首歌 / 列出我的本地歌曲');
  }

  private addJsonArtifact(taskId: string,
    id: string,
    data: AgentLocalSongsPayload | AgentRecommendPayload | AgentChipsPayload): void {
    const part: Part = { mediaType: 'application/json', data: data };
    const param: TaskArtifactParam = {
      artifactId: 'artifact-' + id + '-' + this.uuid(),
      parts: [part],
      append: false,
      lastChunk: true
    };
    this.server?.addArtifact(taskId, param);
  }

  private updateStatus(taskId: string, state: TaskState, text: string): void {
    const part: Part = { mediaType: 'text/plain', text: text };
    const message: Message = {
      messageId: this.uuid(),
      role: Role.AGENT,
      parts: [part]
    };
    const status: TaskStatus = { state: state, message: message };
    this.server?.updateStatus(taskId, status);
  }

  private parseCount(userInput: string): number {
    const match = userInput.match(/(\d+)\s*首/);
    if (match !== null && match.length > 1) {
      const value = parseInt(match[1], 10);
      if (!Number.isNaN(value)) {
        return Math.max(1, Math.min(MAX_RECOMMEND_COUNT, value));
      }
    }
    return DEFAULT_RECOMMEND_COUNT;
  }

  private parseTheme(userInput: string): string {
    const markers: string[] = ['主题：', '主题:', '风格：', '风格:'];
    for (let i = 0; i < markers.length; i++) {
      const index = userInput.indexOf(markers[i]);
      if (index >= 0) {
        const rest = userInput.substring(index + markers[i].length).trim();
        if (rest.length > 0) {
          return rest;
        }
      }
    }
    return '';
  }

  private extractJson(text: string): string {
    const start = text.indexOf('{');
    const end = text.lastIndexOf('}');
    if (start >= 0 && end > start) {
      return text.substring(start, end + 1);
    }
    return '';
  }

  private uuid(): string {
    const hex = '0123456789abcdef';
    let out = '';
    for (let i = 0; i < 36; i++) {
      if (i === 8 || i === 13 || i === 18 || i === 23) {
        out = out + '-';
      } else if (i === 14) {
        out = out + '4';
      } else if (i === 19) {
        out = out + hex.charAt(8 + Math.floor(Math.random() * 4));
      } else {
        out = out + hex.charAt(Math.floor(Math.random() * 16));
      }
    }
    return out;
  }
}
