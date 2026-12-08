/**
 * 矢量图标组件：全部使用 SVG 资源（resources/base/media/ic_*.svg），
 * 通过 Image 渲染并支持 fillColor 着色，可随 iconSize 无损放大。
 */

export enum MusicIconKind {
  NOTE,
  LIST,
  PERSON,
  SPARKLE,
  MIC,
  HEART,
  CHEVRON_DOWN,
  MORE,
  CLOSE,
  PREV,
  PLAY,
  PAUSE,
  NEXT,
  SORT,
  SHUFFLE,
  LOOP,
  SEQ,
  EQUALIZER,
  STAR,
  CLOCK,
  PLUS,
  IMPORT,
  CHEVRON_RIGHT,
  AI
}

@Component
export struct MusicIcon {
  @Prop kind: MusicIconKind = MusicIconKind.NOTE;
  @Prop iconSize: number = 20;
  @Prop color: string = '#FFFFFF';
  @Prop darkColor: string = '';
  @Prop filled: boolean = false;
  @Prop strokeWeight: number = 1.8;
  @StorageLink('app_dark_mode') darkMode: boolean = false;

  private effectiveColor(): string {
    return this.darkMode && this.darkColor.length > 0 ? this.darkColor : this.color;
  }

  private iconRes(): Resource {
    if (this.kind === MusicIconKind.LIST) {
      return $r('app.media.ic_list');
    }
    if (this.kind === MusicIconKind.PERSON) {
      return $r('app.media.ic_person');
    }
    if (this.kind === MusicIconKind.SPARKLE) {
      return $r('app.media.ic_sparkle');
    }
    if (this.kind === MusicIconKind.MIC) {
      return $r('app.media.ic_mic');
    }
    if (this.kind === MusicIconKind.HEART) {
      return $r('app.media.ic_heart');
    }
    if (this.kind === MusicIconKind.CHEVRON_DOWN) {
      return $r('app.media.ic_chevron_down');
    }
    if (this.kind === MusicIconKind.MORE) {
      return $r('app.media.ic_more');
    }
    if (this.kind === MusicIconKind.CLOSE) {
      return $r('app.media.ic_close');
    }
    if (this.kind === MusicIconKind.PREV) {
      return $r('app.media.ic_prev');
    }
    if (this.kind === MusicIconKind.PLAY) {
      return $r('app.media.ic_play');
    }
    if (this.kind === MusicIconKind.PAUSE) {
      return $r('app.media.ic_pause');
    }
    if (this.kind === MusicIconKind.NEXT) {
      return $r('app.media.ic_next');
    }
    if (this.kind === MusicIconKind.SORT) {
      return $r('app.media.ic_sort');
    }
    if (this.kind === MusicIconKind.SHUFFLE) {
      return $r('app.media.ic_shuffle');
    }
    if (this.kind === MusicIconKind.LOOP) {
      return $r('app.media.ic_loop');
    }
    if (this.kind === MusicIconKind.SEQ) {
      return $r('app.media.ic_seq');
    }
    if (this.kind === MusicIconKind.EQUALIZER) {
      return $r('app.media.ic_equalizer');
    }
    if (this.kind === MusicIconKind.STAR) {
      return $r('app.media.ic_star');
    }
    if (this.kind === MusicIconKind.CLOCK) {
      return $r('app.media.ic_clock');
    }
    if (this.kind === MusicIconKind.PLUS) {
      return $r('app.media.ic_plus');
    }
    if (this.kind === MusicIconKind.IMPORT) {
      return $r('app.media.ic_import');
    }
    if (this.kind === MusicIconKind.CHEVRON_RIGHT) {
      return $r('app.media.ic_chevron_right');
    }
    if (this.kind === MusicIconKind.AI) {
      return $r('app.media.ic_ai');
    }
    return $r('app.media.ic_note');
  }

  build() {
    Image(this.iconRes())
      .width(this.iconSize)
      .height(this.iconSize)
      .objectFit(ImageFit.Contain)
      .fillColor(this.effectiveColor())
      .draggable(false)
  }
}
