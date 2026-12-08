import { common } from '@kit.AbilityKit';
import { MusicAppContextHolder } from './MusicAppContextHolder';
import { MusicExtensionContextHolder } from './MusicExtensionContextHolder';

export class MusicContextProvider {
  static getContext(): common.Context {
    const uiContext = MusicAppContextHolder.tryGetContext();
    if (uiContext !== undefined) {
      return uiContext;
    }
    const extensionContext = MusicExtensionContextHolder.tryGetContext();
    if (extensionContext !== undefined) {
      return extensionContext;
    }
    throw new Error('Music context is not initialized');
  }
}
