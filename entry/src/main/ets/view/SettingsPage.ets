import { MusicSkin, MusicSkinPalette } from '../common/MusicSkin';
import { MusicSettingsStore } from '../service/MusicSettingsStore';
import { MusicScanService, MusicScanSummary } from '../service/MusicScanService';
import { MusicRecommendationService } from '../service/MusicRecommendationService';
import { MusicSongDao } from '../db/MusicSongDao';
import { MusicHistoryDao } from '../db/MusicHistoryDao';
import { MusicHistoryEntry, MusicHistoryDayGroup } from '../model/MusicHistoryEntry';
import { MusicPlayerService } from '../service/MusicPlayerService';
import { MusicSoundEffectUtil, MusicSoundPreset, MusicSoundPresetInfo } from '../model/MusicSoundEffect';
import { MusicRecommendResultDao } from '../db/MusicRecommendResultDao';
import { MusicAppContextHolder } from '../common/MusicAppContextHolder';
import { MusicConstants } from '../common/MusicConstants';
import { MusicLogger } from '../common/MusicLogger';
import { MusicIcon, MusicIconKind } from './components/MusicIcons';
import { MusicTextInputDialog } from './components/MusicTextInputDialog';

@Component
export struct SettingsPage {
  @StorageProp('app_skin') appSkin: number = 0;
  @Consume('navStack') navStack: NavPathStack;
  @State apiKey: string = '';
  @State model: string = MusicConstants.DEFAULT_MODEL;
  @State modelCustom: boolean = false;
  @State customModel: string = '';
  @State aiExpanded: boolean = false;
  @State usageTotal: number = 0;
  @State usagePrompt: number = 0;
  @State usageCompletion: number = 0;
  @State testing: boolean = false;
  @State effectEnabled: boolean = true;
  @State soundPreset: number = 0;
  @State provider: string = 'deepseek';
  @State keyConfigured: boolean = false;
  @State topArtist: string = '';
  @State songTotal: number = 0;
  @State playsTotal: number = 0;
  @State historyExpanded: boolean = false;
  @State historySort: number = 0;
  @State historyEntries: MusicHistoryEntry[] = [];
  @State historyGroups: MusicHistoryDayGroup[] = [];
  @State scanFolders: string[] = [];
  @State showDonateCustom: boolean = false;
  @StorageLink('app_top_inset') topInset: number = 0;
  @StorageLink('app_bottom_inset') bottomInset: number = 0;
  @StorageLink('app_songs_version') @Watch('onSongsChanged') songsVersion: number = 0;
  @StorageLink('app_recommend_version') @Watch('onRecommendChanged') recommendVersion: number = 0;
  @StorageLink('app_history_version') @Watch('onHistoryChanged') historyVersion: number = 0;
  private historyLoadSeq: number = 0;

  aboutToAppear(): void {
    this.loadSettings();
    this.loadOverview();
    this.loadUsage();
  }

  onSongsChanged(): void {
    this.loadOverview();
  }

  onRecommendChanged(): void {
    this.loadUsage();
  }

