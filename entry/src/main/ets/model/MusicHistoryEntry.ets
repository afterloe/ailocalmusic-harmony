export class MusicHistoryEntry {
  songId: number = -1;
  title: string = '';
  artist: string = '';
  album: string = '';
  playedAt: number = 0;
  count: number = 1;
}

export class MusicHistoryDayGroup {
  label: string = '';
  entries: MusicHistoryEntry[] = [];
}
