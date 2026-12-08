import { MusicSkin } from '../../common/MusicSkin';
import { MusicSongSortUtil } from '../../model/MusicSongSort';

@Component
export struct MusicSortSheet {
  @StorageProp('app_skin') appSkin: number = 0;
  current: number = 0;
  onCancel: () => void = () => {};
  onSelect: (mode: number) => void = () => {};

  private labels: string[] = MusicSongSortUtil.labels();

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.music_overlay'))
        .onClick(() => {
          this.onCancel();
        })

      Column({ space: 4 }) {
        Text('排序方式')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.music_text_primary'))
          .width('100%')
          .padding({ top: 18, bottom: 10 })

        ForEach(this.labels, (label: string, index: number) => {
          Row() {
            Text(label)
              .fontSize(15)
              .fontColor(index === this.current ? MusicSkin.palette(this.appSkin).accent : $r('app.color.music_text_primary'))
            Blank()
            if (index === this.current) {
              Text('✓')
                .fontSize(16)
                .fontColor(MusicSkin.palette(this.appSkin).accent)
            }
          }
          .width('100%')
          .height(50)
          .onClick(() => {
            this.onSelect(index);
          })
        }, (label: string, index: number): string => index + '_' + label)

        Divider().color($r('app.color.music_divider'))
        Row() {
          Text('取消')
            .fontSize(15)
            .fontColor($r('app.color.music_text_secondary'))
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .height(50)
        .onClick(() => {
          this.onCancel();
        })
      }
      .width('100%')
      .padding({ left: 20, right: 20, bottom: 12 })
      .backgroundColor($r('app.color.music_bg_card'))
      .borderRadius({ topLeft: 20, topRight: 20 })
    }
    .width('100%')
    .height('100%')
  }
}
