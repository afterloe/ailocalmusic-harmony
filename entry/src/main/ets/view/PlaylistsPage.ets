import { MusicSkin } from '../common/MusicSkin';
import { MusicPlaylist } from '../model/MusicPlaylist';
import { MusicPlaylistDao } from '../db/MusicPlaylistDao';
import { MusicPlaylistTxtService, MusicPlaylistTxtResult } from '../service/MusicPlaylistTxtService';
import { MusicAppContextHolder } from '../common/MusicAppContextHolder';
import { MusicLogger } from '../common/MusicLogger';
import { MusicTextInputDialog } from './components/MusicTextInputDialog';
import { MusicIcon, MusicIconKind } from './components/MusicIcons';
import { MusicAiPlaylistService } from '../service/MusicAiPlaylistService';
import { vibrator } from '@kit.SensorServiceKit';

@Component
export struct PlaylistsPage {
  onOpenAi: () => void = () => {};
  @StorageProp('app_skin') appSkin: number = 0;
  @Consume('navStack') navStack: NavPathStack;
  @State playlists: MusicPlaylist[] = [];
  @State showCreate: boolean = false;
  @State showRename: boolean = false;
  @State sortMode: boolean = false;
  /** 排序模式下正在被长按/拖拽的歌单 id，用于放大与描边反馈 */
  @State draggingId: number = -1;
  @State importing: boolean = false;
  @State importProgress: string = '';
  @State importPercent: number = 0;
  @State activePlaylist: MusicPlaylist = new MusicPlaylist();
  @StorageLink('app_top_inset') topInset: number = 0;
  @StorageLink('app_bottom_inset') bottomInset: number = 0;
  @StorageLink('app_playlists_version') @Watch('onVersionChanged') playlistsVersion: number = 0;
  /** 当前 Tab 下标（由首页透传）：切回歌单页时强制刷新，覆盖在其他页面创建/修改歌单的场景 */
  @Prop @Watch('onTabVisibleChanged') visibleTab: number = 0;
  private reloadSeq: number = 0;

  aboutToAppear(): void {
    this.reload();
  }

  onVersionChanged(): void {
    this.reload();
  }

  onTabVisibleChanged(): void {
    if (this.visibleTab === 1) {
      this.reload();
    }
  }

