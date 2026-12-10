import { picker, fileIo as fs, fileShare } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { MusicSongInfo } from '../model/MusicSongInfo';
import { MusicSongDao } from '../db/MusicSongDao';
import { MusicMetadataUtil, MusicMetadataData } from '../util/MusicMetadataUtil';
import { MusicFormatUtil } from '../util/MusicFormatUtil';
import { MusicFileUtil } from '../util/MusicFileUtil';
import { MusicLogger } from '../common/MusicLogger';

export class MusicImportResult {
  imported: number = 0;
  duplicated: number = 0;
  failed: number = 0;
}

export class MusicImportService {
  static async pickAndImport(context: common.UIAbilityContext): Promise<MusicImportResult> {
    const result = new MusicImportResult();
    const audioPicker = new picker.AudioViewPicker(context);
    const options = new picker.AudioSelectOptions();
    options.maxSelectNumber = 500;
    const uris: string[] = await audioPicker.select(options);
    for (let i = 0; i < uris.length; i++) {
      const outcome = await MusicImportService.importUri(context, uris[i], false);
      if (outcome === 'imported') {
        result.imported = result.imported + 1;
      } else if (outcome === 'duplicated') {
        result.duplicated = result.duplicated + 1;
      } else {
        result.failed = result.failed + 1;
      }
    }
    return result;
  }

  static async pickFolderAndImport(context: common.UIAbilityContext): Promise<MusicImportResult> {
    const folderUri = await MusicImportService.pickFolderUri(context);
    if (folderUri.length === 0) {
      return new MusicImportResult();
    }
    return await MusicImportService.importFolderUri(context, folderUri);
  }

  /**
   * 手机上的文件夹选择依赖 FolderSelection 系统能力，API 26 以下及部分模拟器不支持，
   * 直接调用 FOLDER 模式会提示「功能暂不支持」。这里先做能力判断，不支持时降级为选择歌曲文件。
   */
  static supportsFolderSelection(): boolean {
    try {
      return canIUse('SystemCapability.FileManagement.UserFileService.FolderSelection');
    } catch (error) {
      return false;
    }
  }

  /** 不支持文件夹选择的设备：改用文件选择器多选音频文件导入 */
  static async pickAndImportFiles(context: common.UIAbilityContext): Promise<MusicImportResult> {
    const docPicker = new picker.DocumentViewPicker(context);
    const options = new picker.DocumentSelectOptions();
    options.selectMode = picker.DocumentSelectMode.FILE;
    options.maxSelectNumber = 500;
    options.fileSuffixFilters = ['.mp3', '.flac', '.wav', '.m4a', '.aac', '.ogg', '.opus', '.wma'];
    const uris: string[] = await docPicker.select(options);
    const result = new MusicImportResult();
    for (let i = 0; i < uris.length; i++) {
      const outcome = await MusicImportService.importUri(context, uris[i], false);
      if (outcome === 'imported') {
        result.imported = result.imported + 1;
      } else if (outcome === 'duplicated') {
        result.duplicated = result.duplicated + 1;
      } else {
        result.failed = result.failed + 1;
      }
    }
    return result;
  }

  static async pickFolderUri(context: common.UIAbilityContext): Promise<string> {
    if (!MusicImportService.supportsFolderSelection()) {
      return '';
    }
    const docPicker = new picker.DocumentViewPicker(context);
    const options = new picker.DocumentSelectOptions();
    options.selectMode = picker.DocumentSelectMode.FOLDER;
    options.maxSelectNumber = 1;
    const folderUris: string[] = await docPicker.select(options);
    if (folderUris.length === 0) {
      return '';
    }
    const folderUri = folderUris[0];
    try {
      const policy: fileShare.PolicyInfo = {
        uri: folderUri,
        operationMode: fileShare.OperationMode.READ_MODE
      };
      await fileShare.persistPermission([policy]);
    } catch (error) {
      MusicLogger.warn('MusicImportService', 'persist folder permission failed: ' + JSON.stringify(error));
    }
    return folderUri;
  }

