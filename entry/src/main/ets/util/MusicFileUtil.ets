import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';

export class MusicFileUtil {
  static readText(uri: string): string {
    const stat = fs.statSync(uri);
    const size = stat.size;
    if (size <= 0) {
      return '';
    }
    const buffer = new ArrayBuffer(size);
    const file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
    try {
      fs.readSync(file.fd, buffer);
    } finally {
      fs.closeSync(file);
    }
    return MusicFileUtil.decodeBytes(new Uint8Array(buffer));
  }

  /**
   * 智能解码：兼容 UTF-8 / UTF-8 BOM / UTF-16 / GB18030（GBK）。
   * 大量中文歌词与歌单 TXT 来自旧客户端，用 GBK 编码保存，直接按 UTF-8 读会乱码。
   */
  private static decodeBytes(bytes: Uint8Array): string {
    if (bytes.length >= 3 && bytes[0] === 0xEF && bytes[1] === 0xBB && bytes[2] === 0xBF) {
      return MusicFileUtil.decodeWith('utf-8', bytes.subarray(3));
    }
    if (bytes.length >= 2 && bytes[0] === 0xFF && bytes[1] === 0xFE) {
      return MusicFileUtil.decodeWith('utf-16le', bytes.subarray(2));
    }
    if (bytes.length >= 2 && bytes[0] === 0xFE && bytes[1] === 0xFF) {
      return MusicFileUtil.decodeWith('utf-16be', bytes.subarray(2));
    }
    const utf8 = MusicFileUtil.tryDecodeStrict('utf-8', bytes);
    if (utf8 !== undefined) {
      return utf8;
    }
    const gb18030 = MusicFileUtil.tryDecodeStrict('gb18030', bytes);
    if (gb18030 !== undefined) {
      return gb18030;
    }
    const gbk = MusicFileUtil.tryDecodeStrict('gbk', bytes);
    if (gbk !== undefined) {
      return gbk;
    }
    return MusicFileUtil.decodeWith('utf-8', bytes);
  }

  private static tryDecodeStrict(encoding: string, bytes: Uint8Array): string | undefined {
    try {
      const decoder = util.TextDecoder.create(encoding, { fatal: true, ignoreBOM: true });
      return decoder.decodeToString(bytes);
    } catch (error) {
      return undefined;
    }
  }

  private static decodeWith(encoding: string, bytes: Uint8Array): string {
    try {
      const decoder = util.TextDecoder.create(encoding, { ignoreBOM: true });
      return decoder.decodeToString(bytes);
    } catch (error) {
      const decoder = util.TextDecoder.create('utf-8');
      return decoder.decodeToString(bytes);
    }
  }

  static writeText(uri: string, content: string): void {
    const file = fs.openSync(uri, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
    try {
      fs.writeSync(file.fd, content);
    } finally {
      fs.closeSync(file);
    }
  }

  // Picker folder URIs (file://docs/...) cannot be passed to fs.listFile directly,
  // because listFile requires a filesystem path. Build possible path forms to try.
  static toPathCandidates(uri: string): string[] {
    const candidates: string[] = [];
    MusicFileUtil.addCandidate(candidates, uri);
    try {
      const parsed = new fileUri.FileUri(uri);
      const path = parsed.path;
      MusicFileUtil.addCandidate(candidates, path);
      try {
        MusicFileUtil.addCandidate(candidates, decodeURIComponent(path));
      } catch (error) {
        // ignore
      }
    } catch (error) {
      // ignore
    }
    const storageIndex = uri.indexOf('/storage/');
    if (storageIndex >= 0) {
      MusicFileUtil.addCandidate(candidates, uri.substring(storageIndex));
    }
    return candidates;
  }

  private static addCandidate(list: string[], value: string): void {
    if (value.length > 0 && list.indexOf(value) < 0) {
      list.push(value);
    }
  }

  static childRef(base: string, relative: string): string {
    const cleanRelative = relative.startsWith('/') ? relative.substring(1) : relative;
    return base.endsWith('/') ? base + cleanRelative : base + '/' + cleanRelative;
  }
}
