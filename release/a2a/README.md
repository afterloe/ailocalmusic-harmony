# A2A 目录

- `agent-card.json`：当前工程 AgentCard 的副本（只读参考）。
- `test-plan.md`：真机测试用例。
- `review-checklist.md`：小艺审核材料清单。

**源文件（改这里才生效）：**

`entry/src/main/resources/base/profile/agent_config.json`

## 最短执行顺序

1. 小艺开放平台创建智能体草稿 → 复制平台 **AgentID**。
2. 修改 `agent_config.json`：
   - `agentId` = 平台 AgentID
   - `name` = `AI本地音乐播放器`
   - `iconUrl` / `provider.url` / `documentationUrl` = 真实 HTTPS
   - `provider.organization` = 真实组织
3. 用**发布证书**重新构建 App，安装真机。
4. 小艺平台“关联应用”：
   - 包名 `cn.afterloe.ailocalmusic`
   - 模块 `entry`
   - Ability `MusicAgentAbility`
   - 开启关联
5. 真机测试三个 skill（见 `test-plan.md`）。
6. 提交智能体审核并发布。
7. 从 AppGallery 安装正式包后，再做一次 A2A 回归。

> 当前 App 有“卡在首页”问题，必须先修复；详情见 `../README.md`。
