<div align="center">

# AI 本地音乐播放器 · HarmonyOS

**ArkTS / ArkUI · 本地曲库 · DeepSeek AI 推荐**

</div>

这是「AI 本地音乐播放器」的 HarmonyOS NEXT 原生客户端。项目总览见 [`ailocalmusic`](https://github.com/afterloe/ailocalmusic)，Windows / Linux 桌面端见 [`ailocalmusic-desktop`](https://github.com/afterloe/ailocalmusic-desktop)。

## 截图

| 正在播放 | AI 推荐 | 我的 |
|:---:|:---:|:---:|
| <img src="release/screenshots/final/02-正在播放.png" width="250" alt="正在播放"> | <img src="release/screenshots/final/03-AI推荐.png" width="250" alt="AI 推荐"> | <img src="release/screenshots/final/05-我的.png" width="250" alt="我的"> |

> 截图采集于 2026-12-04（v1.0.0），最新版本在 AI 推荐页入口与底栏有少量调整。截图使用个人测试曲库，歌曲信息仅用于界面展示。

## 功能

- **本地曲库**：授权文件夹后一键扫描，支持 MP3 / FLAC / M4A / AAC / OGG / WAV 等常见格式；自动加载同名 `.lrc` 歌词。
- **播放**：后台播放、进度/音量、顺序/随机/单曲循环、切歌淡入淡出、声浪可视化与歌词滚动。
- **歌单、收藏与历史**：新建/重命名/删除歌单，TXT 多文件导入，收藏与最近 7 天听歌历史。
- **AI 推荐**：把完整曲库发送给 DeepSeek 生成带理由的推荐，流式展示思考过程；10 秒无数据或网络异常自动回退本机推荐；支持数量/主题/排除歌单的个性化，以及导入外部大模型返回的 JSON。
- **音效与主题**：人声增强、环绕声场；四套主题皮肤，明暗模式跟随系统。
- **系统集成**：服务卡片、小艺 A2A 智能体扩展（Agent Extension）、备份扩展。
- **数据本地化**：曲库、歌词、歌单与历史保存在本机 RDB；音频不会上传。

## 工程结构

```text
AppScope/                         应用级配置与图标
entry/src/main/ets/
  pages/                          页面入口
  view/                           页面与 UI 组件
  viewmodel/                      状态与业务编排
  service/                        扫描、播放、歌词、AI 推荐、卡片、A2A
  db/                             RDB 数据库与 DAO
  model/                          数据模型
  agentextability/                小艺 A2A 智能体扩展
  entryformability/               服务卡片扩展
  entrybackupability/             备份扩展
entry/src/main/resources/         字符串、媒体资源与配置
release/                          上架材料、隐私模板、签名说明、截图
```

## 环境与构建

- DevEco Studio（HarmonyOS NEXT）
- 兼容 SDK：`6.1.1(24)`；目标 SDK：`26.0.1`
- 运行时无第三方 JS 依赖；AI 通过 HTTPS 调用 DeepSeek

构建步骤：

1. 用 DevEco Studio 打开本目录。
2. 配置签名（本地调试可使用自动签名；发布签名见 [`release/03-Release签名与构建.md`](release/03-Release签名与构建.md)）。
3. `Build > Build Hap(s)/APP(s)` 生成安装包。

签名证书、私钥与密码（`signing/`、`.sign/`、`local.properties` 等）已加入 `.gitignore`，不会提交到仓库。签名后的 `.hap` / `.app` 也不进入仓库，请在本地或 GitHub Releases 发布。

## 发布材料

`release/` 目录包含 AppGallery 上架步骤、小艺 A2A 智能体说明、隐私政策/用户协议模板、权限与数据安全说明、发布前自检清单，以及商店截图和图标资源。商店截图规格与采集注意事项见 [`release/screenshots/README.md`](release/screenshots/README.md)。

权限声明：

- `ohos.permission.INTERNET`：调用 DeepSeek AI 推荐
- `ohos.permission.KEEP_BACKGROUND_RUNNING`：后台播放
- `ohos.permission.FILE_ACCESS_PERSIST`：持久化用户授权的音乐目录

## 相关仓库

| 仓库 | 说明 |
|---|---|
| [`ailocalmusic`](https://github.com/afterloe/ailocalmusic) | 项目总览、截图与发布入口 |
| [`ailocalmusic-desktop`](https://github.com/afterloe/ailocalmusic-desktop) | Windows / Linux 桌面客户端 |
| **本仓库** | HarmonyOS NEXT 客户端 |

## 说明

- 个人自用项目，非商业发行；未附带开源许可证。
- 上架相关文档与隐私模板仅供参考，请按实际开发者信息与平台要求修改。
- AI 生成内容仅供参考，使用时请遵守对应模型服务商的条款。
