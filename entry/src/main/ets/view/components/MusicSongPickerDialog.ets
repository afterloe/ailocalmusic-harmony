import { MusicSkin } from '../../common/MusicSkin';
import { MusicSongInfo } from '../../model/MusicSongInfo';
import { MusicSongDao } from '../../db/MusicSongDao';
import { MusicFormatUtil } from '../../util/MusicFormatUtil';
import { MusicLogger } from '../../common/MusicLogger';

/** 从曲库多选歌曲，加入当前歌单 */
@Component
export struct MusicSongPickerDialog {
  @StorageProp('app_skin') appSkin: number = 0;
  playlistTitle: string = '歌单';
  onCancel: () => void = () => {};
  onConfirm: (songIds: number[]) => void = () => {};

  @State keyword: string = '';
  @State allSongs: MusicSongInfo[] = [];
  @State filtered: MusicSongInfo[] = [];
  @State selectedIds: number[] = [];

  aboutToAppear(): void {
    this.load();
  }

  private async load(): Promise<void> {
    try {
      this.allSongs = await MusicSongDao.queryAll();
      this.applyFilter();
    } catch (error) {
      MusicLogger.warn('MusicSongPickerDialog', 'load songs failed');
    }
  }

  private applyFilter(): void {
    const kw = this.keyword.trim().toLowerCase();
    if (kw.length === 0) {
      this.filtered = this.allSongs.slice();
      return;
    }
    const list: MusicSongInfo[] = [];
    for (let i = 0; i < this.allSongs.length; i++) {
      const song = this.allSongs[i];
      if (song.title.toLowerCase().indexOf(kw) >= 0 ||
        song.artist.toLowerCase().indexOf(kw) >= 0 ||
        song.album.toLowerCase().indexOf(kw) >= 0) {
        list.push(song);
      }
    }
    this.filtered = list;
  }

  private toggle(id: number): void {
    const next = this.selectedIds.slice();
    const index = next.indexOf(id);
    if (index >= 0) {
      next.splice(index, 1);
    } else {
      next.push(id);
    }
    this.selectedIds = next;
  }

  private isSelected(id: number): boolean {
    return this.selectedIds.indexOf(id) >= 0;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.music_overlay'))
        .onClick(() => {
          this.onCancel();
        })

      Column({ space: 12 }) {
        Text('添加歌曲到《' + this.playlistTitle + '》')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        TextInput({ placeholder: '搜索曲库歌曲', text: this.keyword })
          .width('100%')
          .height(38)
          .fontSize(14)
          .backgroundColor($r('app.color.music_bg_subtle2'))
          .onChange((value: string) => {
            this.keyword = value;
            this.applyFilter();
          })

        if (this.filtered.length === 0) {
          Column({ space: 8 }) {
            Text(this.keyword.length > 0 ? '没有匹配的歌曲' : '曲库里还没有歌曲')
              .fontSize(13)
              .fontColor($r('app.color.music_text_secondary'))
          }
          .width('100%')
          .padding({ top: 24, bottom: 24 })
        } else {
          Scroll() {
            Column({ space: 6 }) {
              ForEach(this.filtered, (song: MusicSongInfo) => {
                Row({ space: 10 }) {
                  Column() {
                    if (this.isSelected(song.id)) {
                      Text('✓')
                        .fontSize(14)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(Color.White)
                    }
                  }
                  .width(22)
                  .height(22)
                  .borderRadius(11)
                  .backgroundColor(this.isSelected(song.id) ? MusicSkin.palette(this.appSkin).accent : Color.Transparent)
                  .border({
                    width: 1.5,
                    color: this.isSelected(song.id) ? MusicSkin.palette(this.appSkin).accent : '#8A8A8E'
                  })
                  .justifyContent(FlexAlign.Center)

                  Column({ space: 2 }) {
                    Text(song.title)
                      .fontSize(14)
                      .fontColor($r('app.color.music_text_primary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(song.artist.length > 0 ? song.artist : '未知艺术家')
                      .fontSize(11)
                      .fontColor($r('app.color.music_text_secondary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Text(MusicFormatUtil.formatDuration(song.duration))
                    .fontSize(11)
                    .fontColor($r('app.color.music_text_secondary'))
                }
                .width('100%')
                .padding({ top: 8, bottom: 8, left: 10, right: 10 })
                .backgroundColor($r('app.color.music_bg_subtle2'))
                .borderRadius(10)
                .onClick(() => {
                  this.toggle(song.id);
                })
              }, (song: MusicSongInfo): string => '' + song.id)
            }
            .width('100%')
          }
          .width('100%')
          .constraintSize({ maxHeight: 320 })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: false })
        }

        Row({ space: 10 }) {
          Button('取消')
            .layoutWeight(1)
            .fontSize(14)
            .backgroundColor($r('app.color.music_bg_subtle'))
            .fontColor($r('app.color.music_text_primary'))
            .onClick(() => {
              this.onCancel();
            })
          Button('加入（' + this.selectedIds.length + '）')
            .layoutWeight(1)
            .fontSize(14)
            .backgroundColor(MusicSkin.palette(this.appSkin).accent)
            .fontColor(Color.White)
            .enabled(this.selectedIds.length > 0)
            .onClick(() => {
              this.onConfirm(this.selectedIds.slice());
            })
        }
        .width('100%')
      }
      .width('90%')
      .padding(20)
      .backgroundColor($r('app.color.music_bg_card'))
      .borderRadius(16)
    }
    .width('100%')
    .height('100%')
  }
}
