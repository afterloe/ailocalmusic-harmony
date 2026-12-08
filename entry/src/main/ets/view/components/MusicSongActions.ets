@Component
export struct MusicSongActions {
  songTitle: string = '';
  songArtist: string = '';
  songFavorite: boolean = false;
  onClose: () => void = () => {};
  onPlay: () => void = () => {};
  onAddToPlaylist: () => void = () => {};
  onEdit: () => void = () => {};
  onImportLyric: () => void = () => {};
  onToggleFavorite: () => void = () => {};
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
          this.onClose();
        })

      Column({ space: 2 }) {
        Column({ space: 4 }) {
          Text(this.songTitle)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.songArtist.length > 0 ? this.songArtist : '未知艺术家')
            .fontSize(12)
            .fontColor($r('app.color.music_text_secondary'))
        }
        .width('100%')
        .padding({ top: 16, bottom: 8 })

        this.ActionRow('立即播放', $r('app.color.music_text_primary'), this.onPlay)
        Divider().color($r('app.color.music_divider'))
        this.ActionRow('加入歌单', $r('app.color.music_text_primary'), this.onAddToPlaylist)
        Divider().color($r('app.color.music_divider'))
        this.ActionRow('编辑歌曲信息', $r('app.color.music_text_primary'), this.onEdit)
        Divider().color($r('app.color.music_divider'))
        this.ActionRow('导入歌词(.lrc)', $r('app.color.music_text_primary'), this.onImportLyric)
        Divider().color($r('app.color.music_divider'))
        this.ActionRow(this.songFavorite ? '取消收藏' : '收藏歌曲', $r('app.color.music_text_primary'), this.onToggleFavorite)
        Divider().color($r('app.color.music_divider'))
        this.ActionRow('删除歌曲', $r('app.color.music_danger'), this.onDelete)
        Divider().color($r('app.color.music_divider'))
        this.ActionRow('取消', $r('app.color.music_text_secondary'), this.onClose)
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
