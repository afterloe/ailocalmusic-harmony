export class MusicConstants {
  static readonly BUNDLE_NAME: string = 'cn.afterloe.ailocalmusic';
  static readonly ABILITY_NAME: string = 'EntryAbility';

  static readonly KEY_SONGS_VERSION: string = 'app_songs_version';
  static readonly KEY_PLAYLISTS_VERSION: string = 'app_playlists_version';
  static readonly KEY_PLAYER_SONG_ID: string = 'app_player_songId';
  static readonly KEY_PLAYER_TITLE: string = 'app_player_title';
  static readonly KEY_PLAYER_ARTIST: string = 'app_player_artist';
  static readonly KEY_PLAYER_ALBUM: string = 'app_player_album';
  static readonly KEY_PLAYER_IS_PLAYING: string = 'app_player_isPlaying';
  static readonly KEY_PLAYER_POSITION: string = 'app_player_positionMs';
  static readonly KEY_PLAYER_DURATION: string = 'app_player_durationMs';
  static readonly KEY_PLAYER_MODE: string = 'app_player_mode';
  static readonly KEY_TOP_INSET: string = 'app_top_inset';
  static readonly KEY_BOTTOM_INSET: string = 'app_bottom_inset';
  static readonly KEY_DARK_MODE: string = 'app_dark_mode';
  static readonly KEY_AI_REQUEST: string = 'app_ai_request';
  static readonly KEY_QUEUE_VERSION: string = 'app_queue_version';
  /** 每次写入播放历史后自增，设置页据此刷新听歌历史 */
  static readonly KEY_HISTORY_VERSION: string = 'app_history_version';
  /** 一次性标记：从迷你播放器进入播放页时自动展开播放列表 */
  static readonly KEY_OPEN_PLAYER_QUEUE: string = 'app_open_player_queue';
  /** 应用是否在前台：页面的高频定时器/动画据此启停，避免后台空转堆积渲染任务 */
  static readonly KEY_APP_FOREGROUND: string = 'app_foreground';
  /** 一次性标记：从实况窗/卡片再次拉起应用时，请求跳转当前歌曲播放页 */
  static readonly KEY_ROUTE_PLAYER: string = 'app_route_player';

  static readonly HISTORY_RETENTION_DAYS: number = 7;

  static readonly PREFS_NAME: string = 'music_settings';
  static readonly PREF_AI_PROVIDER: string = 'ai_provider';
  static readonly PREF_XIAOYI_AGENT_ID: string = 'xiaoyi_agent_id';
  static readonly AI_PROVIDER_DEEPSEEK: string = 'deepseek';
  static readonly AI_PROVIDER_XIAOYI: string = 'xiaoyi';
  static readonly PREF_API_KEY: string = 'deepseek_api_key';
  static readonly PREF_BASE_URL: string = 'deepseek_base_url';
  static readonly PREF_MODEL: string = 'deepseek_model';
  static readonly PREF_PROMPT: string = 'deepseek_prompt';
  static readonly PREF_PLAY_MODE: string = 'play_mode';
  static readonly PREF_EFFECT: string = 'audio_effect_enabled';
  static readonly PREF_SOUND_PRESET: string = 'sound_effect_preset';
  static readonly PREF_SOUND_BANDS: string = 'sound_effect_bands';
  static readonly PREF_SCAN_FOLDERS: string = 'scan_folders';
  static readonly PREF_SONG_SORT: string = 'song_sort';
  static readonly PREF_QUEUE_IDS: string = 'queue_song_ids';
  static readonly PREF_QUEUE_CURRENT_ID: string = 'queue_current_id';
  static readonly PREF_QUEUE_POSITION: string = 'queue_position_ms';
  static readonly PREF_RECOMMEND_RESULT: string = 'recommend_result';
  static readonly PREF_RECOMMEND_COUNT: string = 'recommend_count';
  static readonly PREF_RECOMMEND_THEME: string = 'recommend_theme';
  static readonly PREF_RECOMMEND_EXCLUDE_PLAYLISTS: string = 'recommend_exclude_playlists';
  static readonly PREF_MOCK_CLEANUP_DONE: string = 'mock_cleanup_done';
  static readonly KEY_RECOMMEND_VERSION: string = 'app_recommend_version';
  /** 我的页 AI 口味标签：标签 JSON、生成时的历史签名、上次生成时间 */
  static readonly PREF_TASTE_TAGS: string = 'taste_tags';
  static readonly PREF_TASTE_TAGS_SIG: string = 'taste_tags_sig';
  static readonly PREF_TASTE_TAGS_AT: string = 'taste_tags_at';
  /** 听歌历史变化后自动重算 AI 标签的最小间隔，避免连续切歌时频繁请求模型 */
  static readonly TASTE_TAGS_COOLDOWN_MS: number = 5 * 60 * 1000;

  static readonly FORM_NAME: string = 'music_card';
  static readonly FORM_RECOMMEND_NAME: string = 'recommend_card';
  static readonly FORM_MODULE_NAME: string = 'entry';
  static readonly FORM_ABILITY_NAME: string = 'MusicFormAbility';
  static readonly FORM_DIMENSION_2_2: number = 2;
  static readonly PREF_FORM_IDS: string = 'form_ids';
  static readonly PREF_CARD_TITLE: string = 'card_title';
  static readonly PREF_CARD_ARTIST: string = 'card_artist';
  static readonly PREF_CARD_PLAYING: string = 'card_playing';
  static readonly PREF_CARD_SONG_ID: string = 'card_song_id';
  static readonly PREF_CARD_RECOMMEND_STATE: string = 'card_recommend_state';
  static readonly PREF_CARD_RECOMMEND_TEXT: string = 'card_recommend_text';
  static readonly PREF_CARD_RECOMMEND_UPDATED_AT: string = 'card_recommend_updated_at';

  static readonly DEFAULT_BASE_URL: string = 'https://api.deepseek.com';
  static readonly DEFAULT_MODEL: string = 'deepseek-flash';

  static readonly DB_NAME: string = 'music.db';
  static readonly LRC_DIR: string = 'lyrics';
}

