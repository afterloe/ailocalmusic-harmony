# AI本地音乐播放器 — 上架发布包

> 本目录是**发布准备材料**，不是已经可以提交的商店包。  
> 应用商城（AppGallery）与小艺开放平台的正式提交都需要开发者账号、实名认证、发布证书、隐私政策 URL 和人工审核，无法由代码助手代替点击提交。

## 初始封版信息（2026-12-04）

- 版本：`1.0.0 (1000000)`。
- 初始封版构建：`devecocli build` 成功（2026-12-04 17:00:36）；初始未签名快照保留在 `artifacts/entry-default-unsigned.hap`。
- 初始封版快照 SHA-256：`9C5CE05DB1DA2ABF22D2885721728A06F5F11EC5AB5446B614EA90F5D0FFBB7F`。
- **最新重新构建：2026-12-07 10:37（含 12-05/07 全部修复）**，发布签名包：`artifacts/AI本地音乐播放器-1.0.0-release-signed.app` 和 `...-signed.hap`；大小/SHA-256 见 `artifacts/README.md`。
- 本版修复：启动卡加载页、推荐页旧数据空字段导致切 Tab JSCrash、卡片生成防重入/状态机、AI 推荐失败自动回退本机推荐；按最终 UI 移除设置页“服务卡片”入口。
- 仍待外部流程完成：小艺 AgentID/URL 回写、商店截图重采、AppGallery 与小艺审核提交；发布证书签名 `.app`/`.hap` 已生成。

## 2026-12-05/07 回归修复

- 歌单：歌单播放/推荐新结果改为替换播放队列；歌单详情新增“＋从曲库添加歌曲”和批量管理（全选/移除）；修复重命名时目标歌单 id 取旧值。
- 播放：切歌先淡出旧歌再换源，淡入淡出改到原生音频线程逐采样执行；播放历史只在真正出声时记录一次，切歌不再重复计数。
- 推荐：DeepSeek 流式请求连续 10 秒完全收不到任何数据（think/正文/心跳等）时才取消请求并走本机智能推荐；只要有任意返回就继续等待，不再等到 120/180 秒 readTimeout。
- 深色模式：恢复“跟随系统”改到页面 loadContent 完成回调；回前台发现颜色模式变化时主动对齐并重设系统栏；配置回调里的窗口更新改为延迟到 UI 上下文并去重，修复夜间切白天后应用仍深色或概率假死。
- 迷你播放器：歌单详情/播放队列常驻底部，底部安全区与首页对齐；歌单列表里的当前曲显示“播放中/已暂停”，不用再猜歌曲是否在播放。
- 底栏导航：在“歌单”和“我的”之间新增“AI推荐”入口；点击迷你播放器进入播放页会自动展开播放列表，底栏右侧唱片入口保持只进播放页。
- 听歌历史：修正“按时间/按次数”切换只改状态不刷新列表的问题；切换排序后立即重排，并避免点排序标签时误触发卡片收起。
- 听歌历史（补充）：分组计数改为克隆条目，切换排序不再把播放次数重复累加；展开/切排序会重新查库，刚播放的歌曲会立即出现在“今天”里；播放后“常听歌手/已听次数”概览也同步刷新。
- 播放列表：面板顶部的“随机播放”原来是一个快捷按钮而非模式状态，容易和播放页的顺序模式矛盾；改为显示“播放模式：顺序/随机/单曲循环”，点击与播放页模式按钮同步切换。
- 歌单导入：按钮改为“文件导入”，支持一次选择多个 TXT；每个文件生成一个独立歌单。行格式支持“歌名 - 歌手”“歌手 - 歌名”“歌名<tab>歌手”“歌名 歌手”、无空格/全角横线/下划线/竖线、带序号与尾部时长等；无匹配的文件会跳过并提示。
- AI 推荐：原“定制”按钮改为“个性化”；右上角改为“导入”入口。内部 DeepSeek 和外部模型共用同一套“提示词 + 完整曲库文件”：外部把曲库保存为 TXT 作为附件上传，内部把同一文件内容放进请求；取消 120~400 首候选池裁剪，除个性化排除外包含全部本地曲库。模型返回的 JSON 可粘贴或从文件导入，匹配本地曲库后写入 AI 推荐。
- 发布签名包已按以上修改重新构建，见 `artifacts/README.md`（2026-12-07 10:37，`verify-app` 通过）。

## 启动卡加载：已修复

> DFX 结论：启动 `pages/Index` 时静态 import 链把 `@kit.AgentFrameworkKit` 拉进首帧，加载原生模块时 `libdeviceinfo_ndk.z.so` 在 `default` 命名空间解析失败，主线程 SIGTRAP，表现为长时间卡加载页。  
> 已从 `Index → RecommendPage / SettingsPage` 启动链移除 `@kit.AgentFrameworkKit` 和 `MusicXiaoyiService` 静态引用；A2A 服务端 `MusicAgentAbility` 保留在独立扩展进程。冷启动已验证可进入曲库首页。

这意味着：应用内不再显示“用小艺推荐”客户端按钮，设置里不再填写小艺智能体 ID；**小艺 A2A 仍通过系统小艺调用应用的服务端智能体**。发布前请再冷启动回归 3 次，并验证 A2A 服务端真机调用。

## 这个文件夹里有什么

