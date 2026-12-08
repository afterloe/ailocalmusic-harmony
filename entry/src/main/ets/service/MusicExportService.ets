import { picker } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { MusicSongInfo } from '../model/MusicSongInfo';
import { MusicFormatUtil } from '../util/MusicFormatUtil';
import { MusicFileUtil } from '../util/MusicFileUtil';

export class MusicExportService {
  private static escapeCsv(value: string): string {
    const escaped = value.split('"').join('""');
    return '"' + escaped + '"';
  }

  private static toCsv(songs: MusicSongInfo[]): string {
    const header = '序号,标题,艺术家,专辑,时长,文件名,大小,URI';
    const rows: string[] = [header];
    for (let i = 0; i < songs.length; i++) {
      const s = songs[i];
      const row = (i + 1) + ',' +
        MusicExportService.escapeCsv(s.title) + ',' +
        MusicExportService.escapeCsv(s.artist) + ',' +
        MusicExportService.escapeCsv(s.album) + ',' +
        MusicExportService.escapeCsv(MusicFormatUtil.formatDuration(s.duration)) + ',' +
        MusicExportService.escapeCsv(s.fileName) + ',' +
        MusicExportService.escapeCsv(MusicFormatUtil.formatFileSize(s.fileSize)) + ',' +
        MusicExportService.escapeCsv(s.uri);
      rows.push(row);
    }
    return rows.join('\n');
  }

  private static toJson(songs: MusicSongInfo[]): string {
    const records: Record<string, string>[] = [];
    for (let i = 0; i < songs.length; i++) {
      const s = songs[i];
      const record: Record<string, string> = {
        'id': '' + s.id,
        'title': s.title,
        'artist': s.artist,
        'album': s.album,
        'durationMs': '' + s.duration,
        'fileName': s.fileName,
        'fileSize': '' + s.fileSize,
        'uri': s.uri
      };
      records.push(record);
    }
    return JSON.stringify(records);
  }

  static async exportSongs(context: common.UIAbilityContext, songs: MusicSongInfo[], format: string): Promise<string> {
    if (songs.length === 0) {
      throw new Error('没有可导出的歌曲');
    }
    const isJson = format === 'json';
    const content = isJson ? MusicExportService.toJson(songs) : MusicExportService.toCsv(songs);
    const suffix = isJson ? '.json' : '.csv';
    const fileName = 'songs_' + MusicFormatUtil.nowText() + suffix;

    const docPicker = new picker.DocumentViewPicker(context);
    const options = new picker.DocumentSaveOptions();
    options.newFileNames = [fileName];
    options.fileSuffixChoices = [suffix];
    const uris: string[] = await docPicker.save(options);
    if (uris.length === 0) {
      return '';
    }
    MusicFileUtil.writeText(uris[0], content);
    return uris[0];
  }
}
