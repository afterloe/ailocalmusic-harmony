import { picker } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { MusicSongInfo } from '../model/MusicSongInfo';
import { MusicSongDao } from '../db/MusicSongDao';
import { MusicPlaylistDao } from '../db/MusicPlaylistDao';
import { MusicFileUtil } from '../util/MusicFileUtil';
import { MusicFormatUtil } from '../util/MusicFormatUtil';
import { MusicLogger } from '../common/MusicLogger';

export class MusicPlaylistTxtResult {
  playlistName: string = '';
  playlistNames: string[] = [];
  matched: number = 0;
  total: number = 0;
  files: number = 0;
  skippedFiles: number = 0;
}

class MusicTxtEntry {
  title: string = '';
  artist: string = '';
}

class MusicTxtLine {
  value: string = '';
  candidates: MusicTxtEntry[] = [];
}

class MusicTxtFileContent {
  headerName: string = '';
  lines: MusicTxtLine[] = [];
}

export class MusicPlaylistTxtService {
  private static sanitizeFileName(name: string): string {
    let result = name;
    const illegal: string[] = ['/', '\\', ':', '*', '?', '"', '<', '>', '|'];
    for (let i = 0; i < illegal.length; i++) {
      result = result.split(illegal[i]).join('_');
    }
    return result.length > 0 ? result : 'playlist';
  }

  static buildContent(playlistName: string, songs: MusicSongInfo[]): string {
    const lines: string[] = [];
    lines.push('# 歌单：' + playlistName);
    lines.push('# 每行格式：歌曲标题<TAB>艺术家');
    for (let i = 0; i < songs.length; i++) {
      lines.push(songs[i].title + '\t' + songs[i].artist);
    }
    return lines.join('\n');
  }

  static async exportTxt(context: common.UIAbilityContext, playlistName: string,
    songs: MusicSongInfo[]): Promise<string> {
    if (songs.length === 0) {
      throw new Error('歌单为空，无法导出');
    }
    const content = MusicPlaylistTxtService.buildContent(playlistName, songs);
    const safeName = MusicPlaylistTxtService.sanitizeFileName(playlistName);
    const fileName = safeName + '_' + MusicFormatUtil.nowText() + '.txt';
    const docPicker = new picker.DocumentViewPicker(context);
    const options = new picker.DocumentSaveOptions();
    options.newFileNames = [fileName];
    options.fileSuffixChoices = ['.txt'];
    const uris: string[] = await docPicker.save(options);
    if (uris.length === 0) {
      return '';
    }
    MusicFileUtil.writeText(uris[0], content);
    return uris[0];
  }

  private static async yieldToUi(): Promise<void> {
    // 大批量匹配/写入时主动让出 UI 线程，保证导入遮罩和进度动画持续刷新
    await new Promise<void>((resolve) => {
      setTimeout(() => {
        resolve();
      }, 0);
    });
  }

  /**
   * 文件导入：一次可选多个 TXT，每个文件生成一个歌单。
   * 行格式兼容：
   *   歌名 - 歌手 / 歌手 - 歌名 / 歌名<tab>歌手 / 歌名 歌手
   *   歌名-歌手 / 歌名–歌手 / 歌名—歌手 / 歌名_歌手 / 歌名|歌手
   *   支持 1. / 01 / 【1】 等序号前缀，以及尾部 04:13 时长。
   */
  static async importFiles(context: common.UIAbilityContext, onPicked?: () => void,
    onProgress?: (message: string, percent: number) => void): Promise<MusicPlaylistTxtResult> {
    const result = new MusicPlaylistTxtResult();
    const docPicker = new picker.DocumentViewPicker(context);
    const options = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 20;
    options.fileSuffixFilters = ['.txt'];
    const uris: string[] = await docPicker.select(options);
    if (uris.length === 0) {
      return result;
    }
    result.files = uris.length;
    // 选择完文件立即通知页面显示遮罩，再进入读取和匹配
    if (onPicked !== undefined) {
      onPicked();
    }
    await MusicPlaylistTxtService.yieldToUi();
    const songs: MusicSongInfo[] = await MusicSongDao.queryAll();
    for (let i = 0; i < uris.length; i++) {
      if (onProgress !== undefined) {
        const base = 4 + Math.round((i / uris.length) * 88);
        onProgress('正在读取文件 ' + (i + 1) + '/' + uris.length + '…', base);
      }
      await MusicPlaylistTxtService.yieldToUi();
      await MusicPlaylistTxtService.importOneFile(uris[i], songs, i, uris.length, result, onProgress);
    }
    if (onProgress !== undefined) {
      onProgress('导入完成', 100);
    }
    MusicLogger.info('MusicPlaylistTxtService', 'imported ' + result.playlistNames.length +
      ' playlists, ' + result.matched + '/' + result.total + ' songs from ' + result.files + ' files');
    return result;
  }

