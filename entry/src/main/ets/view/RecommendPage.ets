import { MusicSkin } from '../common/MusicSkin';
import { MusicSongInfo } from '../model/MusicSongInfo';
import { MusicRecommendationResult, MusicRecommendationItem, MusicRecommendOptions } from '../model/MusicRecommendation';
import { MusicPlaylist } from '../model/MusicPlaylist';
import { MusicSongDao } from '../db/MusicSongDao';
import { MusicRecommendationService } from '../service/MusicRecommendationService';
import { MusicPlayMode } from '../model/MusicPlayMode';
import { MusicPlayerService } from '../service/MusicPlayerService';
import { MusicSettingsStore } from '../service/MusicSettingsStore';
import { MusicRecommendResultDao } from '../db/MusicRecommendResultDao';
import { MusicPlaylistDao } from '../db/MusicPlaylistDao';
import { MusicRecommendStoreData } from '../model/MusicRecommendStore';
import { MusicConstants } from '../common/MusicConstants';
import { MusicLogger } from '../common/MusicLogger';
import { MusicIcon, MusicIconKind } from './components/MusicIcons';
import { MusicRecommendCustomDialog } from './components/MusicRecommendCustomDialog';
import { MusicRecommendImportDialog } from './components/MusicRecommendImportDialog';
import { MusicPlaylistPickerDialog } from './components/MusicPlaylistPickerDialog';
import { MusicFormatUtil } from '../util/MusicFormatUtil';

@Component
export struct RecommendPage {
  @StorageProp('app_skin') appSkin: number = 0;
  @State loading: boolean = false;
  @State hasResult: boolean = false;
  @State errorText: string = '';
  @State thinkingText: string = '';
  @State showThinking: boolean = false;
  @State displaySummary: string = '';
  @State summaryTyping: boolean = false;
  @State cursorOn: boolean = true;
  private thinkingScroller: Scroller = new Scroller();
  private summaryTimer: number = -1;
  private summaryCursorTimer: number = -1;
  private summaryTarget: string = '';
  private summaryIndex: number = 0;
  private summaryStep: number = 1;
  @State result: MusicRecommendationResult = new MusicRecommendationResult();
  @StorageLink('app_top_inset') topInset: number = 0;
  @StorageLink('app_bottom_inset') bottomInset: number = 0;
  @State recommendCount: number = 30;
  @State recommendTheme: string = '';
  @State excludePlaylistIds: number[] = [];
  @State playlists: MusicPlaylist[] = [];
  @State showCustom: boolean = false;
  @State showImport: boolean = false;
  @State durations: number[] = [];
  @State activeSongId: number = -1;
  @State showPlaylistPicker: boolean = false;
  @StorageProp('app_recommend_version') @Watch('onRecommendVersionChanged') recommendVersion: number = 0;
  @Consume('navStack') navStack: NavPathStack;

  private onRecommendVersionChanged(): void {
    if (!this.loading) {
      this.restoreResult();
    }
  }

  aboutToAppear(): void {
    this.loadCustomOptions();
    if (!this.hasResult && !this.loading) {
      this.restoreResult();
    }
  }

  aboutToDisappear(): void {
    this.clearSummaryTimers();
    this.summaryTyping = false;
    this.cursorOn = false;
    this.displaySummary = '';
  }

  private clearSummaryTimers(): void {
    if (this.summaryTimer !== -1) {
      clearInterval(this.summaryTimer);
      this.summaryTimer = -1;
    }
    if (this.summaryCursorTimer !== -1) {
      clearInterval(this.summaryCursorTimer);
      this.summaryCursorTimer = -1;
    }
  }

  private stopSummaryTyping(): void {
    this.clearSummaryTimers();
    this.summaryTyping = false;
    this.cursorOn = false;
    this.summaryTarget = '';
    this.summaryIndex = 0;
  }

  private finishSummaryTyping(): void {
    this.clearSummaryTimers();
    this.displaySummary = this.summaryTarget;
    this.summaryTyping = false;
    this.cursorOn = false;
  }

