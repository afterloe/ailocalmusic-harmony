declare const nativePlayer: {
  create(): number;
  setCallback(callback: (event: number, value: number) => void): void;
  setSource(fd: number, size: number): number;
  prepare(autoPlay: boolean): number;
  play(): number;
  pause(): number;
  stop(): number;
  release(): number;
  seek(positionMs: number): number;
  setVolume(volume: number): void;
  startFade(targetVolume: number, durationMs: number): void;
  cancelFade(): void;
  setEffect(mode: number): void;
  getPosition(): number;
  getDuration(): number;
};

export default nativePlayer;
