import { common } from '@kit.AbilityKit';

export class MusicExtensionContextHolder {
  private static ctx: common.Context | undefined = undefined;

  static setContext(context: common.Context): void {
    MusicExtensionContextHolder.ctx = context;
  }

  static hasContext(): boolean {
    return MusicExtensionContextHolder.ctx !== undefined;
  }

  static getContext(): common.Context {
    const context = MusicExtensionContextHolder.ctx;
    if (context === undefined) {
      throw new Error('MusicExtensionContextHolder context is not initialized');
    }
    return context;
  }

  static tryGetContext(): common.Context | undefined {
    return MusicExtensionContextHolder.ctx;
  }
}
