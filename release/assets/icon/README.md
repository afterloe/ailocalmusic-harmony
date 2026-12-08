# 应用图标（已合成）

无需再自己合并 foreground/background。

| 文件 | 用途 |
|---|---|
| `app_icon_1024_square.png` | **AppGallery 上传 / 小艺 A2A iconUrl 上传**（1024×1024，方形，商店/平台自行加圆角） |
| `app_icon_1024_rounded.png` | 圆角/蒙层后的展示效果图（预览、宣传、内部使用） |
| `app_icon_512_rounded.png` | 512 展示尺寸 |
| `app_icon_216_rounded.png` | 216 小尺寸预览 |
| `foreground.png` | 分层图标前景（源文件） |
| `background.png` | 分层图标背景（源文件） |
| `layered_image.json` | HarmonyOS 分层图标配置 |

## 使用建议

- **AppGallery 应用图标**：上传 `app_icon_1024_square.png`。
- **小艺 A2A Agent 图标**：把 `app_icon_1024_square.png` 传到可公开访问的 HTTPS 图床，把 URL 填到 `agent_config.json` 的 `iconUrl`。
- **应用内/系统桌面**：继续使用 `layered_image`（foreground + background），系统会自动应用圆角/蒙层。
- `app_icon_1024_rounded.png` 是显示效果预览，不建议作为 AppGallery 上传源（商店会自己加遮罩，重复圆角可能不自然）。

## 源文件

`foreground.png` 和 `background.png` 是 1024×1024 ARGB；不要删除，否则应用内分层图标失效。
