import { hilog } from '@kit.PerformanceAnalysisKit';

const MUSIC_DOMAIN: number = 0x0001;

export class MusicLogger {
  static info(tag: string, message: string): void {
    hilog.info(MUSIC_DOMAIN, tag, '%{public}s', message);
  }

  static error(tag: string, message: string): void {
    hilog.error(MUSIC_DOMAIN, tag, '%{public}s', message);
  }

  static warn(tag: string, message: string): void {
    hilog.warn(MUSIC_DOMAIN, tag, '%{public}s', message);
  }
}
