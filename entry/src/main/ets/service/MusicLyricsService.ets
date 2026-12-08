import { picker, fileShare, fileIo as fs } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { MusicLrcLine } from '../model/MusicLrcLine';
import { MusicSongInfo } from '../model/MusicSongInfo';
import { MusicLrcParser } from '../util/MusicLrcParser';
import { MusicFileUtil } from '../util/MusicFileUtil';
import { MusicFormatUtil } from '../util/MusicFormatUtil';
import { MusicLyricsDao } from '../db/MusicLyricsDao';
import { MusicSongDao } from '../db/MusicSongDao';
import { MusicLogger } from '../common/MusicLogger';

export class MusicLyricsService {
  static async loadLines(songId: number): Promise<MusicLrcLine[]> {
    if (songId < 0) {
      return [];
    }
    const content = await MusicLyricsDao.getContent(songId);
    if (content.length === 0) {
      return [];
    }
    const offset = await MusicLyricsDao.getOffset(songId);
    const lines = MusicLrcParser.parse(content);
    if (offset !== 0) {
      for (let i = 0; i < lines.length; i++) {
        lines[i].timeMs = lines[i].timeMs + offset;
      }
    }
    return lines;
  }

  static async importSingle(context: common.UIAbilityContext, songId: number): Promise<boolean> {
    const docPicker = new picker.DocumentViewPicker(context);
    const options = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 1;
    options.fileSuffixFilters = ['.lrc'];
    const uris: string[] = await docPicker.select(options);
    if (uris.length === 0) {
      return false;
    }
    const content = MusicFileUtil.readText(uris[0]);
    await MusicLyricsDao.save(songId, content, 0);
    MusicLogger.info('MusicLyricsService', 'imported lrc for song ' + songId);
    return true;
  }

  static async importBatch(context: common.UIAbilityContext): Promise<number> {
    const docPicker = new picker.DocumentViewPicker(context);
    const options = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 200;
    options.fileSuffixFilters = ['.lrc'];
    const uris: string[] = await docPicker.select(options);
    if (uris.length === 0) {
      return 0;
    }
    const songs: MusicSongInfo[] = await MusicSongDao.queryAll();
    let matched = 0;
    for (let i = 0; i < uris.length; i++) {
      const lrcName = MusicFormatUtil.stem(MusicFormatUtil.fileNameFromUri(uris[i])).toLowerCase();
      let targetId = -1;
      for (let s = 0; s < songs.length; s++) {
        const songStem = MusicFormatUtil.stem(songs[s].fileName).toLowerCase();
        if (songStem === lrcName || songs[s].title.toLowerCase() === lrcName) {
          targetId = songs[s].id;
          break;
        }
      }
      if (targetId >= 0) {
        try {
          const content = MusicFileUtil.readText(uris[i]);
          await MusicLyricsDao.save(targetId, content, 0);
          matched = matched + 1;
        } catch (error) {
          MusicLogger.warn('MusicLyricsService', 'batch import failed: ' + JSON.stringify(error));
        }
      }
    }
    return matched;
  }

  static async importFolder(context: common.UIAbilityContext): Promise<number> {
    const docPicker = new picker.DocumentViewPicker(context);
    const options = new picker.DocumentSelectOptions();
    options.selectMode = picker.DocumentSelectMode.FOLDER;
    options.maxSelectNumber = 1;
    const folderUris: string[] = await docPicker.select(options);
    if (folderUris.length === 0) {
      return 0;
    }
    return await MusicLyricsService.importFolderUri(context, folderUris[0]);
  }

  static async importFolderUri(context: common.UIAbilityContext, folderUri: string): Promise<number> {
    const policy: fileShare.PolicyInfo = {
      uri: folderUri,
      operationMode: fileShare.OperationMode.READ_MODE
    };
    try {
      await fileShare.persistPermission([policy]);
    } catch (error) {
      MusicLogger.warn('MusicLyricsService', 'persist folder permission failed');
    }
    try {
      await fileShare.activatePermission([policy]);
    } catch (error) {
      MusicLogger.warn('MusicLyricsService', 'activate folder permission failed');
    }
    const candidates: string[] = MusicFileUtil.toPathCandidates(folderUri);
    let relativePaths: string[] = [];
    let base = '';
    for (let c = 0; c < candidates.length; c++) {
      try {
        const listed = fs.listFileSync(candidates[c], { recursion: true });
        if (listed.length > 0) {
          relativePaths = listed;
          base = candidates[c];
          break;
        }
        if (base.length === 0) {
          base = candidates[c];
        }
      } catch (error) {
        MusicLogger.warn('MusicLyricsService', 'list candidate=' + c + ' failed: ' + JSON.stringify(error));
      }
    }
    if (base.length === 0) {
      MusicLogger.error('MusicLyricsService', 'all folder candidates failed');
      return 0;
    }
    const songs: MusicSongInfo[] = await MusicSongDao.queryAll();
    let matched = 0;
    for (let i = 0; i < relativePaths.length; i++) {
      const relative = relativePaths[i];
      if (!relative.toLowerCase().endsWith('.lrc')) {
        continue;
      }
      const fullUri = MusicFileUtil.childRef(base, relative);
      const lrcName = MusicFormatUtil.stem(MusicFormatUtil.fileNameFromUri(fullUri)).toLowerCase();
      let targetId = -1;
      for (let s = 0; s < songs.length; s++) {
        const songStem = MusicFormatUtil.stem(songs[s].fileName).toLowerCase();
        if (songStem === lrcName || songs[s].title.toLowerCase() === lrcName) {
          targetId = songs[s].id;
          break;
        }
      }
      if (targetId >= 0) {
        try {
          const content = MusicFileUtil.readText(fullUri);
          await MusicLyricsDao.save(targetId, content, 0);
          matched = matched + 1;
        } catch (error) {
          MusicLogger.warn('MusicLyricsService', 'folder lrc import failed');
        }
      }
    }
    return matched;
  }

  static async saveContent(songId: number, content: string): Promise<void> {
    const offset = await MusicLyricsDao.getOffset(songId);
    await MusicLyricsDao.save(songId, content, offset);
  }

  static async setOffset(songId: number, offsetMs: number): Promise<void> {
    const content = await MusicLyricsDao.getContent(songId);
    await MusicLyricsDao.save(songId, content, offsetMs);
  }

  static async hasLyrics(songId: number): Promise<boolean> {
    const content = await MusicLyricsDao.getContent(songId);
    return content.length > 0;
  }
}
