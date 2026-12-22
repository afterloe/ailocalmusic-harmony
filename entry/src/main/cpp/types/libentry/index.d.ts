declare const nativePlayer: {
  create(handle: number): number;
  setCallback(callback: (handle: number, event: number, value: number) => void): void;
  setSource(handle: number, fd: number, size: number): number;
  prepare(handle: number, autoPlay: boolean): number;
  play(handle: number): number;
  pause(handle: number): number;
  stop(handle: number): number;
  release(handle: number): number;
  seek(handle: number, positionMs: number): number;
  setVolume(handle: number, volume: number): void;
  startFade(handle: number, targetVolume: number, durationMs: number): void;
  cancelFade(handle: number): void;
  setEffect(handle: number, mode: number): void;
  getPosition(handle: number): number;
  getDuration(handle: number): number;
  /** 调试：当前环形缓冲水位（样本数），用于验证欠载/供数稳定性 */
  getBufferLevel(handle: number): number;
  /** 调试：累计欠载次数，用于验证起播预填充/缓冲是否足够 */
  getUnderrunCount(handle: number): number;
  /** 读取并清除「播放完成」挂起标志；播放进度轮询用于检测自然播完 */
  checkCompleted(handle: number): boolean;
};

export default nativePlayer;
