import { MusicSkin } from '../../common/MusicSkin';
@Component
export struct MusicSongEditDialog {
  @StorageProp('app_skin') appSkin: number = 0;
  initialTitle: string = '';
  initialArtist: string = '';
  initialAlbum: string = '';
  onCancel: () => void = () => {};
  onConfirm: (title: string, artist: string, album: string) => void = () => {};

  @State editTitle: string = '';
  @State editArtist: string = '';
  @State editAlbum: string = '';

  aboutToAppear(): void {
    this.editTitle = this.initialTitle;
    this.editArtist = this.initialArtist;
    this.editAlbum = this.initialAlbum;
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
        Text('编辑歌曲信息')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)

        TextInput({ text: this.editTitle, placeholder: '歌曲标题' })
          .onChange((value: string) => {
            this.editTitle = value;
          })
        TextInput({ text: this.editArtist, placeholder: '艺术家' })
          .onChange((value: string) => {
            this.editArtist = value;
          })
        TextInput({ text: this.editAlbum, placeholder: '专辑' })
          .onChange((value: string) => {
            this.editAlbum = value;
          })

        Row({ space: 12 }) {
          Button('取消')
            .layoutWeight(1)
            .backgroundColor($r('app.color.music_bg_subtle'))
            .fontColor($r('app.color.music_text_primary'))
            .onClick(() => {
              this.onCancel();
            })
          Button('保存')
            .layoutWeight(1)
            .backgroundColor(MusicSkin.palette(this.appSkin).accent)
            .onClick(() => {
              const title = this.editTitle.trim().length > 0 ? this.editTitle.trim() : '未命名歌曲';
              this.onConfirm(title, this.editArtist.trim(), this.editAlbum.trim());
            })
        }
        .width('100%')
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
