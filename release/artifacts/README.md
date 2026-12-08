# 构建产物说明

## entry-default-unsigned.hap（封版快照）

- 来源：当前工程的 debug 构建产物（未签名），已随 1.0.0 封版更新。
- 更新时间：2026-12-04 17:00:36
- 大小：3,303,194 bytes
- SHA-256：`9C5CE05DB1DA2ABF22D2885721728A06F5F11EC5AB5446B614EA90F5D0FFBB7F`
- 用途：仅用于对照/内部检查。
- **不能上传 AppGallery，也不能作为小艺 A2A 真机测试的发布包。**
- 正式包必须使用 AGC 发布证书/Profile 重新构建。

## 已生成的发布签名包（2026-12-07 10:37 重新构建）

> 本次重新构建包含：2026-12-05 周末回归修复（歌单/推荐队列替换、歌单批量管理与加歌、重命名时序、原生淡入淡出、播放历史去重）、推荐 10 秒无进展本地兜底、深色模式启动/回前台修复、迷你播放器补全、底栏“AI推荐”入口与迷你播放器自动展开播放列表、听歌历史即时刷新与播放次数稳定、播放列表面板播放模式统一、歌单“文件导入”（多选 TXT、多种行格式），以及 AI 推荐“提示词 + 完整曲库文件”统一链路：内部 DeepSeek 把同一份曲库文件内容放进请求，外部模型保存为 TXT 作为附件；取消候选池裁剪，除个性化排除外包含全部本地曲库；`agent_config.json` 修复已在上一版包含。`verify-app` 对 `.app` 和 `.hap` 均校验通过。

- AppGallery 上传优先使用 `.app`：
  - `AI本地音乐播放器-1.0.0-release-signed.app`
  - 大小：1,088,388 bytes
  - SHA-256：`B1FAED18EF456B554C65509A851924FF1B14C6048F21F27D939D62FC5648B579`
  - 结构：`pac.json` + `pack.info` + `entry-default.hap`，且 **APP 包本身已用发布证书 + Profile 签名**
  - Profile 已包含 ACL：`ohos.permission.FILE_ACCESS_PERSIST`
  - `verify-app` 校验通过
- 已签名的 HAP（备用/真机测试）：
  - `AI本地音乐播放器-1.0.0-release-signed.hap`
  - 大小：2,464,372 bytes
  - SHA-256：`92CD143FAAC0135F0B92110828AD7EF936D236310A2108E73B5B23538286791A`

> 注意：`release/artifacts/Projects-default-signed.app` 是 2026-12-04 17:48 的旧包（1,052,820 bytes），不在发布清单内，建议确认后删除，避免误传。

签名材料：

- 发布证书：`release/签名请求/AI本地音乐播放器发布证书.cer`
- Profile：`release/签名请求/AI本地音乐播放器_ReleaseRelease.p7b`
- CSR：`release/签名请求/ailocalmusic-release.csr`
- 密钥库：`D:\Projects\signing\ailocalmusic-release.p12`（**不要上传/提交**）

## 正式 Release 包

按 `03-Release签名与构建.md` 生成：

```text
entry/build/default/outputs/default/entry-default-signed.app
```

或按 AGC 要求上传 `.hap`：

```text
entry/build/default/outputs/default/entry-default-signed.hap
```

## 上传前

- [ ] 使用发布证书（不是自动调试签名）
- [ ] `versionCode` 已递增
- [ ] `vendor`/`agent_config` 已改
- [ ] 真机安装/启动/播放/卡片/A2A 测试通过
- [ ] 没有把 `.p12/.cer/.p7b/密码` 放进本目录