  private startSummaryTyping(text: string): void {
    this.clearSummaryTimers();
    const target = typeof text === 'string' ? text : '';
    this.summaryTarget = target;
    this.summaryIndex = 0;
    this.displaySummary = '';
    this.cursorOn = true;
    if (target.length === 0) {
      this.summaryTyping = false;
      return;
    }
    this.summaryTyping = true;
    this.summaryStep = target.length > 160 ? Math.ceil(target.length / 160) : 1;
    this.summaryIndex = this.summaryStep;
    this.displaySummary = target.substring(0, this.summaryIndex);
    this.summaryTimer = setInterval(() => {
      if (this.summaryIndex >= this.summaryTarget.length) {
        this.finishSummaryTyping();
        return;
      }
      this.summaryIndex = Math.min(this.summaryTarget.length, this.summaryIndex + this.summaryStep);
      this.displaySummary = this.summaryTarget.substring(0, this.summaryIndex);
      if (this.summaryIndex >= this.summaryTarget.length) {
        this.finishSummaryTyping();
      }
    }, 26);
    this.summaryCursorTimer = setInterval(() => {
      this.cursorOn = !this.cursorOn;
    }, 420);
  }

  private summaryBody(): string {
    if (this.summaryTyping || this.displaySummary.length > 0) {
      return this.displaySummary;
    }
    return typeof this.result.summary === 'string' ? this.result.summary : '';
  }

  private async loadCustomOptions(): Promise<void> {
    try {
      this.recommendCount = await MusicSettingsStore.getRecommendCount();
      this.recommendTheme = await MusicSettingsStore.getRecommendTheme();
      this.excludePlaylistIds = await MusicSettingsStore.getRecommendExcludePlaylists();
    } catch (error) {
      MusicLogger.warn('RecommendPage', 'load custom options failed');
    }
  }

  private async openCustom(): Promise<void> {
    try {
      this.playlists = await MusicPlaylistDao.queryAll();
    } catch (error) {
      this.playlists = [];
    }
    this.showCustom = true;
  }

  private async saveCustomOptions(count: number, theme: string, ids: number[]): Promise<void> {
    this.showCustom = false;
    this.recommendCount = count;
    this.recommendTheme = theme;
    this.excludePlaylistIds = ids;
    try {
      await MusicSettingsStore.setRecommendCount(count);
      await MusicSettingsStore.setRecommendTheme(theme);
      await MusicSettingsStore.setRecommendExcludePlaylists(ids);
    } catch (error) {
      this.toast('保存失败');
      return;
    }
    if (this.loading) {
      this.toast('个性化设置已保存，当前推荐生成中');
      return;
    }
    // 个性化确认后直接按新条件生成推荐，不用再手动点一次「生成推荐」
    this.toast('个性化设置已保存，开始生成推荐');
    await this.generate();
  }

  /** 清空个性化选项并持久化：数量恢复默认 30、无主题、不排除歌单 → 下一次为综合推荐 */
  private async resetPersonalization(): Promise<void> {
    this.recommendCount = 30;
    this.recommendTheme = '';
    this.excludePlaylistIds = [];
    try {
      await MusicSettingsStore.setRecommendCount(30);
      await MusicSettingsStore.setRecommendTheme('');
      await MusicSettingsStore.setRecommendExcludePlaylists([]);
    } catch (error) {
      MusicLogger.warn('RecommendPage', 'reset personalization failed');
    }
  }