export class MusicSql {
  static readonly CREATE_SONGS: string =
    'CREATE TABLE IF NOT EXISTS songs (' +
    'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
    'uri TEXT NOT NULL UNIQUE, ' +
    'title TEXT NOT NULL DEFAULT \'\', ' +
    'artist TEXT DEFAULT \'\', ' +
    'album TEXT DEFAULT \'\', ' +
    'duration INTEGER DEFAULT 0, ' +
    'file_name TEXT DEFAULT \'\', ' +
    'file_size INTEGER DEFAULT 0, ' +
    'mime_type TEXT DEFAULT \'\', ' +
    'added_at INTEGER DEFAULT 0, ' +
    'play_count INTEGER DEFAULT 0, ' +
    'last_played_at INTEGER DEFAULT 0, ' +
    'favorite INTEGER DEFAULT 0)';

  static readonly CREATE_PLAYLISTS: string =
    'CREATE TABLE IF NOT EXISTS playlists (' +
    'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
    'name TEXT NOT NULL DEFAULT \'\', ' +
    'cover_uri TEXT DEFAULT \'\', ' +
    'created_at INTEGER DEFAULT 0, ' +
    'sort_order INTEGER DEFAULT 0)';

  static readonly CREATE_PLAYLIST_SONGS: string =
    'CREATE TABLE IF NOT EXISTS playlist_songs (' +
    'playlist_id INTEGER NOT NULL, ' +
    'song_id INTEGER NOT NULL, ' +
    'sort_order INTEGER DEFAULT 0, ' +
    'PRIMARY KEY (playlist_id, song_id))';

  static readonly CREATE_HISTORY: string =
    'CREATE TABLE IF NOT EXISTS play_history (' +
    'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
    'song_id INTEGER NOT NULL, ' +
    'played_at INTEGER NOT NULL)';

  static readonly CREATE_LYRICS: string =
    'CREATE TABLE IF NOT EXISTS lyrics (' +
    'song_id INTEGER PRIMARY KEY, ' +
    'content TEXT DEFAULT \'\', ' +
    'offset_ms INTEGER DEFAULT 0, ' +
    'updated_at INTEGER DEFAULT 0)';

  static readonly CREATE_HISTORY_INDEX: string =
    'CREATE INDEX IF NOT EXISTS idx_history_song ON play_history(song_id)';

  static readonly CREATE_RECOMMEND_RESULT: string =
    'CREATE TABLE IF NOT EXISTS recommend_result (' +
    'id INTEGER PRIMARY KEY CHECK (id = 1), ' +
    'payload TEXT DEFAULT \'\', ' +
    'provider TEXT DEFAULT \'\', ' +
    'prompt_tokens INTEGER DEFAULT 0, ' +
    'completion_tokens INTEGER DEFAULT 0, ' +
    'total_tokens INTEGER DEFAULT 0, ' +
    'updated_at INTEGER DEFAULT 0)';

  static readonly CREATE_TOKEN_USAGE: string =
    'CREATE TABLE IF NOT EXISTS token_usage (' +
    'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
    'day TEXT NOT NULL DEFAULT \'\', ' +
    'model TEXT DEFAULT \'\', ' +
    'prompt_tokens INTEGER DEFAULT 0, ' +
    'completion_tokens INTEGER DEFAULT 0, ' +
    'total_tokens INTEGER DEFAULT 0, ' +
    'created_at INTEGER NOT NULL)';

  static readonly CREATE_TOKEN_USAGE_INDEX: string =
    'CREATE INDEX IF NOT EXISTS idx_token_usage_created ON token_usage(created_at)';
}
