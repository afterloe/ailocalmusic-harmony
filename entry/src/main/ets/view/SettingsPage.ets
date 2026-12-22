import { MusicSkin, MusicSkinPalette } from '../common/MusicSkin';
import { MusicSettingsStore } from '../service/MusicSettingsStore';
import { MusicScanService, MusicScanSummary } from '../service/MusicScanService';
import { MusicRecommendationService } from '../service/MusicRecommendationService';
import { MusicRecommendationResult } from '../model/MusicRecommendation';
import { MusicSongDao } from '../db/MusicSongDao';
import { MusicHistoryDao } from '../db/MusicHistoryDao';
import { MusicHistoryEntry, MusicHistoryDayGroup } from '../model/MusicHistoryEntry';
import { MusicPlayerService } from '../service/MusicPlayerService';
import { MusicSoundEffectUtil, MusicSoundPreset, MusicSoundPresetInfo } from '../model/MusicSoundEffect';
import { MusicRecommendResultDao } from '../db/MusicRecommendResultDao';
import { MusicTokenUsageDao } from '../db/MusicTokenUsageDao';
import { MusicTokenUsageDay } from '../model/MusicTokenUsage';
import { MusicAppContextHolder } from '../common/MusicAppContextHolder';
import { MusicConstants } from '../common/MusicConstants';
import { MusicLogger } from '../common/MusicLogger';
import { MusicIcon, MusicIconKind } from './components/MusicIcons';

@Component
export struct SettingsPage {
  @StorageProp('app_skin') appSkin: number = 0;
  @Consume('navStack') navStack: NavPathStack;
  @State apiKey: string = '';
  @State model: string = MusicConstants.DEFAULT_MODEL;
  @State modelCustom: boolean = false;
  @State customModel: string = '';
  /** 接口实时查询到的可用模型（GET /models），不写死 */
  @State availableModels: string[] = [];
  @State modelsLoading: boolean = false;
  @State modelsError: string = '';
  @State aiExpanded: boolean = false;
  @State usageTotal: number = 0;
  @State usagePrompt: number = 0;
  @State usageCompletion: number = 0;
  /** 近 7 天每天的 token 消耗，用于 AI 推荐模型卡片里的柱状图 */
  @State tokenDays: MusicTokenUsageDay[] = [];
  @State testing: boolean = false;
  /** AI 推荐顺带生成的听歌口味标签，随最近一次推荐结果更新 */
  @State aiTags: string[] = [];
  @State effectEnabled: boolean = true;
  @State soundPreset: number = 0;
  @State provider: string = 'deepseek';
  @State keyConfigured: boolean = false;
  /** 近 7 天最常听的歌手及其播放次数，用于「常听」标签和右上角角标 */
  @State topArtist: string = '';
  @State topArtistPlays: number = 0;
  @State songTotal: number = 0;
  @State playsTotal: number = 0;
  @State historyExpanded: boolean = false;
  @State historySort: number = 0;
  @State historyEntries: MusicHistoryEntry[] = [];
  @State historyGroups: MusicHistoryDayGroup[] = [];
  @State scanFolders: string[] = [];
  /** 当前系统是否支持文件夹选择；不支持时改为多选歌曲文件导入 */
  @State folderSelectable: boolean = true;
  @StorageLink('app_top_inset') topInset: number = 0;
  @StorageLink('app_bottom_inset') bottomInset: number = 0;
  @StorageLink('app_songs_version') @Watch('onSongsChanged') songsVersion: number = 0;
  @StorageLink('app_recommend_version') @Watch('onRecommendChanged') recommendVersion: number = 0;
  @StorageLink('app_history_version') @Watch('onHistoryChanged') historyVersion: number = 0;
  private historyLoadSeq: number = 0;
  private overviewLoadSeq: number = 0;
  /** 当前听歌历史签名（总播放次数:最近播放时间），与上次生成标签时的签名比对判断是否过期 */
  private historySig: string = '';
  private lastTagsSig: string = '';
  private lastTagsAt: number = 0;
  private tagsRefreshing: boolean = false;
  private tagsLoaded: boolean = false;

  aboutToAppear(): void {
    this.folderSelectable = MusicScanService.supportsFolderSelection();
    this.loadSettings();
    // 先读回持久化标签再查概览，避免首次进入时误判标签过期而重复请求模型
    this.loadTasteTags().then(() => {
      this.loadOverview();
    });
    this.loadUsage();
  }

  onSongsChanged(): void {
    this.loadOverview();
  }

  onRecommendChanged(): void {
    this.loadUsage();
    // 推荐结果里顺带生成了口味标签（已综合曲库与历史），同步为最新标签
    this.syncTagsFromRecommendation();
  }

  onHistoryChanged(): void {
    // 播放历史/次数变化时同时刷新概览统计、历史列表和 AI 标签
    this.loadOverview();
  }

  private toggleHistoryExpanded(): void {
    this.historyExpanded = !this.historyExpanded;
    if (this.historyExpanded) {
      // 展开时重新查库，保证刚播放的歌曲和次数是最新的
      this.loadHistory();
    }
  }

  private async loadUsage(): Promise<void> {
    try {
      const stored = await MusicRecommendResultDao.load();
      if (stored !== undefined) {
        this.usageTotal = stored.totalTokens;
        this.usagePrompt = stored.promptTokens;
        this.usageCompletion = stored.completionTokens;
      }
      this.tokenDays = await MusicTokenUsageDao.recentDays(7);
    } catch (error) {
      MusicLogger.warn('SettingsPage', 'load usage failed');
    }
  }

