import { avSession } from '@kit.AVSessionKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { wantAgent, WantAgent, Want, common } from '@kit.AbilityKit';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { MusicSongInfo } from '../model/MusicSongInfo';
import { MusicPlayMode, MusicPlayModeUtil } from '../model/MusicPlayMode';
import { MusicConstants } from '../common/MusicConstants';
import { MusicLogger } from '../common/MusicLogger';
import { MusicAppContextHolder } from '../common/MusicAppContextHolder';
import { MusicSongDao } from '../db/MusicSongDao';
import { MusicHistoryDao } from '../db/MusicHistoryDao';
import { MusicSettingsStore } from './MusicSettingsStore';
import { MusicNativeEvent, MusicNativePlayer } from './MusicNativePlayer';
import { MusicCardService } from './MusicCardService';
import { MusicSoundEffectUtil } from '../model/MusicSoundEffect';

const PLAYER_TAG: string = 'MusicPlayerService';
/** 音频中断提示（OH_AudioInterrupt_Hint） */
const INTERRUPT_HINT_RESUME: number = 1;
const INTERRUPT_HINT_PAUSE: number = 2;
const INTERRUPT_HINT_STOP: number = 3;
const INTERRUPT_HINT_DUCK: number = 4;
const INTERRUPT_HINT_UNDUCK: number = 5;
const INTERRUPT_HINT_MUTE: number = 6;
const INTERRUPT_HINT_UNMUTE: number = 7;
/** 输出设备变化原因（OH_AudioStream_DeviceChangeReason） */
const DEVICE_REASON_OLD_UNAVAILABLE: number = 2;
const DEVICE_REASON_OVERRIDE: number = 3;
// 切歌淡出时长：旧歌平滑退场后再换源，配合新歌淡入形成连续过渡
/** 切歌淡出时长：只需消除硬切的爆音，越短越无感 */
const FADE_OUT_MS: number = 70;
/** 双管线交叉淡化时长：主路淡出、备路淡入的重叠时间 */
const CROSSFADE_MS: number = 380;

export class MusicPlayerService {
  private static instance: MusicPlayerService | undefined = undefined;

  /** 主/备两路原生播放管线：主路播放时备路预加载下一首，切歌时交叉淡化实现无缝衔接 */
  private players: MusicNativePlayer[] = [new MusicNativePlayer(0), new MusicNativePlayer(1)];
  private activeIndex: number = 0;
  private slotFiles: (fs.File | undefined)[] = [undefined, undefined];
  /** 备路已预加载的队列下标与歌曲 id（防止队列被编辑后错播） */
  private preloadQueueIndex: number = -1;
  private preloadSongId: number = -1;
  private preloadReady: boolean = false;
  private preloadTimer: number = -1;
  private crossfadeTimer: number = -1;
  private crossfading: boolean = false;
  private session: avSession.AVSession | undefined = undefined;
  private context: common.UIAbilityContext | undefined = undefined;
  private queue: MusicSongInfo[] = [];
  private currentIndex: number = -1;
  private currentSong: MusicSongInfo | undefined = undefined;
  private mode: MusicPlayMode = MusicPlayMode.SEQUENCE;
  private shuffleOrder: number[] = [];
  private shuffleCursor: number = 0;
  private pendingAutoPlay: boolean = false;
  private sourcePrepared: boolean = false;
  /** 被系统/其他应用的音频焦点抢占而暂停（区别于用户手动暂停），中断结束后可自动续播 */
  private systemInterrupted: boolean = false;
  /** 用户最近一次操作是主动暂停：中断结束时不再自动续播 */
  private userPaused: boolean = false;
  private effectEnabled: boolean = true;
  private queueSource: string = '本地歌曲';
  private artworkUri: string = '';
  private soundPreset: number = 0;
  private soundBands: number[] = [0, 0, 0, 0, 0];
  private bgRunning: boolean = false;
  private lastPosUpdate: number = 0;
  private lastSessionUpdate: number = 0;
  private fadeTimer: number = -1;
  private fadeValue: number = 1.0;
  private prepareSeq: number = 0;
  private lastRecordedSeq: number = -1;
  /** 防止旧音频流水线重复上报 COMPLETED 导致一次播完连跳两首 */
  private lastCompletedAt: number = 0;

  static getInstance(): MusicPlayerService {
    if (MusicPlayerService.instance === undefined) {
      MusicPlayerService.instance = new MusicPlayerService();
    }
    return MusicPlayerService.instance;
  }

