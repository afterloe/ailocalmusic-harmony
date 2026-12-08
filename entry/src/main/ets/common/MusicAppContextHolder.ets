import { common } from '@kit.AbilityKit';

export class MusicAppContextHolder {
  private static ctx: common.UIAbilityContext | undefined = undefined;

  static setContext(context: common.UIAbilityContext): void {
    MusicAppContextHolder.ctx = context;
  }

  static getContext(): common.UIAbilityContext {
    const context = MusicAppContextHolder.ctx;
    if (context === undefined) {
      throw new Error('MusicAppContextHolder context is not initialized');
    }
    return context;
  }

  static tryGetContext(): common.UIAbilityContext | undefined {
    return MusicAppContextHolder.ctx;
  }
}