  private async reload(): Promise<void> {
    const seq = this.reloadSeq + 1;
    this.reloadSeq = seq;
    try {
      const list = await MusicPlaylistDao.queryAll();
      // 并发刷新时只让最后一次结果落地，避免旧查询覆盖新列表
      if (seq !== this.reloadSeq) {
        return;
      }
      this.playlists = list;
      MusicLogger.info('PlaylistsPage', 'reload ok, count=' + list.length);
    } catch (error) {
      MusicLogger.error('PlaylistsPage', 'reload failed: ' + JSON.stringify(error));
    }
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message, duration: 2000 });
  }

  private bumpPlaylists(): void {
    const current = AppStorage.get<number>('app_playlists_version');
    AppStorage.setOrCreate('app_playlists_version', (current === undefined ? 0 : current) + 1);
  }

  private async createPlaylist(name: string): Promise<void> {
    this.showCreate = false;
    try {
      await MusicPlaylistDao.create(name);
      // 本页直接刷新，不依赖 @Watch 的间接刷新
      await this.reload();
      this.bumpPlaylists();
      this.toast('歌单已创建');
    } catch (error) {
      MusicLogger.error('PlaylistsPage', 'create failed: ' + JSON.stringify(error));
      this.toast('创建失败');
    }
  }

  private async renamePlaylist(name: string): Promise<void> {
    this.showRename = false;
    // 目标 id 在菜单点击时同步写入 AppStorage，避免 @State activePlaylist 的更新时序导致取到 -1
    const storedId = AppStorage.get<number>('app_rename_target_id');
    const id: number = storedId !== undefined && storedId >= 0 ? storedId : this.activePlaylist.id;
    if (id < 0) {
      this.toast('重命名失败');
      return;
    }
    try {
      await MusicPlaylistDao.rename(id, name);
      // 显式刷新列表，不依赖 @Watch 的间接刷新
      await this.reload();
      this.bumpPlaylists();
      this.toast('已重命名');
    } catch (error) {
      MusicLogger.error('PlaylistsPage', 'rename failed: ' + JSON.stringify(error));
      this.toast('重命名失败');
    }
  }

  private confirmDelete(): void {
    const target = this.activePlaylist;
    AlertDialog.show({
      title: '删除歌单',
      message: '确定删除歌单《' + target.name + '》吗？歌单内歌曲不会被删除。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: $r('app.color.music_danger'),
        action: () => {
          this.deletePlaylist(target);
        }
      }
    });
  }

  private async deletePlaylist(playlist: MusicPlaylist): Promise<void> {
    try {
      await MusicPlaylistDao.deleteById(playlist.id);
      await this.reload();
      this.bumpPlaylists();
      this.toast('歌单已删除');
    } catch (error) {
      this.toast('删除失败');
    }
  }

  private async importFiles(): Promise<void> {
    if (this.importing) {
      return;
    }
    let startedAt = 0;
    let toastMessage = '';
    try {
      const result: MusicPlaylistTxtResult = await MusicPlaylistTxtService.importFiles(
        MusicAppContextHolder.getContext(),
        () => {
          startedAt = Date.now();
          this.importProgress = '正在读取文件…';
          this.importPercent = 4;
          this.importing = true;
        },
        (message: string, percent: number) => {
          this.importProgress = message;
          this.importPercent = percent;
        }
      );
      if (result.files === 0) {
        return;
      }
      await this.reload();
      this.bumpPlaylists();
      if (result.playlistNames.length === 0) {
        toastMessage = result.total > 0
          ? '没有匹配到本地歌曲（共 ' + result.total + ' 首）'
          : '所选文件没有可导入的歌曲';
      } else if (result.playlistNames.length === 1) {
        toastMessage = '已导入《' + result.playlistNames[0] + '》：匹配 ' + result.matched + '/' + result.total + ' 首';
      } else {
        toastMessage = '已导入 ' + result.playlistNames.length + ' 个歌单：匹配 ' +
          result.matched + '/' + result.total + ' 首';
      }
      if (result.skippedFiles > 0) {
        toastMessage += '，' + result.skippedFiles + ' 个文件无匹配';
      }
    } catch (error) {
      MusicLogger.error('PlaylistsPage', 'import files failed: ' + JSON.stringify(error));
      toastMessage = '导入文件失败';
    } finally {
      // 太快的导入也至少让遮罩停留一小段时间，避免一闪而过
      if (startedAt > 0) {
        const elapsed = Date.now() - startedAt;
        if (elapsed < 320) {
          await new Promise<void>((resolve) => {
            setTimeout(() => {
              resolve();
            }, 320 - elapsed);
          });
        }
      }
      this.importing = false;
      this.importProgress = '';
      this.importPercent = 0;
    }
    if (toastMessage.length > 0) {
      this.toast(toastMessage);
    }
  }

  private openDetail(playlist: MusicPlaylist): void {
    AppStorage.setOrCreate('app_active_playlist_id', playlist.id);
    // 从详情页返回时强制刷新，覆盖详情页内改名/增删歌曲的场景
    this.navStack.pushPathByName('playlistDetail', new Object(), (popInfo: PopInfo) => {
      this.reload();
    });
  }

  private async saveRecommendationAs(): Promise<void> {
    const d = new Date();
    const name = 'AI推荐 ' + (d.getMonth() + 1) + '-' + d.getDate() + ' ' + d.getHours() + ':' + d.getMinutes();
    const ok = await MusicAiPlaylistService.saveLastRecommendationAs(name);
    if (ok) {
      await this.reload();
      this.bumpPlaylists();
      this.toast('已保存为歌单：' + name);
    } else {
      this.toast('暂无 AI 推荐结果，请先到 AI 推荐生成');
    }
  }

  private movePlaylist(from: number, to: number): void {
    this.endDragFeedback();
    if (from === to || from < 0 || to < 0 ||
      from >= this.playlists.length || to >= this.playlists.length) {
      return;
    }
    const list = this.playlists.slice();
    const moved = list.splice(from, 1)[0];
    list.splice(to, 0, moved);
    this.playlists = list;
    this.savePlaylistOrder(list);
  }

  /** 长按/拖拽开始：放大选中行并轻震一下，让用户知道已经“拿起来”了 */
  private beginDragFeedback(index: number): void {
    if (index < 0 || index >= this.playlists.length) {
      return;
    }
    const target = this.playlists[index];
    if (this.draggingId === target.id) {
      return;
    }
    this.draggingId = target.id;
    this.haptic();
  }

  private endDragFeedback(): void {
    this.draggingId = -1;
  }

  private async haptic(): Promise<void> {
    try {
      await vibrator.startVibration({ type: 'time', duration: 30 }, { id: 0, usage: 'unknown' });
    } catch (error) {
      // 设备不支持震动或未授权时忽略
    }
  }

  private async savePlaylistOrder(list: MusicPlaylist[]): Promise<void> {
    try {
      await MusicPlaylistDao.saveOrder(list);
    } catch (error) {
      MusicLogger.error('PlaylistsPage', 'save order failed: ' + JSON.stringify(error));
      this.toast('排序保存失败');
    }
  }

  private playlistMenu(playlist: MusicPlaylist): MenuElement[] {
    const items: MenuElement[] = [];
    const renameItem: MenuElement = {
      value: '重命名歌单',
      action: () => {
        this.activePlaylist = playlist;
        // 同步写入目标 id，避免 @State 对象更新时序导致重命名时取到旧值
        AppStorage.setOrCreate('app_rename_target_id', playlist.id);
        this.showRename = true;
      }
    };
    const deleteItem: MenuElement = {
      value: '删除歌单',
      action: () => {
        this.activePlaylist = playlist;
        this.confirmDelete();
      }
    };
    items.push(renameItem);
    items.push(deleteItem);
    return items;
  }

  @Builder
  PlaylistRow(playlist: MusicPlaylist, sortable: boolean) {
    Row({ space: 10 }) {
      Column() {
        MusicIcon({ kind: MusicIconKind.LIST, iconSize: 26, color: MusicSkin.palette(this.appSkin).accent, darkColor: MusicSkin.palette(this.appSkin).bright })
      }
      .width(44)
      .height(44)
      .borderRadius(10)
      .backgroundColor(MusicSkin.palette(this.appSkin).tint)
      .justifyContent(FlexAlign.Center)

      Column({ space: 4 }) {
        Text(playlist.name)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.music_text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text('共 ' + playlist.songCount + ' 首')
          .fontSize(12)
          .fontColor($r('app.color.music_text_secondary'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .onClick(() => {
        // 排序模式下点击不进入详情，避免与长按拖拽手势冲突
        if (!sortable) {
          this.openDetail(playlist);
        }
      })

      if (sortable) {
        Column({ space: 3 }) {
          Row().width(16).height(2).borderRadius(1).backgroundColor('#9AA3B5')
          Row().width(16).height(2).borderRadius(1).backgroundColor('#9AA3B5')
          Row().width(16).height(2).borderRadius(1).backgroundColor('#9AA3B5')
        }
        .padding({ left: 10, right: 6 })
        .height(32)
        .justifyContent(FlexAlign.Center)
      } else {
        Column() {
          MusicIcon({ kind: MusicIconKind.MORE, iconSize: 22, color: '#8A8A8E', darkColor: '#9AA3B5' })
        }
        .padding({ left: 10, right: 6 })
        .height(32)
        .justifyContent(FlexAlign.Center)
        .bindMenu(this.playlistMenu(playlist))
      }
    }
    .width('100%')
    .padding(12)
    // 拖拽选中反馈：不改变尺寸，用主题色浅底 + 投影表示“已拿起”，避免放大后盖住相邻行
    .backgroundColor(playlist.id === this.draggingId ? MusicSkin.palette(this.appSkin).tint : $r('app.color.music_bg_card'))
    .borderRadius(12)
    .shadow({
      radius: playlist.id === this.draggingId ? 14 : 0,
      color: MusicSkin.alphaAccent(this.appSkin, '33'),
      offsetY: playlist.id === this.draggingId ? 4 : 0
    })
    .animation({ duration: 160, curve: Curve.EaseOut })
  }

  build() {
    Stack() {
      Column() {
        Column({ space: 12 }) {
          Row({ space: 10 }) {
            Column({ space: 3 }) {
              Text('歌单')
                .fontSize(30)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.music_text_primary'))
              Text(this.sortMode ? '长按拖动排序' : '共 ' + this.playlists.length + ' 个歌单')
                .fontSize(12)
                .fontColor($r('app.color.music_text_secondary'))
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Button(this.importing ? '导入中…' : '文件导入')
              .height(34)
              .fontSize(12)
              .backgroundColor($r('app.color.music_bg_card'))
              .fontColor($r('app.color.music_text_body'))
              .borderRadius(17)
              .enabled(!this.importing)
              .onClick(() => {
                this.importFiles();
              })
            Button('新建歌单')
              .height(34)
              .fontSize(12)
              .backgroundColor(MusicSkin.palette(this.appSkin).accent)
              .fontColor(Color.White)
              .borderRadius(17)
              .onClick(() => {
                this.showCreate = true;
              })
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: this.topInset + 14, bottom: 12 })

        Column() {
          Row({ space: 12 }) {
            Column() {
              MusicIcon({ kind: MusicIconKind.AI, iconSize: 22, color: '#FFFFFF' })
            }
            .width(44)
            .height(44)
            .borderRadius(12)
            .linearGradient({ angle: 135, colors: [[MusicSkin.palette(this.appSkin).accent, 0.0], [MusicSkin.palette(this.appSkin).bright, 1.0]] })
            .justifyContent(FlexAlign.Center)

            Column({ space: 3 }) {
              Text('AI 歌单')
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.music_text_primary'))
              Text('智能推荐 · 点击进入 AI 推荐')
                .fontSize(11)
                .fontColor($r('app.color.music_text_secondary'))
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            .onClick(() => {
              this.onOpenAi();
            })

            Text('另存为')
              .fontSize(11)
              .fontColor(MusicSkin.palette(this.appSkin).accent)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .backgroundColor(MusicSkin.palette(this.appSkin).tint)
              .borderRadius(10)
              .onClick(() => {
                this.saveRecommendationAs();
              })
          }
          .width('100%')
          .padding(12)
          .backgroundColor($r('app.color.music_bg_card'))
          .borderRadius(12)
        }
        .width('100%')
        .padding({ left: 12, right: 12 })

        // AI 歌单与我的歌单之间的分隔区：右侧排序入口，同时隔开上下两段
        Row() {
          Blank()
          if (this.playlists.length > 0) {
            Row({ space: 4 }) {
              MusicIcon({
                kind: MusicIconKind.SORT,
                iconSize: 14,
                color: this.sortMode ? '#FFFFFF' : MusicSkin.palette(this.appSkin).accent,
                darkColor: this.sortMode ? '#FFFFFF' : MusicSkin.palette(this.appSkin).bright
              })
              Text(this.sortMode ? '完成' : '排序')
                .fontSize(11)
                .fontColor(this.sortMode ? Color.White : MusicSkin.palette(this.appSkin).accent)
            }
            .padding({ left: 10, right: 12, top: 5, bottom: 5 })
            .backgroundColor(this.sortMode ? MusicSkin.palette(this.appSkin).accent : MusicSkin.palette(this.appSkin).tint)
            .borderRadius(11)
            .onClick(() => {
              this.sortMode = !this.sortMode;
              this.endDragFeedback();
            })
          }
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 14 })

        if (this.playlists.length === 0) {
          Column({ space: 12 }) {
            Text('还没有歌单')
              .fontSize(16)
              .fontColor($r('app.color.music_text_primary'))
            Text('点击「新建歌单」创建你的第一个歌单')
              .fontSize(13)
              .fontColor($r('app.color.music_text_secondary'))
            Button('新建歌单')
              .backgroundColor(MusicSkin.palette(this.appSkin).accent)
              .onClick(() => {
                this.showCreate = true;
              })
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 10 }) {
            if (this.sortMode) {
              // 排序模式：长按行拖动，ForEach.onMove 提供拖拽交互，落位后写回顺序
              ForEach(this.playlists, (playlist: MusicPlaylist) => {
                ListItem() {
                  this.PlaylistRow(playlist, true)
                }
                // 键里必须包含行上会变化的字段（名称、歌曲数）：只用 id 时改名/增删后 ForEach 会复用旧组件不更新
              }, (playlist: MusicPlaylist): string =>
                playlist.id + '|' + playlist.name + '|' + playlist.songCount)
              .onMove((from: number, to: number) => {
                this.movePlaylist(from, to);
              }, {
                // API 20+：长按/拖拽开始时给选中行放大与震动反馈
                onLongPress: (index: number) => {
                  this.beginDragFeedback(index);
                },
                onDragStart: (index: number) => {
                  this.beginDragFeedback(index);
                },
                onDrop: () => {
                  this.endDragFeedback();
                }
              })
            } else {
              ForEach(this.playlists, (playlist: MusicPlaylist) => {
                ListItem() {
                  this.PlaylistRow(playlist, false)
                }
              }, (playlist: MusicPlaylist): string =>
                playlist.id + '|' + playlist.name + '|' + playlist.songCount)
            }
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 12, right: 12, top: 10 })
          .contentEndOffset(184 + this.bottomInset)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: false })
        }
      }
      .width('100%')
      .height('100%')

      if (this.showCreate) {
        MusicTextInputDialog({
          dialogTitle: '新建歌单',
          placeholder: '请输入歌单名称',
          initialValue: '',
          onCancel: () => {
            this.showCreate = false;
          },
          onConfirm: (value: string) => {
            this.createPlaylist(value);
          }
        })
      }

      if (this.showRename) {
        MusicTextInputDialog({
          dialogTitle: '重命名歌单',
          placeholder: '请输入新的歌单名称',
          initialValue: this.activePlaylist.name,
          onCancel: () => {
            this.showRename = false;
          },
          onConfirm: (value: string) => {
            this.renamePlaylist(value);
          }
        })
      }

      if (this.importing) {
        MusicImportOverlay({
          message: this.importProgress,
          percentage: this.importPercent
        })
      }

    }
    .width('100%')
    .height('100%')
  }
}

