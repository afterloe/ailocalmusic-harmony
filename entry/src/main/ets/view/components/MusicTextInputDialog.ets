import { MusicSkin } from '../../common/MusicSkin';
@Component
export struct MusicTextInputDialog {
  @StorageProp('app_skin') appSkin: number = 0;
  dialogTitle: string = '';
  placeholder: string = '';
  initialValue: string = '';
  onCancel: () => void = () => {};
  onConfirm: (value: string) => void = () => {};

  @State inputText: string = '';

  aboutToAppear(): void {
    this.inputText = this.initialValue;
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

      Column({ space: 14 }) {
        Text(this.dialogTitle)
          .fontSize(17)
          .fontWeight(FontWeight.Medium)

        TextInput({ text: this.inputText, placeholder: this.placeholder })
          .onChange((value: string) => {
            this.inputText = value;
          })

        Row({ space: 12 }) {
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
              const value = this.inputText.trim();
              if (value.length > 0) {
                this.onConfirm(value);
              }
            })
        }
        .width('100%')
      }
      .width('84%')
      .padding(20)
      .backgroundColor($r('app.color.music_bg_card'))
      .borderRadius(16)
    }
    .width('100%')
    .height('100%')
  }
}
