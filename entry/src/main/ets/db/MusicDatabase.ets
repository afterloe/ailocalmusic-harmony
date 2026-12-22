import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { MusicContextProvider } from '../common/MusicContextProvider';
import { MusicConstants, MusicSql } from '../common/MusicConstants';
import { MusicLogger } from '../common/MusicLogger';

export class MusicDatabase {
  private static store: relationalStore.RdbStore | undefined = undefined;
  private static initializing: Promise<relationalStore.RdbStore> | undefined = undefined;

  static async ensureReady(): Promise<relationalStore.RdbStore> {
    if (MusicDatabase.store !== undefined) {
      return MusicDatabase.store;
    }
    if (MusicDatabase.initializing !== undefined) {
      return await MusicDatabase.initializing;
    }
    MusicDatabase.initializing = MusicDatabase.doInit();
    return await MusicDatabase.initializing;
  }

  private static async doInit(): Promise<relationalStore.RdbStore> {
    const context: common.Context = MusicContextProvider.getContext();
    const config: relationalStore.StoreConfig = {
      name: MusicConstants.DB_NAME,
      securityLevel: relationalStore.SecurityLevel.S1
    };
    const store: relationalStore.RdbStore = await relationalStore.getRdbStore(context, config);
    await store.executeSql(MusicSql.CREATE_SONGS);
    await store.executeSql(MusicSql.CREATE_PLAYLISTS);
    await store.executeSql(MusicSql.CREATE_PLAYLIST_SONGS);
    await store.executeSql(MusicSql.CREATE_HISTORY);
    await store.executeSql(MusicSql.CREATE_LYRICS);
    await store.executeSql(MusicSql.CREATE_HISTORY_INDEX);
    await store.executeSql(MusicSql.CREATE_RECOMMEND_RESULT);
    await store.executeSql(MusicSql.CREATE_TOKEN_USAGE);
    await store.executeSql(MusicSql.CREATE_TOKEN_USAGE_INDEX);
    await MusicDatabase.ensurePlaylistSortColumn(store);
    MusicDatabase.store = store;
    MusicLogger.info('MusicDatabase', 'database initialized');
    return store;
  }

  /** 老版本库没有 playlists.sort_order：CREATE TABLE IF NOT EXISTS 不会改已有表，这里检测后补列 */
  private static async ensurePlaylistSortColumn(store: relationalStore.RdbStore): Promise<void> {
    const rs = await store.querySql('PRAGMA table_info(playlists)');
    let exists = false;
    while (rs.goToNextRow()) {
      // table_info 列序：cid, name, type, notnull, dflt_value, pk
      if (rs.getString(1) === 'sort_order') {
        exists = true;
        break;
      }
    }
    rs.close();
    if (!exists) {
      await store.executeSql('ALTER TABLE playlists ADD COLUMN sort_order INTEGER DEFAULT 0');
      MusicLogger.info('MusicDatabase', 'migrated playlists.sort_order');
    }
  }
}
