import { MusicSkin } from '../../common/MusicSkin';
import { MusicPlaylist } from '../../model/MusicPlaylist';

@Component
export struct MusicRecommendCustomDialog {
  @StorageProp('app_skin') appSkin: number = 0;
  count: number = 30;
  theme: string = '';
  playlists: MusicPlaylist[] = [];
  checkedIds: number[] = [];
  onCancel: () => void = () => {};
  onConfirm: (count: number, theme: string, checkedIds: number[]) => void = () => {};

  @State countText: string = '30';
  @State themeText: string = '';
  @State checked: number[] = [];

  aboutToAppear(): void {
    this.countText = '' + this.count;
    this.themeText = this.theme;
    this.checked = this.checkedIds.slice();
  }

  private toggle(id: number): void {
    const next: number[] = [];
    let found = false;
    for (let i = 0; i < this.checked.length; i++) {
      if (this.checked[i] === id) {
        found = true;
      } else {
        next.push(this.checked[i]);
      }
    }
    if (!found) {
      next.push(id);
    }
    this.checked = next;
  }

  private isChecked(id: number): boolean {
    return this.checked.indexOf(id) >= 0;
  }

  private confirm(): void {
    let value = parseInt(this.countText, 10);
    if (isNaN(value) || value < 1) {
      value = 30;
    }
    if (value > 100) {
      value = 100;
    }
    this.onConfirm(value, this.themeText.trim(), this.checked.slice());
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
        Text('个性化推荐')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.music_text_primary'))
          .width('100%')

        Row({ space: 10 }) {
          Text('推荐数量')
            .fontSize(13)
            .fontColor($r('app.color.music_text_body'))
          Blank()
          TextInput({ text: this.countText })
            .type(InputType.Number)
            .width(110)
            .textAlign(TextAlign.Center)
            .onChange((value: string) => {
              this.countText = value;
            })
            .onSubmit(() => {
              this.confirm();
            })
          Text('首')
            .fontSize(12)
            .fontColor($r('app.color.music_text_secondary'))
        }
        .width('100%')

        Column({ space: 6 }) {
          Text('推荐主题（可选）')
            .fontSize(13)
            .fontColor($r('app.color.music_text_body'))
            .width('100%')
          TextInput({ text: this.themeText, placeholder: '留空则综合推荐，如「适合跑步的高燃歌曲」' })
            .onChange((value: string) => {
              this.themeText = value;
            })
            .onSubmit(() => {
              this.confirm();
            })
        }
        .width('100%')

        Column({ space: 6 }) {
          Text('排除以下歌单中的歌曲（可选）')
            .fontSize(13)
            .fontColor($r('app.color.music_text_body'))
            .width('100%')
          if (this.playlists.length === 0) {
            Text('暂无歌单')
              .fontSize(12)
              .fontColor($r('app.color.music_text_tertiary'))
              .width('100%')
          } else {
            Scroll() {
              Column() {
                ForEach(this.playlists, (playlist: MusicPlaylist) => {
                  Row({ space: 8 }) {
                    Column({ space: 2 }) {
                      Text(playlist.name)
                        .fontSize(14)
                        .fontColor($r('app.color.music_text_primary'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text('' + playlist.songCount + ' 首')
                        .fontSize(11)
                        .fontColor($r('app.color.music_text_secondary'))
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    Checkbox()
                      .select(this.isChecked(playlist.id))
                      .selectedColor(MusicSkin.palette(this.appSkin).accent)
                      .onChange(() => {
                        this.toggle(playlist.id);
                      })
                  }
                  .width('100%')
                  .padding({ top: 8, bottom: 8 })
                }, (playlist: MusicPlaylist): string => '' + playlist.id)
              }
              .width('100%')
            }
            .width('100%')
            .height(150)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: false })
          }
        }
        .width('100%')

        Text('默认会排除上次推荐过的歌曲，保证每次推荐都有新鲜感')
          .fontSize(11)
          .fontColor($r('app.color.music_text_tertiary'))
          .width('100%')

        Row({ space: 10 }) {
          Button('取消')
            .layoutWeight(1)
            .backgroundColor($r('app.color.music_bg_subtle'))
            .fontColor($r('app.color.music_text_primary'))
            .onClick(() => {
              this.onCancel();
            })
          Button('确定')
            .layoutWeight(1)
            .backgroundColor(MusicSkin.palette(this.appSkin).accent)
            .onClick(() => {
              this.confirm();
            })
        }
        .width('100%')
      }
      .width('86%')
      .padding(18)
      .backgroundColor($r('app.color.music_bg_card'))
      .borderRadius(20)
    }
    .width('100%')
    .height('100%')
  }
}
