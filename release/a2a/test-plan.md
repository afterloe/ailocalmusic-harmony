# A2A 真机测试计划

> 测试包必须是**发布证书签名的 release 包**；调试证书可能导致关联/授权失败。  
> 当前 App 有“卡在首页”问题，先修复再执行本计划。

## 环境

- 设备：`[机型/序列号]`
- 系统：`[HarmonyOS 版本]`
- 小艺版本：`[版本]`
- 应用：`cn.afterloe.ailocalmusic` / `1.0.0`
- 智能体 AgentID：`[平台实际 AgentID]`
- 是否已关联应用：`[是/否]`

## 用例

| # | 场景 | 操作 | 预期 | 结果 |
|---|---|---|---|---|
| 1 | 启动 Agent | 安装 App，打开一次，杀进程，再让小艺调用 | 日志 `onCreate/agentCard=ok/A2A server created` | [ ] |
| 2 | 本地歌曲 | 说“我本地有哪些歌” | 返回 `local-songs` JSON，数量正确，不崩溃 | [ ] |
| 3 | 推荐 | 说“根据我的口味推荐 20 首歌” | 返回 `recommendations`，AI 推荐页出现结果 | [ ] |
| 4 | 保存 | 发送含 items 的 JSON/说“保存到 AI 推荐” | SQLite 写入，去重，匹配失败项跳过 | [ ] |
| 5 | 快捷建议 | 触发 PerceptionSuggest | 返回三个 chip | [ ] |
| 6 | 取消 | 执行中说“取消” | 状态 CANCELED | [ ] |
| 7 | 无歌曲 | 空曲库调用 | 友好失败/提示，不崩溃 | [ ] |
| 8 | 无 Key | 未配置 DeepSeek | 本地推荐可用，不请求外网 AI | [ ] |
| 9 | 断网 | 关网调用推荐/保存 | 本地推荐/保存可用；不崩溃 | [ ] |
| 10 | 冷启动 | App 未运行，直接对小艺说 | 能拉起 Agent，DB 可用 | [ ] |
| 11 | 应用未关联 | 平台未关联/未发布 | 提示未授权；按 `02` 修复 | [ ] |
| 12 | 卡片联动 | 推荐后看卡片 | 迷你卡片更新当前歌曲；AI 推荐卡片正常 | [ ] |
| 13 | 重复调用 | 连续两次推荐 | 不重复启动/不崩溃 | [ ] |
| 14 | 大曲库 | 1000+ 首 | 返回时间可接受，不 ANR | [ ] |

## 日志检查

```powershell
hdc shell hilog -r
hdc shell hilog | Select-String "MusicAgentAbility|A2A server|agentCard|agent db"
```

通过标准：

- `agentCard=ok`
- `A2A server created`
- `agent db ready`
- 无 `create A2A server failed`
- 无 JS crash/ANR

## 推荐语句

- “我本地有哪些歌”
- “列出我的本地歌曲”
- “根据我的口味推荐 20 首歌”
- “小艺帮我推荐点歌”
- “换一批新鲜的推荐”
- “把这 10 首歌保存到 AI 推荐”
- “取消”

## 结果记录

- 通过：`[数量]/14`
- 阻塞问题：`[填写]`
- 截图/录屏：`[路径]`
- 测试人/日期：`[填写]`
