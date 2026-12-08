import { media } from '@kit.MediaKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { MusicLogger } from '../common/MusicLogger';
import { MusicFormatUtil } from './MusicFormatUtil';

export class MusicMetadataData {
  title: string = '';
  artist: string = '';
  album: string = '';
  duration: number = 0;
}

export class MusicMetadataUtil {
  static async extract(uri: string, fileName: string): Promise<MusicMetadataData> {
    const result = new MusicMetadataData();
    let file: fs.File | undefined = undefined;
    let extractor: media.AVMetadataExtractor | undefined = undefined;
    try {
      file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
      extractor = await media.createAVMetadataExtractor();
      extractor.fdSrc = { fd: file.fd };
      const meta: media.AVMetadata = await extractor.fetchMetadata();
      if (meta.title !== undefined && meta.title.length > 0) {
        result.title = meta.title;
      }
      if (meta.artist !== undefined) {
        result.artist = meta.artist;
      }
      if (meta.album !== undefined) {
        result.album = meta.album;
      }
      if (meta.duration !== undefined) {
        const parsedDuration = parseInt(meta.duration, 10);
        if (!isNaN(parsedDuration)) {
          result.duration = parsedDuration;
        }
      }
    } catch (error) {
      MusicLogger.warn('MusicMetadataUtil', 'extract metadata failed: ' + JSON.stringify(error));
    } finally {
      if (extractor !== undefined) {
        try {
          await extractor.release();
        } catch (error) {
          MusicLogger.warn('MusicMetadataUtil', 'release extractor failed');
        }
      }
      if (file !== undefined) {
        try {
          fs.closeSync(file);
        } catch (error) {
          MusicLogger.warn('MusicMetadataUtil', 'close file failed');
        }
      }
    }
    if (result.title.length === 0) {
      result.title = MusicFormatUtil.stem(fileName);
    }
    return result;
  }
}
