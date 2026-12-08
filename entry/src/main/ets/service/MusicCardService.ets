import { preferences } from '@kit.ArkData';
import { fileIo } from '@kit.CoreFileKit';
import { formBindingData, formProvider } from '@kit.FormKit';
import { MusicContextProvider } from '../common/MusicContextProvider';
import { MusicConstants } from '../common/MusicConstants';
import { MusicLogger } from '../common/MusicLogger';

export class MusicCardData {
  title: string = 'AI 本地音乐';
  artist: string = '暂无播放';
  isPlaying: boolean = false;
  songId: number = -1;
  recommendState: string = 'idle';
  recommendText: string = '一键生成 30 首';
}

export class MusicCardService {
  private static prefs: preferences.Preferences | undefined = undefined;

  private static async getPrefs(): Promise<preferences.Preferences> {
    if (MusicCardService.prefs !== undefined) {
      return MusicCardService.prefs;
    }
    const store = await preferences.getPreferences(
      MusicContextProvider.getContext(), MusicConstants.PREFS_NAME);
    MusicCardService.prefs = store;
    return store;
  }

  static async buildData(): Promise<MusicCardData> {
    const data = new MusicCardData();
    try {
      const prefs = await MusicCardService.getPrefs();
      const title = await prefs.get(MusicConstants.PREF_CARD_TITLE, data.title);
      if (typeof title === 'string' && title.length > 0) {
        data.title = title;
      }
      const artist = await prefs.get(MusicConstants.PREF_CARD_ARTIST, data.artist);
      if (typeof artist === 'string' && artist.length > 0) {
        data.artist = artist;
      }
      const playing = await prefs.get(MusicConstants.PREF_CARD_PLAYING, 0);
      if (typeof playing === 'number') {
        data.isPlaying = playing === 1;
      }
      const songId = await prefs.get(MusicConstants.PREF_CARD_SONG_ID, -1);
      if (typeof songId === 'number') {
        data.songId = songId;
      }
      const recommendState = await prefs.get(MusicConstants.PREF_CARD_RECOMMEND_STATE,
        data.recommendState);
      if (typeof recommendState === 'string' && recommendState.length > 0) {
        data.recommendState = recommendState;
      }
      const recommendText = await prefs.get(MusicConstants.PREF_CARD_RECOMMEND_TEXT,
        data.recommendText);
      if (typeof recommendText === 'string' && recommendText.length > 0) {
        data.recommendText = recommendText;
      }
    } catch (error) {
      MusicLogger.warn('MusicCardService', 'read card data failed');
    }
    return data;
  }

  static async buildBindingData(): Promise<formBindingData.FormBindingData> {
    const data = await MusicCardService.buildData();
    return formBindingData.createFormBindingData(data);
  }

  static async syncFromPlayer(title: string, artist: string, isPlaying: boolean,
    songId: number): Promise<void> {
    try {
      const prefs = await MusicCardService.getPrefs();
      await prefs.put(MusicConstants.PREF_CARD_TITLE, title);
      await prefs.put(MusicConstants.PREF_CARD_ARTIST, artist);
      await prefs.put(MusicConstants.PREF_CARD_PLAYING, isPlaying ? 1 : 0);
      await prefs.put(MusicConstants.PREF_CARD_SONG_ID, songId);
      await prefs.flush();
      await MusicCardService.updateAll();
    } catch (error) {
      MusicLogger.warn('MusicCardService', 'sync card failed');
    }
  }

  static async setRecommendState(state: string, text: string): Promise<void> {
    try {
      const prefs = await MusicCardService.getPrefs();
      await prefs.put(MusicConstants.PREF_CARD_RECOMMEND_STATE, state);
      await prefs.put(MusicConstants.PREF_CARD_RECOMMEND_TEXT, text);
      await prefs.put(MusicConstants.PREF_CARD_RECOMMEND_UPDATED_AT, Date.now());
      await prefs.flush();
      await MusicCardService.updateAll();
    } catch (error) {
      MusicLogger.warn('MusicCardService', 'set recommend state failed');
    }
  }

  static async resetGeneratingState(): Promise<void> {
    try {
      const prefs = await MusicCardService.getPrefs();
      const state = await prefs.get(MusicConstants.PREF_CARD_RECOMMEND_STATE, 'idle');
      const updatedAt = await prefs.get(MusicConstants.PREF_CARD_RECOMMEND_UPDATED_AT, 0);
      const updated = typeof updatedAt === 'number' ? updatedAt : 0;
      if (state === 'generating' && (updated === 0 || Date.now() - updated > 60000)) {
        await prefs.put(MusicConstants.PREF_CARD_RECOMMEND_STATE, 'idle');
        await prefs.put(MusicConstants.PREF_CARD_RECOMMEND_TEXT, '一键生成 30 首');
        await prefs.flush();
        await MusicCardService.updateAll();
      }
    } catch (error) {
      MusicLogger.warn('MusicCardService', 'reset generating state failed');
    }
  }

  static async updateAll(): Promise<void> {
    try {
      const ids = await MusicCardService.getFormIds();
      if (ids.length === 0) {
        return;
      }
      const binding = await MusicCardService.buildBindingData();
      for (let i = 0; i < ids.length; i++) {
        try {
          await formProvider.updateForm(ids[i], binding);
        } catch (error) {
          MusicLogger.warn('MusicCardService', 'update form failed: ' + ids[i]);
        }
      }
    } catch (error) {
      MusicLogger.warn('MusicCardService', 'update forms failed');
    }
  }

  private static formIdsPath(): string {
    return MusicContextProvider.getContext().filesDir + '/music_card_forms.json';
  }

  static async getFormIds(): Promise<string[]> {
    try {
      const raw = fileIo.readTextSync(MusicCardService.formIdsPath());
      if (raw.length === 0) {
        return [];
      }
      const parsed = JSON.parse(raw) as string[];
      if (!Array.isArray(parsed)) {
        return [];
      }
      const result: string[] = [];
      for (let i = 0; i < parsed.length; i++) {
        if (typeof parsed[i] === 'string' && parsed[i].length > 0) {
          result.push(parsed[i]);
        }
      }
      return result;
    } catch (error) {
      return [];
    }
  }

  static async addFormId(formId: string): Promise<void> {
    if (formId.length === 0) {
      return;
    }
    const ids = await MusicCardService.getFormIds();
    if (!ids.includes(formId)) {
      ids.push(formId);
      await MusicCardService.saveFormIds(ids);
    }
  }

  static async removeFormId(formId: string): Promise<void> {
    const ids = await MusicCardService.getFormIds();
    const next: string[] = [];
    for (let i = 0; i < ids.length; i++) {
      if (ids[i] !== formId) {
        next.push(ids[i]);
      }
    }
    if (next.length !== ids.length) {
      await MusicCardService.saveFormIds(next);
    }
  }

  private static async saveFormIds(ids: string[]): Promise<void> {
    try {
      const file = fileIo.openSync(MusicCardService.formIdsPath(),
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, JSON.stringify(ids));
      fileIo.closeSync(file);
    } catch (error) {
      MusicLogger.warn('MusicCardService', 'save form ids failed');
    }
  }
}