  static async importFolderUri(context: common.UIAbilityContext, folderUri: string): Promise<MusicImportResult> {
    const result = new MusicImportResult();
    const policy: fileShare.PolicyInfo = {
      uri: folderUri,
      operationMode: fileShare.OperationMode.READ_MODE
    };
    try {
      await fileShare.persistPermission([policy]);
    } catch (error) {
      MusicLogger.warn('MusicImportService', 'persist folder permission failed: ' + JSON.stringify(error));
    }
    try {
      await fileShare.activatePermission([policy]);
    } catch (error) {
      MusicLogger.warn('MusicImportService', 'activate folder permission failed');
    }

    const candidates: string[] = MusicFileUtil.toPathCandidates(folderUri);
    MusicLogger.info('MusicImportService', 'scan folder uri=' + folderUri + ' candidates=' + candidates.length);

    const allSongs: MusicSongInfo[] = await MusicSongDao.queryAll();
    const existingUris: Set<string> = new Set<string>();
    for (let s = 0; s < allSongs.length; s++) {
      existingUris.add(allSongs[s].uri);
    }

    let relativePaths: string[] = [];
    let base = '';
    for (let c = 0; c < candidates.length; c++) {
      try {
        const listed = fs.listFileSync(candidates[c], { recursion: true });
        if (listed.length > 0) {
          relativePaths = listed;
          base = candidates[c];
          MusicLogger.info('MusicImportService', 'list ok candidate=' + c + ' count=' + listed.length);
          break;
        }
        if (base.length === 0) {
          base = candidates[c];
        }
        MusicLogger.info('MusicImportService', 'list empty candidate=' + c);
      } catch (error) {
        MusicLogger.warn('MusicImportService', 'list candidate=' + c + ' failed: ' + JSON.stringify(error));
      }
    }

    if (base.length === 0) {
      MusicLogger.error('MusicImportService', 'all folder candidates failed');
      return result;
    }

    for (let i = 0; i < relativePaths.length; i++) {
      const relative = relativePaths[i];
      if (!MusicImportService.isAudioFile(relative)) {
        continue;
      }
      const fullRef = MusicFileUtil.childRef(base, relative);
      if (existingUris.has(fullRef)) {
        result.duplicated = result.duplicated + 1;
        try {
          const stat = fs.statSync(fullRef);
          if (stat.mtime !== undefined && stat.mtime > 0) {
            await MusicSongDao.updateAddedAt(fullRef, stat.mtime * 1000);
          }
        } catch (error) {
          MusicLogger.warn('MusicImportService', 'backfill addedAt failed for ' + relative);
        }
        continue;
      }
      const outcome = await MusicImportService.importUri(context, fullRef, true);
      if (outcome === 'imported') {
        existingUris.add(fullRef);
        result.imported = result.imported + 1;
      } else if (outcome === 'duplicated') {
        result.duplicated = result.duplicated + 1;
      } else {
        result.failed = result.failed + 1;
      }
    }
    return result;
  }

  private static isAudioFile(name: string): boolean {
    const lower = name.toLowerCase();
    return lower.endsWith('.mp3') || lower.endsWith('.flac') || lower.endsWith('.wav') ||
      lower.endsWith('.m4a') || lower.endsWith('.aac') || lower.endsWith('.ogg') ||
      lower.endsWith('.opus') || lower.endsWith('.wma');
  }

  private static async importUri(context: common.UIAbilityContext, uri: string,
    skipExistCheck: boolean): Promise<string> {
    if (!skipExistCheck) {
      const existed = await MusicSongDao.findByUri(uri);
      if (existed !== undefined) {
        return 'duplicated';
      }
    }
    try {
      const policy: fileShare.PolicyInfo = {
        uri: uri,
        operationMode: fileShare.OperationMode.READ_MODE
      };
      try {
        await fileShare.persistPermission([policy]);
      } catch (error) {
        MusicLogger.warn('MusicImportService', 'persist permission failed: ' + JSON.stringify(error));
      }

      const fileName = MusicFormatUtil.fileNameFromUri(uri);
      let fileSize = 0;
      let modifiedAt = 0;
      try {
        const stat = fs.statSync(uri);
        fileSize = stat.size;
        if (stat.mtime !== undefined && stat.mtime > 0) {
          modifiedAt = stat.mtime;
        }
      } catch (error) {
        MusicLogger.warn('MusicImportService', 'stat failed for ' + fileName);
      }

      const meta: MusicMetadataData = await MusicMetadataUtil.extract(uri, fileName);

      const song = new MusicSongInfo();
      song.uri = uri;
      song.title = meta.title;
      song.artist = meta.artist;
      song.album = meta.album;
      song.duration = meta.duration;
      song.fileName = fileName;
      song.fileSize = fileSize;
      song.mimeType = MusicImportService.mimeFromName(fileName);
      // 用文件修改时间作为"添加时间"，排序结果与文件管理器一致
      song.addedAt = modifiedAt > 0 ? modifiedAt * 1000 : Date.now();
      await MusicSongDao.upsert(song);
      return 'imported';
    } catch (error) {
      MusicLogger.error('MusicImportService', 'import failed: ' + JSON.stringify(error));
      return 'failed';
    }
  }

  private static mimeFromName(fileName: string): string {
    const lower = fileName.toLowerCase();
    if (lower.endsWith('.mp3')) {
      return 'audio/mpeg';
    }
    if (lower.endsWith('.flac')) {
      return 'audio/flac';
    }
    if (lower.endsWith('.wav')) {
      return 'audio/wav';
    }
    if (lower.endsWith('.m4a')) {
      return 'audio/mp4';
    }
    if (lower.endsWith('.aac')) {
      return 'audio/aac';
    }
    if (lower.endsWith('.ogg')) {
      return 'audio/ogg';
    }
    return 'audio/*';
  }
}
