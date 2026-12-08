# 当前工程发布信息（核对用）

| 项 | 当前值 | 发布前动作 |
|---|---|---|
| 应用名称 | AI本地音乐播放器 | 与商店/智能体统一 |
| 包名 | cn.afterloe.ailocalmusic | 不要改（已上架后不可改） |
| versionName | 1.0.0 | 按版本计划 |
| versionCode | 1000000 | 每次提交递增 |
| vendor | AILocalMusic | 已完成 |
| compatibleSdkVersion | 6.1.1(24) | 确认发布 API |
| targetSdkVersion | 26.0.1 | 确认发布 API |
| 设备 | phone | 与商店一致 |
| 图标 | $media:layered_image | 已合成 `app_icon_1024_square.png` / 圆角展示图 |
| 应用标签 | $string:app_name = AI本地音乐播放器 | 与商店一致 |

## 构建快照（2026-12-07 最新）

| 项 | 值 |
|---|---|
| 构建时间 | 2026-12-07 10:37（Release 签名，`verify-app` 通过） |
| 发布 `.app` | `release/artifacts/AI本地音乐播放器-1.0.0-release-signed.app` |
| `.app` 大小/SHA-256 | 1,088,388 bytes / `B1FAED18EF456B554C65509A851924FF1B14C6048F21F27D939D62FC5648B579` |
| 发布 `.hap` | `release/artifacts/AI本地音乐播放器-1.0.0-release-signed.hap` |
| `.hap` 大小/SHA-256 | 2,464,372 bytes / `92CD143FAAC0135F0B92110828AD7EF936D236310A2108E73B5B23538286791A` |
| 初始封版快照（历史） | `release/artifacts/entry-default-unsigned.hap`（2026-12-04，3,303,194 bytes） |

## Ability / Extension

| 名称 | 类型 | 说明 |
|---|---|---|
| EntryAbility | UIAbility | 主界面；`backgroundModes: audioPlayback`；导出 |
| EntryBackupAbility | backup | 备份扩展；不导出 |
| MusicAgentAbility | agent | 小艺 A2A Server；导出；metadata `ohos.extension.agent` |
| MusicFormAbility | form | 迷你播放器/AI 推荐卡片；metadata `ohos.extension.form` |

## 权限

| 权限 | 用途 |
|---|---|
| ohos.permission.INTERNET | 可选 AI 推荐、A2A |
| ohos.permission.KEEP_BACKGROUND_RUNNING | 后台播放、卡片控制 |
| ohos.permission.FILE_ACCESS_PERSIST | 保留用户选择的音乐文件/目录 |

## A2A

| 项 | 当前值 | 发布前动作 |
|---|---|---|
| agentId | cn.afterloe.ailocalmusic.music | **替换为小艺平台实际 AgentID** |
| name | AI本地音乐 | 建议改为 AI本地音乐播放器 |
| version | 1.0.0 | 与 App 版本对齐 |
| minAppVersion | 1.0.0 | 与 App 版本对齐 |
| iconUrl | developer.huawei.com 占位 | 真实 HTTPS 图标 |
| provider.organization | AILocalMusic | 真实组织 |
| provider.url | developer.huawei.com 占位 | 真实 HTTPS |
| documentationUrl | developer.huawei.com 占位 | 真实 HTTPS 说明页 |
| category | 娱乐 | 与平台类目一致；如需英文用 entertainment |
| skills | local_songs / recommend_songs / save_recommendations | 与平台/代码一致 |

## 数据存储

- SQLite：歌曲、歌单、播放记录、AI 推荐结果、设置等。
- Preferences：应用设置/卡片数据。
- 文件：卡片 formId（`filesDir/music_card_forms.json`，供 UIAbility 与 FormExtension 跨进程共享）。
- AssetStore：DeepSeek API Key（用户配置）。
- 音频文件：用户设备原位置，不上传。
