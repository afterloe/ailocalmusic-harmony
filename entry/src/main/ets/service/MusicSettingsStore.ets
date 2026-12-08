import { preferences } from '@kit.ArkData';
import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';
import { MusicContextProvider } from '../common/MusicContextProvider';
import { MusicConstants } from '../common/MusicConstants';

export class MusicSettingsStore {
  private static prefs: preferences.Preferences | undefined = undefined;

  private static async getPrefs(): Promise<preferences.Preferences> {
    if (MusicSettingsStore.prefs !== undefined) {
      return MusicSettingsStore.prefs;
    }
    const store = await preferences.getPreferences(
      MusicContextProvider.getContext(), MusicConstants.PREFS_NAME);
    MusicSettingsStore.prefs = store;
    return store;
  }

  static async getString(key: string, defValue: string): Promise<string> {
    const store = await MusicSettingsStore.getPrefs();
    const value = await store.get(key, defValue);
    if (typeof value === 'string') {
      return value;
    }
    return defValue;
  }

  static async setString(key: string, value: string): Promise<void> {
    const store = await MusicSettingsStore.getPrefs();
    await store.put(key, value);
    await store.flush();
  }

  static async getNumber(key: string, defValue: number): Promise<number> {
    const store = await MusicSettingsStore.getPrefs();
    const value = await store.get(key, defValue);
    if (typeof value === 'number') {
      return value;
    }
    return defValue;
  }

  static async setNumber(key: string, value: number): Promise<void> {
    const store = await MusicSettingsStore.getPrefs();
    await store.put(key, value);
    await store.flush();
  }

  private static readonly API_KEY_ALIAS: string = 'deepseek_api_key';

  private static strToBytes(value: string): Uint8Array {
    const encoder = new util.TextEncoder();
    return encoder.encodeInto(value);
  }

  private static bytesToStr(bytes: Uint8Array): string {
    const decoder = util.TextDecoder.create('utf-8');
    return decoder.decodeToString(bytes);
  }

