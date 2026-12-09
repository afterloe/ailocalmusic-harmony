import { MusicSkin } from '../common/MusicSkin';
import { MusicSongInfo } from '../model/MusicSongInfo';
import { MusicPlaylist } from '../model/MusicPlaylist';
import { MusicPlaylistDao } from '../db/MusicPlaylistDao';
import { MusicSongDao } from '../db/MusicSongDao';
import { MusicRecommendationService } from '../service/MusicRecommendationService';
import { MusicAiPlaylistService } from '../service/MusicAiPlaylistService';
import { MusicPlayerService } from '../service/MusicPlayerService';
import { MusicPlayMode } from '../model/MusicPlayMode';
import { MusicExportService } from '../service/MusicExportService';
import { MusicPlaylistTxtService } from '../service/MusicPlaylistTxtService';
import { MusicAppContextHolder } from '../common/MusicAppContextHolder';
import { MusicLogger } from '../common/MusicLogger';
import { MusicWindowUtil } from '../common/MusicWindowUtil';
import { MusicTextInputDialog } from './components/MusicTextInputDialog';
import { MusicSongListItem } from './components/MusicSongListItem';
import { MusicMiniPlayer } from './components/MusicMiniPlayer';
import { MusicIcon, MusicIconKind } from './components/MusicIcons';
import { MusicSongDataSource } from '../viewmodel/MusicSongDataSource';
import { MusicSongPickerDialog } from './components/MusicSongPickerDialog';

@Component
export struct PlaylistDetailPage {
  @StorageProp('app_skin') appSkin: number = 0;
  @State playlistId: number = -1;
  @State playlistName: string = '';
  @State songs: MusicSongInfo[] = [];
  @State loading: boolean = true;
  @State showRename: boolean = false;
  @State aiGenerating: boolean = false;
  @State showSongPicker: boolean = false;
  @State selectMode: boolean = false;
  @State selectedIds: number[] = [];
  private dataSource: MusicSongDataSource = new MusicSongDataSource();
  @Consume('navStack') navStack: NavPathStack;
  onOpenAi: () => void = () => {};
  @StorageLink('app_player_songId') currentId: number = -1;
  @StorageLink('app_top_inset') topInset: number = 0;
  @StorageLink('app_bottom_inset') bottomInset: number = 0;
  @StorageLink('app_playlists_version') @Watch('onVersionChanged') playlistsVersion: number = 0;
  @StorageLink('app_songs_version') @Watch('onVersionChanged') songsVersion: number = 0;

  aboutToAppear(): void {
    MusicWindowUtil.setStatusBarContent('#FFFFFF');
  }

  aboutToDisappear(): void {
    MusicWindowUtil.applyThemeBar();
  }

  onVersionChanged(): void {
    if (this.playlistId >= 0) {
      this.reload();
    }
  }

