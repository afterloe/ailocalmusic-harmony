# A2A Agent Skills（平台配置对照）

## 1. 获取本地歌曲

- id：`local_songs`
- 名称：获取本地歌曲
- 输入：`text/plain`
- 输出：`application/json`
- 示例：
  - 我本地有哪些歌
  - 列出我的本地歌曲
  - 读取我的本地歌单
- 返回：`local-songs` artifact
  ```json
  {
    "total": 1099,
    "items": [
      {
        "id": 1,
        "title": "歌曲名",
        "artist": "歌手",
        "album": "专辑",
        "duration": 240000,
        "favorite": false,
        "playCount": 3
      }
    ]
  }
  ```

## 2. 推荐歌曲

- id：`recommend_songs`
- 名称：推荐歌曲
- 输入：`text/plain`
- 输出：`application/json`、`text/plain`
- 示例：
  - 根据我的口味推荐20首歌
  - 小艺帮我推荐点歌
  - 换一批新鲜的推荐
- 行为：
  - 优先 `MusicRecommendationService.recommendLocal`
  - 失败再 `recommend`（可能调用 DeepSeek）
  - 写入 SQLite（AI 推荐）
  - 返回 `recommendations` artifact
- 返回：
  ```json
  {
    "summary": "小艺根据你的听歌偏好挑选了这些本地歌曲",
    "provider": "小艺",
    "items": [
      { "songId": 1, "title": "歌曲名", "artist": "歌手", "album": "专辑", "reason": "你常听" }
    ]
  }
  ```

## 3. 保存推荐

- id：`save_recommendations`
- 名称：保存推荐
- 输入：`application/json`、`text/plain`
- 输出：`text/plain`、`application/json`
- 示例：
  - 把这10首歌保存到AI推荐
  - 写入推荐结果
- 输入 JSON：
  ```json
  {
    "summary": "小艺为你保存的推荐",
    "provider": "小艺",
    "items": [
      { "songId": 1, "reason": "你常听" },
      { "title": "歌曲名", "artist": "歌手", "reason": "相似风格" }
    ]
  }
  ```
- 匹配规则：`songId` 优先；否则 `title` + `artist`；匹配不到跳过；去重。
- 结果：写入 SQLite；返回完成状态。

## 4. 快捷建议（PerceptionSuggest）

返回三个 chip：

- 推荐 20 首歌 → “根据我的听歌偏好推荐20首歌”
- 我的本地歌曲 → “列出我的本地歌曲”
- 换一批新鲜推荐 → “推荐一些我最近没怎么听过的歌”

## 5. 状态与取消

- Execute 开始：WORKING
- 完成：COMPLETED + 文本状态
- 失败：FAILED + 错误文本
- Cancel：CANCELED

> 平台侧 skill id 必须与上述 id 完全一致；代码会优先读取 metadata 中的 skill id。
