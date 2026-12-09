import { MusicSkin } from '../../common/MusicSkin';
import { MusicLrcLine } from '../../model/MusicLrcLine';
import { MusicLyricsService } from '../../service/MusicLyricsService';
import { MusicLrcParser } from '../../util/MusicLrcParser';

@Component
export struct MusicLyricsView {
  @StorageProp('app_skin') appSkin: number = 0;
  @StorageLink('app_player_songId') @Watch('onSongChanged') songId: number = -1;
  @StorageLink('app_player_positionMs') @Watch('onPositionChanged') positionMs: number = 0;
  @State lines: MusicLrcLine[] = [];
  @State activeIndex: number = -1;
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.loadLines();
  }

  onSongChanged(): void {
    // 先清空旧歌词，避免 ForEach 复用旧 item 导致第一行/标题行残留到下一首
    this.lines = [];
    this.activeIndex = -1;
    this.loadLines();
  }

  private async loadLines(): Promise<void> {
    const songId = this.songId;
    const lines = await MusicLyricsService.loadLines(songId);
    // 加载期间切歌时丢弃旧结果
    if (this.songId !== songId) {
      return;
    }
    this.lines = lines;
    this.activeIndex = MusicLrcParser.activeIndex(this.lines, this.positionMs);
    // 等 List 挂载稳定后再滚到当前歌词；页面转场后再补一次
    setTimeout(() => {
      this.scrollToActive();
    }, 80);
    setTimeout(() => {
      this.scrollToActive();
    }, 320);
  }

  onPositionChanged(): void {
    const index = MusicLrcParser.activeIndex(this.lines, this.positionMs);
    if (index !== this.activeIndex) {
      this.activeIndex = index;
      this.scrollToActive();
    }
  }

  private scrollToActive(): void {
    if (this.activeIndex >= 0) {
      try {
        this.scroller.scrollToIndex(this.activeIndex, true, ScrollAlign.CENTER);
      } catch (error) {
        // scroller may not be attached yet
      }
    }
  }

  build() {
    Column() {
      if (this.lines.length === 0) {
        Text('暂无歌词，可在歌曲菜单中导入 .lrc 文件')
          .fontSize(13)
          .fontColor($r('app.color.music_text_secondary'))
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding(24)
      } else {
        List({ scroller: this.scroller }) {
          ForEach(this.lines, (line: MusicLrcLine, index: number) => {
            ListItem() {
              Text(line.text.length > 0 ? line.text : '♪')
                .fontSize(index === this.activeIndex ? 19 : 16)
                .fontWeight(index === this.activeIndex ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(index === this.activeIndex ? MusicSkin.palette(this.appSkin).accent : $r('app.color.music_text_secondary'))
                .opacity(index === this.activeIndex ? 1 : Math.max(0.25, 0.82 - Math.abs(index - this.activeIndex) * 0.2))
                .textAlign(TextAlign.Center)
                .width('100%')
                .padding({
                  top: index === this.activeIndex ? 8 : 6,
                  bottom: index === this.activeIndex ? 8 : 6,
                  left: 16,
                  right: 16
                })
            }
          }, (line: MusicLrcLine, index: number): string =>
            this.songId + '_' + index + '_' + line.timeMs + '_' + line.text)
        }
        .width('100%')
        .height(250)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: false })
        .onAppear(() => {
          this.scrollToActive();
        })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }
}