  private static async importOneFile(uri: string, songs: MusicSongInfo[], fileIndex: number,
    fileCount: number, result: MusicPlaylistTxtResult,
    onProgress?: (message: string, percent: number) => void): Promise<void> {
    let content = '';
    try {
      content = MusicFileUtil.readText(uri);
    } catch (error) {
      MusicLogger.warn('MusicPlaylistTxtService', 'read txt failed: ' + JSON.stringify(error));
      result.skippedFiles = result.skippedFiles + 1;
      return;
    }
    const stem = MusicFormatUtil.stem(MusicFormatUtil.fileNameFromUri(uri));
    const parsed: MusicTxtFileContent = MusicPlaylistTxtService.parseContent(content);
    result.total = result.total + parsed.lines.length;
    if (parsed.lines.length === 0) {
      result.skippedFiles = result.skippedFiles + 1;
      return;
    }
    const fileBase = 4 + Math.round((fileIndex / fileCount) * 88);
    const ids: number[] = [];
    const seenIds: Set<number> = new Set<number>();
    for (let i = 0; i < parsed.lines.length; i++) {
      const line = parsed.lines[i];
      let song: MusicSongInfo | undefined = undefined;
      for (let c = 0; c < line.candidates.length; c++) {
        song = MusicPlaylistTxtService.matchSong(songs, line.candidates[c].title, line.candidates[c].artist);
        if (song !== undefined) {
          break;
        }
      }
      if (song === undefined) {
        // 兜底：整行归一化后同时包含歌名和歌手，兼容“陈奕迅《淘汰》”“淘汰 陈奕迅”等
        song = MusicPlaylistTxtService.matchLine(songs, line.value);
      }
      if (song !== undefined && !seenIds.has(song.id)) {
        seenIds.add(song.id);
        ids.push(song.id);
      }
      if ((i + 1) % 8 === 0) {
        if (onProgress !== undefined) {
          const percent = fileBase + Math.round(((i + 1) / parsed.lines.length) * 45);
          onProgress('正在匹配文件 ' + (fileIndex + 1) + '/' + fileCount + '：' +
            (i + 1) + '/' + parsed.lines.length + ' 首…', Math.min(percent, 95));
        }
        await MusicPlaylistTxtService.yieldToUi();
      }
    }
    if (ids.length === 0) {
      result.skippedFiles = result.skippedFiles + 1;
      return;
    }
    const finalName = parsed.headerName.length > 0
      ? parsed.headerName
      : (stem.length > 0 ? stem : '导入歌单');
    if (onProgress !== undefined) {
      onProgress('正在创建歌单《' + finalName + '》…',
        Math.min(4 + Math.round(((fileIndex + 1) / fileCount) * 88), 97));
    }
    await MusicPlaylistTxtService.yieldToUi();
    const playlistId = await MusicPlaylistDao.create(finalName);
    for (let i = 0; i < ids.length; i++) {
      await MusicPlaylistDao.addSong(playlistId, ids[i]);
      if ((i + 1) % 20 === 0 || i === ids.length - 1) {
        if (onProgress !== undefined) {
          const percent = 4 + Math.round(((fileIndex + 1) / fileCount) * 88) +
            Math.round(((i + 1) / ids.length) * 6);
          onProgress('正在写入歌单 ' + (i + 1) + '/' + ids.length + ' 首…', Math.min(percent, 99));
        }
        await MusicPlaylistTxtService.yieldToUi();
      }
    }
    result.matched = result.matched + ids.length;
    result.playlistNames.push(finalName);
    if (result.playlistName.length === 0) {
      result.playlistName = finalName;
    }
  }