  static async getApiKey(): Promise<string> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, MusicSettingsStore.strToBytes(MusicSettingsStore.API_KEY_ALIAS));
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    try {
      const result = await asset.query(query);
      if (result.length > 0) {
        const secret = result[0].get(asset.Tag.SECRET) as Uint8Array;
        if (secret !== undefined) {
          return MusicSettingsStore.bytesToStr(secret);
        }
      }
    } catch (error) {
      // asset not found, fall through to migration
    }
    // 迁移旧版本 preferences 中明文保存的 Key
    const legacy = await MusicSettingsStore.getString(MusicConstants.PREF_API_KEY, '');
    if (legacy.length > 0) {
      try {
        await MusicSettingsStore.setApiKey(legacy);
        await MusicSettingsStore.setString(MusicConstants.PREF_API_KEY, '');
      } catch (error) {
        // keep legacy if migration failed
      }
      return legacy;
    }
    return '';
  }

  static async setApiKey(value: string): Promise<void> {
    await MusicSettingsStore.clearApiKey();
    if (value.length === 0) {
      return;
    }
    const attributes: asset.AssetMap = new Map();
    attributes.set(asset.Tag.ALIAS, MusicSettingsStore.strToBytes(MusicSettingsStore.API_KEY_ALIAS));
    attributes.set(asset.Tag.SECRET, MusicSettingsStore.strToBytes(value));
    attributes.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
    await asset.add(attributes);
  }

  static async clearApiKey(): Promise<void> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, MusicSettingsStore.strToBytes(MusicSettingsStore.API_KEY_ALIAS));
    try {
      await asset.remove(query);
    } catch (error) {
      // ignore when not found
    }
  }

  static async getBaseUrl(): Promise<string> {
    return await MusicSettingsStore.getString(MusicConstants.PREF_BASE_URL, MusicConstants.DEFAULT_BASE_URL);
  }

  static async getModel(): Promise<string> {
    const stored = await MusicSettingsStore.getString(MusicConstants.PREF_MODEL, '');
    // 旧模型名统一迁移到当前官方 ID，避免接口因模型枚举下线而报错
    if (stored.length === 0 || stored === 'deepseek-chat' || stored === 'deepseek-reasoner' ||
      stored === 'deepseek-v4-flash' || stored === 'deepseek-v4-flash-vision-exp') {
      return MusicConstants.DEFAULT_MODEL;
    }
    return stored;
  }

  /** 官方 API 的模型 ID 与对外展示名可能不同，界面统一显示可读名称 */
  static modelDisplayName(model: string): string {
    if (model === 'deepseek-flash' || model === 'deepseek-v4.1-flash' ||
      model === 'deepseek-v4-flash') {
      return 'DeepSeek-V4.1-Flash';
    }
    if (model === 'deepseek-v4-pro' || model === 'deepseek-pro') {
      return 'DeepSeek-V4-Pro';
    }
    return model.length > 0 ? model : 'DeepSeek';
  }

  static async getPrompt(): Promise<string> {
    return await MusicSettingsStore.getString(MusicConstants.PREF_PROMPT, '');
  }

  static async setPrompt(value: string): Promise<void> {
    await MusicSettingsStore.setString(MusicConstants.PREF_PROMPT, value);
  }

  static async getAiProvider(): Promise<string> {
    const stored = await MusicSettingsStore.getString(MusicConstants.PREF_AI_PROVIDER, '');
    if (stored === 'xiaoyi' || stored === 'deepseek') {
      return stored;
    }
    const key = await MusicSettingsStore.getApiKey();
    return key.length > 0 ? 'deepseek' : 'xiaoyi';
  }

  static async setAiProvider(provider: string): Promise<void> {
    await MusicSettingsStore.setString(MusicConstants.PREF_AI_PROVIDER, provider);
  }

  static async getEffectEnabled(): Promise<boolean> {
    const value = await MusicSettingsStore.getNumber(MusicConstants.PREF_EFFECT, 1);
    return value === 1;
  }

  static async setEffectEnabled(enabled: boolean): Promise<void> {
    await MusicSettingsStore.setNumber(MusicConstants.PREF_EFFECT, enabled ? 1 : 0);
  }

  static async getScanFolders(): Promise<string[]> {
    const raw = await MusicSettingsStore.getString(MusicConstants.PREF_SCAN_FOLDERS, '');
    if (raw.length === 0) {
      return [];
    }
    try {
      const parsed = JSON.parse(raw) as string[];
      if (Array.isArray(parsed)) {
        return parsed;
      }
    } catch (error) {
      // ignore malformed content
    }
    return [];
  }

  static async setScanFolders(folders: string[]): Promise<void> {
    await MusicSettingsStore.setString(MusicConstants.PREF_SCAN_FOLDERS, JSON.stringify(folders));
  }

  static async getXiaoyiAgentId(): Promise<string> {
    return await MusicSettingsStore.getString(MusicConstants.PREF_XIAOYI_AGENT_ID, '');
  }

  static async setXiaoyiAgentId(agentId: string): Promise<void> {
    await MusicSettingsStore.setString(MusicConstants.PREF_XIAOYI_AGENT_ID, agentId);
  }

  static async getSoundPreset(): Promise<number> {
    return await MusicSettingsStore.getNumber(MusicConstants.PREF_SOUND_PRESET, 0);
  }

  static async setSoundPreset(preset: number): Promise<void> {
    await MusicSettingsStore.setNumber(MusicConstants.PREF_SOUND_PRESET, preset);
  }

  static async getSoundBands(): Promise<number[]> {
    const raw = await MusicSettingsStore.getString(MusicConstants.PREF_SOUND_BANDS, '');
    if (raw.length === 0) {
      return [0, 0, 0, 0, 0];
    }
    try {
      const parsed = JSON.parse(raw) as number[];
      if (Array.isArray(parsed) && parsed.length === 5) {
        return parsed;
      }
    } catch (error) {
      // ignore malformed content
    }
    return [0, 0, 0, 0, 0];
  }

  static async setSoundBands(bands: number[]): Promise<void> {
    await MusicSettingsStore.setString(MusicConstants.PREF_SOUND_BANDS, JSON.stringify(bands));
  }

  static async getSongSort(): Promise<number> {
    return await MusicSettingsStore.getNumber(MusicConstants.PREF_SONG_SORT, 2);
  }

  static async getRecommendCount(): Promise<number> {
    const value = await MusicSettingsStore.getNumber(MusicConstants.PREF_RECOMMEND_COUNT, 30);
    if (value < 1) {
      return 30;
    }
    return value > 100 ? 100 : value;
  }

  static async setRecommendCount(value: number): Promise<void> {
    await MusicSettingsStore.setNumber(MusicConstants.PREF_RECOMMEND_COUNT, value);
  }

  static async getRecommendTheme(): Promise<string> {
    return await MusicSettingsStore.getString(MusicConstants.PREF_RECOMMEND_THEME, '');
  }

  static async setRecommendTheme(value: string): Promise<void> {
    await MusicSettingsStore.setString(MusicConstants.PREF_RECOMMEND_THEME, value);
  }

  static async getRecommendExcludePlaylists(): Promise<number[]> {
    const raw = await MusicSettingsStore.getString(MusicConstants.PREF_RECOMMEND_EXCLUDE_PLAYLISTS, '');
    if (raw.length === 0) {
      return [];
    }
    try {
      const parsed = JSON.parse(raw) as number[];
      if (Array.isArray(parsed)) {
        return parsed;
      }
    } catch (error) {
      // ignore malformed content
    }
    return [];
  }

  static async setRecommendExcludePlaylists(ids: number[]): Promise<void> {
    await MusicSettingsStore.setString(MusicConstants.PREF_RECOMMEND_EXCLUDE_PLAYLISTS, JSON.stringify(ids));
  }

  static async setSongSort(mode: number): Promise<void> {
    await MusicSettingsStore.setNumber(MusicConstants.PREF_SONG_SORT, mode);
  }
}
