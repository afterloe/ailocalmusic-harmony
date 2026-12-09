import { MusicSkin } from '../../common/MusicSkin';
import { MusicPlaylist } from '../../model/MusicPlaylist';
import { MusicPlaylistDao } from '../../db/MusicPlaylistDao';

@Component
export struct MusicPlaylistPickerDialog {
  @StorageProp('app_skin') appSkin: number = 0;
  onCancel: () => void = () => {};
  onSelectExisting: (playlistId: number) => void = () => {};
  onCreateAndSelect: (name: string) => void = () => {};

  @State playlists: MusicPlaylist[] = [];
  @State newName: string = '';

  aboutToAppear(): void {
    this.load();
  }

  private async load(): Promise<void> {
    this.playlists = await MusicPlaylistDao.queryAll();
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
        Text('加入歌单')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)

        if (this.playlists.length === 0) {
          Text('还没有歌单，可在下方新建一个歌单')
            .fontSize(13)
            .fontColor($r('app.color.music_text_secondary'))
            .padding({ top: 8, bottom: 8 })
        } else {
          Scroll() {
            Column({ space: 8 }) {
              ForEach(this.playlists, (playlist: MusicPlaylist) => {
                Row() {
                  Column({ space: 2 }) {
                    Text(playlist.name)
                      .fontSize(15)
                      .fontColor($r('app.color.music_text_primary'))
                    Text('共 ' + playlist.songCount + ' 首')
                      .fontSize(11)
                      .fontColor($r('app.color.music_text_secondary'))
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                }
                .width('100%')
                .padding({ top: 10, bottom: 10, left: 12, right: 12 })
                .backgroundColor($r('app.color.music_bg_subtle2'))
                .borderRadius(10)
                .onClick(() => {
                  this.onSelectExisting(playlist.id);
                })
              }, (playlist: MusicPlaylist): string => '' + playlist.id)
            }
            .width('100%')
          }
          .width('100%')
          .constraintSize({ maxHeight: 260 })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: false })
        }

        Row({ space: 8 }) {
          TextInput({ text: this.newName, placeholder: '新建歌单名称' })
            .layoutWeight(1)
            .onChange((value: string) => {
              this.newName = value;
            })
          Button('新建并加入')
            .fontSize(13)
            .backgroundColor(MusicSkin.palette(this.appSkin).accent)
            .onClick(() => {
              const name = this.newName.trim();
              if (name.length > 0) {
                this.onCreateAndSelect(name);
              }
            })
        }
        .width('100%')

        Button('取消')
          .width('100%')
          .backgroundColor($r('app.color.music_bg_subtle'))
          .fontColor($r('app.color.music_text_primary'))
          .onClick(() => {
            this.onCancel();
          })
      }
      .width('86%')
      .padding(20)
      .backgroundColor($r('app.color.music_bg_card'))
      .borderRadius(16)
    }
    .width('100%')
    .height('100%')
  }
}