  private async reload(): Promise<void> {
    // 首次进入才显示整页 loading，后续增删/排序不闪屏
    this.loading = this.songs.length === 0;
    try {
      const playlist: MusicPlaylist | undefined = await MusicPlaylistDao.getById(this.playlistId);
      if (playlist !== undefined) {
        this.playlistName = playlist.name;
      }
      const list = await MusicPlaylistDao.getSongs(this.playlistId);
      this.songs = list;
      this.dataSource.setData(list);
    } catch (error) {
      MusicLogger.error('PlaylistDetailPage', 'reload failed: ' + JSON.stringify(error));
    } finally {
      this.loading = false;
    }
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message, duration: 2000 });
  }

  private bumpPlaylists(): void {
    const current = AppStorage.get<number>('app_playlists_version');
    AppStorage.setOrCreate('app_playlists_version', (current === undefined ? 0 : current) + 1);
  }

  private async playAll(): Promise<void> {
    if (this.songs.length === 0) {
      return;
    }
    MusicPlayerService.getInstance().setQueueSource('歌单：' + (this.playlistName.length > 0 ? this.playlistName : '歌单'));
    MusicPlayerService.getInstance().setMode(MusicPlayMode.SHUFFLE);
    // 只有曲库点歌是追加队列；歌单播放一律替换队列
    await MusicPlayerService.getInstance().loadQueue(this.songs, 0, true);
  }

  private async playAt(index: number): Promise<void> {
    if (index < 0 || index >= this.songs.length) {
      return;
    }
    MusicPlayerService.getInstance().setQueueSource('歌单：' + (this.playlistName.length > 0 ? this.playlistName : '歌单'));
    MusicPlayerService.getInstance().setMode(MusicPlayMode.SHUFFLE);
    // 只有曲库点歌是追加队列；歌单播放一律替换队列
    await MusicPlayerService.getInstance().loadQueue(this.songs, index, true);
    this.navStack.pushPath({ name: 'player' });
  }

  private async generateAiPlaylist(): Promise<void> {
    if (this.aiGenerating) {
      return;
    }
    if (this.songs.length === 0) {
      this.toast('歌单为空，无法生成 AI 歌单');
      return;
    }
    this.aiGenerating = true;
    this.toast('正在根据歌单风格生成 AI 歌单，请稍候…');
    try {
      const result = await MusicRecommendationService.recommendByPlaylist(this.songs);
      if (result.items.length === 0) {
        this.toast('AI 未能生成歌单，请稍后再试');
        return;
      }
      const ids: number[] = result.items.map((item): number => item.songId);
      const songs = await MusicSongDao.getByIds(ids);
      if (songs.length === 0) {
        this.toast('生成结果为空');
        return;
      }
      await MusicAiPlaylistService.saveAiPlaylist(songs);
      this.bumpPlaylists();
      MusicPlayerService.getInstance().setQueueSource('AI 歌单');
      MusicPlayerService.getInstance().setMode(MusicPlayMode.SHUFFLE);
      MusicPlayerService.getInstance().loadQueue(songs, 0, true);
      this.toast('AI 歌单已生成并开始播放（共 ' + songs.length + ' 首）');
    } catch (error) {
      const message = error instanceof Error ? error.message : '生成失败';
      this.toast('生成失败：' + message);
    } finally {
      this.aiGenerating = false;
    }
  }

  private async move(song: MusicSongInfo, up: boolean): Promise<void> {
    try {
      await MusicPlaylistDao.moveSong(this.playlistId, song.id, up);
      this.reload();
    } catch (error) {
      this.toast('移动失败');
    }
  }

  private async removeSong(song: MusicSongInfo): Promise<void> {
    try {
      await MusicPlaylistDao.removeSong(this.playlistId, song.id);
      this.bumpPlaylists();
      this.reload();
      this.toast('已从歌单移除');
    } catch (error) {
      this.toast('移除失败');
    }
  }

  private toggleSelect(songId: number): void {
    const next = this.selectedIds.slice();
    const index = next.indexOf(songId);
    if (index >= 0) {
      next.splice(index, 1);
    } else {
      next.push(songId);
    }
    this.selectedIds = next;
  }

  private toggleSelectAll(): void {
    if (this.selectedIds.length === this.songs.length) {
      this.selectedIds = [];
      return;
    }
    const ids: number[] = [];
    for (let i = 0; i < this.songs.length; i++) {
      ids.push(this.songs[i].id);
    }
    this.selectedIds = ids;
  }

  private exitSelectMode(): void {
    this.selectMode = false;
    this.selectedIds = [];
  }

  private confirmRemoveSelected(): void {
    const count = this.selectedIds.length;
    if (count === 0) {
      this.toast('请先选择歌曲');
      return;
    }
    AlertDialog.show({
      title: '批量移除',
      message: '确定从歌单移除选中的 ' + count + ' 首歌曲吗？曲库里的歌曲不会被删除。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '移除',
        fontColor: $r('app.color.music_danger'),
        action: () => {
          this.removeSelected();
        }
      }
    });
  }

  private async removeSelected(): Promise<void> {
    const ids = this.selectedIds.slice();
    try {
      await MusicPlaylistDao.removeSongs(this.playlistId, ids);
      this.exitSelectMode();
      await this.reload();
      this.bumpPlaylists();
      this.toast('已移除 ' + ids.length + ' 首');
    } catch (error) {
      this.toast('移除失败');
    }
  }

  private async addSongsToCurrent(songIds: number[]): Promise<void> {
    this.showSongPicker = false;
    if (songIds.length === 0) {
      return;
    }
    try {
      const added = await MusicPlaylistDao.addSongs(this.playlistId, songIds);
      await this.reload();
      this.bumpPlaylists();
      this.toast(added > 0 ? ('已添加 ' + added + ' 首' + (added < songIds.length ? '，' + (songIds.length - added) + ' 首已在歌单中' : '')) : '所选歌曲都已在歌单中');
    } catch (error) {
      MusicLogger.error('PlaylistDetailPage', 'add songs failed: ' + JSON.stringify(error));
      this.toast('添加失败');
    }
  }

  private async rename(name: string): Promise<void> {
    this.showRename = false;
    try {
      await MusicPlaylistDao.rename(this.playlistId, name);
      this.bumpPlaylists();
      this.reload();
      this.toast('已重命名');
    } catch (error) {
      this.toast('重命名失败');
    }
  }

  private async exportTxt(): Promise<void> {
    try {
      const name = this.playlistName.length > 0 ? this.playlistName : '歌单';
      const uri = await MusicPlaylistTxtService.exportTxt(MusicAppContextHolder.getContext(), name, this.songs);
      if (uri.length > 0) {
        this.toast('歌单 TXT 已导出');
      }
    } catch (error) {
      const message = error instanceof Error ? error.message : '导出失败';
      this.toast(message);
    }
  }

  private async exportList(): Promise<void> {
    try {
      const uri = await MusicExportService.exportSongs(MusicAppContextHolder.getContext(), this.songs, 'csv');
      if (uri.length > 0) {
        this.toast('歌单清单已导出');
      }
    } catch (error) {
      this.toast('导出失败');
    }
  }

  private buildMenu(): MenuElement[] {
    const items: MenuElement[] = [];
    const exportTxtItem: MenuElement = {
      value: '导出 TXT',
      action: () => {
        this.exportTxt();
      }
    };
    const exportCsvItem: MenuElement = {
      value: '导出清单 CSV',
      action: () => {
        this.exportList();
      }
    };
    const manageItem: MenuElement = {
      value: '批量管理歌曲',
      action: () => {
        this.selectMode = true;
        this.selectedIds = [];
      }
    };
    const renameItem: MenuElement = {
      value: '重命名歌单',
      action: () => {
        this.showRename = true;
      }
    };
    const deleteItem: MenuElement = {
      value: '删除歌单',
      action: () => {
        this.confirmDelete();
      }
    };
    items.push(manageItem);
    items.push(renameItem);
    items.push(exportTxtItem);
    items.push(exportCsvItem);
    items.push(deleteItem);
    return items;
  }

  private confirmDelete(): void {
    const targetName = this.playlistName.length > 0 ? this.playlistName : '歌单';
    AlertDialog.show({
      title: '删除歌单',
      message: '确定删除歌单《' + targetName + '》吗？歌单内歌曲不会被删除。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: $r('app.color.music_danger'),
        action: () => {
          this.deletePlaylist();
        }
      }
    });
  }

  private async deletePlaylist(): Promise<void> {
    try {
      await MusicPlaylistDao.deleteById(this.playlistId);
      this.bumpPlaylists();
      this.navStack.pop();
      this.toast('歌单已删除');
    } catch (error) {
      this.toast('删除失败');
    }
  }

  private songMenu(song: MusicSongInfo): MenuElement[] {
    const items: MenuElement[] = [];
    const upItem: MenuElement = {
      value: '上移',
      action: () => {
        this.move(song, true);
      }
    };
    const downItem: MenuElement = {
      value: '下移',
      action: () => {
        this.move(song, false);
      }
    };
    const removeItem: MenuElement = {
      value: '从歌单移除',
      action: () => {
        this.removeSong(song);
      }
    };
    items.push(upItem);
    items.push(downItem);
    items.push(removeItem);
    return items;
  }

  @Builder
  Hero() {
    Column() {
      Row() {
        Column() {
          MusicIcon({ kind: MusicIconKind.CHEVRON_RIGHT, iconSize: 22, color: '#FFFFFF' })
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .backgroundColor('#26FFFFFF')
        .justifyContent(FlexAlign.Center)
        .rotate({ angle: 180 })
        .onClick(() => {
          this.navStack.pop();
        })
        Blank()
      }
      .width('100%')
      .padding({ top: 6 })

      Row({ space: 16 }) {
        Stack() {
          Column()
            .width(82)
            .height(82)
            .borderRadius(41)
            .border({ width: 1, color: '#33FFFFFF' })
          Column()
            .width(68)
            .height(68)
            .borderRadius(34)
            .border({ width: 1, color: '#26FFFFFF' })
          Column() {
            MusicIcon({ kind: MusicIconKind.NOTE, iconSize: 28, color: MusicSkin.palette(this.appSkin).onDeep })
          }
          .width(44)
          .height(44)
          .borderRadius(22)
          .backgroundColor(MusicSkin.palette(this.appSkin).accent)
          .justifyContent(FlexAlign.Center)
        }
        .width(96)
        .height(96)
        .borderRadius(24)
        .linearGradient({ angle: 145, colors: [[MusicSkin.palette(this.appSkin).vinyl1, 0.0], [MusicSkin.palette(this.appSkin).vinyl2, 0.6], [MusicSkin.palette(this.appSkin).vinyl3, 1.0]] })
        .clip(true)
        .shadow({ radius: 18, color: '#4D0A2A66', offsetY: 8 })

        Column({ space: 6 }) {
          Text(this.playlistName.length > 0 ? this.playlistName : '歌单')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor(Color.White)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text('共 ' + this.songs.length + ' 首')
            .fontSize(12)
            .fontColor('#CFE0FF')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding({ top: 18 })

      Row({ space: 10 }) {
        Button('播放全部')
          .height(38)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .backgroundColor(Color.White)
          .fontColor(MusicSkin.palette(this.appSkin).heroMid)
          .borderRadius(19)
          .padding({ left: 20, right: 20 })
          .onClick(() => {
            this.playAll();
          })
        Button(this.aiGenerating ? '生成中…' : 'AI 推荐')
          .height(38)
          .fontSize(13)
          .backgroundColor('#26FFFFFF')
          .fontColor(Color.White)
          .borderRadius(19)
          .enabled(!this.aiGenerating)
          .onClick(() => {
            this.generateAiPlaylist();
          })
        Blank()
      }
      .width('100%')
      .padding({ top: 18 })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: this.topInset + 8, bottom: 24 })
    .linearGradient({ angle: 180, colors: [[MusicSkin.palette(this.appSkin).heroTop, 0.0], [MusicSkin.palette(this.appSkin).heroMid, 0.55], [MusicSkin.palette(this.appSkin).accent, 1.0]] })
    .borderRadius({ bottomLeft: 28, bottomRight: 28 })
  }

  @Builder
  ListHeader() {
    Row({ space: 10 }) {
      Column() {
        MusicIcon({ kind: MusicIconKind.PLAY, iconSize: 22, color: '#FFFFFF' })
      }
      .width(40)
      .height(40)
      .borderRadius(20)
      .backgroundColor(MusicSkin.palette(this.appSkin).accent)
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        this.playAll();
      })

      Text('播放全部')
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.music_text_primary'))
      Text('' + this.songs.length)
        .fontSize(13)
        .fontColor($r('app.color.music_text_secondary'))
      Blank()
      if (this.selectMode) {
        Text('已选 ' + this.selectedIds.length)
          .fontSize(13)
          .fontColor(MusicSkin.palette(this.appSkin).accent)
        Column() {
          MusicIcon({ kind: MusicIconKind.CLOSE, iconSize: 18, color: '#5A6475', darkColor: '#C6CDDC' })
        }
        .width(36)
        .height(36)
        .justifyContent(FlexAlign.Center)
        .onClick(() => {
          this.exitSelectMode();
        })
      } else {
        Column() {
          MusicIcon({ kind: MusicIconKind.PLUS, iconSize: 22, color: '#5A6475', darkColor: '#C6CDDC' })
        }
        .width(36)
        .height(36)
        .justifyContent(FlexAlign.Center)
        .onClick(() => {
          this.showSongPicker = true;
        })
        Column() {
          MusicIcon({ kind: MusicIconKind.MORE, iconSize: 22, color: '#5A6475', darkColor: '#C6CDDC' })
        }
        .width(36)
        .height(36)
        .justifyContent(FlexAlign.Center)
        .bindMenu(this.buildMenu())
      }
    }
    .width('100%')
    .padding({ left: 20, right: 14, top: 14, bottom: 6 })
  }

  build() {
    NavDestination() {
      Stack() {
        Column() {
          this.Hero()
          this.ListHeader()

          if (this.loading) {
            Column({ space: 10 }) {
              LoadingProgress()
                .width(36)
                .height(36)
              Text('正在加载歌单…')
                .fontSize(13)
                .fontColor($r('app.color.music_text_secondary'))
            }
            .width('100%')
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else if (this.songs.length === 0) {
            Column({ space: 8 }) {
              Text('歌单还是空的')
                .fontSize(15)
                .fontColor($r('app.color.music_text_primary'))
              Text('点击列表上方的「＋」从曲库添加歌曲')
                .fontSize(12)
                .fontColor($r('app.color.music_text_secondary'))
                .textAlign(TextAlign.Center)
            }
            .width('100%')
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else {
            List({ space: 8 }) {
              LazyForEach(this.dataSource, (song: MusicSongInfo, index: number) => {
                ListItem() {
                  MusicSongListItem({
                    songData: song,
                    highlight: song.id === this.currentId,
                    menuItems: this.songMenu(song),
                    selectMode: this.selectMode,
                    selected: this.selectedIds.indexOf(song.id) >= 0,
                    onPlay: () => {
                      this.playAt(index);
                    },
                    onToggleSelect: () => {
                      this.toggleSelect(song.id);
                    }
                  })
                }
              }, (song: MusicSongInfo, index: number): string => index + '_' + song.id)
            }
            .width('100%')
            .layoutWeight(1)
            .padding({ left: 12, right: 12 })
            .scrollBar(BarState.Off)
            .cachedCount(8)
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: false })
          }

          if (this.selectMode) {
            Row({ space: 10 }) {
              Button(this.selectedIds.length === this.songs.length ? '取消全选' : '全选')
                .fontSize(13)
                .height(38)
                .layoutWeight(1)
                .backgroundColor($r('app.color.music_bg_subtle'))
                .fontColor($r('app.color.music_text_primary'))
                .onClick(() => {
                  this.toggleSelectAll();
                })
              Button('移除选中（' + this.selectedIds.length + '）')
                .fontSize(13)
                .height(38)
                .layoutWeight(1)
                .backgroundColor(MusicSkin.palette(this.appSkin).accent)
                .fontColor(Color.White)
                .enabled(this.selectedIds.length > 0)
                .onClick(() => {
                  this.confirmRemoveSelected();
                })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 10, bottom: 10 })
            .backgroundColor($r('app.color.music_bg_card'))
          } else {
            MusicMiniPlayer()
          }
          // 与首页底栏一致，至少留出 34vp，避免迷你播放器被系统手势条/三键导航遮住
          Column()
            .width('100%')
            .height(this.bottomInset + 34)
        }
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.music_bg_page'))

        if (this.showRename) {
          MusicTextInputDialog({
            dialogTitle: '重命名歌单',
            placeholder: '请输入新的歌单名称',
            initialValue: this.playlistName,
            onCancel: () => {
              this.showRename = false;
            },
            onConfirm: (value: string) => {
              this.rename(value);
            }
          })
        }

        if (this.showSongPicker) {
          MusicSongPickerDialog({
            playlistTitle: this.playlistName.length > 0 ? this.playlistName : '歌单',
            onCancel: () => {
              this.showSongPicker = false;
            },
            onConfirm: (songIds: number[]) => {
              this.addSongsToCurrent(songIds);
            }
          })
        }
      }
      .width('100%')
      .height('100%')
    }
    .hideTitleBar(true)
    .onReady(() => {
      const stored = AppStorage.get<number>('app_active_playlist_id');
      if (stored !== undefined) {
        this.playlistId = stored;
        this.reload();
      }
    })
  }
}