  private customSummary(): string {
    let text = '数量 ' + this.recommendCount +
      (this.recommendTheme.length > 0 ? (' · 主题：' + this.recommendTheme) : ' · 无主题');
    text = text + (this.excludePlaylistIds.length > 0
      ? (' · 排除 ' + this.excludePlaylistIds.length + ' 个歌单')
      : ' · 排除上次推荐') + ' · 近 7 天听过的优先排除';
    return text;
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message, duration: 2000 });
  }

  private async loadDurations(): Promise<void> {
    try {
      const ids: number[] = this.result.items.map((item: MusicRecommendationItem): number => item.songId);
      const songs = await MusicSongDao.getByIds(ids);
      const values: number[] = [];
      for (let i = 0; i < ids.length; i++) {
        let duration = 0;
        for (let s = 0; s < songs.length; s++) {
          if (songs[s].id === ids[i]) {
            duration = songs[s].duration;
            break;
          }
        }
        values.push(duration);
      }
      this.durations = values;
    } catch (error) {
      this.durations = [];
    }
  }

  private indexBySongId(songId: number): number {
    for (let i = 0; i < this.result.items.length; i++) {
      if (this.result.items[i].songId === songId) {
        return i;
      }
    }
    return 0;
  }

  private itemMenu(songId: number): MenuElement[] {
    const items: MenuElement[] = [];
    const playItem: MenuElement = {
      value: '播放',
      action: () => {
        this.playAt(this.indexBySongId(songId));
      }
    };
    const addItem: MenuElement = {
      value: '加入歌单',
      action: () => {
        this.activeSongId = songId;
        this.showPlaylistPicker = true;
      }
    };
    items.push(playItem);
    items.push(addItem);
    return items;
  }

  private async addToPlaylist(playlistId: number): Promise<void> {
    this.showPlaylistPicker = false;
    try {
      await MusicPlaylistDao.addSong(playlistId, this.activeSongId);
      const current = AppStorage.get<number>('app_playlists_version');
      AppStorage.setOrCreate('app_playlists_version', (current === undefined ? 0 : current) + 1);
      this.toast('已加入歌单');
    } catch (error) {
      this.toast('加入歌单失败');
    }
  }

  private async createPlaylistAndAdd(name: string): Promise<void> {
    this.showPlaylistPicker = false;
    try {
      const playlistId = await MusicPlaylistDao.create(name);
      await MusicPlaylistDao.addSong(playlistId, this.activeSongId);
      const current = AppStorage.get<number>('app_playlists_version');
      AppStorage.setOrCreate('app_playlists_version', (current === undefined ? 0 : current) + 1);
      this.toast('已新建歌单并加入');
    } catch (error) {
      this.toast('新建歌单失败');
    }
  }

  private async restoreResult(): Promise<void> {
    try {
      const stored: MusicRecommendStoreData | undefined = await MusicRecommendResultDao.load();
      if (stored !== undefined && stored.payload.length > 0) {
        const parsed = JSON.parse(stored.payload) as MusicRecommendationResult;
        if (parsed !== null && Array.isArray(parsed.items) && parsed.items.length > 0) {
          const safe = new MusicRecommendationResult();
          safe.summary = typeof parsed.summary === 'string' ? parsed.summary : '';
          safe.provider = typeof parsed.provider === 'string' ? parsed.provider : '';
          safe.model = typeof parsed.model === 'string' ? parsed.model : '';
          safe.fromLocal = parsed.fromLocal === true;
          safe.promptTokens = typeof parsed.promptTokens === 'number' ? parsed.promptTokens : 0;
          safe.completionTokens = typeof parsed.completionTokens === 'number' ? parsed.completionTokens : 0;
          safe.totalTokens = typeof parsed.totalTokens === 'number' ? parsed.totalTokens : 0;
          safe.reasoning = typeof parsed.reasoning === 'string' ? parsed.reasoning : '';
          safe.tags = MusicRecommendationService.sanitizeTags(parsed.tags);
          safe.items = parsed.items;
          this.stopSummaryTyping();
          this.displaySummary = '';
          this.result = safe;
          this.hasResult = true;
          this.loadDurations();
          return;
        }
      }
    } catch (error) {
      MusicLogger.warn('RecommendPage', 'restore result failed');
    }
    this.generate();
  }

  private async persistResult(): Promise<void> {
    try {
      const data = new MusicRecommendStoreData();
      data.payload = JSON.stringify(this.result);
      data.provider = this.result.provider;
      data.promptTokens = this.result.promptTokens;
      data.completionTokens = this.result.completionTokens;
      data.totalTokens = this.result.totalTokens;
      data.updatedAt = Date.now();
      await MusicRecommendResultDao.save(data);
      const current = AppStorage.get<number>(MusicConstants.KEY_RECOMMEND_VERSION);
      AppStorage.setOrCreate(MusicConstants.KEY_RECOMMEND_VERSION, (current === undefined ? 0 : current) + 1);
    } catch (error) {
      MusicLogger.warn('RecommendPage', 'persist result failed');
    }
  }

  private async generate(): Promise<void> {
    this.loading = true;
    this.errorText = '';
    this.thinkingText = '';
    this.showThinking = false;
    this.stopSummaryTyping();
    this.displaySummary = '';
    try {
      const options = new MusicRecommendOptions();
      options.count = this.recommendCount;
      options.theme = this.recommendTheme;
      options.excludePlaylistIds = this.excludePlaylistIds;
      this.result = await MusicRecommendationService.recommend(options, (text: string) => {
        const value = typeof text === 'string' ? text : '';
        // 流式回调可能不在 UI 线程，必须切回 UI 上下文再改 @State
        try {
          this.getUIContext().runScopedTask(() => {
            this.thinkingText = value;
            try {
              this.thinkingScroller.scrollEdge(Edge.Bottom);
            } catch (error) {
              // scroller not attached yet
            }
          });
        } catch (error) {
          // page context unavailable
        }
      });
      this.hasResult = true;
      // 生成结束后思考过程自动收起，只保留可展开入口
      this.showThinking = false;
      this.persistResult();
      this.loadDurations();
      // 新结果就绪后用推荐歌曲替换整个播放队列并立即播放，避免旧队列残留
      const queue = await this.buildQueue();
      if (queue.length > 0) {
        MusicPlayerService.getInstance().setQueueSource('AI 推荐');
        MusicPlayerService.getInstance().setMode(MusicPlayMode.SEQUENCE);
        await MusicPlayerService.getInstance().loadQueue(queue, 0, true);
      }
      // 正文推荐语逐字打出，增加生成后的交互感
      this.startSummaryTyping(this.result.summary);
      // 个性化推荐完成后清空个性化选项，下一次回到综合推荐（数量恢复默认、无主题、不排除歌单）
      if (this.recommendTheme.length > 0 || this.excludePlaylistIds.length > 0 ||
        this.recommendCount !== 30) {
        await this.resetPersonalization();
      }
    } catch (error) {
      const message = error instanceof Error ? error.message : '推荐生成失败';
      this.errorText = message;
      MusicLogger.error('RecommendPage', 'generate failed: ' + message);
    } finally {
      this.loading = false;
    }
  }

  private onExternalImported(result: MusicRecommendationResult): void {
    this.showImport = false;
    this.loading = false;
    this.errorText = '';
    this.thinkingText = '';
    this.showThinking = false;
    this.stopSummaryTyping();
    this.displaySummary = '';
    this.result = result;
    this.hasResult = true;
    this.persistResult();
    this.loadDurations();
    this.toast('已导入 ' + result.items.length + ' 首外部推荐');
  }

  private async buildQueue(): Promise<MusicSongInfo[]> {
    const ids: number[] = this.result.items.map((item: MusicRecommendationItem): number => item.songId);
    return await MusicSongDao.getByIds(ids);
  }

  private async playAll(): Promise<void> {
    const queue = await this.buildQueue();
    if (queue.length > 0) {
      MusicPlayerService.getInstance().setQueueSource('AI 推荐');
      MusicPlayerService.getInstance().setMode(MusicPlayMode.SEQUENCE);
      await MusicPlayerService.getInstance().loadQueue(queue, 0, true);
    }
  }

  private async playAt(index: number): Promise<void> {
    const queue = await this.buildQueue();
    if (index >= 0 && index < queue.length) {
      MusicPlayerService.getInstance().setQueueSource('AI 推荐');
      MusicPlayerService.getInstance().setMode(MusicPlayMode.SEQUENCE);
      await MusicPlayerService.getInstance().loadQueue(queue, index, true);
      this.navStack.pushPath({ name: 'player' });
    }
  }

  build() {
    Stack() {
      Scroll() {
      Column({ space: 12 }) {
        Column({ space: 14 }) {
          Row({ space: 12 }) {
            Column({ space: 3 }) {
              Text('AI 推荐')
                .fontSize(30)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.music_text_primary'))
              Text(this.loading ? '正在分析你的听歌偏好…' : ('根据听歌偏好 · 默认 ' + this.recommendCount + ' 首，可个性化'))
                .fontSize(12)
                .fontColor($r('app.color.music_text_secondary'))
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Row({ space: 4 }) {
              MusicIcon({ kind: MusicIconKind.IMPORT, iconSize: 17, color: '#FFFFFF' })
              Text('导入')
                .fontSize(13)
                .fontColor(Color.White)
            }
            .height(36)
            .padding({ left: 12, right: 12 })
            .borderRadius(18)
            .clip(true)
            .linearGradient({ angle: 135, colors: [[MusicSkin.palette(this.appSkin).accent, 0.0], [MusicSkin.palette(this.appSkin).bright, 1.0]] })
            .shadow({ radius: 10, color: MusicSkin.alphaAccent(this.appSkin, '40'), offsetY: 3 })
            .onClick(() => {
              if (this.loading) {
                this.toast('正在生成推荐，请稍候');
                return;
              }
              this.showImport = true;
            })
          }
          .width('100%')

          Row({ space: 10 }) {
            Button(this.loading ? '推荐中...' : '生成推荐')
              .layoutWeight(1)
              .height(44)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .backgroundColor(MusicSkin.palette(this.appSkin).accent)
              .fontColor(Color.White)
              .borderRadius(22)
              .enabled(!this.loading)
              .onClick(() => {
                this.generate();
              })
            Button('个性化')
              .height(44)
              .fontSize(14)
              .backgroundColor($r('app.color.music_bg_card'))
              .fontColor($r('app.color.music_text_primary'))
              .borderRadius(22)
              .onClick(() => {
                this.openCustom();
              })
            if (this.hasResult && this.result.items.length > 0) {
              Button('播放全部')
                .height(44)
                .fontSize(15)
                .backgroundColor(MusicSkin.palette(this.appSkin).tint)
                .fontColor(MusicSkin.palette(this.appSkin).accent)
                .borderRadius(22)
                .onClick(() => {
                  this.playAll();
                })
            }
          }
          .width('100%')

          Text(this.customSummary())
            .fontSize(11)
            .fontColor($r('app.color.music_text_tertiary'))
            .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: this.topInset + 14, bottom: 12 })

        if (this.errorText.length > 0) {
          Text(this.errorText)
            .fontSize(13)
            .fontColor($r('app.color.music_danger'))
            .width('100%')
            .padding({ left: 16, right: 16 })
        }

        if (this.hasResult || this.loading) {
          Column({ space: 6 }) {
            Row({ space: 8 }) {
              Text(this.loading || !this.result.fromLocal ? 'AI 生成内容' : '本机推荐')
                .fontSize(10)
                .fontColor(Color.White)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .backgroundColor(MusicSkin.palette(this.appSkin).accent)
                .borderRadius(8)
              Text(this.loading ? 'DeepSeek 思考中' : (((typeof this.result.provider === 'string' && this.result.provider.length > 0) ? this.result.provider : '本机智能') + ' 推荐'))
                .fontSize(11)
                .fontColor(this.loading || !this.result.fromLocal ? MusicSkin.palette(this.appSkin).accent : $r('app.color.music_text_secondary'))
                .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                .backgroundColor(this.loading || !this.result.fromLocal ? MusicSkin.palette(this.appSkin).tint : $r('app.color.music_bg_subtle'))
                .borderRadius(8)
              Blank()
              Text(this.loading ? '推荐中…' : ('共 ' + (Array.isArray(this.result.items) ? this.result.items.length : 0) + ' 首'))
                .fontSize(11)
                .fontColor($r('app.color.music_text_secondary'))
            }
            .width('100%')

            Text() {
              Span(this.loading ? '正在生成推荐，思考过程会实时滚动…' : this.summaryBody())
              Span(this.summaryTyping && this.cursorOn ? '▍' : '')
                .fontColor(MusicSkin.palette(this.appSkin).accent)
            }
            .fontSize(13)
            .fontColor($r('app.color.music_text_primary'))
            .width('100%')

            if (!this.loading && this.result.tags.length > 0) {
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.result.tags, (tag: string) => {
                  Text(tag)
                    .fontSize(11)
                    .fontColor(MusicSkin.palette(this.appSkin).accent)
                    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    .backgroundColor(MusicSkin.palette(this.appSkin).tint)
                    .borderRadius(9)
                    .margin({ right: 6, bottom: 6 })
                }, (tag: string): string => tag)
              }
              .width('100%')
            }

            Text(this.result.fromLocal
              ? '以上推荐由本机智能根据你的曲库与听歌习惯生成，仅供参考；歌曲信息来自你的本地曲库。'
              : '以上推荐文字、推荐理由均由 AI 生成，仅供参考；歌曲信息来自你的本地曲库。')
              .fontSize(10)
              .fontColor($r('app.color.music_text_tertiary'))
              .width('100%')

            if (!this.loading && typeof this.result.model === 'string' && this.result.model.length > 0) {
              Text('使用模型：' + MusicSettingsStore.modelDisplayName(this.result.model))
                .fontSize(11)
                .fontColor($r('app.color.music_text_tertiary'))
                .width('100%')
            }

            if (this.loading) {
              Row({ space: 6 }) {
                LoadingProgress()
                  .width(14)
                  .height(14)
                Text('思考过程 · 实时生成中')
                  .fontSize(11)
                  .fontColor(MusicSkin.palette(this.appSkin).accent)
                Text('（' + this.thinkingText.length + ' 字）')
                  .fontSize(10)
                  .fontColor($r('app.color.music_text_tertiary'))
              }
              .width('100%')

              Scroll(this.thinkingScroller) {
                Text(this.thinkingText.length > 0 ? this.thinkingText : '正在等待模型思考…')
                  .fontSize(11)
                  .fontColor($r('app.color.music_text_secondary'))
                  .width('100%')
              }
              .width('100%')
              .height(200)
              .padding(10)
              .backgroundColor($r('app.color.music_bg_subtle'))
              .borderRadius(8)
              .scrollBar(BarState.Off)
              .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: false })
            } else if (typeof this.result.reasoning === 'string' && this.result.reasoning.length > 0) {
              Row({ space: 6 }) {
                Text(this.showThinking ? '收起思考过程' : '查看思考过程')
                  .fontSize(11)
                  .fontColor(MusicSkin.palette(this.appSkin).accent)
                Text('（' + this.result.reasoning.length + ' 字）')
                  .fontSize(10)
                  .fontColor($r('app.color.music_text_tertiary'))
              }
              .width('100%')
              .onClick(() => {
                this.showThinking = !this.showThinking;
              })

              if (this.showThinking) {
                Scroll(this.thinkingScroller) {
                  Text(this.result.reasoning)
                    .fontSize(11)
                    .fontColor($r('app.color.music_text_secondary'))
                    .width('100%')
                }
                .width('100%')
                .height(200)
                .padding(10)
                .backgroundColor($r('app.color.music_bg_subtle'))
                .borderRadius(8)
                .scrollBar(BarState.Off)
                .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: false })
              }
            }
          }
          .width('calc(100% - 24vp)')
          .padding(12)
          .backgroundColor($r('app.color.music_bg_card'))
          .borderRadius(12)
          .margin({ bottom: 6 })

          ForEach(this.result.items, (item: MusicRecommendationItem, index: number) => {
            Row({ space: 10 }) {
              Column({ space: 4 }) {
                Text(item.title)
                  .fontSize(16)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.music_text_primary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(item.artist.length > 0 ? item.artist : '未知艺术家')
                  .fontSize(12)
                  .fontColor($r('app.color.music_text_secondary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(item.reason)
                  .fontSize(11)
                  .fontColor($r('app.color.music_text_tertiary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              .onClick(() => {
                this.playAt(index);
              })

              Text(MusicFormatUtil.formatDuration(this.durations[index] !== undefined ? this.durations[index] : 0))
                .fontSize(12)
                .fontColor($r('app.color.music_text_secondary'))

              Column() {
                MusicIcon({ kind: MusicIconKind.MORE, iconSize: 16, color: '#8A8A8E', darkColor: '#9AA3B5' })
              }
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .justifyContent(FlexAlign.Center)
              .bindMenu(this.itemMenu(item.songId))
            }
            .width('calc(100% - 24vp)')
            .padding({ left: 16, right: 12, top: 12, bottom: 12 })
            .backgroundColor($r('app.color.music_bg_card'))
            .borderRadius(12)
          }, (item: MusicRecommendationItem): string => '' + item.songId)
        } else if (!this.loading && this.errorText.length === 0) {
          Column({ space: 8 }) {
            Text('还没有推荐结果')
              .fontSize(15)
              .fontColor($r('app.color.music_text_primary'))
            Text('点击「生成推荐」开始，或在右上角「导入」粘贴其他大模型的推荐；生成推荐需先在设置中填写 DeepSeek API Key')
              .fontSize(12)
              .fontColor($r('app.color.music_text_secondary'))
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .padding(24)
        }
      }
      .width('100%')
      .padding({ bottom: 184 + this.bottomInset })
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: false })

      if (this.showCustom) {
        MusicRecommendCustomDialog({
          count: this.recommendCount,
          theme: this.recommendTheme,
          playlists: this.playlists,
          checkedIds: this.excludePlaylistIds,
          onCancel: () => {
            this.showCustom = false;
          },
          onConfirm: (count: number, theme: string, ids: number[]) => {
            this.saveCustomOptions(count, theme, ids);
          }
        })
      }

      if (this.showImport) {
        MusicRecommendImportDialog({
          count: this.recommendCount,
          theme: this.recommendTheme,
          excludePlaylistIds: this.excludePlaylistIds,
          onCancel: () => {
            this.showImport = false;
          },
          onImported: (result: MusicRecommendationResult) => {
            this.onExternalImported(result);
          }
        })
      }

      if (this.showPlaylistPicker) {
        MusicPlaylistPickerDialog({
          onCancel: () => {
            this.showPlaylistPicker = false;
          },
          onSelectExisting: (playlistId: number) => {
            this.addToPlaylist(playlistId);
          },
          onCreateAndSelect: (name: string) => {
            this.createPlaylistAndAdd(name);
          }
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
