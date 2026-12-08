import { MusicSkin } from '../../common/MusicSkin';
import { MusicConstants } from '../../common/MusicConstants';
import { MusicPlayerService } from '../../service/MusicPlayerService';
import { MusicFormatUtil } from '../../util/MusicFormatUtil';
import { MusicIcon, MusicIconKind } from './MusicIcons';

@Component
export struct MusicMiniPlayer {
  @StorageProp('app_skin') appSkin: number = 0;
  @Consume('navStack') navStack: NavPathStack;
  @StorageLink('app_player_songId') songId: number = -1;
  @StorageLink('app_player_title') title: string = '';
  @StorageLink('app_player_artist') artist: string = '';
  @StorageLink('app_player_isPlaying') isPlaying: boolean = false;
  @StorageLink('app_player_positionMs') positionMs: number = 0;
  @StorageLink('app_player_durationMs') durationMs: number = 0;

  /** 从迷你播放器进播放页时带上“自动展开播放列表”标记；首页唱片入口不走这里 */
  private openPlayer(): void {
    AppStorage.setOrCreate(MusicConstants.KEY_OPEN_PLAYER_QUEUE, true);
    this.navStack.pushPath({ name: 'player' });
  }

  build() {
    Column() {
      if (this.songId >= 0) {
        Column({ space: 8 }) {
          Row({ space: 12 }) {
            Column() {
              MusicIcon({ kind: MusicIconKind.NOTE, iconSize: 26, color: MusicSkin.palette(this.appSkin).accent, darkColor: MusicSkin.palette(this.appSkin).bright })
            }
            .width(44)
            .height(44)
            .borderRadius(22)
            .backgroundColor(MusicSkin.palette(this.appSkin).tint)
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              this.openPlayer();
            })

            Column({ space: 2 }) {
              Text(this.title)
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.music_text_primary'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text((this.artist.length > 0 ? this.artist : '未知艺术家') + '   ' + MusicFormatUtil.formatDuration(this.positionMs))
                .fontSize(11)
                .fontColor($r('app.color.music_text_secondary'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            .onClick(() => {
              this.openPlayer();
            })

            Button() {
              MusicIcon({
                kind: this.isPlaying ? MusicIconKind.PAUSE : MusicIconKind.PLAY,
                iconSize: this.isPlaying ? 14 : 18,
                color: '#FFFFFF'
              })
            }
            .width(40)
            .height(40)
            .borderRadius(20)
            .backgroundColor(MusicSkin.palette(this.appSkin).accent)
            .onClick(() => {
              MusicPlayerService.getInstance().toggle();
            })

            Button() {
              MusicIcon({ kind: MusicIconKind.NEXT, iconSize: 22, color: '#1B1B1F', darkColor: '#E9EDF7' })
            }
            .width(40)
            .height(40)
            .borderRadius(20)
            .backgroundColor($r('app.color.music_bg_subtle'))
            .onClick(() => {
              MusicPlayerService.getInstance().next();
            })
          }
          .width('100%')

          Progress({ value: this.positionMs, total: this.durationMs > 0 ? this.durationMs : 1, type: ProgressType.Linear })
            .width('100%')
            .height(3)
            .color(MusicSkin.palette(this.appSkin).accent)
            .backgroundColor($r('app.color.music_track'))
        }
        .width('calc(100% - 32vp)')
        .padding(10)
        .backgroundColor($r('app.color.music_nav_pill_bg'))
        .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
        .border({ width: 1, color: $r('app.color.music_nav_pill_border') })
        .borderRadius(22)
        .shadow({ radius: 14, color: '#14000000', offsetY: 4 })
        .margin({ bottom: 8 })
      }
    }
    .width('100%')
  }
}
