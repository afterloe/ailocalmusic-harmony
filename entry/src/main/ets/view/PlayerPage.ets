import { MusicSkin } from '../common/MusicSkin';
import { MusicPlayerService } from '../service/MusicPlayerService';
import { MusicPlayMode, MusicPlayModeUtil } from '../model/MusicPlayMode';
import { MusicFormatUtil } from '../util/MusicFormatUtil';
import { MusicSongDao } from '../db/MusicSongDao';
import { MusicHistoryDao } from '../db/MusicHistoryDao';
import { MusicSongInfo } from '../model/MusicSongInfo';
import { MusicListenedSong } from '../model/MusicRecommendation';
import { MusicLyricsService } from '../service/MusicLyricsService';
import { MusicAppContextHolder } from '../common/MusicAppContextHolder';
import { MusicLogger } from '../common/MusicLogger';
import { MusicConstants } from '../common/MusicConstants';
import { MusicLyricsView } from './components/MusicLyricsView';
import { MusicIcon, MusicIconKind } from './components/MusicIcons';

const SHEET_BG: string = '#F4F5F9';
const SHEET_TEXT: string = '#1B1F28';
const SHEET_TEXT_SUB: string = '#8A8F99';
const SHEET_DIVIDER: string = '#EBEDF2';
const DARK_TEXT_DIM: string = '#6F7A8E';
const DARK_TEXT_FAINT: string = '#96A0B5';

/**
 * 稳定的伪随机数（0~1）：基于歌曲种子、音柱下标与盐值生成。
 * 同一首歌内每次重绘结果一致，避免宽度/起点逐帧闪烁。
 */
function waveHash(seed: number, index: number, salt: number): number {
  const value = Math.sin(seed * 12.9898 + index * 78.233 + salt * 37.719) * 43758.5453;
  return value - Math.floor(value);
}

