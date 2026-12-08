export class MusicFormatUtil {
  static fileNameFromUri(uri: string): string {
    let name = uri;
    const slashIndex = name.lastIndexOf('/');
    if (slashIndex >= 0) {
      name = name.substring(slashIndex + 1);
    }
    try {
      name = decodeURIComponent(name);
    } catch (error) {
      // keep raw name
    }
    return name;
  }

  static stem(fileName: string): string {
    const dotIndex = fileName.lastIndexOf('.');
    if (dotIndex > 0) {
      return fileName.substring(0, dotIndex);
    }
    return fileName;
  }

  static formatDuration(ms: number): string {
    if (ms <= 0) {
      return '--:--';
    }
    const totalSeconds = Math.floor(ms / 1000);
    const minutes = Math.floor(totalSeconds / 60);
    const seconds = totalSeconds % 60;
    const minuteText = minutes < 10 ? '0' + minutes : '' + minutes;
    const secondText = seconds < 10 ? '0' + seconds : '' + seconds;
    return minuteText + ':' + secondText;
  }

  static formatFileSize(bytes: number): string {
    if (bytes <= 0) {
      return '0 B';
    }
    if (bytes < 1024) {
      return bytes + ' B';
    }
    if (bytes < 1024 * 1024) {
      return (bytes / 1024).toFixed(1) + ' KB';
    }
    return (bytes / (1024 * 1024)).toFixed(1) + ' MB';
  }

  static nowText(): string {
    const date = new Date();
    return date.getFullYear() + '-' + MusicFormatUtil.pad2(date.getMonth() + 1) + '-' + MusicFormatUtil.pad2(date.getDate());
  }

  private static pad2(value: number): string {
    return value < 10 ? '0' + value : '' + value;
  }
}
