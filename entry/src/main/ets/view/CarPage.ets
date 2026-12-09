import { MusicSkin } from '../common/MusicSkin';
import { MusicPlayerService } from '../service/MusicPlayerService';
import { MusicFormatUtil } from '../util/MusicFormatUtil';
import { MusicIcon, MusicIconKind } from './components/MusicIcons';

/**
 * HiCar 车载大屏界面：横屏、大按钮、少层级，保证驾驶中一眼看清、一下点中。
 */
@Component
export struct CarPage {
  @StorageProp('app_skin') appSkin: number = 0;
  @StorageProp('app_dark_mode') darkMode: boolean = false;
  @StorageLink('app_player_songId') songId: number = -1;
  @StorageLink('app_player_title') title: string = '';
  @StorageLink('app_player_artist') artist: string = '';
  @StorageLink('app_player_isPlaying') isPlaying: boolean = false;
  @StorageLink('app_player_positionMs') positionMs: number = 0;
  @StorageLink('app_player_durationMs') durationMs: number = 0;

  @Builder
  ControlButton(kind: MusicIconKind, size: number, filled: boolean, action: () => void) {
    Button() {
      MusicIcon({
        kind: kind,
        iconSize: filled ? 30 : 26,
        color: filled ? '#FFFFFF' : MusicSkin.palette(this.appSkin).accent
      })
    }
    .width(size)
    .height(size)
    .borderRadius(size / 2)
    .backgroundColor(filled ? MusicSkin.palette(this.appSkin).accent : MusicSkin.palette(this.appSkin).tint)
    .onClick(action)
  }

  build() {
    Column({ space: 18 }) {
      Row({ space: 10 }) {
        Text('HiCar 车载模式')
          .fontSize(14)
          .fontColor(MusicSkin.palette(this.appSkin).accent)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .backgroundColor(MusicSkin.palette(this.appSkin).tint)
          .borderRadius(12)
        Blank()
        Text('AILocalMusic')
          .fontSize(13)
          .fontColor($r('app.color.music_text_tertiary'))
      }
      .width('100%')

      Row({ space: 32 }) {
        Column() {
          Column() {
            Column()
              .width(240)
              .height(240)
              .borderRadius(120)
              .linearGradient({
                angle: 145,
                colors: [
                  [MusicSkin.palette(this.appSkin).vinyl1, 0.0],
                  [MusicSkin.palette(this.appSkin).vinyl2, 0.6],
                  [MusicSkin.palette(this.appSkin).vinyl3, 1.0]
                ]
              })
            Column() {
              MusicIcon({ kind: MusicIconKind.NOTE, iconSize: 40, color: MusicSkin.palette(this.appSkin).onDeep })
            }
            .width(96)
            .height(96)
            .borderRadius(48)
            .backgroundColor(MusicSkin.palette(this.appSkin).accent)
            .justifyContent(FlexAlign.Center)
            .position({ x: 72, y: 72 })
          }
          .width(240)
          .height(240)
        }
        .width(260)
        .height('100%')
        .justifyContent(FlexAlign.Center)

        Column({ space: 14 }) {
          Column({ space: 8 }) {
            Text(this.songId >= 0 ? this.title : '还没有播放中的歌曲')
              .fontSize(34)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.music_text_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Text(this.songId >= 0 ? (this.artist.length > 0 ? this.artist : '未知艺术家') : '请在手机上选择歌曲后开始播放')
              .fontSize(18)
              .fontColor($r('app.color.music_text_secondary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          Column({ space: 6 }) {
            Progress({
              value: this.songId >= 0 ? this.positionMs : 0,
              total: this.durationMs > 0 ? this.durationMs : 1,
              type: ProgressType.Linear
            })
              .width('100%')
              .height(6)
              .color(MusicSkin.palette(this.appSkin).accent)
              .backgroundColor($r('app.color.music_track'))
            Row() {
              Text(MusicFormatUtil.formatDuration(this.songId >= 0 ? this.positionMs : 0))
                .fontSize(13)
                .fontColor($r('app.color.music_text_tertiary'))
              Blank()
              Text(MusicFormatUtil.formatDuration(this.durationMs))
                .fontSize(13)
                .fontColor($r('app.color.music_text_tertiary'))
            }
            .width('100%')
          }
          .width('100%')

          Row({ space: 28 }) {
            this.ControlButton(MusicIconKind.PREV, 72, false, () => {
              MusicPlayerService.getInstance().previous();
            })
            this.ControlButton(this.isPlaying ? MusicIconKind.PAUSE : MusicIconKind.PLAY, 92, true, () => {
              MusicPlayerService.getInstance().toggle();
            })
            this.ControlButton(MusicIconKind.NEXT, 72, false, () => {
              MusicPlayerService.getInstance().next();
            })
          }
          .width('100%')
          .justifyContent(FlexAlign.Start)
          .margin({ top: 6 })
        }
        .layoutWeight(1)
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 48, right: 48, top: 24, bottom: 24 })
    .linearGradient({
      angle: 160,
      colors: [
        [MusicSkin.page(this.appSkin, this.darkMode, 0), 0.0],
        [MusicSkin.page(this.appSkin, this.darkMode, 1), 1.0]
      ]
    })
  }
}
