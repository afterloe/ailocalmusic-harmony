import { window } from '@kit.ArkUI';
import { ConfigurationConstant } from '@kit.AbilityKit';
import { MusicAppContextHolder } from './MusicAppContextHolder';
import { MusicLogger } from './MusicLogger';
import { MusicConstants } from './MusicConstants';

export class MusicWindowUtil {
  static isDarkMode(): boolean {
    // 优先使用 EntryAbility 对齐后的全局状态，避免后台切换深浅色后
    // context.config 与页面实际主题短暂不一致，把状态栏图标设成反色。
    const stored = AppStorage.get<boolean>(MusicConstants.KEY_DARK_MODE);
    if (stored !== undefined) {
      return stored;
    }
    const context = MusicAppContextHolder.tryGetContext();
    if (context === undefined) {
      return false;
    }
    return context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  }

  static async setStatusBarContent(color: string): Promise<void> {
    try {
      const context = MusicAppContextHolder.tryGetContext();
      if (context === undefined) {
        return;
      }
      const win = await window.getLastWindow(context);
      await win.setWindowSystemBarProperties({
        statusBarContentColor: color,
        navigationBarContentColor: color
      });
    } catch (error) {
      MusicLogger.warn('MusicWindowUtil', 'set system bar content failed');
    }
  }

  static async applyThemeBar(): Promise<void> {
    await MusicWindowUtil.setStatusBarContent(MusicWindowUtil.isDarkMode() ? '#FFFFFF' : '#1B1B1F');
  }
}
