import { MusicSkin } from '../common/MusicSkin';
import { MusicSongInfo } from '../model/MusicSongInfo';
import { MusicSongDao } from '../db/MusicSongDao';
import { MusicPlaylistDao } from '../db/MusicPlaylistDao';
import { MusicScanService, MusicScanSummary } from '../service/MusicScanService';
import { MusicLyricsService } from '../service/MusicLyricsService';
import { MusicPlayerService } from '../service/MusicPlayerService';
import { MusicSettingsStore } from '../service/MusicSettingsStore';
import { MusicAppContextHolder } from '../common/MusicAppContextHolder';
import { MusicLogger } from '../common/MusicLogger';
import { MusicSongSortUtil } from '../model/MusicSongSort';
import { MusicSongDataSource } from '../viewmodel/MusicSongDataSource';
import { MusicSongListItem } from './components/MusicSongListItem';
import { MusicSongEditDialog } from './components/MusicSongEditDialog';
import { MusicPlaylistPickerDialog } from './components/MusicPlaylistPickerDialog';
import { MusicIcon, MusicIconKind } from './components/MusicIcons';

@Component
export struct SongsPage {
  @StorageProp('app_skin') appSkin: number = 0;
  private dataSource: MusicSongDataSource = new MusicSongDataSource();
  onOpenAi: () => void = () => {};
  @State songCount: number = 0;
  @State keyword: string = '';
  @State loading: boolean = false;
  @State showEdit: boolean = false;
  @State showPlaylistPicker: boolean = false;
  @State scanning: boolean = false;
  /** 当前系统是否支持文件夹选择；不支持时「一键扫描」降级为选择歌曲文件 */
  @State folderSelectable: boolean = true;
  @State refreshing: boolean = false;
  @State sortMode: number = 2;
  @State activeSong: MusicSongInfo = new MusicSongInfo();
  @StorageLink('app_top_inset') topInset: number = 0;
  @StorageLink('app_bottom_inset') bottomInset: number = 0;
  @StorageLink('app_songs_version') @Watch('onVersionChanged') songsVersion: number = 0;
  @Consume('navStack') navStack: NavPathStack;

  aboutToAppear(): void {
    this.folderSelectable = MusicScanService.supportsFolderSelection();
    this.loadSort();
  }

  private async loadSort(): Promise<void> {
    try {
      this.sortMode = await MusicSettingsStore.getSongSort();
    } catch (error) {
      this.sortMode = 2;
    }
    this.reload();
  }

  onVersionChanged(): void {
    this.reload();
  }

