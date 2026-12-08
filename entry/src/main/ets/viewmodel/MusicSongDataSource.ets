import { MusicSongInfo } from '../model/MusicSongInfo';

export class MusicSongDataSource implements IDataSource {
  private listeners: DataChangeListener[] = [];
  private data: MusicSongInfo[] = [];

  totalCount(): number {
    return this.data.length;
  }

  getData(index: number): MusicSongInfo {
    return this.data[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const index = this.listeners.indexOf(listener);
    if (index >= 0) {
      this.listeners.splice(index, 1);
    }
  }

  setData(list: MusicSongInfo[]): void {
    this.data = list;
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded();
    }
  }

  getAll(): MusicSongInfo[] {
    return this.data;
  }
}
