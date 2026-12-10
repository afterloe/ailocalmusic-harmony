import { pasteboard } from '@kit.BasicServicesKit';
import { picker } from '@kit.CoreFileKit';
import { MusicSkin } from '../../common/MusicSkin';
import { MusicAppContextHolder } from '../../common/MusicAppContextHolder';
import { MusicLogger } from '../../common/MusicLogger';
import { MusicFileUtil } from '../../util/MusicFileUtil';
import { MusicFormatUtil } from '../../util/MusicFormatUtil';
import { MusicRecommendationService } from '../../service/MusicRecommendationService';
import { MusicSongDao } from '../../db/MusicSongDao';
import { MusicSongInfo } from '../../model/MusicSongInfo';
import { MusicRecommendationItem, MusicRecommendationResult } from '../../model/MusicRecommendation';
import { MusicIcon, MusicIconKind } from './MusicIcons';

class ExternalRawItem {
  id?: number | string;
  songId?: number | string;
  title?: string;
  artist?: string;
  album?: string;
  reason?: string;
}

class ExternalRawPayload {
  summary?: string;
  provider?: string;
  tags?: string[];
  items?: ExternalRawItem[];
  songs?: ExternalRawItem[];
  recommendations?: ExternalRawItem[];
}

/** 导入其他大模型生成的推荐 JSON；同时提供含本地曲库 id 的提示词 */
@Component
export struct MusicRecommendImportDialog {
  @StorageProp('app_skin') appSkin: number = 0;
  count: number = 30;
  theme: string = '';
  excludePlaylistIds: number[] = [];
  onCancel: () => void = () => {};
  onImported: (result: MusicRecommendationResult) => void = () => {};

  @State libraryText: string = '';
  @State libraryCount: number = 0;
  @State prompt: string = '';
  @State promptError: string = '';
  @State preparing: boolean = true;
  @State promptExpanded: boolean = false;
  @State jsonText: string = '';
  @State importing: boolean = false;
  @State errorText: string = '';

  aboutToAppear(): void {
    this.preparePrompt();
  }

