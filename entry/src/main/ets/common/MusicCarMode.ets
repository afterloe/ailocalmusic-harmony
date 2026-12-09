import { smartMobilityCommon } from '@kit.CarKit';
import { MusicLogger } from './MusicLogger';

export class MusicCarMode {
  static readonly KEY_ON_HICAR: string = 'app_on_hicar';
  private static awareness: smartMobilityCommon.SmartMobilityAwareness | undefined = undefined;
  private static callback: ((info: smartMobilityCommon.SmartMobilityInfo) => void) | undefined = undefined;
  private static registered: boolean = false;
  private static displayId: number = -1;

  static init(displayId: number): void {
    MusicCarMode.displayId = displayId;
    MusicCarMode.refresh(displayId);
    if (MusicCarMode.registered) {
      return;
    }
    try {
      const awareness = smartMobilityCommon.getSmartMobilityAwareness();
      MusicCarMode.awareness = awareness;
      const callback = (info: smartMobilityCommon.SmartMobilityInfo): void => {
        MusicCarMode.apply(info, MusicCarMode.displayId);
      };
      MusicCarMode.callback = callback;
      const types: smartMobilityCommon.SmartMobilityType[] = [smartMobilityCommon.SmartMobilityType.HICAR];
      awareness.on('smartMobilityStatus', types, callback);
      MusicCarMode.registered = true;
      MusicLogger.info('MusicCarMode', 'HiCar status listener registered');
    } catch (error) {
      MusicLogger.warn('MusicCarMode', 'init HiCar awareness failed');
    }
  }

  static refresh(displayId: number): void {
    MusicCarMode.displayId = displayId;
    try {
      const awareness = MusicCarMode.awareness !== undefined
        ? MusicCarMode.awareness
        : smartMobilityCommon.getSmartMobilityAwareness();
      MusicCarMode.awareness = awareness;
      const info = awareness.getSmartMobilityStatus(smartMobilityCommon.SmartMobilityType.HICAR);
      MusicCarMode.apply(info, displayId);
    } catch (error) {
      MusicCarMode.setOnHiCar(false);
    }
  }

  static release(): void {
    if (!MusicCarMode.registered || MusicCarMode.awareness === undefined) {
      return;
    }
    try {
      const types: smartMobilityCommon.SmartMobilityType[] = [smartMobilityCommon.SmartMobilityType.HICAR];
      const callback = MusicCarMode.callback;
      if (callback !== undefined) {
        MusicCarMode.awareness.off('smartMobilityStatus', types, callback);
      } else {
        MusicCarMode.awareness.off('smartMobilityStatus', types);
      }
    } catch (error) {
      MusicLogger.warn('MusicCarMode', 'release HiCar listener failed');
    }
    MusicCarMode.registered = false;
    MusicCarMode.callback = undefined;
    MusicCarMode.awareness = undefined;
  }

  private static apply(info: smartMobilityCommon.SmartMobilityInfo, displayId: number): void {
    let onHiCar = false;
    if (info.status === smartMobilityCommon.SmartMobilityStatus.RUNNING) {
      const raw = info.data['DISPLAY_ID'];
      if (typeof raw === 'number') {
        onHiCar = Number(raw) === displayId;
      }
    }
    MusicCarMode.setOnHiCar(onHiCar);
  }

  private static setOnHiCar(onHiCar: boolean): void {
    if (AppStorage.get<boolean>(MusicCarMode.KEY_ON_HICAR) === onHiCar) {
      return;
    }
    AppStorage.setOrCreate(MusicCarMode.KEY_ON_HICAR, onHiCar);
    MusicLogger.info('MusicCarMode', 'on HiCar=' + onHiCar);
  }
}
