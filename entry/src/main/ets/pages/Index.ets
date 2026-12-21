import { MusicSkin } from '../common/MusicSkin';
import { SongsPage } from '../view/SongsPage';
import { PlaylistsPage } from '../view/PlaylistsPage';
import { RecommendPage } from '../view/RecommendPage';
import { SettingsPage } from '../view/SettingsPage';
import { PlayerPage } from '../view/PlayerPage';
import { PlaylistDetailPage } from '../view/PlaylistDetailPage';
import { PlayQueuePage } from '../view/PlayQueuePage';
import { MusicMiniPlayer } from '../view/components/MusicMiniPlayer';
import { MusicIcon, MusicIconKind } from '../view/components/MusicIcons';
import { MusicConstants } from '../common/MusicConstants';
import { CarPage } from '../view/CarPage';

@Entry
@Component
struct Index {
  @StorageProp('app_skin') appSkin: number = 0;
  @StorageProp('app_on_hicar') onHiCar: boolean = false;
  @Provide('navStack') navStack: NavPathStack = new NavPathStack();
  private tabsController: TabsController = new TabsController();
  @State activeTab: number = 0;
  @State vinylAngle: number = 0;
  private vinylTimer: number = -1;
  @StorageLink('app_bottom_inset') bottomInset: number = 0;
  @StorageLink('app_player_isPlaying') @Watch('onPlayingChanged') isPlaying: boolean = false;
  @StorageProp('app_foreground') @Watch('onAppForegroundChanged') appForeground: boolean = true;
  @StorageProp('app_route_player') @Watch('onRoutePlayerRequested') routePlayer: boolean = false;

  aboutToAppear(): void {
    if (this.isPlaying && this.appForeground) {
      this.startVinyl();
    }
  }

  private startVinyl(): void {
    if (this.vinylTimer !== -1 || !this.appForeground) {
      return;
    }
    // 长时间运行后收敛角度，避免数值无限增大
    if (this.vinylAngle > 36000) {
      this.vinylAngle = this.vinylAngle % 360;
    }
    this.vinylTimer = setInterval(() => {
      // 不取模：角度持续递增，避免 354°→0° 时出现反向回弹（上发条感）
      this.vinylAngle = this.vinylAngle + 6;
    }, 100);
  }

  private stopVinyl(): void {
    if (this.vinylTimer !== -1) {
      clearInterval(this.vinylTimer);
      this.vinylTimer = -1;
    }
  }

  private onPlayingChanged(): void {
    if (this.isPlaying && this.appForeground) {
      this.startVinyl();
    } else {
      this.stopVinyl();
    }
  }

  private onAppForegroundChanged(): void {
    if (this.appForeground && this.isPlaying) {
      this.startVinyl();
    } else {
      this.stopVinyl();
    }
  }

  /** 消费“从实况窗/灵动岛拉起后跳播放页”的一次性请求 */
  private onRoutePlayerRequested(): void {
    if (!this.routePlayer) {
      return;
    }
    AppStorage.setOrCreate(MusicConstants.KEY_ROUTE_PLAYER, false);
    if (!this.isPlaying) {
      return;
    }
    const names: string[] = this.navStack.getAllPathName();
    if (names.length > 0 && names[names.length - 1] === 'player') {
      return;
    }
    this.navStack.pushPath({ name: 'player' });
  }

  @Builder
  PageMap(name: string) {
    if (name === 'player') {
      PlayerPage()
    } else if (name === 'playlistDetail') {
      PlaylistDetailPage({
        onOpenAi: () => {
          this.openAi();
        }
      })
    } else if (name === 'queue') {
      PlayQueuePage()
    }
  }

  private openAi(): void {
    this.tabsController.changeIndex(2);
    this.activeTab = 2;
    this.refreshRecommend();
  }

  private refreshRecommend(): void {
    const current = AppStorage.get<number>(MusicConstants.KEY_RECOMMEND_VERSION);
    AppStorage.setOrCreate(MusicConstants.KEY_RECOMMEND_VERSION,
      (current === undefined ? 0 : current) + 1);
  }

