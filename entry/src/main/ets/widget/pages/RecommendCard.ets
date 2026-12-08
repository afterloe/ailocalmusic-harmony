import { MusicSkin } from '../../common/MusicSkin';
@Entry
@Component
struct RecommendCard {
  @LocalStorageProp('recommendState') recommendState: string = 'idle';
  @LocalStorageProp('recommendText') recommendText: string = '一键生成 30 首';

  build() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        Stack() {
          Image($r('app.media.ic_sparkle'))
            .width(24)
            .height(24)
            .objectFit(ImageFit.Contain)
            .fillColor('#FFFFFF')
        }
        .width(44)
        .height(44)
        .borderRadius(22)
        .backgroundColor(MusicSkin.palette(0).accent)

        Column({ space: 3 }) {
          Text('AI 推荐')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.music_text_primary'))
            .maxLines(1)
          Text('30 首')
            .fontSize(11)
            .fontColor($r('app.color.music_text_secondary'))
            .maxLines(1)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')

      Text(this.recommendText)
        .fontSize(11)
        .fontColor($r('app.color.music_text_secondary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      Button(this.recommendState === 'generating' ? '生成中…' :
        (this.recommendState === 'error' ? '重试' : '生成并播放'))
        .width('100%')
        .height(34)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .enabled(this.recommendState !== 'generating')
        .backgroundColor(this.recommendState === 'generating' ?
          '#A9B8D8' : MusicSkin.palette(0).accent)
        .onClick(() => {
          postCardAction(this, {
            action: 'call',
            abilityName: 'EntryAbility',
            params: {
              method: 'cardCommand',
              command: 'recommend30'
            }
          });
        })
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .justifyContent(FlexAlign.SpaceBetween)
    .backgroundColor($r('app.color.music_bg_card'))
    .borderRadius(16)
  }
}