| 路径 | 用途 |
|---|---|
| `01-AppGallery上架步骤.md` | 华为应用市场（AppGallery）从创建应用到提交审核的步骤 |
| `02-小艺A2A上架步骤.md` | **重点**：小艺开放平台 A2A 智能体创建、关联应用、测试、审核、发布 |
| `03-Release签名与构建.md` | 发布证书、Profile、Release 构建与安装验证 |
| `04-隐私政策与用户协议模板.md` | 可直接改成正式文本的隐私政策/用户协议模板 |
| `05-权限与数据安全说明.md` | 权限用途、数据流、第三方 AI/A2A 说明、数据安全表 |
| `06-上架材料与文案.md` | 应用名称、简介、关键词、年龄分级、截图要求、版权/AI 声明 |
| `07-发布前自检清单.md` | 提交前逐项打勾，避免常见拒审 |
| `metadata/app-info.md` | 当前工程的实际包名、版本、权限、扩展能力清单 |
| `metadata/agent-card.json` | A2A AgentCard 参考副本（源文件在工程内） |
| `metadata/agent-skills.md` | 三个 A2A skill 的 ID、示例、输入输出 |
| `a2a/test-plan.md` | A2A 真机测试用例与日志检查 |
| `a2a/review-checklist.md` | 小艺智能体审核材料清单 |
| `config-samples/` | 当前 module/agent/form/build 配置副本，便于对照 |
| `artifacts/entry-default-unsigned.hap` | **未签名**构建产物，仅作参考，不能上架 |
| `assets/icon/` | 已合成好的应用图标（1024 方形/圆角展示图/512/216）+ 分层源文件 |
| `screenshots/drafts/` | 内部草稿截图，含系统界面和测试歌曲，**不可直接作为商店截图** |
| `screenshots/final/` | 3 张已按 9:16/1080×1920 处理（正在播放/AI推荐/我的）；采集于旧 UI，**提交前需重采**；生成脚本 `make_store_shots.py` |

## 推荐执行顺序

1. **先修 P0**：解决“卡在首页”，真机冷启动/热启动各 3 次通过。
2. **确定发布身份**：开发者名称、应用名称、包名 `cn.afterloe.ailocalmusic`、版本 `1.0.0 (1000000)`。
3. **AppGallery 创建应用**：拿到 AppID；创建发布证书和 Profile（见 03）。
4. **小艺开放平台创建智能体草稿**：拿到平台 **AgentID**（不是随便写的 `cn.afterloe.ailocalmusic.music`）。
5. **回写 AgentID/URL/名称**：修改 `entry/src/main/resources/base/profile/agent_config.json`，重新构建。
6. **Release 构建**：使用发布证书签名，真机安装测试（邀请测试/真机测试）。
7. **AppGallery 提交**：先邀请测试或直接提审；A2A 智能体关联应用需要应用在 AppGallery 可被识别。
8. **小艺 A2A 提交审核**：关联应用、测试 skills、提交 Agent 审核。
9. **发布后回归**：从 AppGallery 安装正式包，再走一次 A2A 全链路。

> 顺序说明：小艺平台需要“关联应用”，而关联应用需要 AppGallery 的包名/AppID/签名信息。因此通常是**应用先上架或进入测试**，智能体再完成关联与发布；如果平台允许草稿关联，可先创建 Agent 草稿拿 AgentID，回写后再发布应用。

## 必须先改的占位符（否则大概率拒审/关联失败）

> 已完成：`vendor` 已改为 **AILocalMusic**，无需再改。应用图标已合成到 `assets/icon/`，无需自己合并。

| 位置 | 当前值 | 必须改成 |
|---|---|---|
| `agent_config.json` → `agentId` | `cn.afterloe.ailocalmusic.music` | **小艺开放平台实际 AgentID** |
| `agent_config.json` → `iconUrl` | `https://developer.huawei.com/.../logo.png` | 真实 HTTPS 图标（1024×1024 PNG） |
| `agent_config.json` → `provider.url` | `https://developer.huawei.com/...` | 真实 HTTPS 官网/主页 |
| `agent_config.json` → `documentationUrl` | `https://developer.huawei.com/...` | 真实 HTTPS 使用说明页 |
| `agent_config.json` → `provider.organization` | `AILocalMusic` | 真实开发者/组织名称 |
| `agent_config.json` → `name` | `AI本地音乐` | 建议与商店应用名一致：`AI本地音乐播放器` |
| 隐私政策/用户协议 | 无 | 托管到公网 HTTPS，填入 AGC 和小艺平台 |
| 商店截图 | `screenshots/final/` 3 张（9:16，旧 UI） | 必须用 2026-12-07 之后的新包重采（个性化/导入/底栏/播放器已变），补到 4–5 张，royalty-free 曲库，去掉版权歌曲名 |

## 不能自动完成的部分

- AppGallery 开发者实名、应用创建、证书/Profile 申请、提交审核、隐私政策审核。
- 小艺开放平台的智能体创建、AgentID 分配、关联应用授权、真机测试、审核发布。
- 发布证书 `.p12/.cer/.p7b` 的生成与保管。
- 版权/内容合规、AI 生成内容声明、隐私政策法律审核。

## 当前工程事实（便于核对）

- 包名：`cn.afterloe.ailocalmusic`
- vendor：`AILocalMusic`
- 版本：`1.0.0` / `versionCode 1000000`
- 设备：`phone`
- 兼容 SDK：`6.1.1(24)`，目标 SDK：`26.0.1`
- 主 Ability：`EntryAbility`（`backgroundModes: audioPlayback`）
- 扩展：`EntryBackupAbility`、`MusicAgentAbility`（type=agent）、`MusicFormAbility`（type=form，两个卡片）
- 权限：`ohos.permission.INTERNET`、`ohos.permission.KEEP_BACKGROUND_RUNNING`、`ohos.permission.FILE_ACCESS_PERSIST`
- 运行时依赖：无第三方 JS 运行时依赖；AI 通过 HTTPS 调用 DeepSeek（用户自行配置 Key），A2A 通过系统 Agent Framework Kit。