  async init(context: common.UIAbilityContext): Promise<void> {
    this.context = context;
    try {
      // 默认顺序播放，和界面初始值保持一致；用户选择过的模式以持久化值为准
      const storedMode = await MusicSettingsStore.getNumber(MusicConstants.PREF_PLAY_MODE,
        MusicPlayMode.SEQUENCE);
      this.mode = MusicPlayModeUtil.fromNumber(storedMode);
    } catch (error) {
      this.mode = MusicPlayMode.SEQUENCE;
    }
    try {
      this.soundPreset = MusicSoundEffectUtil.normalize(await MusicSettingsStore.getSoundPreset());
      this.soundBands = await MusicSettingsStore.getSoundBands();
      this.effectEnabled = this.soundPreset !== 0;
    } catch (error) {
      this.soundPreset = 0;
      this.soundBands = [0, 0, 0, 0, 0];
      this.effectEnabled = false;
    }
    AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_MODE, this.mode);
    MusicNativePlayer.setup((handle: number, event: number, value: number) => {
      this.handleNativeEvent(handle, event, value);
    });
    this.player().setEffect(this.soundPreset);
    this.standby().setEffect(this.soundPreset);
    await this.restoreQueue();
  }

  private player(): MusicNativePlayer {
    return this.players[this.activeIndex];
  }

  private standbyIndex(): number {
    return 1 - this.activeIndex;
  }

  private standby(): MusicNativePlayer {
    return this.players[this.standbyIndex()];
  }

  private closeSlotFile(index: number): void {
    const file = this.slotFiles[index];
    this.slotFiles[index] = undefined;
    if (file !== undefined) {
      try {
        fs.closeSync(file);
      } catch (error) {
        MusicLogger.warn(PLAYER_TAG, 'close slot file failed');
      }
    }
  }

  /**
   * 备路预加载下一首：主路播放时另起一条解码管线准备下一曲。
   * 预加载是同步的原生调用，延迟执行避免卡在切歌/起播的瞬间。
   */
  private schedulePreload(): void {
    this.cancelPreloadTimer();
    this.preloadTimer = setTimeout(() => {
      this.preloadTimer = -1;
      this.preloadNext();
    }, 500);
  }

  private cancelPreloadTimer(): void {
    if (this.preloadTimer !== -1) {
      clearTimeout(this.preloadTimer);
      this.preloadTimer = -1;
    }
  }

  private cancelCrossfadeTimer(): void {
    if (this.crossfadeTimer !== -1) {
      clearTimeout(this.crossfadeTimer);
      this.crossfadeTimer = -1;
    }
  }

  /** 预判“下一首”（与 next() 的推进规则一致；随机模式下一轮顺序会重建，无法预知的场景不预加载） */
  private computePreloadNextIndex(): number {
    if (this.queue.length <= 1) {
      return -1;
    }
    if (this.mode === MusicPlayMode.SHUFFLE) {
      if (this.shuffleOrder.length === 0) {
        return -1;
      }
      const cursor = this.shuffleCursor + 1;
      if (cursor >= this.shuffleOrder.length) {
        return -1;
      }
      return this.shuffleOrder[cursor];
    }
    return (this.currentIndex + 1) % this.queue.length;
  }

  private preloadNext(): void {
    if (this.crossfading || !this.isPlaying()) {
      return;
    }
    const nextIndex = this.computePreloadNextIndex();
    if (nextIndex < 0 || nextIndex === this.currentIndex || nextIndex >= this.queue.length) {
      return;
    }
    const song = this.queue[nextIndex];
    if (this.preloadReady && this.preloadQueueIndex === nextIndex && this.preloadSongId === song.id) {
      return;
    }
    const slot = this.standbyIndex();
    const standby = this.players[slot];
    this.preloadReady = false;
    this.preloadQueueIndex = -1;
    this.preloadSongId = -1;
    standby.release();
    this.closeSlotFile(slot);
    try {
      const file = fs.openSync(song.uri, fs.OpenMode.READ_ONLY);
      this.slotFiles[slot] = file;
      let size = 0;
      try {
        size = fs.statSync(file.fd).size;
      } catch (error) {
        size = 0;
      }
      standby.setEffect(this.soundPreset);
      standby.setVolume(0);
      standby.setSource(file.fd, size);
      this.preloadQueueIndex = nextIndex;
      this.preloadSongId = song.id;
      standby.prepare(false);
      MusicLogger.info(PLAYER_TAG, 'preload next index=' + nextIndex + ' songId=' + song.id +
        ' slot=' + slot);
    } catch (error) {
      MusicLogger.warn(PLAYER_TAG, 'preload next failed: ' + JSON.stringify(error));
      this.preloadQueueIndex = -1;
      this.preloadSongId = -1;
      this.closeSlotFile(slot);
    }
  }

  /** 备路确实就绪且与目标一致时才走交叉淡化 */
  private canCrossfadeTo(index: number): boolean {
    if (!this.preloadReady || this.preloadQueueIndex !== index || index < 0 ||
      index >= this.queue.length) {
      return false;
    }
    return this.preloadSongId === this.queue[index].id;
  }

  /**
   * 双管线交叉淡化切歌：备路（已预加载）起播并淡入，主路淡出后退役。
   * 全程无静音间隙，效果等同系统音乐应用的无缝切歌。
   */
  private crossfadeTo(index: number): void {
    const song = this.queue[index];
    const oldIndex = this.activeIndex;
    const newIndex = this.standbyIndex();
    const oldPlayer = this.players[oldIndex];
    const newPlayer = this.players[newIndex];
    this.prepareSeq = this.prepareSeq + 1;
    this.currentIndex = index;
    this.currentSong = song;
    if (this.mode === MusicPlayMode.SHUFFLE) {
      const position = this.shuffleOrder.indexOf(index);
      if (position >= 0) {
        this.shuffleCursor = position;
      }
    }
    this.publishSong(song);
    this.bumpQueueVersion();
    MusicLogger.info(PLAYER_TAG, 'crossfade to index=' + index + ' songId=' + song.id +
      ' from slot=' + oldIndex + ' to slot=' + newIndex);
    // 事件路由立即切到新管线，旧管线只负责淡出
    this.activeIndex = newIndex;
    this.preloadReady = false;
    this.preloadQueueIndex = -1;
    this.preloadSongId = -1;
    this.sourcePrepared = true;
    this.pendingAutoPlay = false;
    this.crossfading = true;
    this.stopFade();
    this.fadeValue = 1.0;
    newPlayer.cancelFade();
    newPlayer.setVolume(0);
    newPlayer.play();
    newPlayer.startFade(1.0, CROSSFADE_MS);
    oldPlayer.cancelFade();
    oldPlayer.startFade(0.0, CROSSFADE_MS);
    this.cancelCrossfadeTimer();
    this.crossfadeTimer = setTimeout(() => {
      this.crossfadeTimer = -1;
      this.crossfading = false;
      oldPlayer.pause();
      oldPlayer.release();
      this.closeSlotFile(oldIndex);
      // 旧管线退役后再为新的下一首预加载
      this.schedulePreload();
    }, CROSSFADE_MS + 60);
    this.persistQueue();
  }

  private handleNativeEvent(handle: number, event: number, value: number): void {
    if (handle !== this.player().handle) {
      // 备路管线的事件：只关心预加载完成，其余（含退役阶段）忽略
      if (event === MusicNativeEvent.PREPARED && handle === this.standby().handle) {
        this.preloadReady = this.preloadQueueIndex >= 0;
        MusicLogger.info(PLAYER_TAG, 'preload ready index=' + this.preloadQueueIndex);
      }
      return;
    }
    if (event === MusicNativeEvent.PREPARED) {
      this.sourcePrepared = true;
      this.applyEffectToPlayer();
      if (this.pendingAutoPlay) {
        this.pendingAutoPlay = false;
        this.player().play();
      }
    } else if (event === MusicNativeEvent.PLAYING) {
      AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_IS_PLAYING, true);
      this.syncCard(true);
      // 起播淡入：交叉淡化时由淡化曲线接管，普通起播 180ms 即可
      if (!this.crossfading) {
        this.fadeTo(1.0, 180);
      }
      this.updateSessionState(true);
      this.startBackground();
      // 只在真正发出声音时记账；prepareSeq 相同的暂停/恢复不重复计入历史
      if (this.lastRecordedSeq !== this.prepareSeq) {
        this.lastRecordedSeq = this.prepareSeq;
        const song = this.currentSong;
        if (song !== undefined) {
          this.recordPlay(song.id);
        }
      }
      // 起播稳定后为下一首预加载（双管线），切歌时即可交叉淡化
      if (!this.crossfading) {
        this.schedulePreload();
      }
    } else if (event === MusicNativeEvent.PAUSED) {
      AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_IS_PLAYING, false);
      this.syncCard(false);
      this.updateSessionState(false);
    } else if (event === MusicNativeEvent.COMPLETED) {
      const now = Date.now();
      if (now - this.lastCompletedAt < 500) {
        MusicLogger.warn(PLAYER_TAG, 'duplicate completion ignored');
        return;
      }
      this.lastCompletedAt = now;
      this.fadeValue = 0;
      this.player().setVolume(0);
      this.syncCard(false);
      this.onCompleted();
    } else if (event === MusicNativeEvent.ERROR) {
      AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_IS_PLAYING, false);
      MusicLogger.error(PLAYER_TAG, 'native player error: ' + value);
    } else if (event === MusicNativeEvent.TIME) {
      this.handleTime(value);
    } else if (event === MusicNativeEvent.DURATION) {
      AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_DURATION, value);
    } else if (event === MusicNativeEvent.INTERRUPT) {
      this.handleInterrupt(value);
    } else if (event === MusicNativeEvent.DEVICE_CHANGE) {
      this.handleDeviceChange(value);
    }
  }

  /**
   * 输出设备变化（官方建议：设备不可用时暂停播放）。
   * 拔耳机/蓝牙断开时立即淡出暂停，避免声音外放；视为用户暂停，不自动续播。
   */
  private handleDeviceChange(reason: number): void {
    if (reason === DEVICE_REASON_OLD_UNAVAILABLE || reason === DEVICE_REASON_OVERRIDE) {
      if (this.isPlaying()) {
        this.userPaused = true;
        this.systemInterrupted = false;
        this.persistQueue();
        this.fadeTo(0.0, 120, () => {
          this.player().pause();
        });
        MusicLogger.info(PLAYER_TAG, 'output device unavailable, pause playback reason=' + reason);
      }
    }
  }

  /**
   * 处理音频焦点中断（其他应用广告/短视频/来电等抢占焦点）：
   * 被抢占时暂停并标记「系统中断」；中断结束（RESUME/UNMUTE）且用户没手动暂停时自动续播，
   * 对齐系统音乐应用的播控体验。DUCK/UNDUCK 只做音量压低与恢复。
   */
  private handleInterrupt(value: number): void {
    const hint = Math.round(value % 100);
    if (hint === INTERRUPT_HINT_PAUSE || hint === INTERRUPT_HINT_STOP || hint === INTERRUPT_HINT_MUTE) {
      if (this.isPlaying()) {
        this.systemInterrupted = true;
        // 走淡出再暂停，避免被打断时出现爆音；不置 userPaused，便于之后自动续播
        this.fadeTo(0.0, 200, () => {
          this.player().pause();
        });
      }
      MusicLogger.info(PLAYER_TAG, 'audio focus interrupted hint=' + hint);
      return;
    }
    if (hint === INTERRUPT_HINT_DUCK) {
      if (this.isPlaying()) {
        this.player().startFade(0.3, 200);
      }
      return;
    }
    if (hint === INTERRUPT_HINT_UNDUCK) {
      if (this.isPlaying()) {
        this.player().startFade(1.0, 200);
      }
      return;
    }
    if (hint === INTERRUPT_HINT_RESUME || hint === INTERRUPT_HINT_UNMUTE) {
      const wasInterrupted = this.systemInterrupted;
      this.systemInterrupted = false;
      if (wasInterrupted && !this.userPaused && !this.isPlaying()) {
        MusicLogger.info(PLAYER_TAG, 'audio focus returned, auto resume');
        this.play();
      }
    }
  }

  private handleTime(time: number): void {
    const now = Date.now();
    if (now - this.lastPosUpdate >= 300) {
      this.lastPosUpdate = now;
      AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_POSITION, time);
    }
    if (now - this.lastSessionUpdate >= 1000) {
      this.lastSessionUpdate = now;
      this.updateSessionPosition(time);
    }
  }

  private onCompleted(): void {
    if (this.mode === MusicPlayMode.SINGLE_LOOP && this.currentIndex >= 0) {
      this.playAt(this.currentIndex, true);
      return;
    }
    this.next();
  }

  private buildShuffleOrder(startIndex: number): void {
    const count = this.queue.length;
    const order: number[] = [];
    for (let i = 0; i < count; i++) {
      order.push(i);
    }
    for (let i = count - 1; i > 0; i--) {
      const j = Math.floor(Math.random() * (i + 1));
      const temp = order[i];
      order[i] = order[j];
      order[j] = temp;
    }
    if (startIndex >= 0 && startIndex < count) {
      const position = order.indexOf(startIndex);
      if (position > 0) {
        order.splice(position, 1);
        order.unshift(startIndex);
      }
    }
    this.shuffleOrder = order;
    this.shuffleCursor = 0;
  }

  async loadQueue(songs: MusicSongInfo[], startIndex: number, autoPlay: boolean): Promise<void> {
    this.queue = songs.slice();
    if (this.queue.length === 0) {
      return;
    }
    this.bumpQueueVersion();
    let actualStart = startIndex;
    if (actualStart < 0 || actualStart >= this.queue.length) {
      actualStart = 0;
    }
    if (this.mode === MusicPlayMode.SHUFFLE) {
      this.buildShuffleOrder(actualStart);
    }
    await this.playAt(actualStart, autoPlay);
  }

  /** 追加到当前播放队列（不替换），并从指定歌曲开始播放；已存在的歌曲不重复添加。
   *  仅用于曲库点歌：曲库误触概率高，需保留原队列；其他入口一律用 loadQueue 替换队列。 */
  async appendToQueue(songs: MusicSongInfo[], startSongId: number, autoPlay: boolean): Promise<void> {
    if (songs.length === 0) {
      return;
    }
    const existingIds: Set<number> = new Set<number>();
    for (let q = 0; q < this.queue.length; q++) {
      existingIds.add(this.queue[q].id);
    }
    for (let i = 0; i < songs.length; i++) {
      const song = songs[i];
      if (!existingIds.has(song.id)) {
        this.queue.push(song);
        existingIds.add(song.id);
      }
    }
    let playIndex = -1;
    for (let q = 0; q < this.queue.length; q++) {
      if (this.queue[q].id === startSongId) {
        playIndex = q;
        break;
      }
    }
    if (playIndex < 0) {
      playIndex = this.queue.length > 0 ? this.queue.length - 1 : -1;
    }
    if (playIndex < 0) {
      return;
    }
    this.bumpQueueVersion();
    if (this.mode === MusicPlayMode.SHUFFLE) {
      this.buildShuffleOrder(playIndex);
    }
    await this.playAt(playIndex, autoPlay);
  }

  async playAt(index: number, autoPlay: boolean): Promise<void> {
    if (index < 0 || index >= this.queue.length) {
      return;
    }
    if (autoPlay) {
      this.userPaused = false;
      this.systemInterrupted = false;
    }
    this.prepareSeq = this.prepareSeq + 1;
    const seq = this.prepareSeq;
    // 预加载命中：双管线交叉淡化，真正无缝切歌
    if (autoPlay && this.isPlaying() && index !== this.currentIndex && this.canCrossfadeTo(index)) {
      this.crossfadeTo(index);
      return;
    }
    this.currentIndex = index;
    const song = this.queue[index];
    this.currentSong = song;
    this.publishSong(song);
    if (this.mode === MusicPlayMode.SHUFFLE) {
      const position = this.shuffleOrder.indexOf(index);
      if (position >= 0) {
        this.shuffleCursor = position;
      }
    }
    // 先把歌曲信息、队列和页面跳转放出去，音频准备延后执行，
    // 避免打开大文件/解码初始化阻塞"点歌 -> 播放页"的跳转
    // 若当前有歌在播，先淡出旧歌再换源，消除硬切静音的卡壳感；
    // 首播或自然播完（已静音）时直接换源，避免多余等待。
    if (this.isPlaying() && this.fadeValue > 0.01) {
      this.fadeTo(0, FADE_OUT_MS, () => {
        this.prepareCurrent(autoPlay, seq);
      });
    } else {
      setTimeout(() => {
        this.prepareCurrent(autoPlay, seq);
      }, 40);
    }
    // 播放历史改到 PLAYING 事件里记账，避免切歌/预加载时重复写入
    this.persistQueue();
  }

  private publishSong(song: MusicSongInfo): void {
    AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_SONG_ID, song.id);
    AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_TITLE, song.title);
    AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_ARTIST, song.artist);
    AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_ALBUM, song.album);
    AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_DURATION, song.duration);
    AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_POSITION, 0);
    this.updateSessionMetadata(song);
    MusicCardService.syncFromPlayer(song.title, song.artist, this.isPlaying(), song.id);
  }

  private syncCard(playing: boolean): void {
    const song = this.currentSong;
    if (song === undefined) {
      return;
    }
    MusicCardService.syncFromPlayer(song.title, song.artist, playing, song.id);
  }

  private async prepareCurrent(autoPlay: boolean, seq: number): Promise<void> {
    if (seq !== this.prepareSeq) {
      return;
    }
    const song = this.currentSong;
    if (song === undefined) {
      return;
    }
    this.sourcePrepared = false;
    this.pendingAutoPlay = false;
    this.stopFade();
    this.fadeValue = 0;
    this.player().setVolume(0);
    try {
      const file = fs.openSync(song.uri, fs.OpenMode.READ_ONLY);
      const slot = this.activeIndex;
      const previous = this.slotFiles[slot];
      this.slotFiles[slot] = file;
      let size = 0;
      try {
        size = fs.statSync(file.fd).size;
      } catch (error) {
        size = 0;
      }
      this.player().setSource(file.fd, size);
      if (previous !== undefined) {
        try {
          fs.closeSync(previous);
        } catch (error) {
          // ignore close failure
        }
      }
      if (seq !== this.prepareSeq) {
        return;
      }
      this.player().setEffect(this.soundPreset);
      this.player().prepare(autoPlay);
    } catch (error) {
      MusicLogger.error(PLAYER_TAG, 'open source failed: ' + JSON.stringify(error));
    }
  }

  private stopFade(): void {
    if (this.fadeTimer !== -1) {
      clearTimeout(this.fadeTimer);
      this.fadeTimer = -1;
    }
    // 冻结原生渐变到当前增益，避免取消时音量跳变
    this.player().cancelFade();
  }

  private fadeTo(target: number, durationMs: number, done?: () => void): void {
    this.stopFade();
    this.fadeValue = target;
    if (durationMs <= 0) {
      this.player().setVolume(target);
      if (done !== undefined) {
        done();
      }
      return;
    }
    // 渐变交给原生音频线程逐采样执行，JS 只用一个定时器衔接后续动作
    this.player().startFade(target, durationMs);
    if (done !== undefined) {
      this.fadeTimer = setTimeout(() => {
        this.fadeTimer = -1;
        done();
      }, durationMs);
    }
  }

  private recordPlay(songId: number): void {
    this.recordPlayAsync(songId);
  }

  private async recordPlayAsync(songId: number): Promise<void> {
    try {
      await MusicSongDao.incrementPlay(songId);
      await MusicHistoryDao.insert(songId);
      // 通知设置页刷新听歌历史和概览统计
      const current = AppStorage.get<number>(MusicConstants.KEY_HISTORY_VERSION);
      AppStorage.setOrCreate(MusicConstants.KEY_HISTORY_VERSION,
        (current === undefined ? 0 : current) + 1);
    } catch (error) {
      MusicLogger.warn(PLAYER_TAG, 'record play failed: ' + JSON.stringify(error));
    }
  }

  play(): void {
    this.userPaused = false;
    this.systemInterrupted = false;
    if (this.currentSong === undefined && this.queue.length > 0) {
      this.playAt(0, true);
      return;
    }
    if (!this.sourcePrepared && this.queue.length > 0 && this.currentIndex >= 0 &&
      this.currentIndex < this.queue.length) {
      this.playAt(this.currentIndex, true);
      return;
    }
    this.player().play();
  }

  pause(): void {
    this.userPaused = true;
    this.systemInterrupted = false;
    this.persistQueue();
    this.fadeTo(0.0, 260, () => {
      this.player().pause();
    });
  }

  toggle(): void {
    const playing = AppStorage.get<boolean>(MusicConstants.KEY_PLAYER_IS_PLAYING);
    if (playing === true) {
      this.pause();
    } else {
      this.play();
    }
  }

  seek(timeMs: number): void {
    this.player().seek(timeMs);
    AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_POSITION, timeMs);
    this.persistQueue();
  }

  next(): void {
    if (this.queue.length === 0) {
      return;
    }
    if (this.mode === MusicPlayMode.SHUFFLE && this.shuffleOrder.length > 0) {
      this.shuffleCursor = this.shuffleCursor + 1;
      if (this.shuffleCursor >= this.shuffleOrder.length) {
        this.buildShuffleOrder(-1);
        this.shuffleCursor = 0;
      }
      this.playAt(this.shuffleOrder[this.shuffleCursor], true);
      return;
    }
    const nextIndex = (this.currentIndex + 1) % this.queue.length;
    this.playAt(nextIndex, true);
  }

  previous(): void {
    if (this.queue.length === 0) {
      return;
    }
    if (this.mode === MusicPlayMode.SHUFFLE && this.shuffleOrder.length > 0) {
      this.shuffleCursor = this.shuffleCursor - 1;
      if (this.shuffleCursor < 0) {
        this.shuffleCursor = this.shuffleOrder.length - 1;
      }
      this.playAt(this.shuffleOrder[this.shuffleCursor], true);
      return;
    }
    const prevIndex = (this.currentIndex - 1 + this.queue.length) % this.queue.length;
    this.playAt(prevIndex, true);
  }

  setMode(mode: MusicPlayMode): void {
    this.mode = mode;
    AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_MODE, mode);
    MusicSettingsStore.setNumber(MusicConstants.PREF_PLAY_MODE, mode).catch((error: BusinessError) => {
      MusicLogger.warn(PLAYER_TAG, 'persist mode failed');
    });
    if (mode === MusicPlayMode.SHUFFLE) {
      this.buildShuffleOrder(this.currentIndex);
    }
  }

  cycleMode(): MusicPlayMode {
    const next = MusicPlayModeUtil.nextMode(this.mode);
    this.setMode(next);
    return next;
  }

  getMode(): MusicPlayMode {
    return this.mode;
  }

  getCurrentSong(): MusicSongInfo | undefined {
    return this.currentSong;
  }

  getQueue(): MusicSongInfo[] {
    return this.queue;
  }

  setQueueSource(source: string): void {
    this.queueSource = source;
  }

  getQueueSource(): string {
    return this.queueSource;
  }

  private async ensureArtworkUri(): Promise<string> {
    if (this.artworkUri.length > 0) {
      return this.artworkUri;
    }
    try {
      const context = this.context !== undefined ? this.context : MusicAppContextHolder.tryGetContext();
      if (context === undefined) {
        return '';
      }
      const data = await context.resourceManager.getRawFileContent('disc_cover.png');
      const path = context.cacheDir + '/disc_cover.png';
      const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, data.buffer);
      } finally {
        fs.closeSync(file);
      }
      this.artworkUri = fileUri.getUriFromPath(path);
    } catch (error) {
      MusicLogger.warn(PLAYER_TAG, 'prepare artwork failed');
    }
    return this.artworkUri;
  }

  private bumpQueueVersion(): void {
    const current = AppStorage.get<number>(MusicConstants.KEY_QUEUE_VERSION);
    AppStorage.setOrCreate(MusicConstants.KEY_QUEUE_VERSION, (current === undefined ? 0 : current) + 1);
  }

  removeFromQueue(index: number): void {
    if (index < 0 || index >= this.queue.length) {
      return;
    }
    this.queue.splice(index, 1);
    if (index < this.currentIndex) {
      this.currentIndex = this.currentIndex - 1;
    }
    this.bumpQueueVersion();
    this.persistQueue();
  }

  clearQueue(): void {
    this.queue = [];
    this.currentIndex = -1;
    this.bumpQueueVersion();
    this.persistQueue();
  }

  private async persistQueue(): Promise<void> {
    try {
      const ids: number[] = [];
      for (let i = 0; i < this.queue.length; i++) {
        ids.push(this.queue[i].id);
      }
      await MusicSettingsStore.setString(MusicConstants.PREF_QUEUE_IDS, JSON.stringify(ids));
      let currentId = -1;
      if (this.currentIndex >= 0 && this.currentIndex < this.queue.length) {
        currentId = this.queue[this.currentIndex].id;
      }
      await MusicSettingsStore.setNumber(MusicConstants.PREF_QUEUE_CURRENT_ID, currentId);
      const position = AppStorage.get<number>(MusicConstants.KEY_PLAYER_POSITION);
      await MusicSettingsStore.setNumber(MusicConstants.PREF_QUEUE_POSITION,
        position === undefined ? 0 : position);
    } catch (error) {
      MusicLogger.warn(PLAYER_TAG, 'persist queue failed');
    }
  }

  private async restoreQueue(): Promise<void> {
    try {
      const raw = await MusicSettingsStore.getString(MusicConstants.PREF_QUEUE_IDS, '');
      if (raw.length === 0) {
        return;
      }
      const ids = JSON.parse(raw) as number[];
      if (!Array.isArray(ids) || ids.length === 0) {
        return;
      }
      const songs: MusicSongInfo[] = await MusicSongDao.getByIds(ids);
      if (songs.length === 0) {
        return;
      }
      this.queue = songs;
      this.bumpQueueVersion();
      const currentId = await MusicSettingsStore.getNumber(MusicConstants.PREF_QUEUE_CURRENT_ID, -1);
      let index = -1;
      for (let i = 0; i < songs.length; i++) {
        if (songs[i].id === currentId) {
          index = i;
          break;
        }
      }
      if (index >= 0) {
        this.currentIndex = index;
        this.currentSong = songs[index];
        this.publishSong(songs[index]);
        // 恢复的队列同样要补齐随机顺序，否则界面显示随机但 next 会退回顺序
        if (this.mode === MusicPlayMode.SHUFFLE) {
          this.buildShuffleOrder(index);
        }
        const position = await MusicSettingsStore.getNumber(MusicConstants.PREF_QUEUE_POSITION, 0);
        AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_POSITION, position);
        AppStorage.setOrCreate(MusicConstants.KEY_PLAYER_IS_PLAYING, false);
      }
      MusicLogger.info(PLAYER_TAG, 'restored queue with ' + songs.length + ' songs');
    } catch (error) {
      MusicLogger.warn(PLAYER_TAG, 'restore queue failed');
    }
  }

  isPlaying(): boolean {
    const playing = AppStorage.get<boolean>(MusicConstants.KEY_PLAYER_IS_PLAYING);
    return playing === true;
  }

  isEffectEnabled(): boolean {
    return this.soundPreset !== 0;
  }

  getSoundPreset(): number {
    return this.soundPreset;
  }

  getSoundBands(): number[] {
    return this.soundBands.slice();
  }

  setSoundEffect(preset: number, bands: number[]): void {
    this.soundPreset = MusicSoundEffectUtil.normalize(preset);
    this.soundBands = bands.slice();
    this.effectEnabled = this.soundPreset !== 0;
    MusicSettingsStore.setSoundPreset(preset).catch((error: BusinessError) => {
      MusicLogger.warn(PLAYER_TAG, 'persist sound preset failed');
    });
    MusicSettingsStore.setSoundBands(this.soundBands).catch((error: BusinessError) => {
      MusicLogger.warn(PLAYER_TAG, 'persist sound bands failed');
    });
    this.applyEffectToPlayer();
  }

  applyEffect(enabled: boolean): void {
    this.effectEnabled = enabled;
    MusicSettingsStore.setEffectEnabled(enabled).catch((error: BusinessError) => {
      MusicLogger.warn(PLAYER_TAG, 'persist effect failed');
    });
    this.applyEffectToPlayer();
  }

  private applyEffectToPlayer(): void {
    this.player().setEffect(this.soundPreset);
  }

  private async ensureSession(): Promise<void> {
    if (this.session !== undefined) {
      return;
    }
    const context = this.context !== undefined ? this.context : MusicAppContextHolder.tryGetContext();
    if (context === undefined) {
      return;
    }
    try {
      const session = await avSession.createAVSession(context, 'AILocalMusic', 'audio');
      session.on('play', () => {
        this.play();
      });
      session.on('pause', () => {
        this.pause();
      });
      session.on('stop', () => {
        this.pause();
      });
      session.on('seek', (time: number) => {
        this.seek(time);
      });
      session.on('playNext', () => {
        this.next();
      });
      session.on('playPrevious', () => {
        this.previous();
      });
      await session.activate();
      this.session = session;
    } catch (error) {
      MusicLogger.warn(PLAYER_TAG, 'create session failed: ' + JSON.stringify(error));
    }
  }

  private updateSessionMetadata(song: MusicSongInfo): void {
    this.updateSessionMetadataAsync(song);
  }

  private async updateSessionMetadataAsync(song: MusicSongInfo): Promise<void> {
    await this.ensureSession();
    const session = this.session;
    if (session === undefined) {
      return;
    }
    try {
      const metadata: avSession.AVMetadata = {
        assetId: '' + song.id,
        title: song.title,
        artist: song.artist,
        album: song.album,
        duration: song.duration
      };
      const artwork = await this.ensureArtworkUri();
      if (artwork.length > 0) {
        metadata.mediaImage = artwork;
      }
      await session.setAVMetadata(metadata);
    } catch (error) {
      MusicLogger.warn(PLAYER_TAG, 'set metadata failed');
    }
  }

  private updateSessionState(playing: boolean): void {
    this.updateSessionStateAsync(playing);
  }

  private async updateSessionStateAsync(playing: boolean): Promise<void> {
    await this.ensureSession();
    const session = this.session;
    if (session === undefined) {
      return;
    }
    try {
      const state: avSession.AVPlaybackState = {
        state: playing ? avSession.PlaybackState.PLAYBACK_STATE_PLAY : avSession.PlaybackState.PLAYBACK_STATE_PAUSE
      };
      await session.setAVPlaybackState(state);
    } catch (error) {
      MusicLogger.warn(PLAYER_TAG, 'set playback state failed');
    }
  }

  private updateSessionPosition(time: number): void {
    this.updateSessionPositionAsync(time);
  }

  private async updateSessionPositionAsync(time: number): Promise<void> {
    const session = this.session;
    if (session === undefined) {
      return;
    }
    try {
      const state: avSession.AVPlaybackState = {
        state: avSession.PlaybackState.PLAYBACK_STATE_PLAY,
        position: { elapsedTime: time, updateTime: Date.now() }
      };
      await session.setAVPlaybackState(state);
    } catch (error) {
      MusicLogger.warn(PLAYER_TAG, 'set position failed');
    }
  }

  async ensureBackgroundRunning(): Promise<void> {
    await this.startBackgroundAsync();
  }

  private startBackground(): void {
    this.startBackgroundAsync();
  }

  private async startBackgroundAsync(): Promise<void> {
    if (this.bgRunning) {
      return;
    }
    const context = this.context !== undefined ? this.context : MusicAppContextHolder.tryGetContext();
    if (context === undefined) {
      return;
    }
    try {
      const want: Want = {
        bundleName: MusicConstants.BUNDLE_NAME,
        abilityName: MusicConstants.ABILITY_NAME
      };
      const info: wantAgent.WantAgentInfo = {
        wants: [want],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent: WantAgent = await wantAgent.getWantAgent(info);
      await backgroundTaskManager.startBackgroundRunning(
        context, backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK, agent);
      this.bgRunning = true;
    } catch (error) {
      MusicLogger.warn(PLAYER_TAG, 'start background failed: ' + JSON.stringify(error));
    }
  }

  private async stopBackground(): Promise<void> {
    if (!this.bgRunning) {
      return;
    }
    const context = this.context !== undefined ? this.context : MusicAppContextHolder.tryGetContext();
    if (context === undefined) {
      return;
    }
    try {
      await backgroundTaskManager.stopBackgroundRunning(context);
    } catch (error) {
      MusicLogger.warn(PLAYER_TAG, 'stop background failed');
    }
    this.bgRunning = false;
  }

  async release(): Promise<void> {
    this.stopFade();
    await this.stopBackground();
    const session = this.session;
    if (session !== undefined) {
      try {
        await session.destroy();
      } catch (error) {
        MusicLogger.warn(PLAYER_TAG, 'destroy session failed');
      }
      this.session = undefined;
    }
    this.cancelPreloadTimer();
    this.cancelCrossfadeTimer();
    this.crossfading = false;
    this.preloadReady = false;
    this.preloadQueueIndex = -1;
    this.preloadSongId = -1;
    for (let i = 0; i < this.players.length; i++) {
      this.players[i].release();
      this.closeSlotFile(i);
    }
  }
}