  private static parseContent(content: string): MusicTxtFileContent {
    const parsed = new MusicTxtFileContent();
    let text = content;
    if (text.length > 0 && text.charCodeAt(0) === 0xFEFF) {
      text = text.substring(1);
    }
    const rawLines: string[] = text.split('\n');
    for (let i = 0; i < rawLines.length; i++) {
      const raw = rawLines[i].trim();
      if (raw.length === 0) {
        continue;
      }
      if (parsed.headerName.length === 0) {
        const header = MusicPlaylistTxtService.extractHeaderName(raw);
        if (header.length > 0) {
          parsed.headerName = header;
        }
      }
      const line = MusicPlaylistTxtService.parseLine(raw);
      if (line !== undefined) {
        parsed.lines.push(line);
      }
    }
    return parsed;
  }

  private static extractHeaderName(line: string): string {
    const start = line.indexOf('【');
    const end = line.indexOf('】');
    if (start >= 0 && end > start) {
      return line.substring(start + 1, end).trim();
    }
    // 兼容应用自己导出的文件头：# 歌单：夜跑
    let text = line.trim();
    if (text.startsWith('#')) {
      text = text.substring(1).trim();
    }
    if (text.startsWith('歌单')) {
      const rest = text.substring(2).trim();
      if (rest.startsWith('：') || rest.startsWith(':')) {
        return rest.substring(1).trim();
      }
    }
    return '';
  }

  private static isAllDigits(value: string): boolean {
    if (value.length === 0) {
      return false;
    }
    for (let i = 0; i < value.length; i++) {
      const ch = value.charAt(i);
      if (ch < '0' || ch > '9') {
        return false;
      }
    }
    return true;
  }

  private static stripIndexPrefix(value: string): string {
    let text = value.trim();
    // [1] / 【1】 / (1) / （1） 形式的序号
    const openers: string[] = ['[', '【', '(', '（'];
    const closers: string[] = [']', '】', ')', '）'];
    for (let i = 0; i < openers.length; i++) {
      if (text.startsWith(openers[i])) {
        const end = text.indexOf(closers[i], 1);
        if (end > 1 && MusicPlaylistTxtService.isAllDigits(text.substring(1, end).trim())) {
          text = text.substring(end + 1).trim();
          if (text.length > 0) {
            const mark = text.charAt(0);
            if (mark === '.' || mark === '、' || mark === '．' || mark === ')' || mark === '）' ||
              mark === ':' || mark === '：') {
              text = text.substring(1).trim();
            }
          }
          break;
        }
      }
    }
    let index = 0;
    while (index < text.length) {
      const ch = text.charAt(index);
      if (ch < '0' || ch > '9') {
        break;
      }
      index = index + 1;
    }
    if (index === 0) {
      return text;
    }
    while (index < text.length && text.charAt(index) === ' ') {
      index = index + 1;
    }
    if (index >= text.length) {
      return text;
    }
    const mark = text.charAt(index);
    if (mark === '.' || mark === '、' || mark === '．' || mark === ')' || mark === '）' ||
      mark === ':' || mark === '：') {
      let rest = text.substring(index + 1);
      while (rest.length > 0 && rest.charAt(0) === ' ') {
        rest = rest.substring(1);
      }
      return rest;
    }
    return text;
  }

  private static isDurationToken(token: string): boolean {
    let text = token.trim();
    if (text.length < 4) {
      return false;
    }
    if (text.startsWith('(') || text.startsWith('（') || text.startsWith('[') || text.startsWith('【')) {
      text = text.substring(1);
    }
    if (text.endsWith(')') || text.endsWith('）') || text.endsWith(']') || text.endsWith('】')) {
      text = text.substring(0, text.length - 1);
    }
    const parts: string[] = text.split(':');
    if (parts.length !== 2 || parts[0].length < 1 || parts[0].length > 3 || parts[1].length !== 2) {
      return false;
    }
    if (!MusicPlaylistTxtService.isAllDigits(parts[0]) || !MusicPlaylistTxtService.isAllDigits(parts[1])) {
      return false;
    }
    const seconds = (parts[1].charCodeAt(0) - 48) * 10 + (parts[1].charCodeAt(1) - 48);
    return seconds < 60;
  }

