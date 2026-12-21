import nativePlayer from 'libentry.so';

export enum MusicNativeEvent {
  PREPARED = 1,
  PLAYING = 2,
  PAUSED = 3,
  COMPLETED = 4,
  ERROR = 5,
  TIME = 6,
  DURATION = 7,
  /** 音频焦点中断：value = forceType * 100 + hint */
  INTERRUPT = 8,
  /** 音频输出设备变化：value = OH_AudioStream_DeviceChangeReason */
  DEVICE_CHANGE = 9
}

export type MusicNativeEventCallback = (event: number, value: number) => void;

export class MusicNativePlayer {
  private static instance: MusicNativePlayer | undefined = undefined;
  private eventCallback: MusicNativeEventCallback | undefined = undefined;

  static getInstance(): MusicNativePlayer {
    if (MusicNativePlayer.instance === undefined) {
      MusicNativePlayer.instance = new MusicNativePlayer();
    }
    return MusicNativePlayer.instance;
  }

  init(): void {
    nativePlayer.create();
    nativePlayer.setCallback((event: number, value: number) => {
      const callback = this.eventCallback;
      if (callback !== undefined) {
        callback(event, value);
      }
    });
  }

  setEventCallback(callback: MusicNativeEventCallback): void {
    this.eventCallback = callback;
  }

  setSource(fd: number, size: number): number {
    return nativePlayer.setSource(fd, size);
  }

  prepare(autoPlay: boolean): number {
    return nativePlayer.prepare(autoPlay);
  }

  play(): number {
    return nativePlayer.play();
  }

  pause(): number {
    return nativePlayer.pause();
  }

  stop(): number {
    return nativePlayer.stop();
  }

  release(): number {
    return nativePlayer.release();
  }

  seek(positionMs: number): number {
    return nativePlayer.seek(positionMs);
  }

  setVolume(volume: number): void {
    nativePlayer.setVolume(volume);
  }

  startFade(targetVolume: number, durationMs: number): void {
    nativePlayer.startFade(targetVolume, durationMs);
  }

  cancelFade(): void {
    nativePlayer.cancelFade();
  }

  setEffect(mode: number): void {
    nativePlayer.setEffect(mode);
  }

  getPosition(): number {
    return nativePlayer.getPosition();
  }

  getDuration(): number {
    return nativePlayer.getDuration();
  }
}