  /** 读取持久化的口味标签与上次生成时的历史签名 */
  private async loadTasteTags(): Promise<void> {
    try {
      this.lastTagsSig = await MusicSettingsStore.getString(MusicConstants.PREF_TASTE_TAGS_SIG, '');
      this.lastTagsAt = await MusicSettingsStore.getNumber(MusicConstants.PREF_TASTE_TAGS_AT, 0);
      const raw = await MusicSettingsStore.getString(MusicConstants.PREF_TASTE_TAGS, '');
      let tags: string[] = [];
      if (raw.length > 0) {
        tags = MusicRecommendationService.sanitizeTags(JSON.parse(raw) as string[]);
      }
      if (tags.length === 0) {
        // 升级兼容：旧版本没有单独存标签，先用最近一次推荐结果里的标签展示
        const stored = await MusicRecommendResultDao.load();
        if (stored !== undefined && stored.payload.length > 0) {
          const parsed = JSON.parse(stored.payload) as MusicRecommendationResult;
          tags = MusicRecommendationService.sanitizeTags(parsed.tags);
        }
      }
      this.aiTags = tags;
    } catch (error) {
      MusicLogger.warn('SettingsPage', 'load taste tags failed');
    }
    this.tagsLoaded = true;
  }

  /** 把最新推荐结果里的标签写成当前口味标签，并记录生成时的历史签名 */
  private async syncTagsFromRecommendation(): Promise<void> {
    try {
      const stored = await MusicRecommendResultDao.load();
      if (stored === undefined || stored.payload.length === 0) {
        return;
      }
      const parsed = JSON.parse(stored.payload) as MusicRecommendationResult;
      const tags = MusicRecommendationService.sanitizeTags(parsed.tags);
      if (tags.length === 0) {
        return;
      }
      this.aiTags = tags;
      this.lastTagsAt = Date.now();
      await MusicSettingsStore.setString(MusicConstants.PREF_TASTE_TAGS, JSON.stringify(tags));
      await MusicSettingsStore.setNumber(MusicConstants.PREF_TASTE_TAGS_AT, this.lastTagsAt);
      if (this.historySig.length > 0) {
        this.lastTagsSig = this.historySig;
        await MusicSettingsStore.setString(MusicConstants.PREF_TASTE_TAGS_SIG, this.lastTagsSig);
      }
    } catch (error) {
      MusicLogger.warn('SettingsPage', 'sync recommend tags failed');
    }
  }

  /** 历史有变化且超过冷却期时，让 AI 依据最近听歌历史重新总结口味标签 */
  private maybeRefreshTasteTags(): void {
    if (!this.tagsLoaded || this.tagsRefreshing || this.historySig.length === 0) {
      return;
    }
    if (this.historySig === this.lastTagsSig) {
      return;
    }
    if (this.lastTagsAt > 0 && Date.now() - this.lastTagsAt < MusicConstants.TASTE_TAGS_COOLDOWN_MS) {
      return;
    }
    this.tagsRefreshing = true;
    this.refreshTasteTags();
  }

  private async refreshTasteTags(): Promise<void> {
    // 记录请求发出时的历史签名：若请求期间又播放了新歌，下一轮由后续 loadOverview 再触发
    const requestSig = this.historySig;
    try {
      const tags = await MusicRecommendationService.generateTasteTags();
      if (tags.length > 0) {
        this.aiTags = tags;
        this.lastTagsSig = requestSig;
        this.lastTagsAt = Date.now();
        await MusicSettingsStore.setString(MusicConstants.PREF_TASTE_TAGS, JSON.stringify(tags));
        await MusicSettingsStore.setString(MusicConstants.PREF_TASTE_TAGS_SIG, this.lastTagsSig);
        await MusicSettingsStore.setNumber(MusicConstants.PREF_TASTE_TAGS_AT, this.lastTagsAt);
      } else {
        // 空结果（未配置 Key/断网/历史为空）不更新签名，保留旧标签；记录时间避免高频重试
        this.lastTagsAt = Date.now();
      }
    } catch (error) {
      MusicLogger.warn('SettingsPage', 'generate taste tags failed');
      // 失败也记录时间，避免断网时每次历史变化都立即重试
      this.lastTagsAt = Date.now();
    }
    this.tagsRefreshing = false;
  }

  private async loadSettings(): Promise<void> {
    this.provider = await MusicSettingsStore.getAiProvider();
    if (this.provider !== 'deepseek') {
      this.provider = 'deepseek';
      try {
        await MusicSettingsStore.setAiProvider('deepseek');
      } catch (error) {
        MusicLogger.warn('SettingsPage', 'normalize provider failed');
      }
    }
    const storedKey = await MusicSettingsStore.getApiKey();
    this.keyConfigured = storedKey.length > 0;
    this.apiKey = '';
    this.model = await MusicSettingsStore.getModel();
    this.modelCustom = this.model !== MusicConstants.DEFAULT_MODEL;
    this.customModel = this.modelCustom ? this.model : '';
    this.effectEnabled = MusicPlayerService.getInstance().isEffectEnabled();
    this.soundPreset = MusicPlayerService.getInstance().getSoundPreset();
    this.scanFolders = await MusicScanService.getFolders();
    if (this.keyConfigured) {
      this.loadModels();
    }
  }

  /** 从接口拉取可用模型列表；模型会迭代，不在客户端写死，失败时回退到已保存模型 + 自定义输入 */
  private async loadModels(): Promise<void> {
    if (this.modelsLoading) {
      return;
    }
    const key = await MusicSettingsStore.getApiKey();
    if (key.length === 0) {
      this.availableModels = [];
      this.modelsError = '';
      return;
    }
    this.modelsLoading = true;
    this.modelsError = '';
    try {
      const models = await MusicRecommendationService.listModels();
      this.availableModels = models;
      if (models.length === 0) {
        this.modelsError = '接口未返回可用模型，可点「自定义」手动填写模型 ID';
      } else if (models.indexOf(this.model) >= 0) {
        // 已保存的模型就在接口列表中：按列表项选中，而不是落在「自定义」
        this.modelCustom = false;
        this.customModel = '';
      }
    } catch (error) {
      this.availableModels = [];
      const message = error instanceof Error ? error.message : '获取模型列表失败';
      this.modelsError = '获取模型列表失败：' + message;
    } finally {
      this.modelsLoading = false;
    }
  }