  private static stripTrailingDuration(value: string): string {
    const text = value.trim();
    const lastSpace = text.lastIndexOf(' ');
    if (lastSpace > 0) {
      const tail = text.substring(lastSpace + 1);
      if (MusicPlaylistTxtService.isDurationToken(tail)) {
        return text.substring(0, lastSpace).trim();
      }
    }
    const lastOpen = Math.max(text.lastIndexOf('('), text.lastIndexOf('（'),
      text.lastIndexOf('['), text.lastIndexOf('【'));
    if (lastOpen > 0) {
      const tail = text.substring(lastOpen);
      if (MusicPlaylistTxtService.isDurationToken(tail)) {
        return text.substring(0, lastOpen).trim();
      }
    }
    return text;
  }

  private static stripDecorations(value: string): string {
    let text = value.trim();
    const bullets: string[] = ['- ', '– ', '— ', '• ', '· ', '* '];
    for (let i = 0; i < bullets.length; i++) {
      if (text.startsWith(bullets[i])) {
        text = text.substring(bullets[i].length).trim();
        break;
      }
    }
    if (text.length >= 2) {
      const first = text.charAt(0);
      const last = text.charAt(text.length - 1);
      if ((first === '"' && last === '"') || (first === '\'' && last === '\'') ||
        (first === '“' && last === '”') || (first === '‘' && last === '’') ||
        (first === '「' && last === '」') || (first === '『' && last === '』')) {
        text = text.substring(1, text.length - 1).trim();
      }
    }
    return text;
  }

  private static parseLine(line: string): MusicTxtLine | undefined {
    let value = line.trim();
    if (value.length === 0 || value.startsWith('#')) {
      return undefined;
    }
    if (MusicPlaylistTxtService.extractHeaderName(value).length > 0) {
      return undefined;
    }
    if (value.indexOf('\t') < 0 && value.indexOf(' - ') < 0 && value.length <= 16 &&
      value.charAt(value.length - 1) === '首') {
      return undefined;
    }
    value = MusicPlaylistTxtService.stripIndexPrefix(value);
    value = MusicPlaylistTxtService.stripTrailingDuration(value);
    value = MusicPlaylistTxtService.stripDecorations(value);
    if (value.length === 0) {
      return undefined;
    }
    const candidates = MusicPlaylistTxtService.buildCandidates(value);
    if (candidates.length === 0) {
      return undefined;
    }
    const entry = new MusicTxtLine();
    entry.value = value;
    entry.candidates = candidates;
    return entry;
  }

  private static buildCandidates(value: string): MusicTxtEntry[] {
    const entries: MusicTxtEntry[] = [];
    const seen: Set<string> = new Set<string>();
    const add = (title: string, artist: string): void => {
      const t = title.trim();
      const a = artist.trim();
      if (t.length === 0) {
        return;
      }
      const key = t.toLowerCase() + '\u0001' + a.toLowerCase();
      if (seen.has(key)) {
        return;
      }
      seen.add(key);
      const entry = new MusicTxtEntry();
      entry.title = t;
      entry.artist = a;
      entries.push(entry);
    };
    add(value, '');
    if (value.indexOf('\t') >= 0) {
      const parts: string[] = value.split('\t');
      if (parts.length >= 2) {
        add(parts[0], parts[1]);
        add(parts[1], parts[0]);
      }
    }
    const separators: string[] = [
      ' - ', ' – ', ' — ', ' | ', ' / ', ' ~ ',
      '－', '—', '–', '-', '|', '｜', '_', '/', '\\', ',', '，', '、', ':', '：'
    ];
    for (let i = 0; i < separators.length; i++) {
      const sep = separators[i];
      const positions: number[] = [];
      const last = value.lastIndexOf(sep);
      if (last > 0) {
        positions.push(last);
      }
      const first = value.indexOf(sep);
      if (first > 0 && first !== last) {
        positions.push(first);
      }
      for (let p = 0; p < positions.length; p++) {
        const pos = positions[p];
        const left = value.substring(0, pos);
        const right = value.substring(pos + sep.length);
        add(left, right);
        add(right, left);
      }
    }
    const lastSpace = value.lastIndexOf(' ');
    if (lastSpace > 0) {
      add(value.substring(0, lastSpace), value.substring(lastSpace + 1));
      add(value.substring(lastSpace + 1), value.substring(0, lastSpace));
    }
    return entries;
  }