@Component
struct MusicImportOverlay {
  @StorageProp('app_skin') appSkin: number = 0;
  @Prop message: string = '';
  @Prop percentage: number = 0;
  @State dotPhase: number = 0;
  @State discAngle: number = 0;
  private dotTimer: number = -1;

  aboutToAppear(): void {
    this.dotTimer = setInterval(() => {
      this.dotPhase = (this.dotPhase + 1) % 3;
    }, 260);
  }

  aboutToDisappear(): void {
    if (this.dotTimer !== -1) {
      clearInterval(this.dotTimer);
      this.dotTimer = -1;
    }
  }

  private percentValue(): number {
    if (this.percentage < 0) {
      return 0;
    }
    if (this.percentage > 100) {
      return 100;
    }
    return this.percentage;
  }

  private startDisc(): void {
    try {
      this.getUIContext().animateTo({
        duration: 2800,
        curve: Curve.Linear,
        iterations: -1,
        playMode: PlayMode.Normal
      }, () => {
        this.discAngle = 360;
      });
    } catch (error) {
      // 动画不可用时保持静态唱片外观
    }
  }

  @Builder
  Dot(index: number, color: string) {
    Column()
      .width(6)
      .height(6)
      .borderRadius(3)
      .backgroundColor(color)
      .scale({
        x: this.dotPhase === index ? 1.6 : 0.8,
        y: this.dotPhase === index ? 1.6 : 0.8
      })
      .opacity(this.dotPhase === index ? 1 : 0.32)
      .animation({ duration: 280, curve: Curve.EaseInOut })
  }

