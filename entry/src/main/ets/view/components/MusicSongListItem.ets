import { MusicSkin } from '../../common/MusicSkin';
import { MusicSongInfo } from '../../model/MusicSongInfo';
import { MusicFormatUtil } from '../../util/MusicFormatUtil';
import { MusicIcon, MusicIconKind } from './MusicIcons';

@Component
export struct MusicSongListItem {
  @StorageProp('app_skin') appSkin: number = 0;
  @StorageLink('app_player_isPlaying') isPlaying: boolean = false;
  songData: MusicSongInfo = new MusicSongInfo();
  menuItems: MenuElement[] = [];
  @Prop highlight: boolean = false;
  @Prop selectMode: boolean = false;
  @Prop selected: boolean = false;
  onPlay: () => void = () => {};
  onToggleSelect: () => void = () => {};

  build() {
    Row({ space: 10 }) {
      if (this.selectMode) {
        Column() {
          if (this.selected) {
            Text('✓')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(Color.White)
          }
        }
        .width(22)
        .height(22)
        .borderRadius(11)
        .backgroundColor(this.selected ? MusicSkin.palette(this.appSkin).accent : Color.Transparent)
        .border({ width: 1.5, color: this.selected ? MusicSkin.palette(this.appSkin).accent : '#8A8A8E' })
        .justifyContent(FlexAlign.Center)
        .onClick(() => {
          this.onToggleSelect();
        })
      }

      Column({ space: 4 }) {
        Row({ space: 6 }) {
          Text(this.songData.title)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.highlight ? MusicSkin.palette(this.appSkin).accent : $r('app.color.music_text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.highlight) {
            Text(this.isPlaying ? '播放中' : '已暂停')
              .fontSize(10)
              .fontColor($r('app.color.music_accent'))
              .backgroundColor($r('app.color.music_accent_bg'))
              .borderRadius(4)
              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
          }
        }
        .width('100%')

        Text(this.songData.artist.length > 0 ? this.songData.artist : '未知艺术家')
          .fontSize(12)
          .fontColor($r('app.color.music_text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .onClick(() => {
        if (this.selectMode) {
          this.onToggleSelect();
        } else {
          this.onPlay();
        }
      })

      Text(MusicFormatUtil.formatDuration(this.songData.duration))
        .fontSize(12)
        .fontColor($r('app.color.music_text_secondary'))

      if (!this.selectMode) {
        Column() {
          MusicIcon({ kind: MusicIconKind.MORE, iconSize: 16, color: '#8A8A8E', darkColor: '#9AA3B5' })
        }
        .padding({ left: 8, right: 8, top: 6, bottom: 6 })
        .justifyContent(FlexAlign.Center)
        .bindMenu(this.menuItems)
      }
    }
    .width('100%')
    .padding({ left: 16, right: 12, top: 12, bottom: 12 })
    .backgroundColor($r('app.color.music_bg_card'))
    .borderRadius(12)
  }
}
