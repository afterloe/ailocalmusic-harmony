import { MusicLrcLine } from '../model/MusicLrcLine';

export class MusicLrcParser {
  static parse(text: string): MusicLrcLine[] {
    const result: MusicLrcLine[] = [];
    const rawLines: string[] = text.split('\n');
    for (let i = 0; i < rawLines.length; i++) {
      const line = rawLines[i].trim();
      if (line.length === 0) {
        continue;
      }
      const times: number[] = [];
      const tagRegex = new RegExp('\\[(\\d{1,3}):(\\d{1,2})(?:[.:](\\d{1,3}))?\\]', 'g');
      let match = tagRegex.exec(line);
      while (match !== null) {
        const minutes = parseInt(match[1], 10);
        const seconds = parseInt(match[2], 10);
        let fractionMs = 0;
        if (match[3] !== undefined && match[3].length > 0) {
          fractionMs = Math.round(parseFloat('0.' + match[3]) * 1000);
        }
        times.push(minutes * 60000 + seconds * 1000 + fractionMs);
        match = tagRegex.exec(line);
      }
      if (times.length === 0) {
        continue;
      }
      const content = line.replace(tagRegex, '').trim();
      for (let t = 0; t < times.length; t++) {
        result.push(new MusicLrcLine(times[t], content));
      }
    }
    result.sort((a: MusicLrcLine, b: MusicLrcLine): number => a.timeMs - b.timeMs);
    return result;
  }

  static activeIndex(lines: MusicLrcLine[], timeMs: number): number {
    if (lines.length === 0) {
      return -1;
    }
    let low = 0;
    let high = lines.length - 1;
    let answer = -1;
    while (low <= high) {
      const mid = Math.floor((low + high) / 2);
      if (lines[mid].timeMs <= timeMs) {
        answer = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return answer;
  }
}
