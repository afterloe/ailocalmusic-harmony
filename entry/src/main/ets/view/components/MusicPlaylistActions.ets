@Component
export struct MusicPlaylistActions {
  playlistName: string = '';
  onCancel: () => void = () => {};
  onRename: () => void = () => {};
  onDelete: () => void = () => {};

  @Builder
  ActionRow(label: string, color: ResourceColor, action: () => void) {
    Row() {
      Text(label)
        .fontSize(16)
        .fontColor(color)
        .layoutWeight(1)
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .height(52)
    .onClick(() => {
      action();
    })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.music_overlay'))
        .onClick(() => {
          this.onCancel();
        })

      Column({ space: 2 }) {
        Text(this.playlistName)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .width('100%')
          .padding({ top: 16, bottom: 10 })

        this.ActionRow('重命名歌单', $r('app.color.music_text_primary'), this.onRename)
        Divider().color($r('app.color.music_divider'))
        this.ActionRow('删除歌单', $r('app.color.music_danger'), this.onDelete)
        Divider().color($r('app.color.music_divider'))
        this.ActionRow('取消', $r('app.color.music_text_secondary'), this.onCancel)
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 12 })
      .backgroundColor($r('app.color.music_bg_card'))
      .borderRadius({ topLeft: 20, topRight: 20 })
    }
    .width('100%')
    .height('100%')
  }
}
