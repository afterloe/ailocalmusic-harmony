import { AbilityConstant, Configuration, ConfigurationConstant, EnvironmentCallback, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { rpc } from '@kit.IPCKit';
import { window, display } from '@kit.ArkUI';
import { MusicAppContextHolder } from '../common/MusicAppContextHolder';
import { MusicDatabase } from '../db/MusicDatabase';
import { MusicHistoryDao } from '../db/MusicHistoryDao';
import { MusicSongDao } from '../db/MusicSongDao';
import { MusicPlaylistDao } from '../db/MusicPlaylistDao';
import { MusicSettingsStore } from '../service/MusicSettingsStore';
import { MusicPlayerService } from '../service/MusicPlayerService';
import { MusicRecommendationService } from '../service/MusicRecommendationService';
import { MusicCardService } from '../service/MusicCardService';
import { MusicScanService } from '../service/MusicScanService';
import { MusicRecommendResultDao } from '../db/MusicRecommendResultDao';
import { MusicRecommendStoreData } from '../model/MusicRecommendStore';
import { MusicRecommendationItem, MusicRecommendOptions } from '../model/MusicRecommendation';
import { MusicLogger } from '../common/MusicLogger';
import { MusicConstants } from '../common/MusicConstants';
import { MusicCarMode } from '../common/MusicCarMode';

const DOMAIN = 0x0000;

class CardCallParams {
  command?: string;
}

class CardCallResult implements rpc.Parcelable {
  marshalling(messageSequence: rpc.MessageSequence): boolean {
    return true;
  }

  unmarshalling(messageSequence: rpc.MessageSequence): boolean {
    return true;
  }
}

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | undefined = undefined;
  private playerReady: boolean = false;
  private pendingCardCommand: string = '';
  private recommendRunning: boolean = false;
  private recommendCooldownUntil: number = 0;
  private lastAppliedDark: boolean | undefined = undefined;
  private pendingDark: boolean = false;
  private themeSyncScheduled: boolean = false;
  private pageLoaded: boolean = false;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
    MusicAppContextHolder.setContext(this.context);
    this.applyMissionLabel();
    AppStorage.setOrCreate(MusicConstants.KEY_DARK_MODE,
      this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    AppStorage.setOrCreate('app_skin', 0);
    AppStorage.setOrCreate(MusicConstants.KEY_APP_FOREGROUND, true);
    AppStorage.setOrCreate(MusicCarMode.KEY_ON_HICAR, false);
    this.initCarMode();
    this.bindThemeEnvironment();
    AppStorage.setOrCreate(MusicConstants.KEY_SONGS_VERSION, 0);
    AppStorage.setOrCreate(MusicConstants.KEY_PLAYLISTS_VERSION, 0);
    AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_SONG_ID, -1);
    AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_TITLE, '');
    AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_ARTIST, '');
    AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_ALBUM, '');
    AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_IS_PLAYING, false);
    AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_POSITION, 0);
    AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_DURATION, 0);
    // 播放模式由 MusicPlayerService.init 从持久化配置读取后写入，避免这里重置成错误模式
    setTimeout(() => {
      if (!this.recommendRunning && this.pendingCardCommand !== 'recommend30') {
        MusicCardService.resetGeneratingState();
      }
    }, 1500);
    try {
      this.callee.on('cardCommand', this.onCardCommand);
    } catch (error) {
      MusicLogger.warn('EntryAbility', 'register card command failed');
    }
    this.bootstrap();
  }

  private onCardCommand = (data: rpc.MessageSequence): CardCallResult => {
    try {
      const raw = data.readString();
      const params = JSON.parse(raw) as CardCallParams;
      if (params.command !== undefined && params.command.length > 0) {
        MusicLogger.info('EntryAbility', 'card command=' + params.command +
          ' playerReady=' + this.playerReady);
        if (params.command === 'recommend30') {
          MusicCardService.setRecommendState('generating', 'AI 正在生成…');
        }
        this.pendingCardCommand = params.command;
        if (this.playerReady) {
          this.applyPendingCardCommand();
        }
      }
    } catch (error) {
      MusicLogger.warn('EntryAbility', 'card command parse failed');
    }
    return new CardCallResult();
  };

  private applyPendingCardCommand(): void {
    const command = this.pendingCardCommand;
    if (command.length === 0) {
      return;
    }
    this.pendingCardCommand = '';
    const player = MusicPlayerService.getInstance();
    if (command === 'toggle') {
      player.toggle();
    } else if (command === 'next') {
      player.next();
    } else if (command === 'previous') {
      player.previous();
    } else if (command === 'recommend30') {
      this.playRecommend30();
    }
  }

  private async playRecommend30(): Promise<void> {
    if (this.recommendRunning) {
      return;
    }
    if (Date.now() < this.recommendCooldownUntil) {
      await MusicCardService.setRecommendState('idle', '请稍后再试');
      return;
    }
    this.recommendRunning = true;
    await MusicCardService.setRecommendState('generating', 'AI 正在生成…');
    try {
      MusicLogger.info('EntryAbility', 'card recommend30 start');
      await MusicPlayerService.getInstance().ensureBackgroundRunning();
      const options = new MusicRecommendOptions();
      options.count = 30;
      const result = await MusicRecommendationService.recommend(options);
      MusicLogger.info('EntryAbility', 'card recommend30 generated, items=' + result.items.length);
      const data = new MusicRecommendStoreData();
      data.payload = JSON.stringify(result);
      data.provider = result.provider;
      data.promptTokens = result.promptTokens;
      data.completionTokens = result.completionTokens;
      data.totalTokens = result.totalTokens;
      data.updatedAt = Date.now();
      await MusicRecommendResultDao.save(data);
      const current = AppStorage.get<number>(MusicConstants.KEY_RECOMMEND_VERSION);
      AppStorage.setOrCreate(MusicConstants.KEY_RECOMMEND_VERSION,
        (current === undefined ? 0 : current) + 1);
      const ids: number[] = result.items.map(
        (item: MusicRecommendationItem): number => item.songId);
      const songs = await MusicSongDao.getByIds(ids);
      if (songs.length === 0) {
        throw new Error('没有可播放的推荐歌曲');
      }
      await MusicPlayerService.getInstance().loadQueue(songs, 0, true);
      const isLocal = result.provider.indexOf('本机') >= 0 || result.provider.indexOf('本地') >= 0;
      await MusicCardService.setRecommendState('done',
        isLocal ? '已播放本地推荐' : '已生成 30 首，正在播放');
      this.recommendCooldownUntil = Date.now() + 10000;
      MusicLogger.info('EntryAbility', 'card recommend30 ready, songs=' + songs.length);
    } catch (error) {
      const message = error instanceof Error ? error.message : JSON.stringify(error);
      await MusicCardService.setRecommendState('error', '生成失败，请重试');
      this.recommendCooldownUntil = Date.now() + 5000;
      MusicLogger.error('EntryAbility', 'card recommend30 failed: ' + message);
    } finally {
      this.recommendRunning = false;
    }
  }

  private applySafeArea(windowStage: window.WindowStage): void {
    try {
      const mainWindow = windowStage.getMainWindowSync();
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      let bottomPx = area.bottomRect.height;
      try {
        const gesture = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM_GESTURE);
        if (gesture.bottomRect.height > bottomPx) {
          bottomPx = gesture.bottomRect.height;
        }
      } catch (error) {
        // gesture area unavailable on some devices
      }
      const density = display.getDefaultDisplaySync().densityPixels;
      const rate = density > 0 ? density : 3;
      const topVp = area.topRect.height / rate;
      const bottomVp = bottomPx / rate;
      AppStorage.setOrCreate(MusicConstants.KEY_TOP_INSET, topVp);
      AppStorage.setOrCreate(MusicConstants.KEY_BOTTOM_INSET, bottomVp);
      MusicLogger.info('EntryAbility', 'insets top=' + topVp + ' bottom=' + bottomVp);
    } catch (error) {
      AppStorage.setOrCreate(MusicConstants.KEY_TOP_INSET, 24);
      AppStorage.setOrCreate(MusicConstants.KEY_BOTTOM_INSET, 0);
      MusicLogger.warn('EntryAbility', 'apply safe area failed');
    }
  }

  private setupWindow(windowStage: window.WindowStage): void {
    try {
      const mainWindow = windowStage.getMainWindowSync();
      this.mainWindow = mainWindow;
      mainWindow.setWindowLayoutFullScreen(true);
      // 系统栏在 loadContent 完成回调里再设置，避免页面还在加载时提前操作窗口；
      // 若页面已加载完成（回调先于本方法执行），这里补一次。
      if (this.pageLoaded) {
        this.applyThemeBars();
      }
    } catch (error) {
      MusicLogger.warn('EntryAbility', 'setup window failed');
    }
  }

  /**
   * HarmonyOS 7 状态栏“快捷返回前应用”读取的是任务标签（mission label）。
   * 不显式设置时系统会显示占位文本 “label”，这里同步为应用名。
   */
  private async applyMissionLabel(): Promise<void> {
    try {
      await this.context.setMissionLabel('AI本地音乐播放器');
      MusicLogger.info('EntryAbility', 'mission label applied');
    } catch (error) {
      MusicLogger.warn('EntryAbility', 'set mission label failed');
    }
  }

  private bindThemeEnvironment(): void {
    try {
      const callback: EnvironmentCallback = {
        onConfigurationUpdated: (config: Configuration) => {
          this.handleThemeChange(config);
        },
        onMemoryLevel: (level: AbilityConstant.MemoryLevel) => {
          MusicLogger.info('EntryAbility', 'memory level changed: ' + level);
        }
      };
      this.context.getApplicationContext().on('environment', callback);
    } catch (error) {
      MusicLogger.warn('EntryAbility', 'bind theme environment failed');
    }
  }

  /**
   * 应用从未在代码里固定 LIGHT/DARK，启动时显式恢复“跟随系统”。
   * SDK 约束：必须在窗口创建且页面 loadContent 完成后调用，否则设置可能不生效，
   * 并会在启动阶段额外触发一次全局配置变更，与系统栏更新叠加时容易卡死。
   */
  private applyFollowSystemColorMode(): void {
    if (!this.pageLoaded) {
      return;
    }
    try {
      this.context.getApplicationContext().setColorMode(
        ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
      MusicLogger.info('EntryAbility', 'follow-system color mode applied');
    } catch (error) {
      MusicLogger.warn('EntryAbility', 'set follow-system color mode failed');
    }
  }

  private handleThemeChange(config: Configuration): void {
    const dark = config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    this.scheduleThemeApply(dark);
  }

  private scheduleThemeApply(dark: boolean): void {
    this.pendingDark = dark;
    if (this.themeSyncScheduled) {
      return;
    }
    this.themeSyncScheduled = true;
    // 不在配置回调里直接操作窗口：先让回调返回，再切到 UI 上下文更新系统栏，
    // 避免系统配置刷新和窗口 API 重入导致主线程卡死。
    setTimeout(() => {
      this.themeSyncScheduled = false;
      const value = this.pendingDark;
      const mainWindow = this.mainWindow;
      if (mainWindow !== undefined) {
        try {
          mainWindow.getUIContext().runScopedTask(() => {
            this.applyThemeBarsWith(value);
          });
          return;
        } catch (error) {
          MusicLogger.warn('EntryAbility', 'theme sync on ui context failed');
        }
      }
      this.applyThemeBarsWith(value);
    }, 0);
  }

  private applyThemeBars(): void {
    const dark = this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    this.applyThemeBarsWith(dark);
  }

  private applyThemeBarsWith(dark: boolean): void {
    if (AppStorage.get<boolean>(MusicConstants.KEY_DARK_MODE) !== dark) {
      AppStorage.setOrCreate(MusicConstants.KEY_DARK_MODE, dark);
    }
    const mainWindow = this.mainWindow;
    if (mainWindow === undefined || this.lastAppliedDark === dark) {
      return;
    }
    try {
      mainWindow.setWindowSystemBarProperties({
        statusBarColor: '#00000000',
        navigationBarColor: '#00000000',
        statusBarContentColor: dark ? '#FFFFFF' : '#1B1B1F',
        navigationBarContentColor: dark ? '#FFFFFF' : '#1B1B1F'
      });
      // 不再调用 setWindowBackgroundColor：页面根容器已用主题背景铺满，
      // 该 API 在部分窗口阶段/机型不可用，且会把上一轮深色底留在窗口上。
      this.lastAppliedDark = dark;
      MusicLogger.info('EntryAbility', 'theme bars applied dark=' + dark);
    } catch (error) {
      MusicLogger.warn('EntryAbility', 'apply theme bars failed');
    }
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    this.handleThemeChange(newConfig);
    this.refreshCarMode();
  }

  private currentDisplayId(): number {
    const displayId = this.context.config.displayId;
    return typeof displayId === 'number' ? displayId : 0;
  }

  private initCarMode(): void {
    try {
      MusicCarMode.init(this.currentDisplayId());
    } catch (error) {
      MusicLogger.warn('EntryAbility', 'init car mode failed');
    }
  }

  private refreshCarMode(): void {
    try {
      MusicCarMode.refresh(this.currentDisplayId());
    } catch (error) {
      MusicLogger.warn('EntryAbility', 'refresh car mode failed');
    }
  }

  private async cleanupMockData(): Promise<void> {
    try {
      const done = await MusicSettingsStore.getNumber(MusicConstants.PREF_MOCK_CLEANUP_DONE, 0);
      if (done === 1) {
        return;
      }
      await MusicSongDao.deleteByUriPrefix('mock://');
      await MusicPlaylistDao.deleteByName('通勤路上');
      await MusicPlaylistDao.deleteByName('夜晚低语');
      await MusicSettingsStore.setNumber(MusicConstants.PREF_MOCK_CLEANUP_DONE, 1);
      MusicLogger.info('EntryAbility', 'mock data cleaned');
    } catch (error) {
      MusicLogger.warn('EntryAbility', 'mock cleanup failed');
    }
  }

  private async bootstrap(): Promise<void> {
    try {
      await MusicDatabase.ensureReady();
      AppStorage.setOrCreate('app_skin', await MusicSettingsStore.getNumber('app_skin', 0));
      await MusicHistoryDao.purgeOlderThan(MusicConstants.HISTORY_RETENTION_DAYS);
      await this.cleanupMockData();
      await MusicPlayerService.getInstance().init(this.context);
      this.playerReady = true;
      this.applyPendingCardCommand();
      await MusicScanService.activateAll();
      MusicLogger.info('EntryAbility', 'bootstrap finished');
    } catch (error) {
      MusicLogger.error('EntryAbility', 'bootstrap failed: ' + JSON.stringify(error));
    }
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
    try {
      this.callee.off('cardCommand');
    } catch (error) {
      MusicLogger.warn('EntryAbility', 'unregister card command failed');
    }
    MusicCarMode.release();
    MusicPlayerService.getInstance().release();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
      // 页面加载完成后再恢复“跟随系统”，这是 setColorMode 的 SDK 约束；
      // 原来在 loadContent 返回时就调用，页面还没加载完，设置可能不生效并引发启动期卡死。
      this.pageLoaded = true;
      this.applyFollowSystemColorMode();
      this.applyThemeBars();
    });

    this.setupWindow(windowStage);
    this.applySafeArea(windowStage);
    this.refreshCarMode();
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
    this.mainWindow = undefined;
    this.lastAppliedDark = undefined;
    this.pageLoaded = false;
  }

  /**
   * 从实况窗/灵动岛、桌面卡片或应用图标再次拉起时走这里。
   * 正在播放时标记一次“跳转播放页”请求，由 Index 侧消费，
   * 避免只把应用拉到首页而不进入当前歌曲的播放界面。
   */
  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onNewWant');
    AppStorage.setOrCreate(MusicConstants.KEY_ROUTE_PLAYER, true);
  }

  onForeground(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
    AppStorage.setOrCreate(MusicConstants.KEY_APP_FOREGROUND, true);
    // 后台期间系统可能已切换深浅色；回到前台主动对齐一次，避免沿用旧的系统栏/图标状态
    const nowDark = this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    const knownDark = AppStorage.get<boolean>(MusicConstants.KEY_DARK_MODE);
    if (this.pageLoaded && knownDark !== undefined && knownDark !== nowDark) {
      // 说明后台期间漏掉了配置回调；再恢复一次“跟随系统”，让资源按当前系统模式重算
      this.applyFollowSystemColorMode();
    }
    this.applyThemeBarsWith(nowDark);
    this.refreshCarMode();
  }

  onBackground(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
    // 停止页面高频定时器/动画，防止后台空转在回到前台时集中排空渲染任务导致卡死
    AppStorage.setOrCreate(MusicConstants.KEY_APP_FOREGROUND, false);
  }
}