  /** 保存/测试连接时实际使用的模型 ID */
  private effectiveModel(): string {
    if (this.modelCustom) {
      const custom = this.customModel.trim();
      if (custom.length > 0) {
        return custom;
      }
    }
    if (this.model.length > 0) {
      return this.model;
    }
    return MusicConstants.DEFAULT_MODEL;
  }

  private async loadOverview(): Promise<void> {
    const seq = this.overviewLoadSeq + 1;
    this.overviewLoadSeq = seq;
    let fresh = false;
    try {
      const songTotal = await MusicSongDao.count();
      const playsTotal = await MusicHistoryDao.totalPlays();
      const latestPlayedAt = await MusicHistoryDao.latestPlayedAt();
      // 只统计最近 7 天，避免历史累计播放让「常听」永远固定为某一位歌手
      const topArtists = await MusicHistoryDao.topArtistsSince(MusicConstants.HISTORY_RETENTION_DAYS, 1);
      // 连续播放会触发多次刷新，旧查询不能覆盖新结果（否则会出现已听次数被 0 盖掉）
      if (seq !== this.overviewLoadSeq) {
        return;
      }
      this.songTotal = songTotal;
      this.playsTotal = playsTotal;
      this.historySig = playsTotal + ':' + latestPlayedAt;
      if (topArtists.length > 0) {
        this.topArtist = topArtists[0].artist;
        this.topArtistPlays = topArtists[0].playCount;
      } else {
        this.topArtist = '';
        this.topArtistPlays = 0;
      }
      fresh = true;
    } catch (error) {
      MusicLogger.warn('SettingsPage', 'load overview failed');
    }
    this.loadHistory();
    if (fresh) {
      this.maybeRefreshTasteTags();
    }
  }

  private async loadHistory(): Promise<void> {
    const seq = this.historyLoadSeq + 1;
    this.historyLoadSeq = seq;
    try {
      await MusicHistoryDao.purgeOlderThan(MusicConstants.HISTORY_RETENTION_DAYS);
      const entries = await MusicHistoryDao.recentEntries(100);
      if (seq !== this.historyLoadSeq) {
        return;
      }
      this.historyEntries = entries;
      this.buildHistoryGroups(entries);
    } catch (error) {
      MusicLogger.warn('SettingsPage', 'load history failed');
      if (seq === this.historyLoadSeq) {
        this.historyGroups = [];
      }
    }
  }

  private localDayStart(timestamp: number): number {
    const d = new Date(timestamp);
    return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
  }

  private dayLabel(timestamp: number): string {
    const diff = Math.round((this.localDayStart(Date.now()) - this.localDayStart(timestamp)) / 86400000);
    if (diff <= 0) {
      return '今天';
    }
    if (diff === 1) {
      return '昨天';
    }
    const d = new Date(timestamp);
    return (d.getMonth() + 1) + '月' + d.getDate() + '日';
  }

  private timeLabel(timestamp: number): string {
    const d = new Date(timestamp);
    const h = d.getHours();
    const m = d.getMinutes();
    return (h < 10 ? '0' : '') + h + ':' + (m < 10 ? '0' : '') + m;
  }

  /** 分组 key 带上排序模式/首条记录；只按 label 做 key 时，组内排序不会触发子列表重建 */
  private historyGroupKey(group: MusicHistoryDayGroup): string {
    const first = group.entries.length > 0 ? group.entries[0] : undefined;
    return group.label + '_' + this.historySort + '_' + group.entries.length + '_' +
      (first !== undefined ? first.songId + '_' + first.playedAt : '0');
  }

  private buildHistoryGroups(entries: MusicHistoryEntry[]): void {
    const groups: MusicHistoryDayGroup[] = [];
    for (let i = 0; i < entries.length; i++) {
      const entry = entries[i];
      const label = this.dayLabel(entry.playedAt);
      if (groups.length === 0 || groups[groups.length - 1].label !== label) {
        const group = new MusicHistoryDayGroup();
        group.label = label;
        groups.push(group);
      }
      const current = groups[groups.length - 1];
      let hitIndex = -1;
      for (let j = 0; j < current.entries.length; j++) {
        if (current.entries[j].songId === entry.songId) {
          hitIndex = j;
          break;
        }
      }
      if (hitIndex >= 0) {
        current.entries[hitIndex].count = current.entries[hitIndex].count + 1;
      } else {
        // 必须克隆条目再计数：historyEntries 会被反复用于重排，
        // 直接对原对象加 count 会让每次切换排序都把次数再累加一遍。
        const item = new MusicHistoryEntry();
        item.songId = entry.songId;
        item.title = entry.title;
        item.artist = entry.artist;
        item.album = entry.album;
        item.playedAt = entry.playedAt;
        item.count = 1;
        current.entries.push(item);
      }
    }
    for (let g = 0; g < groups.length; g++) {
      groups[g].entries.sort((a: MusicHistoryEntry, b: MusicHistoryEntry): number => {
        if (this.historySort === 1) {
          if (b.count !== a.count) {
            return b.count - a.count;
          }
          return b.playedAt - a.playedAt;
        }
        return b.playedAt - a.playedAt;
      });
    }
    this.historyGroups = groups;
  }

