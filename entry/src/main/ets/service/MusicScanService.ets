import { common } from '@kit.AbilityKit';
import { fileShare } from '@kit.CoreFileKit';
import { MusicImportService, MusicImportResult } from './MusicImportService';
import { MusicLyricsService } from './MusicLyricsService';
import { MusicSettingsStore } from './MusicSettingsStore';
import { MusicLogger } from '../common/MusicLogger';

export class MusicScanSummary {
  imported: number = 0;
  duplicated: number = 0;
  failed: number = 0;
  lyricsMatched: number = 0;
  folders: number = 0;
}

export class MusicScanService {
  static async getFolders(): Promise<string[]> {
    return await MusicSettingsStore.getScanFolders();
  }

  /** 当前设备是否支持系统文件夹选择（手机需 API 26+） */
  static supportsFolderSelection(): boolean {
    return MusicImportService.supportsFolderSelection();
  }

  /** 不支持文件夹选择时的降级：多选歌曲文件直接导入 */
  static async pickAndImportFiles(context: common.UIAbilityContext): Promise<MusicImportResult> {
    return await MusicImportService.pickAndImportFiles(context);
  }

  static async addFolder(folderUri: string): Promise<void> {
    if (folderUri.length === 0) {
      return;
    }
    const folders = await MusicSettingsStore.getScanFolders();
    if (folders.indexOf(folderUri) < 0) {
      folders.push(folderUri);
      await MusicSettingsStore.setScanFolders(folders);
    }
  }

  static async removeFolder(folderUri: string): Promise<void> {
    const folders = await MusicSettingsStore.getScanFolders();
    const index = folders.indexOf(folderUri);
    if (index >= 0) {
      folders.splice(index, 1);
      await MusicSettingsStore.setScanFolders(folders);
    }
  }

  static async pickAndAddFolder(context: common.UIAbilityContext): Promise<string> {
    const folderUri = await MusicImportService.pickFolderUri(context);
    if (folderUri.length > 0) {
      await MusicScanService.addFolder(folderUri);
    }
    return folderUri;
  }

  static async activateAll(): Promise<void> {
    const folders = await MusicSettingsStore.getScanFolders();
    for (let i = 0; i < folders.length; i++) {
      try {
        const policy: fileShare.PolicyInfo = {
          uri: folders[i],
          operationMode: fileShare.OperationMode.READ_MODE
        };
        await fileShare.activatePermission([policy]);
      } catch (error) {
        MusicLogger.warn('MusicScanService', 'activate folder permission failed');
      }
    }
  }

  static async scanAll(context: common.UIAbilityContext): Promise<MusicScanSummary> {
    const summary = new MusicScanSummary();
    const folders = await MusicSettingsStore.getScanFolders();
    summary.folders = folders.length;
    for (let i = 0; i < folders.length; i++) {
      const audio: MusicImportResult = await MusicImportService.importFolderUri(context, folders[i]);
      summary.imported = summary.imported + audio.imported;
      summary.duplicated = summary.duplicated + audio.duplicated;
      summary.failed = summary.failed + audio.failed;
      const lyrics = await MusicLyricsService.importFolderUri(context, folders[i]);
      summary.lyricsMatched = summary.lyricsMatched + lyrics;
    }
    MusicLogger.info('MusicScanService', 'scan finished, imported=' + summary.imported +
      ', lyrics=' + summary.lyricsMatched);
    return summary;
  }

  static async oneClickScan(context: common.UIAbilityContext): Promise<MusicScanSummary> {
    const folders = await MusicSettingsStore.getScanFolders();
    if (folders.length === 0) {
      const folderUri = await MusicImportService.pickFolderUri(context);
      if (folderUri.length === 0) {
        return new MusicScanSummary();
      }
      await MusicScanService.addFolder(folderUri);
    }
    return await MusicScanService.scanAll(context);
  }

  static async scanFolderOnly(context: common.UIAbilityContext, folderUri: string): Promise<MusicImportResult> {
    return await MusicImportService.importFolderUri(context, folderUri);
  }
}