  build() {
    Column() {
      Column({ space: 18 }) {
        Row({ space: 14 }) {
          Stack() {
            Column()
              .width(72)
              .height(72)
              .borderRadius(36)
              .backgroundColor(MusicSkin.alphaAccent(this.appSkin, '1F'))
            Column()
              .width(64)
              .height(64)
              .borderRadius(32)
              .border({ width: 1, color: MusicSkin.alphaAccent(this.appSkin, '4D') })
            Stack() {
              Column()
                .width(56)
                .height(56)
                .borderRadius(28)
                .linearGradient({
                  angle: 145,
                  colors: [
                    [MusicSkin.palette(this.appSkin).vinyl1, 0.0],
                    [MusicSkin.palette(this.appSkin).vinyl2, 0.55],
                    [MusicSkin.palette(this.appSkin).vinyl3, 1.0]
                  ]
                })
              Column()
                .width(45)
                .height(45)
                .borderRadius(23)
                .border({ width: 1, color: '#26FFFFFF' })
              Column()
                .width(37)
                .height(37)
                .borderRadius(19)
                .border({ width: 1, color: '#1AFFFFFF' })
              Column() {
                MusicIcon({
                  kind: MusicIconKind.NOTE,
                  iconSize: 13,
                  color: MusicSkin.palette(this.appSkin).onDeep
                })
              }
              .width(22)
              .height(22)
              .borderRadius(11)
              .linearGradient({
                angle: 135,
                colors: [
                  [MusicSkin.palette(this.appSkin).accent, 0.0],
                  [MusicSkin.palette(this.appSkin).bright, 1.0]
                ]
              })
              .justifyContent(FlexAlign.Center)
            }
            .width(56)
            .height(56)
            .rotate({ angle: this.discAngle })
            .onAppear(() => {
              this.startDisc();
            })
          }
          .width(72)
          .height(72)

          Column({ space: 5 }) {
            Text('正在导入歌单')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.music_text_primary'))
            Text(this.message.length > 0 ? this.message : '请稍候…')
              .fontSize(12)
              .fontColor($r('app.color.music_text_secondary'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')

        Column({ space: 7 }) {
          Row() {
            Text('导入进度')
              .fontSize(11)
              .fontColor($r('app.color.music_text_tertiary'))
            Blank()
            Text(Math.round(this.percentValue()) + '%')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(MusicSkin.palette(this.appSkin).accent)
          }
          .width('100%')

          Stack({ alignContent: Alignment.Start }) {
            Row()
              .width('100%')
              .height(6)
              .borderRadius(3)
              .backgroundColor(MusicSkin.alphaAccent(this.appSkin, '26'))
            Row()
              .width(this.percentValue() + '%')
              .height(6)
              .borderRadius(3)
              .linearGradient({
                angle: 90,
                colors: [
                  [MusicSkin.palette(this.appSkin).accent, 0.0],
                  [MusicSkin.palette(this.appSkin).bright, 1.0]
                ]
              })
              .animation({ duration: 300, curve: Curve.EaseOut })
          }
          .width('100%')
          .height(6)
        }
        .width('100%')

        Row({ space: 8 }) {
          Row({ space: 4 }) {
            this.Dot(0, MusicSkin.palette(this.appSkin).accent)
            this.Dot(1, MusicSkin.palette(this.appSkin).bright)
            this.Dot(2, MusicSkin.palette(this.appSkin).accent)
          }
          Text('仅在本机匹配，不会上传你的文件')
            .fontSize(10)
            .fontColor($r('app.color.music_text_tertiary'))
          Blank()
        }
        .width('100%')
      }
      .width(316)
      .padding({ left: 22, right: 22, top: 22, bottom: 20 })
      .backgroundColor($r('app.color.music_bg_card'))
      .borderRadius(24)
      .border({ width: 1, color: MusicSkin.alphaAccent(this.appSkin, '33') })
      .shadow({
        radius: 36,
        color: MusicSkin.alphaAccent(this.appSkin, '59'),
        offsetY: 16
      })
    }
    .width('100%')
    .height('100%')
    .linearGradient({
      angle: 160,
      colors: [
        [MusicSkin.alphaAccent(this.appSkin, '52'), 0.0],
        ['#D90E1219', 0.55],
        ['#F20A0D12', 1.0]
      ]
    })
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
    })
  }
}