@Component
export struct PlayerPage {
  @StorageProp('app_skin') @Watch('onSkinChanged') appSkin: number = 0;
  @StorageProp('app_dark_mode') darkMode: boolean = false;
  @StorageLink('app_player_songId') @Watch('onSongChanged') songId: number = -1;
  @StorageLink('app_player_title') title: string = '';
  @StorageLink('app_player_artist') artist: string = '';
  @StorageLink('app_player_album') album: string = '';
  @StorageLink('app_player_isPlaying') @Watch('onPlayingChanged') isPlaying: boolean = false;
  @StorageProp('app_foreground') @Watch('onAppForegroundChanged') appForeground: boolean = true;
  @StorageLink('app_player_positionMs') positionMs: number = 0;
  @StorageLink('app_player_durationMs') durationMs: number = 0;
  @StorageLink('app_player_mode') mode: number = 0;
  @StorageLink('app_queue_version') @Watch('onQueueChanged') queueVersion: number = 0;
  @Consume('navStack') navStack: NavPathStack;
  @StorageLink('app_top_inset') topInset: number = 0;
  @StorageLink('app_bottom_inset') bottomInset: number = 0;
  @State dragging: boolean = false;
  @State dragValue: number = 0;
  @State showQueue: boolean = false;
  @State showLyrics: boolean = false;
  @State effectOn: boolean = true;
  @State queueSongs: MusicSongInfo[] = [];
  @State historySongs: MusicListenedSong[] = [];
  @State sheetTab: number = 0;
  private waveHeights: number[] = [];
  private waveTimer: number = -1;
  private wavePhase: number = 0;
  private waveSettings: RenderingContextSettings = new RenderingContextSettings(true);
  private waveCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.waveSettings);
  @State waveWidth: number = 0;
  private waveCanvasHeight: number = 300;
  private queueAutoOpenTimer: number = -1;

  aboutToAppear(): void {
    this.effectOn = MusicPlayerService.getInstance().isEffectEnabled();
    // 以播放服务里的真实模式为准，避免界面显示与实际播放模式不一致
    this.mode = MusicPlayerService.getInstance().getMode();
    this.syncQueue();
    this.loadHistory();
    this.updateWave(true);
    this.syncLyricsVisibility();
    if (this.isPlaying) {
      this.startWave();
    }
    this.consumeOpenQueueRequest();
  }

  /** 从迷你播放器进来时自动展开播放列表；首页唱片入口不会设置该标记 */
  private consumeOpenQueueRequest(): void {
    if (AppStorage.get<boolean>(MusicConstants.KEY_OPEN_PLAYER_QUEUE) !== true) {
      return;
    }
    AppStorage.setOrCreate(MusicConstants.KEY_OPEN_PLAYER_QUEUE, false);
    // 等播放页转场完成后再弹列表，避免 sheet 和页面转场叠在一起
    this.queueAutoOpenTimer = setTimeout(() => {
      this.queueAutoOpenTimer = -1;
      this.openQueue();
    }, 120);
  }

  aboutToDisappear(): void {
    this.stopWave();
    if (this.queueAutoOpenTimer !== -1) {
      clearTimeout(this.queueAutoOpenTimer);
      this.queueAutoOpenTimer = -1;
    }
  }

  private startWave(): void {
    if (this.waveTimer !== -1 || !this.appForeground) {
      return;
    }
    this.waveTimer = setInterval(() => {
      this.updateWave(false);
    }, 90);
  }

  private stopWave(): void {
    if (this.waveTimer !== -1) {
      clearInterval(this.waveTimer);
      this.waveTimer = -1;
    }
  }

  private onPlayingChanged(): void {
    if (this.isPlaying && this.appForeground) {
      this.startWave();
    } else {
      this.stopWave();
    }
  }

  /** 后台停止 90ms 的 Canvas 重绘，避免回前台时集中排空渲染任务造成主线程卡死 */
  private onAppForegroundChanged(): void {
    if (this.appForeground && this.isPlaying) {
      this.startWave();
    } else {
      this.stopWave();
    }
  }

  onSongChanged(): void {
    this.updateWave(true);
    this.syncLyricsVisibility();
    if (this.isPlaying) {
      this.startWave();
    }
  }

  /** 有可解析歌词时自动展开歌词；没有歌词时显示纯频谱 */
  private async syncLyricsVisibility(): Promise<void> {
    const songId = this.songId;
    if (songId < 0) {
      this.setLyricsVisible(false);
      return;
    }
    try {
      const lines = await MusicLyricsService.loadLines(songId);
      if (this.songId !== songId) {
        return;
      }
      this.setLyricsVisible(lines.length > 0);
    } catch (error) {
      this.setLyricsVisible(false);
    }
  }

  private setLyricsVisible(visible: boolean): void {
    this.showLyrics = visible;
    const nextHeight = visible ? 200 : 300;
    if (this.waveCanvasHeight !== nextHeight) {
      this.waveCanvasHeight = nextHeight;
      this.updateWave(false);
    }
  }

  private updateWave(initial: boolean): void {
    if (initial) {
      this.wavePhase = 0.6;
    } else {
      this.wavePhase = this.wavePhase + 0.5;
    }
    const count = 64;
    const seed = this.songId < 0 ? 7 : this.songId;
    const halfMax = this.waveCanvasHeight / 2 - 16;
    const heights: number[] = [];
    for (let i = 0; i < count; i++) {
      // 每首歌固定的“声纹”底纹 + 多频叠加的实时起伏，形成不规则跳动
      const baseProfile = (Math.sin(seed * 0.37 + i * 1.9) + 1) / 2;
      const w1 = Math.sin(this.wavePhase + i * 0.35);
      const w2 = Math.sin(this.wavePhase * 1.7 + i * 0.9 + seed * 0.13);
      const w3 = Math.sin(this.wavePhase * 0.5 + i * 1.6);
      const live = (w1 + w2 + w3) / 3;
      const height = 10 + (Math.abs(live) * 0.8 + 0.2 * baseProfile) * (halfMax - 10);
      heights.push(Math.max(8, Math.min(halfMax, Math.round(height))));
    }
    this.waveHeights = heights;
    this.drawWave();
  }

  onSkinChanged(): void {
    this.drawWave();
  }

  private drawWave(): void {
    // 宽度还没测量完就画会先落在左侧，等测量后再跳到中间；这里等真实宽度到了再画
    if (this.waveHeights.length === 0 || this.waveWidth <= 0) {
      return;
    }
    const ctx = this.waveCtx;
    const width = this.waveWidth;
    const canvasHeight = this.waveCanvasHeight;
    ctx.clearRect(0, 0, width, canvasHeight);

    const palette = MusicSkin.palette(this.appSkin);
    const centerX = width / 2;
    const centerY = canvasHeight / 2;
    const shortSide = Math.min(width, canvasHeight);
    // 一整圈音柱：内圈半径 + 向外/向内的扇形片
    const innerRadius = shortSide * 0.27;
    const maxBar = shortSide * 0.15;
    const count = this.waveHeights.length;
    const halfMax = this.waveCanvasHeight / 2 - 16;
    const seed = this.songId < 0 ? 7 : this.songId;
    // 向内/向外两组音柱的起点环分开一段距离，避免内外起点连成"隐形的圆"
    const ringGap = shortSide * 0.05;
    // 45° 斜向分界线：线一侧的音柱整体变淡，形成镜面反射般的明暗分割
    const lineAngle = Math.PI / 4;
    const maxRadius = shortSide / 2 - 3;
    const slot = Math.PI * 2 / count;

    for (let i = 0; i < count; i++) {
      const norm = Math.max(0, Math.min(1, this.waveHeights[i] / halfMax));
      // 随机化柱长/扇形角度/起点，同一首歌内保持稳定（不逐帧闪烁）
      const lengthSeed = waveHash(seed, i, 1);
      const widthSeed = waveHash(seed, i, 2);
      const baseSeed = waveHash(seed, i, 3);
      const barLength = 5 + norm * maxBar * (0.8 + lengthSeed * 0.5);
      const angle = -Math.PI / 2 + i * slot;
      // 每根音柱是一块扇形片，张角随机（占相邻槽位的 62%~96%）
      const wedgeAngle = slot * (0.62 + widthSeed * 0.34);
      const start = angle - wedgeAngle / 2;
      const end = angle + wedgeAngle / 2;
      // 奇偶柱朝向交错：向外扩散的柱从更靠内的环出发，向心收进的柱从更靠外的环出发
      const inward = i % 2 === 1;
      const jitter = (baseSeed - 0.5) * maxBar * 0.5;
      const baseRadius = (inward ? innerRadius + ringGap : innerRadius - ringGap) + jitter;
      const outwardTip = Math.min(maxRadius, baseRadius + barLength);
      const inwardTip = Math.max(8, baseRadius - barLength);
      const tipRadius = inward ? inwardTip : outwardTip;
      // 高柱用亮色、其余用主色，透明度随高度递增；分界线另一侧整体减淡
      ctx.fillStyle = norm > 0.62 ? palette.bright : palette.accent;
      let alpha = 0.35 + norm * 0.6;
      if (Math.sin(angle - lineAngle) > 0) {
        alpha = alpha * 0.45;
      }
      ctx.globalAlpha = alpha;
      // 环形扇形片：外弧 + 内弧反向闭合后填充
      ctx.beginPath();
      ctx.arc(centerX, centerY, tipRadius, start, end);
      ctx.arc(centerX, centerY, baseRadius, end, start, true);
      ctx.closePath();
      ctx.fill();
    }
    ctx.globalAlpha = 1;
  }

  onQueueChanged(): void {
    this.syncQueue();
  }

  private syncQueue(): void {
    this.queueSongs = MusicPlayerService.getInstance().getQueue().slice();
  }

  private async loadHistory(): Promise<void> {
    try {
      this.historySongs = await MusicHistoryDao.recentSongs(100);
    } catch (error) {
      MusicLogger.warn('PlayerPage', 'load history failed');
      this.historySongs = [];
    }
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message, duration: 1500 });
  }

  private currentMode(): MusicPlayMode {
    return MusicPlayModeUtil.fromNumber(this.mode);
  }

  private modeIconKind(): MusicIconKind {
    const current = this.currentMode();
    if (current === MusicPlayMode.SHUFFLE) {
      return MusicIconKind.SHUFFLE;
    }
    if (current === MusicPlayMode.SINGLE_LOOP) {
      return MusicIconKind.LOOP;
    }
    return MusicIconKind.SEQ;
  }

  private cyclePlayMode(): void {
    const next = MusicPlayerService.getInstance().cycleMode();
    // 同步本地状态，避免 AppStorage 更新异常时界面仍停在旧模式
    this.mode = next;
    this.toast(MusicPlayModeUtil.label(next));
  }

  @State queueSource: string = '本地歌曲';

  private openQueue(): void {
    this.syncQueue();
    this.mode = MusicPlayerService.getInstance().getMode();
    this.queueSource = MusicPlayerService.getInstance().getQueueSource();
    this.loadHistory();
    this.sheetTab = 0;
    this.showQueue = true;
  }

  private currentQueueIndex(): number {
    for (let i = 0; i < this.queueSongs.length; i++) {
      if (this.queueSongs[i].id === this.songId) {
        return i;
      }
    }
    return 0;
  }

  private removeAt(index: number): void {
    MusicPlayerService.getInstance().removeFromQueue(index);
  }

  private clearQueue(): void {
    MusicPlayerService.getInstance().clearQueue();
    this.toast('已清空播放队列');
  }

  private playFromQueue(index: number): void {
    MusicPlayerService.getInstance().playAt(index, true);
  }

  private async playHistorySong(item: MusicListenedSong): Promise<void> {
    try {
      const song = await MusicSongDao.getById(item.id);
      if (song !== undefined) {
        this.showQueue = false;
        MusicPlayerService.getInstance().loadQueue([song], 0, true);
      }
    } catch (error) {
      this.toast('播放失败');
    }
  }

  private async importLyric(): Promise<void> {
    if (this.songId < 0) {
      this.toast('请先播放一首歌曲');
      return;
    }
    try {
      const success = await MusicLyricsService.importSingle(MusicAppContextHolder.getContext(), this.songId);
      this.toast(success ? '歌词导入成功' : '已取消');
    } catch (error) {
      this.toast('歌词导入失败');
    }
  }

  private albumLine(song: MusicSongInfo): string {
    const name = song.artist.length > 0 ? song.artist : '未知艺术家';
    return song.album.length > 0 ? (name + ' - ' + song.album) : name;
  }

  private buildMoreMenu(): MenuElement[] {
    const items: MenuElement[] = [];
    const queueItem: MenuElement = {
      value: '播放队列',
      action: () => {
        this.openQueue();
      }
    };
    const lyricItem: MenuElement = {
      value: '导入歌词',
      action: () => {
        this.importLyric();
      }
    };
    items.push(queueItem);
    items.push(lyricItem);
    return items;
  }

  @Builder
  TopBar() {
    Row() {
      Column() {
        MusicIcon({ kind: MusicIconKind.CHEVRON_DOWN, iconSize: 28, color: '#1B1B1F', darkColor: '#E9EDF7' })
      }
      .width(44)
      .height(44)
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        this.navStack.pop();
      })

      Blank()
    }
    .width('100%')
    .padding({ left: 12, right: 18, top: 8 })
  }

  @Builder
  SoundWave() {
    Column() {
      Canvas(this.waveCtx)
        .width('100%')
        .height(this.waveCanvasHeight)
        .onReady(() => {
          this.drawWave();
        })
        .onAreaChange((oldValue: Area, newValue: Area) => {
          const areaWidth = newValue.width;
          this.waveWidth = typeof areaWidth === 'number' ? areaWidth : 320;
          this.drawWave();
        })
    }
    .width('100%')
    .height(this.waveCanvasHeight + 40)
    .justifyContent(FlexAlign.Center)
    .margin({ top: this.showLyrics ? 16 : 0 })
  }

  @Builder
  SongInfo() {
    Row({ space: 12 }) {
      Column({ space: 5 }) {
        Text(this.title.length > 0 ? this.title : '未在播放')
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.music_text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text((this.artist.length > 0 ? this.artist : '未知艺术家') + (this.album.length > 0 ? ' · ' + this.album : ''))
          .fontSize(13)
          .fontColor($r('app.color.music_text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding({ left: 26, right: 20 })
  }

  @Builder
  ProgressSection() {
    Column({ space: 2 }) {
      Slider({
        value: this.dragging ? this.dragValue : this.positionMs,
        min: 0,
        max: this.durationMs > 0 ? this.durationMs : 1,
        step: 1
      })
        .width('100%')
        .selectedColor(MusicSkin.palette(this.appSkin).accent)
        .trackColor($r('app.color.music_track'))
        .blockColor(MusicSkin.palette(this.appSkin).accent)
        .onChange((value: number, sliderMode: SliderChangeMode) => {
          if (sliderMode === SliderChangeMode.Begin) {
            this.dragging = true;
            this.dragValue = value;
          } else if (sliderMode === SliderChangeMode.Moving) {
            this.dragValue = value;
          } else if (sliderMode === SliderChangeMode.End) {
            this.dragging = false;
            MusicPlayerService.getInstance().seek(value);
          } else {
            MusicPlayerService.getInstance().seek(value);
          }
        })

      Row() {
        Text(MusicFormatUtil.formatDuration(this.dragging ? this.dragValue : this.positionMs))
          .fontSize(11)
          .fontColor($r('app.color.music_text_tertiary'))
        Blank()
        Text(MusicFormatUtil.formatDuration(this.durationMs))
          .fontSize(11)
          .fontColor($r('app.color.music_text_tertiary'))
      }
      .width('100%')
      .padding({ left: 4, right: 4 })
    }
    .width('100%')
    .padding({ left: 24, right: 24, top: 16 })
  }

  @Builder
  Controls() {
    Row() {
      Column() {
        MusicIcon({
          kind: this.modeIconKind(),
          iconSize: 28,
          color: this.currentMode() === MusicPlayMode.SEQUENCE ? '#94A0B5' : MusicSkin.palette(this.appSkin).accent,
          darkColor: this.currentMode() === MusicPlayMode.SEQUENCE ? '#7C8598' : MusicSkin.palette(this.appSkin).bright
        })
      }
      .width(54)
      .height(48)
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        this.cyclePlayMode();
      })

      Column() {
        MusicIcon({ kind: MusicIconKind.PREV, iconSize: 36, color: '#1B1B1F', darkColor: '#E9EDF7' })
      }
      .width(60)
      .height(52)
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        MusicPlayerService.getInstance().previous();
      })

      Column() {
        MusicIcon({
          kind: this.isPlaying ? MusicIconKind.PAUSE : MusicIconKind.PLAY,
          iconSize: this.isPlaying ? 30 : 38,
          color: '#FFFFFF'
        })
      }
      .width(86)
      .height(74)
      .borderRadius(34)
      .linearGradient({ angle: 145, colors: [[MusicSkin.palette(this.appSkin).playA, 0.0], [MusicSkin.palette(this.appSkin).playB, 1.0]] })
      .justifyContent(FlexAlign.Center)
      .shadow({ radius: 20, color: MusicSkin.alphaAccent(this.appSkin, '4D'), offsetY: 8 })
      .onClick(() => {
        MusicPlayerService.getInstance().toggle();
      })

      Column() {
        MusicIcon({ kind: MusicIconKind.NEXT, iconSize: 36, color: '#1B1B1F', darkColor: '#E9EDF7' })
      }
      .width(60)
      .height(52)
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        MusicPlayerService.getInstance().next();
      })

      Column() {
        MusicIcon({ kind: MusicIconKind.LIST, iconSize: 30, color: '#1B1B1F', darkColor: '#E9EDF7' })
      }
      .width(54)
      .height(48)
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        this.openQueue();
      })
    }
    .width('100%')
    .justifyContent(FlexAlign.SpaceBetween)
    .padding({ left: 20, right: 20, top: 20 })
  }

  @Builder
  SheetTabItem(index: number, label: string) {
    Text(label)
      .fontSize(14)
      .fontWeight(this.sheetTab === index ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.sheetTab === index ? MusicSkin.palette(this.appSkin).accent : $r('app.color.music_text_secondary'))
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .padding({ top: 9, bottom: 9 })
      .borderRadius(19)
      .backgroundColor(this.sheetTab === index ? $r('app.color.music_bg_card') : Color.Transparent)
      .shadow(this.sheetTab === index
        ? { radius: 6, color: '#14000000', offsetY: 1 }
        : { radius: 0, color: Color.Transparent, offsetY: 0 })
      .onClick(() => {
        this.sheetTab = index;
      })
  }

  @Builder
  CurrentQueueList() {
    // 打开面板时定位到正在播放的条目
    Column() {
      Row() {
        Row() {
          MusicIcon({
            kind: this.modeIconKind(),
            iconSize: 22,
            color: this.currentMode() === MusicPlayMode.SEQUENCE
              ? '#94A0B5' : MusicSkin.palette(this.appSkin).accent,
            darkColor: this.currentMode() === MusicPlayMode.SEQUENCE
              ? '#7C8598' : MusicSkin.palette(this.appSkin).bright
          })
          Text('播放模式：' + MusicPlayModeUtil.label(this.currentMode()))
            .fontSize(13)
            .fontColor($r('app.color.music_text_body'))
            .margin({ left: 6 })
          Text('点击切换')
            .fontSize(10)
            .fontColor($r('app.color.music_text_tertiary'))
            .margin({ left: 4 })
        }
        .onClick(() => {
          // 与播放页左下角的模式按钮保持一致，避免面板里再放一个“随机播放”的伪状态
          this.cyclePlayMode();
        })
        Blank()
        Text('清空')
          .fontSize(12)
          .fontColor($r('app.color.music_text_secondary'))
          .onClick(() => {
            this.clearQueue();
          })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 10, bottom: 6 })

      if (this.queueSongs.length === 0) {
        Column({ space: 6 }) {
          Text('播放队列为空')
            .fontSize(14)
            .fontColor($r('app.color.music_text_secondary'))
          Text('从歌曲列表点击任意歌曲即可开始播放')
            .fontSize(12)
            .fontColor($r('app.color.music_text_tertiary'))
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List({ initialIndex: this.currentQueueIndex() }) {
          ForEach(this.queueSongs, (song: MusicSongInfo, index: number) => {
            ListItem() {
              Column() {
                Row({ space: 8 }) {
                  Column({ space: 3 }) {
                    Row({ space: 5 }) {
                      Text(song.title)
                        .fontSize(15)
                        .fontWeight(song.id === this.songId ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor(song.id === this.songId ? MusicSkin.palette(this.appSkin).accent : $r('app.color.music_text_primary'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (song.id === this.songId) {
                        MusicIcon({ kind: MusicIconKind.EQUALIZER, iconSize: 18, color: MusicSkin.palette(this.appSkin).accent, darkColor: MusicSkin.palette(this.appSkin).bright })
                      }
                    }
                    .width('100%')

                    Text(this.albumLine(song))
                      .fontSize(11.5)
                      .fontColor(song.id === this.songId ? MusicSkin.palette(this.appSkin).accent : $r('app.color.music_text_secondary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                  .onClick(() => {
                    this.playFromQueue(index);
                  })

                  Column() {
                    MusicIcon({ kind: MusicIconKind.CLOSE, iconSize: 18, color: '#AFB5C1', darkColor: '#7E8494' })
                  }
                  .width(36)
                  .height(36)
                  .justifyContent(FlexAlign.Center)
                  .onClick(() => {
                    this.removeAt(index);
                  })
                }
                .width('100%')
                .padding({ top: 10, bottom: 10 })

                Divider()
                  .color($r('app.color.music_divider'))
              }
            }
          }, (song: MusicSongInfo, index: number): string => index + '_' + song.id)
        }
        .layoutWeight(1)
        .padding({ left: 20, right: 12 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: false })

        Text('已经到底啦')
          .fontSize(11)
          .fontColor($r('app.color.music_text_tertiary'))
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 8, bottom: 14 })
      }
    }
    .layoutWeight(1)
    .width('100%')
  }

  @Builder
  HistoryList() {
    Column() {
      if (this.historySongs.length === 0) {
        Column({ space: 6 }) {
          Text('暂无播放历史')
            .fontSize(14)
            .fontColor($r('app.color.music_text_secondary'))
          Text('播放过的歌曲会记录在这里')
            .fontSize(12)
            .fontColor($r('app.color.music_text_tertiary'))
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List() {
          ForEach(this.historySongs, (item: MusicListenedSong, index: number) => {
            ListItem() {
              Column() {
                Row({ space: 8 }) {
                  Column({ space: 3 }) {
                    Row({ space: 5 }) {
                      Text(item.title)
                        .fontSize(15)
                        .fontWeight(item.id === this.songId ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor(item.id === this.songId ? MusicSkin.palette(this.appSkin).accent : $r('app.color.music_text_primary'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (item.id === this.songId) {
                        MusicIcon({ kind: MusicIconKind.EQUALIZER, iconSize: 18, color: MusicSkin.palette(this.appSkin).accent, darkColor: MusicSkin.palette(this.appSkin).bright })
                      }
                    }
                    .width('100%')

                    Text(item.artist.length > 0 ? item.artist : '未知艺术家')
                      .fontSize(11.5)
                      .fontColor($r('app.color.music_text_secondary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .padding({ top: 10, bottom: 10 })
                .onClick(() => {
                  this.playHistorySong(item);
                })

                Divider()
                  .color($r('app.color.music_divider'))
              }
            }
          }, (item: MusicListenedSong, index: number): string => index + '_' + item.id)
        }
        .layoutWeight(1)
        .padding({ left: 20, right: 16 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: false })

        Text('已经到底啦')
          .fontSize(11)
          .fontColor($r('app.color.music_text_tertiary'))
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 8, bottom: 14 })
      }
    }
    .layoutWeight(1)
    .width('100%')
  }

  @Builder
  QueueSheet() {
    Column() {
      Row() {
        Text('播放列表')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.music_text_primary'))
        Blank()
        Column() {
          MusicIcon({ kind: MusicIconKind.CLOSE, iconSize: 18, color: '#5F6570', darkColor: '#C6CDDC' })
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor($r('app.color.music_bg_subtle'))
        .justifyContent(FlexAlign.Center)
        .onClick(() => {
          this.showQueue = false;
        })
      }
      .width('100%')
      .padding({ left: 20, right: 16, top: 8, bottom: 12 })

      Column() {
        Row() {
          this.SheetTabItem(0, '当前列表 ' + this.queueSongs.length)
          this.SheetTabItem(1, '历史列表 ' + this.historySongs.length)
        }
        .width('100%')
        .padding(4)
        .backgroundColor($r('app.color.music_tab_segment_bg'))
        .borderRadius(23)
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      Text('播放来源：' + this.queueSource + ' ›')
        .fontSize(12)
        .fontColor($r('app.color.music_text_secondary'))
        .width('100%')
        .padding({ left: 20, top: 14, bottom: 4 })

      if (this.sheetTab === 0) {
        this.CurrentQueueList()
      } else {
        this.HistoryList()
      }
    }
    .width('100%')
    .height('100%')
    .padding({ top: 6, bottom: this.bottomInset })
  }

  build() {
    NavDestination() {
      Column() {
        this.TopBar()

        if (this.showLyrics) {
          this.SoundWave()
          MusicLyricsView()
        } else {
          Column() {
            this.SoundWave()
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        }

        this.SongInfo()
        this.ProgressSection()
        this.Controls()
        Column()
          .width('100%')
          .height(40)
      }
      .width('100%')
      .height('100%')
      .padding({ top: this.topInset + 4, bottom: 20 + this.bottomInset })
      .linearGradient({
        angle: 180,
        colors: [
          [MusicSkin.page(this.appSkin, this.darkMode, 0), 0.0],
          [MusicSkin.page(this.appSkin, this.darkMode, 1), 0.58],
          [$r('app.color.music_player_bg_3'), 1.0]
        ]
      })
      .bindSheet($$this.showQueue, this.QueueSheet(), {
        height: '80%',
        dragBar: false,
        showClose: false,
        backgroundColor: $r('app.color.music_sheet_bg'),
        maskColor: '#66000000',
        radius: { topLeft: 28, topRight: 28, bottomLeft: 0, bottomRight: 0 },
        onDisappear: () => {
          this.showQueue = false;
        }
      })
    }
    .hideTitleBar(true)
    .onShown(() => {
      if (this.isPlaying && this.appForeground) {
        this.startWave();
      }
    })
    .onHidden(() => {
      this.stopWave();
    })
  }
}