  @Builder
  NavItem(index: number, kind: MusicIconKind, label: string) {
    Column({ space: 3 }) {
      Column() {
        MusicIcon({
          kind: kind,
          iconSize: 26,
          color: index === this.activeTab ? MusicSkin.palette(this.appSkin).accent : '#78839A',
          darkColor: index === this.activeTab ? MusicSkin.palette(this.appSkin).bright : '#9AA3B5'
        })
      }
      .width(36)
      .height(28)
      .justifyContent(FlexAlign.Center)
      Text(label)
        .fontSize(11)
        .fontWeight(index === this.activeTab ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(index === this.activeTab ? MusicSkin.palette(this.appSkin).accent : $r('app.color.music_text_secondary'))
    }
    .layoutWeight(1)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      this.tabsController.changeIndex(index);
      this.activeTab = index;
      if (index === 2) {
        this.refreshRecommend();
      }
    })
  }

  build() {
    Stack() {
      if (this.onHiCar) {
        CarPage()
      } else {
        Navigation(this.navStack) {
      Stack({ alignContent: Alignment.Bottom }) {
        Tabs({ barPosition: BarPosition.End, controller: this.tabsController }) {
          TabContent() {
            SongsPage({
              onOpenAi: () => {
                this.openAi();
              }
            })
          }

          TabContent() {
            PlaylistsPage({
              visibleTab: this.activeTab,
              onOpenAi: () => {
                this.openAi();
              }
            })
          }

          TabContent() {
            RecommendPage()
          }

          TabContent() {
            SettingsPage()
          }
        }
        .width('100%')
        .height('100%')
        .barHeight(0)
        .onChange((index: number) => {
          this.activeTab = index;
        })

        Column() {
          MusicMiniPlayer()

          Column() {
          Row() {
            Row() {
              this.NavItem(0, MusicIconKind.NOTE, '歌曲')
              this.NavItem(1, MusicIconKind.LIST, '歌单')
              this.NavItem(2, MusicIconKind.AI, 'AI推荐')
              this.NavItem(3, MusicIconKind.PERSON, '我的')
            }
            .layoutWeight(1)
            .height(64)
            .padding({ left: 4, right: 4, top: 6, bottom: 9 })
            .backgroundColor($r('app.color.music_nav_pill_bg'))
            .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
            .borderRadius(32)
            .border({ width: 1, color: $r('app.color.music_nav_pill_border') })
            .shadow({ radius: 20, color: '#1F33415C', offsetY: 8 })

            Stack() {
              Column()
                .width(50)
                .height(50)
                .borderRadius(25)
                .border({ width: 1, color: '#33FFFFFF' })
              Column()
                .width(42)
                .height(42)
                .borderRadius(21)
                .border({ width: 1, color: '#26FFFFFF' })
              Column()
                .width(36)
                .height(36)
                .borderRadius(18)
                .border({ width: 1, color: '#1FFFFFFF' })
              Column() {
                MusicIcon({ kind: MusicIconKind.NOTE, iconSize: 16, color: MusicSkin.palette(this.appSkin).onDeep })
              }
              .width(28)
              .height(28)
              .borderRadius(14)
              .backgroundColor(MusicSkin.palette(this.appSkin).accent)
              .justifyContent(FlexAlign.Center)
            }
            .width(60)
            .height(60)
            .borderRadius(30)
            .linearGradient({ angle: 150, colors: [[MusicSkin.palette(this.appSkin).vinyl1, 0.0], [MusicSkin.palette(this.appSkin).vinyl2, 0.55], [MusicSkin.palette(this.appSkin).vinyl3, 1.0]] })
            .border({ width: 1.5, color: MusicSkin.alphaBright(this.appSkin, '4D') })
            .clip(true)
            .margin({ left: 10 })
            .shadow({ radius: 14, color: MusicSkin.alphaAccent(this.appSkin, '3D'), offsetY: 4 })
            .rotate({ angle: this.vinylAngle })
            .animation({ duration: 100, curve: Curve.Linear })
            .onClick(() => {
              // 唱片入口保持原样：只进播放页，不自动展开播放列表
              AppStorage.setOrCreate(MusicConstants.KEY_OPEN_PLAYER_QUEUE, false);
              this.navStack.pushPath({ name: 'player' });
            })
          }
          .width('100%')
          .padding({ left: 16, right: 16 })
          }
          .width('100%')
          .padding({ top: 6, bottom: 34 + this.bottomInset })
          .backgroundColor($r('app.color.music_bottom_scrim_bg'))
        }
        .width('100%')
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.music_bg_page'))
    }
    .navDestination(this.PageMap)
    .hideTitleBar(true)
    .mode(NavigationMode.Stack)
    .width('100%')
    .height('100%')
      }
    }
    .width('100%')
    .height('100%')
  }
}
