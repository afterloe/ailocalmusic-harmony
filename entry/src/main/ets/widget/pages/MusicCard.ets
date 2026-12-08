import { MusicSkin } from '../../common/MusicSkin';
@Entry
@Component
struct MusicCard {

  @LocalStorageProp('title') title: string = 'AI 本地音乐';
  @LocalStorageProp('artist') artist: string = '暂无播放';
  @LocalStorageProp('isPlaying') isPlaying: boolean = false;

  build() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        Stack() {
          Image($r('app.media.ic_note'))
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
          Text(this.title)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.music_text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.artist)
            .fontSize(11)
            .fontColor($r('app.color.music_text_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .onClick(() => {
        postCardAction(this, {
          action: 'router',
          abilityName: 'EntryAbility',
          params: {}
        });
      })

      Row({ space: 28 }) {
        Image($r('app.media.ic_prev'))
          .width(24)
          .height(24)
          .objectFit(ImageFit.Contain)
          .fillColor($r('app.color.music_text_secondary'))
          .onClick(() => {
            postCardAction(this, {
              action: 'call',
              abilityName: 'EntryAbility',
              params: {
                method: 'cardCommand',
                command: 'previous'
              }
            });
          })

        Stack() {
          Image(this.isPlaying ? $r('app.media.ic_pause') : $r('app.media.ic_play'))
            .width(24)
            .height(24)
            .objectFit(ImageFit.Contain)
            .fillColor('#FFFFFF')
        }
        .width(42)
        .height(42)
        .borderRadius(21)
        .backgroundColor(MusicSkin.palette(0).accent)
        .onClick(() => {
          postCardAction(this, {
            action: 'call',
            abilityName: 'EntryAbility',
            params: {
              method: 'cardCommand',
              command: 'toggle'
            }
          });
        })

        Image($r('app.media.ic_next'))
          .width(24)
          .height(24)
          .objectFit(ImageFit.Contain)
          .fillColor($r('app.color.music_text_secondary'))
          .onClick(() => {
            postCardAction(this, {
              action: 'call',
              abilityName: 'EntryAbility',
              params: {
                method: 'cardCommand',
                command: 'next'
              }
            });
          })
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .justifyContent(FlexAlign.SpaceBetween)
    .backgroundColor($r('app.color.music_bg_card'))
    .borderRadius(16)
  }
}
