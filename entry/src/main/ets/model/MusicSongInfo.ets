export class MusicSongInfo {
  id: number = -1;
  uri: string = '';
  title: string = '';
  artist: string = '';
  album: string = '';
  duration: number = 0;
  fileName: string = '';
  fileSize: number = 0;
  mimeType: string = '';
  addedAt: number = 0;
  playCount: number = 0;
  lastPlayedAt: number = 0;
  favorite: boolean = false;

  clone(): MusicSongInfo {
    const copy = new MusicSongInfo();
    copy.id = this.id;
    copy.uri = this.uri;
    copy.title = this.title;
    copy.artist = this.artist;
    copy.album = this.album;
    copy.duration = this.duration;
    copy.fileName = this.fileName;
    copy.fileSize = this.fileSize;
    copy.mimeType = this.mimeType;
    copy.addedAt = this.addedAt;
    copy.playCount = this.playCount;
    copy.lastPlayedAt = this.lastPlayedAt;
    copy.favorite = this.favorite;
    return copy;
  }
}
