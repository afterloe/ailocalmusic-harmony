import { MusicSkin } from '../common/MusicSkin';
import { MusicSongInfo } from '../model/MusicSongInfo';
import { MusicPlayerService } from '../service/MusicPlayerService';
import { MusicFormatUtil } from '../util/MusicFormatUtil';
import { MusicMiniPlayer } from './components/MusicMiniPlayer';

@Component
export struct PlayQueuePage {
  @StorageProp('app_skin') appSkin: number = 0;
  @StorageLink('app_queue_version') @Watch('reloadQueue') queueVersion: number = 0;
  @StorageLink('app_player_songId') currentId: number = -1;
  @StorageLink('app_bottom_inset') bottomInset: number = 0;
  @State queue: MusicSongInfo[] = [];

  aboutToAppear(): void {
    this.reloadQueue();
  }

  private reloadQueue(): void {
    this.queue = MusicPlayerService.getInstance().getQueue().slice();
  }

  private playAt(index: number): void {
    MusicPlayerService.getInstance().playAt(index, true);
  }

  private removeAt(index: number): void {
    MusicPlayerService.getInstance().removeFromQueue(index);
    this.reloadQueue();
  }

  build() {
    NavDestination() {
      Column() {
        Row() {
          Text('播放队列 · 共 ' + this.queue.length + ' 首')
            .fontSize(13)
            .fontColor($r('app.color.music_text_secondary'))
          Blank()
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 8 })

        if (this.queue.length === 0) {
          Column({ space: 8 }) {
            Text('播放队列为空')
              .fontSize(16)
              .fontColor($r('app.color.music_text_primary'))
            Text('播放歌曲或使用 AI 推荐后会生成播放队列')
              .fontSize(12)
              .fontColor($r('app.color.music_text_secondary'))
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 8 }) {
            ForEach(this.queue, (song: MusicSongInfo, index: number) => {
              ListItem() {
                Row({ space: 10 }) {
                  Text('' + (index + 1))
                    .fontSize(12)
                    .fontColor(song.id === this.currentId ? MusicSkin.palette(this.appSkin).accent : $r('app.color.music_text_tertiary'))
                    .width(26)

                  Column({ space: 3 }) {
                    Text(song.title)
                      .fontSize(15)
                      .fontWeight(song.id === this.currentId ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(song.id === this.currentId ? MusicSkin.palette(this.appSkin).accent : $r('app.color.music_text_primary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(song.artist.length > 0 ? song.artist : '未知艺术家')
                      .fontSize(12)
                      .fontColor($r('app.color.music_text_secondary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                  .onClick(() => {
                    this.playAt(index);
                  })

                  Text(MusicFormatUtil.formatDuration(song.duration))
                    .fontSize(11)
                    .fontColor($r('app.color.music_text_secondary'))

                  Text('移除')
                    .fontSize(12)
                    .fontColor($r('app.color.music_danger'))
                    .padding({ left: 6, right: 4, top: 4, bottom: 4 })
                    .onClick(() => {
                      this.removeAt(index);
                    })
                }
                .width('100%')
                .padding(12)
                .backgroundColor(song.id === this.currentId ? MusicSkin.palette(this.appSkin).tint : $r('app.color.music_bg_card'))
                .borderRadius(12)
              }
            }, (song: MusicSongInfo, index: number): string => index + '_' + song.id)
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 12, right: 12 })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: false })
        }

        MusicMiniPlayer()
        Column()
          .width('100%')
          .height(this.bottomInset + 34)
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.music_bg_page'))
    }
    .title('播放队列')
  }
}
