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

export type MusicNativeEventCallback = (handle: number, event: number, value: number) => void;

/**
 * 原生播放管线句柄。主/备两路实例共用同一套原生实现：
 * 主路播放时备路可提前预加载下一首，切歌时交叉淡化实现无缝衔接。
 */
export class MusicNativePlayer {
  readonly handle: number;

  constructor(handle: number) {
    this.handle = handle;
  }

  /** 创建主/备两路播放管线并注册统一事件回调（事件带 handle 用于区分管线） */
  static setup(callback: MusicNativeEventCallback): void {
    nativePlayer.create(0);
    nativePlayer.create(1);
    nativePlayer.setCallback(callback);
  }

  setSource(fd: number, size: number): number {
    return nativePlayer.setSource(this.handle, fd, size);
  }

  prepare(autoPlay: boolean): number {
    return nativePlayer.prepare(this.handle, autoPlay);
  }

  play(): number {
    return nativePlayer.play(this.handle);
  }

  pause(): number {
    return nativePlayer.pause(this.handle);
  }

  stop(): number {
    return nativePlayer.stop(this.handle);
  }

  release(): number {
    return nativePlayer.release(this.handle);
  }

  seek(positionMs: number): number {
    return nativePlayer.seek(this.handle, positionMs);
  }

  setVolume(volume: number): void {
    nativePlayer.setVolume(this.handle, volume);
  }

  startFade(targetVolume: number, durationMs: number): void {
    nativePlayer.startFade(this.handle, targetVolume, durationMs);
  }

  cancelFade(): void {
    nativePlayer.cancelFade(this.handle);
  }

  setEffect(mode: number): void {
    nativePlayer.setEffect(this.handle, mode);
  }

  getPosition(): number {
    return nativePlayer.getPosition(this.handle);
  }

  getDuration(): number {
    return nativePlayer.getDuration(this.handle);
  }

  /** 调试：当前环形缓冲水位（样本数） */
  getBufferLevel(): number {
    return nativePlayer.getBufferLevel(this.handle);
  }

  /** 调试：累计欠载次数 */
  getUnderrunCount(): number {
    return nativePlayer.getUnderrunCount(this.handle);
  }

  /** 读取并清除「播放完成」挂起标志（用于进度轮询检测自然播完） */
  checkCompleted(): boolean {
    return nativePlayer.checkCompleted(this.handle);
  }
}
