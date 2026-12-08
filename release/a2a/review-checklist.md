# 小艺智能体审核材料清单

## 基础

- [ ] 智能体名称：`[建议 AI本地音乐播放器]`
- [ ] 分类：娱乐/音乐
- [ ] 简介：本地歌曲查询、推荐、保存推荐
- [ ] 图标 1024×1024 HTTPS
- [ ] 开发者/组织：与 AppGallery 一致
- [ ] AgentID：`[平台实际]`
- [ ] 协议：A2A/端侧智能体
- [ ] 输入/输出模式：text/plain、application/json
- [ ] 版本：1.0.0；minAppVersion：1.0.0

## 技能

- [ ] `local_songs`：示例、输入/输出、artifact
- [ ] `recommend_songs`：示例、本地优先、AI 兜底说明
- [ ] `save_recommendations`：JSON 格式、匹配/去重规则
- [ ] PerceptionSuggest 快捷建议
- [ ] Cancel/错误状态

## 关联应用

- [ ] AppGallery 应用已创建（AppID）
- [ ] 包名：`cn.afterloe.ailocalmusic`
- [ ] 模块：`entry`
- [ ] Ability：`MusicAgentAbility`
- [ ] 关联应用开关已开启
- [ ] 应用/智能体已上架或测试状态
- [ ] 发布证书签名一致
- [ ] AgentID 与 App 内 `agent_config.json` 一致

## 测试与演示

- [ ] 真机测试通过（14 项/见 test-plan）
- [ ] 演示视频 30–60 秒
- [ ] 截图：小艺对话 + App AI 推荐结果
- [ ] 冷启动/无 Key/断网/无歌曲测试
- [ ] 无 ANR/闪退/白屏

## 合规

- [ ] 隐私政策 URL
- [ ] 用户协议 URL
- [ ] 语音由小艺处理、App 不录音说明
- [ ] 本地歌曲元数据返回说明
- [ ] AI 推荐/DeepSeek 可选说明
- [ ] 不上传音频说明
- [ ] 版权说明：仅本地播放
- [ ] AI 生成内容声明
- [ ] 未成年人/年龄分级
- [ ] 联系方式

## 发布后

- [ ] 线上 AgentID/版本记录
- [ ] 小艺真机回归
- [ ] AppGallery 正式包回归
- [ ] 监控崩溃/反馈