  private async preparePrompt(): Promise<void> {
    this.preparing = true;
    this.promptError = '';
    try {
      const file = await MusicRecommendationService.buildLibraryFile(this.count, this.excludePlaylistIds);
      this.libraryText = file.text;
      this.libraryCount = file.count;
      // 内部 DeepSeek 和外部模型使用同一套提示词 + 曲库文件
      this.prompt = MusicRecommendationService.buildLibraryPrompt(this.count, this.theme);
    } catch (error) {
      this.promptError = error instanceof Error ? error.message : '曲库文件生成失败';
    } finally {
      this.preparing = false;
    }
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message, duration: 1800 });
  }

  private async copyPrompt(): Promise<void> {
    if (this.prompt.length === 0) {
      this.toast('提示词还没有准备好');
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.prompt);
      await pasteboard.getSystemPasteboard().setData(data);
      this.toast('提示词已复制，请和曲库附件一起发送');
    } catch (error) {
      MusicLogger.warn('MusicRecommendImportDialog', 'copy prompt failed: ' + JSON.stringify(error));
      this.toast('复制失败');
    }
  }

  private async saveLibraryFile(): Promise<void> {
    if (this.libraryText.length === 0) {
      this.toast('曲库文件还没有准备好');
      return;
    }
    try {
      const docPicker = new picker.DocumentViewPicker(MusicAppContextHolder.getContext());
      const options = new picker.DocumentSaveOptions();
      options.newFileNames = ['AI本地曲库_' + MusicFormatUtil.nowText() + '.txt'];
      options.fileSuffixChoices = ['.txt'];
      const uris: string[] = await docPicker.save(options);
      if (uris.length === 0) {
        return;
      }
      MusicFileUtil.writeText(uris[0], this.libraryText);
      this.toast('曲库文件已保存，去外部模型聊天里用附件选择它');
    } catch (error) {
      MusicLogger.warn('MusicRecommendImportDialog', 'save library failed: ' + JSON.stringify(error));
      this.toast('保存失败');
    }
  }

  private async pickJsonFile(): Promise<void> {
    try {
      const docPicker = new picker.DocumentViewPicker(MusicAppContextHolder.getContext());
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.fileSuffixFilters = ['.json', '.txt'];
      const uris: string[] = await docPicker.select(options);
      if (uris.length === 0) {
        return;
      }
      this.jsonText = MusicFileUtil.readText(uris[0]);
      this.errorText = '';
      this.toast('已读取文件');
    } catch (error) {
      MusicLogger.warn('MusicRecommendImportDialog', 'read json file failed: ' + JSON.stringify(error));
      this.toast('读取文件失败');
    }
  }

  private extractJson(text: string): string {
    const source = text.trim();
    try {
      JSON.parse(source);
      return source;
    } catch (error) {
      // 不是纯 JSON，继续尝试从代码块/说明文字中截取
    }
    const objectStart = source.indexOf('{');
    const objectEnd = source.lastIndexOf('}');
    const arrayStart = source.indexOf('[');
    const arrayEnd = source.lastIndexOf(']');
    if (arrayStart >= 0 && arrayEnd > arrayStart &&
      (objectStart < 0 || arrayStart < objectStart)) {
      return source.substring(arrayStart, arrayEnd + 1);
    }
    if (objectStart >= 0 && objectEnd > objectStart) {
      return source.substring(objectStart, objectEnd + 1);
    }
    return '';
  }

  private normalize(value: string): string {
    const lower = value.toLowerCase();
    const dropped = " ()（）[]【】「」『』<>《》\"'“”‘’,，、。.·•!！?？:：;；-—_－–=&+=~～|/\\\t";
    let out = '';
    for (let i = 0; i < lower.length; i++) {
      const ch = lower.charAt(i);
      if (dropped.indexOf(ch) >= 0) {
        continue;
      }
      out = out + ch;
    }
    return out;
  }

  private toId(value: number | string): number {
    if (typeof value === 'number') {
      return Math.round(value);
    }
    const parsed = parseInt(value, 10);
    return isNaN(parsed) ? -1 : parsed;
  }

  private resolveSong(allSongs: MusicSongInfo[], item: ExternalRawItem): MusicSongInfo | undefined {
    let id = -1;
    if (item.id !== undefined) {
      id = this.toId(item.id);
    } else if (item.songId !== undefined) {
      id = this.toId(item.songId);
    }
    if (id >= 0) {
      for (let i = 0; i < allSongs.length; i++) {
        if (allSongs[i].id === id) {
          return allSongs[i];
        }
      }
    }
    const title = item.title;
    if (title === undefined || title.trim().length === 0) {
      return undefined;
    }
    const normTitle = this.normalize(title);
    if (normTitle.length === 0) {
      return undefined;
    }
    const artist = item.artist !== undefined ? item.artist : '';
    const normArtist = this.normalize(artist);
    let best: MusicSongInfo | undefined = undefined;
    let bestLength = 0;
    for (let i = 0; i < allSongs.length; i++) {
      const songTitleNorm = this.normalize(allSongs[i].title);
      if (songTitleNorm.length === 0) {
        continue;
      }
      const titleHit = songTitleNorm === normTitle ||
        songTitleNorm.indexOf(normTitle) >= 0 || normTitle.indexOf(songTitleNorm) >= 0;
      if (!titleHit) {
        continue;
      }
      const songArtistNorm = this.normalize(allSongs[i].artist);
      if (normArtist.length > 0 &&
        songArtistNorm.indexOf(normArtist) < 0 && songTitleNorm.indexOf(normArtist) < 0) {
        continue;
      }
      if (songTitleNorm === normTitle) {
        return allSongs[i];
      }
      if (best === undefined || songTitleNorm.length < bestLength) {
        best = allSongs[i];
        bestLength = songTitleNorm.length;
      }
    }
    return best;
  }

  private async importRecommendations(): Promise<void> {
    if (this.importing) {
      return;
    }
    const text = this.jsonText.trim();
    if (text.length === 0) {
      this.errorText = '请先粘贴或导入模型返回的 JSON';
      return;
    }
    this.importing = true;
    this.errorText = '';
    try {
      const jsonText = this.extractJson(text);
      if (jsonText.length === 0) {
        throw new Error('没有找到 JSON，请粘贴完整返回内容');
      }
      const parsed = JSON.parse(jsonText) as ExternalRawPayload;
      let rawItems: ExternalRawItem[] = [];
      let summary = '';
      let provider = '';
      if (Array.isArray(parsed)) {
        rawItems = parsed as ExternalRawItem[];
      } else {
        if (parsed.items !== undefined) {
          rawItems = parsed.items;
        } else if (parsed.songs !== undefined) {
          rawItems = parsed.songs;
        } else if (parsed.recommendations !== undefined) {
          rawItems = parsed.recommendations;
        }
        if (parsed.summary !== undefined) {
          summary = parsed.summary;
        }
        if (parsed.provider !== undefined) {
          provider = parsed.provider;
        }
      }
      if (rawItems.length === 0) {
        throw new Error('JSON 中没有找到 items/songs/recommendations');
      }
      const allSongs = await MusicSongDao.queryAll();
      if (allSongs.length === 0) {
        throw new Error('本地暂无歌曲，请先导入歌曲');
      }
      const result = new MusicRecommendationResult();
      result.provider = provider.length > 0 ? provider : '外部模型';
      result.summary = summary.length > 0 ? summary : '来自外部大模型的推荐';
      result.model = '外部导入';
      result.fromLocal = false;
      // 外部模型按同一套提示词返回 tags，导入时一并带上
      result.tags = MusicRecommendationService.sanitizeTags(parsed.tags);
      const items: MusicRecommendationItem[] = [];
      const used: Set<number> = new Set<number>();
      for (let i = 0; i < rawItems.length; i++) {
        const rawItem = rawItems[i];
        const song = this.resolveSong(allSongs, rawItem);
        if (song === undefined || used.has(song.id)) {
          continue;
        }
        used.add(song.id);
        const item = new MusicRecommendationItem();
        item.songId = song.id;
        item.title = song.title;
        item.artist = song.artist;
        item.album = song.album;
        item.reason = rawItem.reason !== undefined && rawItem.reason.length > 0
          ? rawItem.reason : '外部模型推荐';
        items.push(item);
        if (items.length >= 100) {
          break;
        }
      }
      if (items.length === 0) {
        throw new Error('推荐中的歌曲都不在本地曲库，请检查 id 或歌名');
      }
      result.items = items;
      this.onImported(result);
    } catch (error) {
      this.errorText = error instanceof Error ? error.message : '导入失败';
    } finally {
      this.importing = false;
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.music_overlay'))
        .onClick(() => {
          this.onCancel();
        })

      Column({ space: 10 }) {
        Row() {
          Column({ space: 3 }) {
            Text('导入外部推荐')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.music_text_primary'))
            Text('把其他大模型生成的歌单导入 AI 推荐')
              .fontSize(11)
              .fontColor($r('app.color.music_text_secondary'))
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Column() {
            MusicIcon({ kind: MusicIconKind.CLOSE, iconSize: 18, color: '#5F6570', darkColor: '#C6CDDC' })
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor($r('app.color.music_bg_subtle'))
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            this.onCancel();
          })
        }
        .width('100%')

        Text('1. 保存曲库 TXT；2. 在外部模型聊天里用附件选择该文件；3. 复制提示词发送；4. 把返回的 JSON 粘贴/导入。')
          .fontSize(11)
          .fontColor($r('app.color.music_text_secondary'))
          .width('100%')

        Row({ space: 8 }) {
          Text('1. 曲库文件')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.music_text_body'))
          if (this.preparing) {
            Text('正在生成…')
              .fontSize(11)
              .fontColor($r('app.color.music_text_tertiary'))
          } else if (this.libraryCount > 0) {
            Text('' + this.libraryCount + ' 首')
              .fontSize(10)
              .fontColor($r('app.color.music_text_tertiary'))
          }
          Blank()
          Button('保存曲库TXT')
            .height(32)
            .fontSize(11)
            .backgroundColor(MusicSkin.palette(this.appSkin).accent)
            .fontColor(Color.White)
            .enabled(!this.preparing && this.libraryText.length > 0)
            .onClick(() => {
              this.saveLibraryFile();
            })
        }
        .width('100%')

        Text('保存时会弹出系统文件保存框（默认文件名 AI本地曲库_时间.txt），可自己选下载/文档目录；保存后在外部模型聊天里用附件选择它。')
          .fontSize(10)
          .fontColor($r('app.color.music_text_tertiary'))
          .width('100%')

        Row({ space: 8 }) {
          Text('2. 推荐提示词')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.music_text_body'))
          Blank()
          Button(this.promptExpanded ? '收起' : '查看')
            .height(30)
            .fontSize(11)
            .backgroundColor($r('app.color.music_bg_subtle'))
            .fontColor($r('app.color.music_text_body'))
            .enabled(!this.preparing && this.prompt.length > 0)
            .onClick(() => {
              this.promptExpanded = !this.promptExpanded;
            })
          Button('复制提示词')
            .height(30)
            .fontSize(11)
            .backgroundColor(MusicSkin.palette(this.appSkin).tint)
            .fontColor(MusicSkin.palette(this.appSkin).accent)
            .enabled(!this.preparing && this.prompt.length > 0)
            .onClick(() => {
              this.copyPrompt();
            })
        }
        .width('100%')

        Text('提示词会要求模型读取附件曲库，并只输出可导入的 JSON。')
          .fontSize(10)
          .fontColor($r('app.color.music_text_tertiary'))
          .width('100%')

        if (this.promptError.length > 0) {
          Text(this.promptError)
            .fontSize(11)
            .fontColor($r('app.color.music_danger'))
            .width('100%')
        } else if (this.promptExpanded && this.prompt.length > 0) {
          Scroll() {
            Text(this.prompt)
              .fontSize(10)
              .fontColor($r('app.color.music_text_secondary'))
              .width('100%')
          }
          .width('100%')
          .height(160)
          .padding(8)
          .backgroundColor($r('app.color.music_bg_subtle'))
          .borderRadius(8)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: false })
        }

        Row({ space: 8 }) {
          Text('3. 模型返回的 JSON')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.music_text_body'))
          Blank()
          Button('从文件导入')
            .height(30)
            .fontSize(11)
            .backgroundColor($r('app.color.music_bg_subtle'))
            .fontColor($r('app.color.music_text_body'))
            .onClick(() => {
              this.pickJsonFile();
            })
        }
        .width('100%')

        TextArea({
          text: this.jsonText,
          placeholder: '粘贴模型返回的 JSON，例如 {"summary":"...","items":[{"id":12,"reason":"..."}]}'
        })
          .width('100%')
          .height(140)
          .fontSize(12)
          .backgroundColor($r('app.color.music_bg_subtle'))
          .borderRadius(8)
          .onChange((value: string) => {
            this.jsonText = value;
          })

        if (this.errorText.length > 0) {
          Text(this.errorText)
            .fontSize(11)
            .fontColor($r('app.color.music_danger'))
            .width('100%')
        }

        Row({ space: 10 }) {
          Button('取消')
            .layoutWeight(1)
            .height(38)
            .fontSize(13)
            .backgroundColor($r('app.color.music_bg_subtle'))
            .fontColor($r('app.color.music_text_primary'))
            .onClick(() => {
              this.onCancel();
            })
          Button(this.importing ? '导入中…' : '导入推荐')
            .layoutWeight(1)
            .height(38)
            .fontSize(13)
            .backgroundColor(MusicSkin.palette(this.appSkin).accent)
            .fontColor(Color.White)
            .enabled(!this.importing)
            .onClick(() => {
              this.importRecommendations();
            })
        }
        .width('100%')
      }
      .width('92%')
      .padding(16)
      .backgroundColor($r('app.color.music_bg_card'))
      .borderRadius(20)
    }
    .width('100%')
    .height('100%')
  }
}
