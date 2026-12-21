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
};

export default nativePlayer;