  onHistoryChanged(): void {
    // 播放历史/次数变化时同时刷新概览统计（常听歌手、已听次数）和历史列表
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
    } catch (error) {
      MusicLogger.warn('SettingsPage', 'load usage failed');
    }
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
  }

  private async loadOverview(): Promise<void> {
    try {
      this.songTotal = await MusicSongDao.count();
      this.playsTotal = await MusicHistoryDao.totalPlays();
      const artists = await MusicHistoryDao.topArtists(1);
      this.topArtist = artists.length > 0 ? artists[0].artist : '';
    } catch (error) {
      MusicLogger.warn('SettingsPage', 'load overview failed');
    }
    this.loadHistory();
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
        let model = MusicConstants.DEFAULT_MODEL;
        if (this.modelCustom) {
          const custom = this.customModel.trim();
          model = custom.length > 0 ? custom : MusicConstants.DEFAULT_MODEL;
        }
        this.model = model;
        await MusicSettingsStore.setString(MusicConstants.PREF_MODEL, model);
      }
      this.toast('配置已保存');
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
      let model = MusicConstants.DEFAULT_MODEL;
      if (this.modelCustom) {
        const custom = this.customModel.trim();
        model = custom.length > 0 ? custom : MusicConstants.DEFAULT_MODEL;
      }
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
          Text('AI 标签')
            .fontSize(10)
            .fontColor('#FFFFFF')
            .padding({ left: 8, right: 8, top: 2, bottom: 2 })
            .backgroundColor(MusicSkin.palette(this.appSkin).accent)
            .borderRadius(7)
          Flex({ wrap: FlexWrap.Wrap }) {
            if (this.topArtist.length > 0) {
              this.TagChip('常听 ' + this.topArtist)
            } else {
              this.TagChip('探索新声音')
            }
            this.TagChip('已听 ' + this.playsTotal + ' 次')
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
          Text('最近 7 天')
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
  ModelChip(custom: boolean, label: string) {
    Text(label)
      .fontSize(12)
      .fontWeight(this.modelCustom === custom ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.modelCustom === custom ? '#FFFFFF' : $r('app.color.music_text_body'))
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
      .backgroundColor(this.modelCustom === custom ? MusicSkin.palette(this.appSkin).accent : $r('app.color.music_bg_subtle'))
      .borderRadius(16)
      .onClick(() => {
        this.modelCustom = custom;
      })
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

        Text('模型')
          .fontSize(12)
          .fontColor($r('app.color.music_text_secondary'))
          .width('100%')
        Row({ space: 8 }) {
          this.ModelChip(false, MusicSettingsStore.modelDisplayName(MusicConstants.DEFAULT_MODEL))
          this.ModelChip(true, '自定义')
        }
        .width('100%')
        if (this.modelCustom) {
          TextInput({ text: this.customModel, placeholder: '输入模型名，如 deepseek-v4-pro' })
            .onChange((value: string) => {
              this.customModel = value;
            })
        }
        Text('官方接口模型 ID：deepseek-flash（对应 DeepSeek-V4.1-Flash）；deepseek-v4.1-flash 是第三方网关的命名。')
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
  DonateChip(label: string, amount: string) {
    Text(label)
      .fontSize(12)
      .fontColor(MusicSkin.palette(this.appSkin).accent)
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .padding({ top: 9, bottom: 9 })
      .backgroundColor(MusicSkin.palette(this.appSkin).tint)
      .borderRadius(16)
      .onClick(() => {
        if (amount.length === 0) {
          this.showDonateCustom = true;
          return;
        }
        this.toast('感谢支持！打赏 ¥' + amount + '（支付功能待接入华为 IAP）');
      })
  }

  @Builder
  DonateCard() {
    Column({ space: 10 }) {
      this.CardTitle('支持开发者')
      Text('如果这个 App 帮到了你，请作者喝杯咖啡')
        .fontSize(11)
        .fontColor($r('app.color.music_text_secondary'))
        .width('100%')
      Row({ space: 8 }) {
        this.DonateChip('2 元', '2')
        this.DonateChip('5 元', '5')
        this.DonateChip('9.9 元', '9.9')
        this.DonateChip('自定义', '')
      }
      .width('100%')
      Button('看视频支持')
        .width('100%')
        .backgroundColor($r('app.color.music_bg_subtle'))
        .fontColor($r('app.color.music_text_primary'))
        .onClick(() => {
          this.toast('激励视频功能待接入广告服务，敬请期待');
        })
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
      Text('授权一次文件夹后，歌曲页「一键扫描」会自动扫描这些目录（含 .lrc 歌词）')
        .fontSize(11)
        .fontColor($r('app.color.music_text_secondary'))
        .width('100%')

      if (this.scanFolders.length === 0) {
        Text('尚未添加扫描文件夹')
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
        Button('添加文件夹')
          .layoutWeight(1)
          .fontSize(13)
          .backgroundColor($r('app.color.music_bg_subtle'))
          .fontColor($r('app.color.music_text_primary'))
          .onClick(() => {
            this.addScanFolder();
          })
        Button('立即扫描')
          .layoutWeight(1)
          .fontSize(13)
          .backgroundColor(MusicSkin.palette(this.appSkin).accent)
          .onClick(() => {
            this.scanNow();
          })
      }
      .width('100%')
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
        this.DonateCard()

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

      if (this.showDonateCustom) {
        MusicTextInputDialog({
          dialogTitle: '自定义打赏金额',
          placeholder: '请输入金额（元）',
          initialValue: '',
          onCancel: () => {
            this.showDonateCustom = false;
          },
          onConfirm: (value: string) => {
            this.showDonateCustom = false;
            this.toast('感谢支持！打赏 ¥' + value + '（支付功能待接入华为 IAP）');
          }
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