  private static normalize(value: string): string {
    const lower = value.toLowerCase();
    const dropped = " ()（）[]【】「」『』<>《》\"'“”‘’,，、。.·•!！?？:：;；-—_－–=&+=~～|/\\\t";
    let out = '';
    for (let i = 0; i < lower.length; i++) {
      const ch = lower.charAt(i);
      if (dropped.indexOf(ch) >= 0) {
        continue;
      }
      out = out + ch;
    }
    return out;
  }

  private static matchSong(songs: MusicSongInfo[], title: string, artist: string): MusicSongInfo | undefined {
    const lowerTitle = title.trim().toLowerCase();
    const lowerArtist = artist.trim().toLowerCase();
    if (lowerTitle.length === 0) {
      return undefined;
    }
    if (lowerArtist.length > 0) {
      for (let i = 0; i < songs.length; i++) {
        if (songs[i].title.trim().toLowerCase() === lowerTitle &&
          songs[i].artist.trim().toLowerCase() === lowerArtist) {
          return songs[i];
        }
      }
    }
    for (let i = 0; i < songs.length; i++) {
      if (songs[i].title.trim().toLowerCase() === lowerTitle) {
        return songs[i];
      }
    }
    const normTitle = MusicPlaylistTxtService.normalize(title);
    const normArtist = MusicPlaylistTxtService.normalize(artist);
    if (normTitle.length === 0) {
      return undefined;
    }
    if (normArtist.length > 0) {
      for (let i = 0; i < songs.length; i++) {
        if (MusicPlaylistTxtService.normalize(songs[i].title) === normTitle &&
          MusicPlaylistTxtService.normalize(songs[i].artist) === normArtist) {
          return songs[i];
        }
      }
    }
    for (let i = 0; i < songs.length; i++) {
      if (MusicPlaylistTxtService.normalize(songs[i].title) === normTitle) {
        return songs[i];
      }
    }
    // 组合包含匹配：本地歌名多为文件名（可能形如“017-歌手 - 歌名”），
    // 要求歌名与歌手同时出现在本地标题/艺术家字段中，取标题最短的候选。
    if (normTitle.length >= 2) {
      let best: MusicSongInfo | undefined = undefined;
      let bestLength = 0;
      for (let i = 0; i < songs.length; i++) {
        const songTitleNorm = MusicPlaylistTxtService.normalize(songs[i].title);
        if (songTitleNorm.length === 0) {
          continue;
        }
        const titleHit = songTitleNorm.indexOf(normTitle) >= 0 || normTitle.indexOf(songTitleNorm) >= 0;
        if (!titleHit) {
          continue;
        }
        if (normArtist.length > 0) {
          const artistInTitle = songTitleNorm.indexOf(normArtist) >= 0;
          const artistInField = MusicPlaylistTxtService.normalize(songs[i].artist).indexOf(normArtist) >= 0;
          if (!artistInTitle && !artistInField) {
            continue;
          }
        }
        if (best === undefined || songTitleNorm.length < bestLength) {
          best = songs[i];
          bestLength = songTitleNorm.length;
        }
      }
      if (best !== undefined) {
        return best;
      }
    }
    return undefined;
  }

  /**
   * 整行兜底匹配：歌名或歌手谁在前都能认出来，如“淘汰 - 陈奕迅”“陈奕迅《淘汰》”“淘汰 陈奕迅”。
   */
  private static matchLine(songs: MusicSongInfo[], value: string): MusicSongInfo | undefined {
    const normLine = MusicPlaylistTxtService.normalize(value);
    if (normLine.length < 2) {
      return undefined;
    }
    let best: MusicSongInfo | undefined = undefined;
    let bestLength = 0;
    for (let i = 0; i < songs.length; i++) {
      const titleNorm = MusicPlaylistTxtService.normalize(songs[i].title);
      if (titleNorm.length === 0) {
        continue;
      }
      const artistNorm = MusicPlaylistTxtService.normalize(songs[i].artist);
      if (artistNorm.length > 0) {
        if (normLine === titleNorm + artistNorm || normLine === artistNorm + titleNorm) {
          return songs[i];
        }
        if (normLine.indexOf(titleNorm) >= 0 && normLine.indexOf(artistNorm) >= 0) {
          if (best === undefined || titleNorm.length < bestLength) {
            best = songs[i];
            bestLength = titleNorm.length;
          }
        }
      } else if (normLine === titleNorm) {
        return songs[i];
      }
    }
    return best;
  }
}