  private async reload(): Promise<void> {
    this.loading = true;
    try {
      const raw: MusicSongInfo[] = this.keyword.length > 0
        ? await MusicSongDao.search(this.keyword)
        : await MusicSongDao.queryAll();
      const list = MusicSongSortUtil.sort(raw, this.sortMode);
      this.dataSource.setData(list);
      this.songCount = list.length;
    } catch (error) {
      MusicLogger.error('SongsPage', 'reload failed: ' + JSON.stringify(error));
    } finally {
      this.loading = false;
    }
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message, duration: 2000 });
  }

  private bumpSongs(): void {
    const current = AppStorage.get<number>('app_songs_version');
    AppStorage.setOrCreate('app_songs_version', (current === undefined ? 0 : current) + 1);
  }

  private bumpPlaylists(): void {
    const current = AppStorage.get<number>('app_playlists_version');
    AppStorage.setOrCreate('app_playlists_version', (current === undefined ? 0 : current) + 1);
  }

  /** 多选歌曲文件导入；调用方负责 scanning 状态 */
  private async doFileImport(): Promise<void> {
    const result = await MusicScanService.pickAndImportFiles(MusicAppContextHolder.getContext());
    const picked = result.imported + result.duplicated + result.failed;
    if (picked === 0) {
      this.toast('已取消');
      return;
    }
    this.bumpSongs();
    if (result.imported > 0) {
      this.toast('导入完成：新增 ' + result.imported + ' 首');
    } else if (result.failed > 0) {
      this.toast('导入完成：部分文件读取失败，请检查文件权限');
    } else {
      this.toast('所选歌曲已在曲库中');
    }
  }

  /** 文件夹选择不可用时的独立入口（也可从空态下方的文字入口触发） */
  private async importSongFiles(): Promise<void> {
    if (this.scanning) {
      return;
    }
    this.scanning = true;
    try {
      await this.doFileImport();
    } catch (error) {
      MusicLogger.error('SongsPage', 'import song files failed: ' + JSON.stringify(error));
      this.toast('导入失败，请重试');
    } finally {
      this.scanning = false;
    }
  }

  private async oneClickScan(): Promise<void> {
    if (this.scanning) {
      return;
    }
    this.scanning = true;
    try {
      if (!this.folderSelectable) {
        // 系统不支持文件夹选择（如 API 26 以下的手机）：降级为多选歌曲文件导入
        await this.doFileImport();
        return;
      }
      const hasFolders = (await MusicScanService.getFolders()).length > 0;
      if (!hasFolders) {
        this.toast('请选择存放音乐文件的文件夹');
      }
      const summary: MusicScanSummary = await MusicScanService.oneClickScan(MusicAppContextHolder.getContext());
      if (summary.folders === 0) {
        this.toast('已取消选择文件夹');
        return;
      }
      this.bumpSongs();
      if (summary.imported > 0 || summary.lyricsMatched > 0) {
        this.toast('扫描完成：新增 ' + summary.imported + ' 首，歌词 ' + summary.lyricsMatched + ' 首');
      } else if (summary.failed > 0) {
        this.toast('扫描完成：部分文件读取失败，请确认文件夹权限后重试');
      } else {
        this.toast('扫描完成：所选文件夹中未发现新的音频文件');
      }
    } catch (error) {
      MusicLogger.error('SongsPage', 'one click scan failed: ' + JSON.stringify(error));
      this.toast('扫描失败，请重试');
    } finally {
      this.scanning = false;
    }
  }

  private async pullRefresh(): Promise<void> {
    try {
      const folders = await MusicScanService.getFolders();
      if (folders.length === 0) {
        this.toast(this.folderSelectable
          ? '请先在「我的 → 音乐库」添加扫描文件夹'
          : '当前系统不支持文件夹扫描，请直接导入歌曲文件');
        return;
      }
      const summary: MusicScanSummary = await MusicScanService.scanAll(MusicAppContextHolder.getContext());
      this.bumpSongs();
      this.reload();
      if (summary.imported > 0) {
        this.toast('扫描完成：新增 ' + summary.imported + ' 首，歌词 ' + summary.lyricsMatched + ' 首');
      } else {
        this.toast('扫描完成：没有新增歌曲');
      }
    } catch (error) {
      MusicLogger.error('SongsPage', 'pull refresh scan failed: ' + JSON.stringify(error));
      this.toast('扫描失败，请重试');
    } finally {
      this.refreshing = false;
    }
  }

  private async playSong(song: MusicSongInfo): Promise<void> {
    const list = this.dataSource.getAll();
    MusicPlayerService.getInstance().setQueueSource('本地歌曲');
    // 曲库点歌误触概率高，保留"追加到当前队列"的行为，不替换已有播放列表
    await MusicPlayerService.getInstance().appendToQueue(list, song.id, true);
    this.navStack.pushPath({ name: 'player' });
  }

  private buildSongMenu(song: MusicSongInfo): MenuElement[] {
    const items: MenuElement[] = [];
    const playItem: MenuElement = {
      value: '播放',
      action: () => {
        this.playSong(song);
      }
    };
    items.push(playItem);
    const playlistItem: MenuElement = {
      value: '加入歌单',
      action: () => {
        this.activeSong = song;
        this.showPlaylistPicker = true;
      }
    };
    items.push(playlistItem);
    const editItem: MenuElement = {
      value: '编辑信息',
      action: () => {
        this.activeSong = song;
        this.showEdit = true;
      }
    };
    items.push(editItem);
    const lyricItem: MenuElement = {
      value: '导入歌词',
      action: () => {
        this.activeSong = song;
        this.importLyric();
      }
    };
    items.push(lyricItem);
    const deleteItem: MenuElement = {
      value: '删除',
      action: () => {
        this.activeSong = song;
        this.confirmDelete();
      }
    };
    items.push(deleteItem);
    return items;
  }

  private buildSortMenu(): MenuElement[] {
    const labels = MusicSongSortUtil.labels();
    const items: MenuElement[] = [];
    for (let i = 0; i < labels.length; i++) {
      const mode = i;
      const prefix = mode === this.sortMode ? '✓ ' : '';
      const item: MenuElement = {
        value: prefix + labels[i],
        action: () => {
          this.selectSort(mode);
        }
      };
      items.push(item);
    }
    return items;
  }

  private async importLyric(): Promise<void> {
    try {
      const success = await MusicLyricsService.importSingle(MusicAppContextHolder.getContext(), this.activeSong.id);
      this.toast(success ? '歌词导入成功' : '已取消');
    } catch (error) {
      this.toast('歌词导入失败');
    }
  }

  private confirmDelete(): void {
    const target = this.activeSong;
    AlertDialog.show({
      title: '删除歌曲',
      message: '确定从歌曲库删除《' + target.title + '》吗？',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: $r('app.color.music_danger'),
        action: () => {
          this.deleteSong(target);
        }
      }
    });
  }

  private async deleteSong(song: MusicSongInfo): Promise<void> {
    try {
      await MusicSongDao.deleteById(song.id);
      this.bumpSongs();
      this.toast('已删除');
    } catch (error) {
      this.toast('删除失败');
    }
  }

  private async saveEdit(title: string, artist: string, album: string): Promise<void> {
    this.showEdit = false;
    try {
      await MusicSongDao.updateMeta(this.activeSong.id, title, artist, album);
      this.bumpSongs();
      this.toast('已保存');
    } catch (error) {
      this.toast('保存失败');
    }
  }

  private async addToExistingPlaylist(playlistId: number): Promise<void> {
    this.showPlaylistPicker = false;
    try {
      await MusicPlaylistDao.addSong(playlistId, this.activeSong.id);
      this.bumpPlaylists();
      this.toast('已加入歌单');
    } catch (error) {
      this.toast('加入歌单失败');
    }
  }

  private async createPlaylistAndAdd(name: string): Promise<void> {
    this.showPlaylistPicker = false;
    try {
      const playlistId = await MusicPlaylistDao.create(name);
      await MusicPlaylistDao.addSong(playlistId, this.activeSong.id);
      this.bumpPlaylists();
      this.toast('已新建歌单并加入');
    } catch (error) {
      this.toast('新建歌单失败');
    }
  }

  private async selectSort(mode: number): Promise<void> {
    this.sortMode = mode;
    try {
      await MusicSettingsStore.setSongSort(mode);
    } catch (error) {
      MusicLogger.warn('SongsPage', 'persist sort failed');
    }
    this.reload();
  }

  build() {
    Stack() {
      Column() {
        Column({ space: 14 }) {
          Row({ space: 12 }) {
            Column({ space: 3 }) {
              Text('曲库')
                .fontSize(30)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.music_text_primary'))
              Text(this.scanning ? '正在扫描本地歌曲…' : ('共 ' + this.songCount + ' 首本地歌曲'))
                .fontSize(12)
                .fontColor($r('app.color.music_text_secondary'))
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Column() {
              MusicIcon({ kind: MusicIconKind.AI, iconSize: 30, color: '#FFFFFF' })
            }
            .width(44)
            .height(44)
            .borderRadius(22)
            .clip(true)
            .linearGradient({ angle: 135, colors: [[MusicSkin.palette(this.appSkin).accent, 0.0], [MusicSkin.palette(this.appSkin).bright, 1.0]] })
            .justifyContent(FlexAlign.Center)
            .shadow({ radius: 10, color: MusicSkin.alphaAccent(this.appSkin, '40'), offsetY: 3 })
            .onClick(() => {
              this.onOpenAi();
            })
          }
          .width('100%')

          Row() {
            Search({ value: this.keyword, placeholder: '搜索歌曲 / 艺术家 / 专辑' })
              .layoutWeight(1)
              .height(48)
              .backgroundColor(Color.Transparent)
              .placeholderColor($r('app.color.music_text_tertiary'))
              .placeholderFont({ size: 15 })
              .textFont({ size: 15 })
              .caretStyle({ color: MusicSkin.palette(this.appSkin).accent })
              .searchIcon({ size: 18, color: MusicSkin.palette(this.appSkin).accent })
              .onChange((value: string) => {
                this.keyword = value;
                this.reload();
              })
          }
          .width('100%')
          .height(52)
          .padding({ left: 4 })
          .backgroundColor($r('app.color.music_bg_card'))
          .borderRadius(26)
          .shadow({ radius: 12, color: '#0F000000', offsetY: 2 })
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: this.topInset + 14, bottom: 12 })

        Row({ space: 10 }) {
          Text(this.keyword.length > 0 ? ('搜索结果 ' + this.songCount + ' 首') : '本地歌曲')
            .fontSize(13)
            .fontColor($r('app.color.music_text_secondary'))
          Blank()
          Row({ space: 3 }) {
            MusicIcon({ kind: MusicIconKind.SORT, iconSize: 20, color: MusicSkin.palette(this.appSkin).accent, darkColor: MusicSkin.palette(this.appSkin).bright })
            Text(MusicSongSortUtil.label(this.sortMode))
              .fontSize(11)
              .fontColor($r('app.color.music_text_secondary'))
          }
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor(MusicSkin.palette(this.appSkin).tint)
          .borderRadius(10)
          .bindMenu(this.buildSortMenu())
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 8 })

        if (this.songCount === 0) {
          Column({ space: 12 }) {
            Text('还没有本地歌曲')
              .fontSize(16)
              .fontColor($r('app.color.music_text_primary'))
            Text(this.folderSelectable
              ? '点击「一键扫描」选择音乐文件夹后自动扫描'
              : '当前系统不支持选择文件夹，可直接选择歌曲文件导入')
              .fontSize(13)
              .fontColor($r('app.color.music_text_secondary'))
              .textAlign(TextAlign.Center)
            Button(this.scanning ? '处理中...' : (this.folderSelectable ? '一键扫描' : '导入歌曲文件'))
              .backgroundColor(MusicSkin.palette(this.appSkin).accent)
              .enabled(!this.scanning)
              .onClick(() => {
                this.oneClickScan();
              })
            if (this.folderSelectable) {
              Text('或直接导入歌曲文件')
                .fontSize(12)
                .fontColor(MusicSkin.palette(this.appSkin).accent)
                .onClick(() => {
                  this.importSongFiles();
                })
            }
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          Refresh({ refreshing: $$this.refreshing }) {
            List({ space: 8 }) {
              LazyForEach(this.dataSource, (song: MusicSongInfo) => {
                ListItem() {
                  MusicSongListItem({
                    songData: song,
                    menuItems: this.buildSongMenu(song),
                    onPlay: () => {
                      this.playSong(song);
                    }
                  })
                }
              }, (song: MusicSongInfo): string => '' + song.id)
            }
            .width('100%')
            .height('100%')
            .padding({ left: 12, right: 12 })
            .contentEndOffset(184 + this.bottomInset)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: false })
          }
          .width('100%')
          .layoutWeight(1)
          .onRefreshing(() => {
            this.pullRefresh();
          })
        }
      }
      .width('100%')
      .height('100%')

      if (this.showEdit) {
        MusicSongEditDialog({
          initialTitle: this.activeSong.title,
          initialArtist: this.activeSong.artist,
          initialAlbum: this.activeSong.album,
          onCancel: () => {
            this.showEdit = false;
          },
          onConfirm: (title: string, artist: string, album: string) => {
            this.saveEdit(title, artist, album);
          }
        })
      }

      if (this.showPlaylistPicker) {
        MusicPlaylistPickerDialog({
          onCancel: () => {
            this.showPlaylistPicker = false;
          },
          onSelectExisting: (playlistId: number) => {
            this.addToExistingPlaylist(playlistId);
          },
          onCreateAndSelect: (name: string) => {
            this.createPlaylistAndAdd(name);
          }
        })
      }

    }
    .width('100%')
    .height('100%')
  }
}