  private async playHistory(entry: MusicHistoryEntry): Promise<void> {
    try {
      const song = await MusicSongDao.getById(entry.songId);
      if (song !== undefined) {
        MusicPlayerService.getInstance().setQueueSource('听歌历史');
        await MusicPlayerService.getInstance().loadQueue([song], 0, true);
        this.navStack.pushPath({ name: 'player' });
      }
    } catch (error) {
      this.toast('播放失败');
    }
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message, duration: 2000 });
  }

  private bumpSongs(): void {
    const current = AppStorage.get<number>('app_songs_version');
    AppStorage.setOrCreate('app_songs_version', (current === undefined ? 0 : current) + 1);
    this.loadOverview();
  }

  private async saveSettings(): Promise<void> {
    try {
      await MusicSettingsStore.setAiProvider(this.provider);
      if (this.provider === 'deepseek') {
        const key = this.apiKey.trim();
        if (key.length > 0) {
          await MusicSettingsStore.setApiKey(key);
          this.keyConfigured = true;
          this.apiKey = '';
        }
        const model = this.effectiveModel();
        this.model = model;
        await MusicSettingsStore.setString(MusicConstants.PREF_MODEL, model);
      }
      this.toast('配置已保存');
      if (this.keyConfigured) {
        // 刚配置好 Key：清除签名并立即尝试按现有历史重算一次口味标签
        this.lastTagsSig = '';
        this.lastTagsAt = 0;
        this.maybeRefreshTasteTags();
        if (this.availableModels.length === 0) {
          this.loadModels();
        }
      }
    } catch (error) {
      this.toast('保存失败');
    }
  }

  private async selectProvider(value: string): Promise<void> {
    if (this.provider === value) {
      return;
    }
    this.provider = value;
    try {
      await MusicSettingsStore.setAiProvider(value);
    } catch (error) {
      MusicLogger.warn('SettingsPage', 'persist provider failed');
    }
  }

  private async clearApiKey(): Promise<void> {
    try {
      await MusicSettingsStore.clearApiKey();
      await MusicSettingsStore.setString(MusicConstants.PREF_API_KEY, '');
      this.keyConfigured = false;
      this.apiKey = '';
      this.availableModels = [];
      this.modelsError = '';
      this.toast('已清除 API Key');
    } catch (error) {
      this.toast('清除失败');
    }
  }

  private selectSoundPreset(id: number): void {
    this.soundPreset = id;
    MusicPlayerService.getInstance().setSoundEffect(id, [0, 0, 0, 0, 0]);
    if (id === MusicSoundPreset.OFF) {
      this.toast('已关闭音效');
    } else if (id === MusicSoundPreset.SYSTEM) {
      this.toast('已切换为系统音频处理');
    } else if (id === MusicSoundPreset.KIRIN) {
      this.toast('已开启：人声增强');
    } else {
      this.toast('已开启：环绕声场');
    }
  }

  private folderLabel(uri: string): string {
    let name = uri;
    const slash = name.lastIndexOf('/');
    if (slash >= 0 && slash < name.length - 1) {
      name = name.substring(slash + 1);
    }
    try {
      name = decodeURIComponent(name);
    } catch (error) {
      MusicLogger.warn('SettingsPage', 'decode folder name failed');
    }
    return name.length > 0 ? name : uri;
  }

  private async addScanFolder(): Promise<void> {
    try {
      const uri = await MusicScanService.pickAndAddFolder(MusicAppContextHolder.getContext());
      if (uri.length === 0) {
        return;
      }
      this.scanFolders = await MusicScanService.getFolders();
      const summary: MusicScanSummary = await MusicScanService.scanAll(MusicAppContextHolder.getContext());
      this.bumpSongs();
      this.toast('已添加并扫描：新增 ' + summary.imported + ' 首');
    } catch (error) {
      MusicLogger.error('SettingsPage', 'add scan folder failed: ' + JSON.stringify(error));
      this.toast('添加扫描文件夹失败');
    }
  }

  /** 系统不支持文件夹选择时的降级入口：多选歌曲文件直接导入 */
  private async importSongFiles(): Promise<void> {
    try {
      const result = await MusicScanService.pickAndImportFiles(MusicAppContextHolder.getContext());
      const picked = result.imported + result.duplicated + result.failed;
      if (picked === 0) {
        return;
      }
      this.bumpSongs();
      this.toast('导入完成：新增 ' + result.imported + ' 首');
    } catch (error) {
      MusicLogger.error('SettingsPage', 'import song files failed: ' + JSON.stringify(error));
      this.toast('导入歌曲失败');
    }
  }

  private async scanNow(): Promise<void> {
    try {
      const summary: MusicScanSummary = await MusicScanService.scanAll(MusicAppContextHolder.getContext());
      this.bumpSongs();
      this.toast('扫描完成：新增 ' + summary.imported + ' 首，歌词 ' + summary.lyricsMatched + ' 首');
    } catch (error) {
      this.toast('扫描失败');
    }
  }

  private async removeScanFolder(uri: string): Promise<void> {
    try {
      await MusicScanService.removeFolder(uri);
      this.scanFolders = await MusicScanService.getFolders();
      this.toast('已移除该扫描文件夹');
    } catch (error) {
      this.toast('移除失败');
    }
  }

  private async testConnection(): Promise<void> {
    if (this.provider !== 'deepseek') {
      this.toast('小艺模式无需测试连接');
      return;
    }
    this.testing = true;
    try {
      const key = this.apiKey.trim();
      if (key.length > 0) {
        await MusicSettingsStore.setApiKey(key);
        this.keyConfigured = true;
        this.apiKey = '';
      }
      const model = this.effectiveModel();
      this.model = model;
      await MusicSettingsStore.setString(MusicConstants.PREF_MODEL, model);
      await MusicRecommendationService.testConnection();
      this.toast('连接成功');
    } catch (error) {
      const message = error instanceof Error ? error.message : '连接失败';
      this.toast('连接失败：' + message);
    } finally {
      this.testing = false;
    }
  }

  @Builder
  PageHeader() {
    Column({ space: 3 }) {
      Text('我的')
        .fontSize(30)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.music_text_primary'))
        .width('100%')
      Text('本地音乐 · 播放与音效 · AI 推荐')
        .fontSize(12)
        .fontColor($r('app.color.music_text_secondary'))
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 4, right: 4, top: this.topInset + 14, bottom: 4 })
  }

  @Builder
  TagChip(label: string) {
    Text(label)
      .fontSize(11)
      .fontColor(MusicSkin.palette(this.appSkin).accent)
      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
      .backgroundColor(MusicSkin.palette(this.appSkin).tint)
      .borderRadius(9)
      .margin({ right: 8, bottom: 8 })
  }

  /** 「常听」歌手标签：右上角数字角标显示该歌手近 7 天的播放次数 */
  @Builder
  ArtistChip() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Text('常听 ' + this.topArtist)
        .fontSize(11)
        .fontColor(MusicSkin.palette(this.appSkin).accent)
        .padding({ left: 10, right: 10, top: 4, bottom: 4 })
        .backgroundColor(MusicSkin.palette(this.appSkin).tint)
        .borderRadius(9)
      if (this.topArtistPlays > 0) {
        Text('' + this.topArtistPlays)
          .fontSize(9)
          .fontColor(Color.White)
          .padding({ left: 4, right: 4, top: 1, bottom: 1 })
          .backgroundColor(MusicSkin.palette(this.appSkin).accent)
          .borderRadius(8)
          .offset({ x: 6, y: -6 })
      }
    }
    .margin({ right: 8, bottom: 8 })
  }

  @Builder
  ProfileCard() {
    Column({ space: 14 }) {
      Row({ space: 12 }) {
        Column() {
          MusicIcon({ kind: MusicIconKind.NOTE, iconSize: 38, color: '#FFFFFF' })
        }
        .width(68)
        .height(68)
        .borderRadius(34)
        .clip(true)
        .linearGradient({ angle: 135, colors: [[MusicSkin.palette(this.appSkin).accent, 0.0], [MusicSkin.palette(this.appSkin).bright, 1.0]] })
        .justifyContent(FlexAlign.Center)

        Column({ space: 8 }) {
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.aiTags, (tag: string) => {
              this.TagChip(tag)
            }, (tag: string): string => tag)
            if (this.topArtist.length > 0) {
              this.ArtistChip()
            }
          }
          .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')

      Divider().color($r('app.color.music_divider'))

      Text('共 ' + this.songTotal + ' 首歌曲 · 数据仅保存在本机')
        .fontSize(12)
        .fontColor($r('app.color.music_text_secondary'))
        .width('100%')
    }
    .width('100%')
    .padding(16)
    .backgroundColor($r('app.color.music_bg_card'))
    .borderRadius(20)
  }

  @Builder
  HistoryCard() {
    Column({ space: 4 }) {
      Row({ space: 8 }) {
        Row({ space: 8 }) {
          Text('听歌历史')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.music_text_primary'))
          Text('最近 7 天 · ' + this.playsTotal + ' 次')
            .fontSize(10)
            .fontColor(MusicSkin.palette(this.appSkin).accent)
            .padding({ left: 8, right: 8, top: 2, bottom: 2 })
            .backgroundColor(MusicSkin.palette(this.appSkin).tint)
            .borderRadius(7)
          Blank()
        }
        .layoutWeight(1)
        .onClick(() => {
          this.toggleHistoryExpanded();
        })

        Text(this.historySort === 0 ? '按时间' : '按次数')
          .fontSize(10)
          .fontColor(MusicSkin.palette(this.appSkin).accent)
          .padding({ left: 8, right: 8, top: 2, bottom: 2 })
          .backgroundColor(MusicSkin.palette(this.appSkin).tint)
          .borderRadius(7)
          .onClick(() => {
            this.historySort = this.historySort === 0 ? 1 : 0;
            // 先用当前数据立即重排，再查库补上刚播放的记录
            this.buildHistoryGroups(this.historyEntries);
            this.loadHistory();
          })
        Column() {
          MusicIcon({
            kind: this.historyExpanded ? MusicIconKind.CHEVRON_DOWN : MusicIconKind.CHEVRON_RIGHT,
            iconSize: 22,
            color: '#8A8F99'
          })
        }
        .width(34)
        .height(34)
        .justifyContent(FlexAlign.Center)
        .onClick(() => {
          this.toggleHistoryExpanded();
        })
      }
      .width('100%')

      if (this.historyExpanded) {
        if (this.historyGroups.length === 0) {
          Text('暂无播放记录，播放歌曲后会记录在这里')
            .fontSize(12)
            .fontColor($r('app.color.music_text_secondary'))
            .width('100%')
            .padding({ top: 8, bottom: 8 })
        } else {
          ForEach(this.historyGroups, (group: MusicHistoryDayGroup) => {
            Column() {
              Text(group.label)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.music_text_secondary'))
                .width('100%')
                .padding({ top: 8, bottom: 2 })

              ForEach(group.entries, (entry: MusicHistoryEntry) => {
                Row({ space: 10 }) {
                  Column({ space: 2 }) {
                    Text(entry.title)
                      .fontSize(14)
                      .fontColor($r('app.color.music_text_primary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(entry.artist.length > 0 ? entry.artist : '未知艺术家')
                      .fontSize(11)
                      .fontColor($r('app.color.music_text_secondary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Column({ space: 2 }) {
                    Text(this.timeLabel(entry.playedAt))
                      .fontSize(11)
                      .fontColor($r('app.color.music_text_tertiary'))
                    Text(entry.count + ' 次')
                      .fontSize(10)
                      .fontColor($r('app.color.music_text_tertiary'))
                  }
                  .alignItems(HorizontalAlign.End)
                }
                .width('100%')
                .padding({ top: 7, bottom: 7 })
                .onClick(() => {
                  this.playHistory(entry);
                })
              }, (entry: MusicHistoryEntry): string => entry.songId + '_' + entry.playedAt)
            }
            .width('100%')
          }, (group: MusicHistoryDayGroup): string => this.historyGroupKey(group))
        }
      } else {
        Text('点击展开，查看看最近 7 天的播放记录')
          .fontSize(11)
          .fontColor($r('app.color.music_text_tertiary'))
          .width('100%')
          .padding({ top: 2 })
      }
    }
    .width('100%')
    .padding(16)
    .backgroundColor($r('app.color.music_bg_card'))
    .borderRadius(20)
  }

  @Builder
  CardTitle(text: string) {
    Text(text)
      .fontSize(17)
      .fontWeight(FontWeight.Bold)
      .fontColor($r('app.color.music_text_primary'))
      .width('100%')
  }

  @Builder
  ProviderChip(value: string, label: string) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.provider === value ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.provider === value ? '#FFFFFF' : $r('app.color.music_text_body'))
      .padding({ left: 18, right: 18, top: 8, bottom: 8 })
      .backgroundColor(this.provider === value ? MusicSkin.palette(this.appSkin).accent : $r('app.color.music_bg_subtle'))
      .borderRadius(18)
      .onClick(() => {
        this.selectProvider(value);
      })
  }

  @Builder
  ModelChip(value: string, label: string) {
    Text(label)
      .fontSize(12)
      .fontWeight(!this.modelCustom && this.model === value ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(!this.modelCustom && this.model === value ? '#FFFFFF' : $r('app.color.music_text_body'))
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
      .backgroundColor(!this.modelCustom && this.model === value
        ? MusicSkin.palette(this.appSkin).accent
        : $r('app.color.music_bg_subtle'))
      .borderRadius(16)
      .margin({ right: 8, bottom: 6 })
      .onClick(() => {
        this.modelCustom = false;
        this.model = value;
      })
  }

  @Builder
  CustomModelChip() {
    Text('自定义')
      .fontSize(12)
      .fontWeight(this.modelCustom ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.modelCustom ? '#FFFFFF' : $r('app.color.music_text_body'))
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
      .backgroundColor(this.modelCustom
        ? MusicSkin.palette(this.appSkin).accent
        : $r('app.color.music_bg_subtle'))
      .borderRadius(16)
      .margin({ right: 8, bottom: 6 })
      .onClick(() => {
        this.modelCustom = true;
      })
  }

  private tokenWeekTotal(): number {
    let sum = 0;
    for (let i = 0; i < this.tokenDays.length; i++) {
      sum += this.tokenDays[i].totalTokens;
    }
    return sum;
  }

  private tokenMax(): number {
    let max = 0;
    for (let i = 0; i < this.tokenDays.length; i++) {
      if (this.tokenDays[i].totalTokens > max) {
        max = this.tokenDays[i].totalTokens;
      }
    }
    return max;
  }

  private tokenBarHeight(value: number): number {
    const max = this.tokenMax();
    if (max <= 0 || value <= 0) {
      return 3;
    }
    const height = Math.round(value / max * 54);
    return height < 4 ? 4 : height;
  }

  private tokenCountLabel(value: number): string {
    if (value <= 0) {
      return '';
    }
    if (value >= 1000000) {
      return (value / 1000000).toFixed(1) + 'M';
    }
    if (value >= 10000) {
      return (value / 1000).toFixed(0) + 'k';
    }
    if (value >= 1000) {
      return (value / 1000).toFixed(1) + 'k';
    }
    return '' + value;
  }

  private tokenDayLabel(day: string, index: number): string {
    if (index === this.tokenDays.length - 1) {
      return '今天';
    }
    if (day.length >= 10) {
      return day.substring(5);
    }
    return day;
  }

  @Builder
  TokenUsageChart() {
    Column({ space: 8 }) {
      Row() {
        Text('近 7 天 Token 消耗')
          .fontSize(12)
          .fontColor($r('app.color.music_text_secondary'))
        Blank()
        Text('共 ' + this.tokenWeekTotal())
          .fontSize(11)
          .fontColor($r('app.color.music_text_tertiary'))
      }
      .width('100%')

      Row({ space: 4 }) {
        ForEach(this.tokenDays, (item: MusicTokenUsageDay, index: number) => {
          Column({ space: 4 }) {
            Text(this.tokenCountLabel(item.totalTokens))
              .fontSize(9)
              .fontColor($r('app.color.music_text_tertiary'))
              .maxLines(1)
            Column()
              .width('68%')
              .height(this.tokenBarHeight(item.totalTokens))
              .borderRadius(4)
              .backgroundColor(index === this.tokenDays.length - 1
                ? MusicSkin.palette(this.appSkin).accent
                : MusicSkin.palette(this.appSkin).tint)
            Text(this.tokenDayLabel(item.day, index))
              .fontSize(9)
              .fontColor(index === this.tokenDays.length - 1
                ? MusicSkin.palette(this.appSkin).accent
                : $r('app.color.music_text_tertiary'))
          }
          .layoutWeight(1)
          .height('100%')
          .justifyContent(FlexAlign.End)
          .alignItems(HorizontalAlign.Center)
        }, (item: MusicTokenUsageDay): string => item.day + ':' + item.totalTokens)
      }
      .width('100%')
      .height(92)
      .alignItems(VerticalAlign.Bottom)

      if (this.tokenWeekTotal() === 0) {
        Text('暂无消耗记录，生成 AI 推荐后开始统计（包含推荐、口味标签等所有模型调用）')
          .fontSize(10)
          .fontColor($r('app.color.music_text_tertiary'))
          .width('100%')
      }
    }
    .width('100%')
    .padding(10)
    .backgroundColor($r('app.color.music_bg_subtle'))
    .borderRadius(12)
  }

  @Builder
  AiConfigCard() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('AI 推荐模型')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.music_text_primary'))
        Text('DeepSeek')
          .fontSize(10)
          .fontColor(MusicSkin.palette(this.appSkin).accent)
          .padding({ left: 8, right: 8, top: 2, bottom: 2 })
          .backgroundColor(MusicSkin.palette(this.appSkin).tint)
          .borderRadius(7)
        Blank()
        Column() {
          MusicIcon({
            kind: this.aiExpanded ? MusicIconKind.CHEVRON_DOWN : MusicIconKind.CHEVRON_RIGHT,
            iconSize: 16,
            color: '#8A8F99'
          })
        }
        .width(30)
        .height(30)
        .justifyContent(FlexAlign.Center)
      }
      .width('100%')
      .onClick(() => {
        this.aiExpanded = !this.aiExpanded;
        if (this.aiExpanded && this.keyConfigured && this.availableModels.length === 0) {
          this.loadModels();
        }
      })

      if (this.aiExpanded) {
        Row({ space: 8 }) {
          this.ProviderChip('deepseek', 'DeepSeek')
        }
        .width('100%')

        if (this.provider === 'deepseek') {
        TextInput({
          text: this.apiKey,
          placeholder: this.keyConfigured ? '已配置 API Key（如需更换请重新输入）' : 'DeepSeek API Key (sk-...)'
        })
          .type(InputType.Password)
          .onChange((value: string) => {
            this.apiKey = value;
          })
        if (this.keyConfigured) {
          Row({ space: 8 }) {
            Text('已保存 Key（系统资产存储加密），界面不显示')
              .fontSize(11)
              .fontColor($r('app.color.music_text_secondary'))
            Blank()
            Text('清除')
              .fontSize(12)
              .fontColor($r('app.color.music_danger'))
              .padding({ left: 6, right: 2, top: 2, bottom: 2 })
              .onClick(() => {
                this.clearApiKey();
              })
          }
          .width('100%')
        }

        Row() {
          Text('接口地址')
            .fontSize(12)
            .fontColor($r('app.color.music_text_secondary'))
          Blank()
          Text(MusicConstants.DEFAULT_BASE_URL)
            .fontSize(12)
            .fontColor($r('app.color.music_text_body'))
        }
        .width('100%')
        .padding({ left: 4, right: 4 })

        Row({ space: 8 }) {
          Text('模型')
            .fontSize(12)
            .fontColor($r('app.color.music_text_secondary'))
          if (this.modelsLoading) {
            LoadingProgress()
              .width(14)
              .height(14)
          }
          Blank()
          Text(this.modelsLoading ? '获取中…' : '刷新模型列表')
            .fontSize(11)
            .fontColor(MusicSkin.palette(this.appSkin).accent)
            .padding({ left: 6, right: 2, top: 2, bottom: 2 })
            .onClick(() => {
              if (!this.modelsLoading) {
                this.loadModels();
              }
            })
        }
        .width('100%')

        Flex({ wrap: FlexWrap.Wrap }) {
          if (this.availableModels.length > 0) {
            ForEach(this.availableModels, (id: string) => {
              this.ModelChip(id, id)
            }, (id: string): string => id)
          } else if (this.model.length > 0) {
            // 列表还没拉到（未配置 Key / 请求失败）时至少显示已保存的模型，避免空白
            this.ModelChip(this.model, this.model)
          }
          this.CustomModelChip()
        }
        .width('100%')

        if (this.modelsError.length > 0) {
          Text(this.modelsError)
            .fontSize(10)
            .fontColor($r('app.color.music_danger'))
            .width('100%')
        }
        if (this.modelCustom) {
          TextInput({ text: this.customModel, placeholder: '输入模型 ID' })
            .onChange((value: string) => {
              this.customModel = value;
            })
        }
        Text('模型列表通过接口实时查询（GET /models），模型迭代后点「刷新模型列表」即可拿到最新可用模型；也可自定义模型 ID。')
          .fontSize(10)
          .fontColor($r('app.color.music_text_tertiary'))
          .width('100%')

        Row({ space: 10 }) {
          Button(this.testing ? '测试中...' : '测试连接')
            .layoutWeight(1)
            .backgroundColor($r('app.color.music_bg_subtle'))
            .fontColor($r('app.color.music_text_primary'))
            .enabled(!this.testing)
            .onClick(() => {
              this.testConnection();
            })
          Button('保存配置')
            .layoutWeight(1)
            .backgroundColor(MusicSkin.palette(this.appSkin).accent)
            .onClick(() => {
              this.saveSettings();
            })
        }
        .width('100%')

        this.TokenUsageChart()

        if (this.usageTotal > 0) {
          Text('上次推荐 Token 参考：总 ' + this.usageTotal +
            '（输入 ' + this.usagePrompt + ' / 输出 ' + this.usageCompletion + '）')
            .fontSize(11)
            .fontColor($r('app.color.music_text_secondary'))
            .width('100%')
        }

        Text('推荐时只发送本地筛选后的候选曲库与近 7 天听歌记录到 DeepSeek；API Key 保存在系统资产存储（AssetStore）中。')
          .fontSize(11)
          .fontColor($r('app.color.music_text_tertiary'))
          .width('100%')
      }
      Text('已支持小艺 A2A：小艺可通过语音获取本地歌曲、生成推荐并写入 AI 推荐。智能体 ID 在小艺开放平台配置，应用内无需填写。')
        .fontSize(11)
        .fontColor($r('app.color.music_text_tertiary'))
        .width('100%')
      }
    }
    .width('100%')
    .padding(16)
    .backgroundColor($r('app.color.music_bg_card'))
    .borderRadius(20)
  }

  @Builder
  SkinCard() {
    Column({ space: 10 }) {
      this.CardTitle('主题皮肤')
      Row() {
        ForEach(MusicSkin.list(), (palette: MusicSkinPalette, index: number) => {
          Column({ space: 6 }) {
            Column()
              .width(40)
              .height(40)
              .borderRadius(20)
              .linearGradient({ angle: 135, colors: [[palette.accent, 0.0], [palette.bright, 1.0]] })
              .border({ width: this.appSkin === index ? 2 : 0, color: palette.accent })
            Text(palette.name)
              .fontSize(11)
              .fontColor(this.appSkin === index ? palette.accent : $r('app.color.music_text_secondary'))
          }
          .layoutWeight(1)
          .onClick(() => {
            MusicSkin.setSkin(index);
            this.toast('已切换皮肤：' + palette.name);
          })
        }, (palette: MusicSkinPalette, index: number): string => palette.name)
      }
      .width('100%')
      .padding({ top: 2, bottom: 2 })
    }
    .width('100%')
    .padding(16)
    .backgroundColor($r('app.color.music_bg_card'))
    .borderRadius(20)
  }

  @Builder
  SoundCard() {
    Column({ space: 10 }) {
      this.CardTitle('播放与音效')

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(MusicSoundEffectUtil.presets(), (preset: MusicSoundPresetInfo) => {
          Text(preset.name)
            .fontSize(12)
            .fontWeight(this.soundPreset === preset.id ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.soundPreset === preset.id ? '#FFFFFF' : $r('app.color.music_text_body'))
            .padding({ left: 14, right: 14, top: 7, bottom: 7 })
            .backgroundColor(this.soundPreset === preset.id ? MusicSkin.palette(this.appSkin).accent : $r('app.color.music_bg_subtle'))
            .borderRadius(16)
            .margin({ right: 8, bottom: 8 })
            .onClick(() => {
              this.selectSoundPreset(preset.id);
            })
        }, (preset: MusicSoundPresetInfo): string => '' + preset.id)
      }
      .width('100%')

      Text(MusicSoundEffectUtil.descOf(this.soundPreset))
        .fontSize(11)
        .fontColor($r('app.color.music_text_secondary'))
        .width('100%')

      Text('说明：人声增强与环绕声场由应用内音频算法处理；系统模式跟随设备音频处理。')
        .fontSize(11)
        .fontColor($r('app.color.music_text_tertiary'))
        .width('100%')
    }
    .width('100%')
    .padding(16)
    .backgroundColor($r('app.color.music_bg_card'))
    .borderRadius(20)
  }

  @Builder
  LibraryCard() {
    Column({ space: 10 }) {
      this.CardTitle('音乐库')
      Text(this.folderSelectable
        ? '授权一次文件夹后，歌曲页「一键扫描」会自动扫描这些目录（含 .lrc 歌词）'
        : '当前系统不支持文件夹选择，可直接导入歌曲文件；歌词可在歌曲菜单中单独导入')
        .fontSize(11)
        .fontColor($r('app.color.music_text_secondary'))
        .width('100%')

      if (this.scanFolders.length === 0) {
        Text(this.folderSelectable ? '尚未添加扫描文件夹' : '当前系统不支持文件夹扫描')
          .fontSize(13)
          .fontColor($r('app.color.music_text_tertiary'))
          .width('100%')
      } else {
        ForEach(this.scanFolders, (folder: string) => {
          Row({ space: 8 }) {
            Text(this.folderLabel(folder))
              .fontSize(13)
              .fontColor($r('app.color.music_text_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            Text('移除')
              .fontSize(12)
              .fontColor($r('app.color.music_danger'))
              .padding({ left: 6, right: 4, top: 4, bottom: 4 })
              .onClick(() => {
                this.removeScanFolder(folder);
              })
          }
          .width('100%')
          .padding({ top: 4, bottom: 4 })
        }, (folder: string): string => folder)
      }

      Row({ space: 10 }) {
        Button(this.folderSelectable ? '添加文件夹' : '导入歌曲文件')
          .layoutWeight(1)
          .fontSize(13)
          .backgroundColor($r('app.color.music_bg_subtle'))
          .fontColor($r('app.color.music_text_primary'))
          .onClick(() => {
            if (this.folderSelectable) {
              this.addScanFolder();
            } else {
              this.importSongFiles();
            }
          })
        if (this.folderSelectable) {
          Button('立即扫描')
            .layoutWeight(1)
            .fontSize(13)
            .backgroundColor(MusicSkin.palette(this.appSkin).accent)
            .onClick(() => {
              this.scanNow();
            })
        }
      }
      .width('100%')

      if (this.folderSelectable) {
        Text('无法选择文件夹？直接导入歌曲文件')
          .fontSize(11)
          .fontColor(MusicSkin.palette(this.appSkin).accent)
          .width('100%')
          .textAlign(TextAlign.Center)
          .onClick(() => {
            this.importSongFiles();
          })
      }
    }
    .width('100%')
    .padding(16)
    .backgroundColor($r('app.color.music_bg_card'))
    .borderRadius(20)
  }

  build() {
    Stack() {
      Scroll() {
      Column({ space: 12 }) {
        this.PageHeader()
        this.ProfileCard()
        this.HistoryCard()
        this.SoundCard()
        this.SkinCard()
        this.LibraryCard()
        this.AiConfigCard()

        Text('AILocalMusic · 本地音乐播放器')
          .fontSize(11)
          .fontColor($r('app.color.music_text_tertiary'))
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 8, bottom: 12 })
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 184 + this.bottomInset })
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: false })
    }
    .width('100%')
    .height('100%')
  }
}
