# Release 签名与构建

> 目标：产出可上传 AppGallery、可用于小艺 A2A 真机测试的**发布证书签名包**。  
> 代码助手无法生成你的发布证书/Profile，也不能代替开发者账号完成签名。

## 1. 当前工程信息

| 项 | 值 |
|---|---|
| 包名 | `cn.afterloe.ailocalmusic` |
| versionName | `1.0.0` |
| versionCode | `1000000` |
| compatibleSdkVersion | `6.1.1(24)` |
| targetSdkVersion | `26.0.1` |
| 设备 | phone |
| 主 Ability | EntryAbility |
| 扩展 | MusicAgentAbility（agent）、MusicFormAbility（form） |

配置文件：

- `AppScope/app.json5`
- `build-profile.json5`
- `entry/src/main/module.json5`

## 2. 在 AGC 创建发布证书/Profile

1. 登录 AppGallery Connect。
2. 进入“证书、APP ID 和 Profile”。
3. 创建发布证书：
   - 生成/上传密钥（.p12），设置密码；
   - 下载发布证书（.cer）。
4. 创建 Profile：
   - 类型：发布；
   - 绑定包名 `cn.afterloe.ailocalmusic`；
   - 选择发布证书；
   - 下载 `.p7b`。
5. 妥善保管：
   - `.p12`、`.cer`、`.p7b`、密码；
   - 不要提交到 Git，不要放进 `release/`。

## 3. 在 DevEco Studio 配置签名

1. File → Project Structure → Signing Configs。
2. 取消“Automatically generate signature”。
3. 选择：
   - Store file：发布 `.p12`
   - Store password
   - Key alias / Key password
   - Profile file：发布 `.p7b`
   - Certpath：发布 `.cer`
4. 应用到 `default` 产品。
5. 确认 `build-profile.json5` 的 `signingConfig` 指向发布配置。
6. 不要使用调试证书做上架包。

## 4. 修改发布元数据

提交前检查：

```text
AppScope/app.json5
  vendor: AILocalMusic（已完成）
  versionCode / versionName

AppScope/resources/base/element/string.json
  app_name: AI本地音乐播放器

entry/src/main/resources/base/profile/agent_config.json
  agentId / iconUrl / provider.url / documentationUrl / name
```

A2A 的 `agentId` 必须是小艺开放平台实际 AgentID，见 `02-小艺A2A上架步骤.md`。

## 5. Release 构建

### 方式 A：DevEco Studio

1. Build → Build Hap(s)/APP(s) → Build APP(s)。
2. 选择 release。
3. 等待构建完成。

### 方式 B：devecocli

```powershell
$env:PATH = "E:\DevEco Studio\tools\node;" + $env:PATH
devecocli build --build-mode release --assemble-type assembleApp
```

如果需要 HAP：

```powershell
devecocli build --build-mode release --assemble-type assembleHap
```

产物通常在：

```text
entry/build/default/outputs/default/entry-default-signed.app
entry/build/default/outputs/default/entry-default-signed.hap
```

## 6. 验证签名包

1. 安装到真机：

```powershell
hdc install -r entry/build/default/outputs/default/entry-default-signed.hap
```

2. 启动：

```powershell
hdc shell aa start -a EntryAbility -b cn.afterloe.ailocalmusic
```

3. 检查：
   - 冷启动/热启动不卡首页；
   - 本地音乐扫描/导入；
   - 播放/暂停/后台/通知；
   - 两张卡片；
   - A2A `MusicAgentAbility` 日志；
   - AI 推荐写入 SQLite。

4. 若安装失败：
   - 签名证书/Profile 与包名不匹配；
   - Profile 类型不是发布/设备未加入；
   - 设备已有同包名不同签名应用，先卸载；
   - `versionCode` 冲突。

## 7. 上传 AppGallery

1. AGC → 应用 → 分发 → 版本 → 新建版本。
2. 上传 `.app`（优先）或按平台要求上传 `.hap`。
3. 填写版本说明、隐私、权限、AI/A2A 声明。
4. 先邀请测试；通过后再正式审核。

## 8. 小艺 A2A 对签名的要求

- A2A 真机测试/发布建议使用**发布证书**签名的包；
- 调试证书包可能无法通过“关联应用/授权”校验；
- 平台关联应用时填写的包名、AppID、版本、签名信息必须与安装包一致；
- 如果更换证书或包名，需要重新关联/更新智能体。

## 9. 当前 `artifacts/entry-default-unsigned.hap`

- 1.0.0 封版快照，更新时间 2026-12-04 17:00:36，大小 3,303,194 bytes；
- SHA-256：`9C5CE05DB1DA2ABF22D2885721728A06F5F11EC5AB5446B614EA90F5D0FFBB7F`；
- 这是**未签名**构建产物，仅用于对照/内部检查；
- 不能上传 AppGallery，也不能作为 A2A 真机测试的发布包；
- 正式包请按本文件重新构建并签名。

## 10. 已生成的正式签名包

- `release/artifacts/AI本地音乐播放器-1.0.0-release-signed.app`（优先上传 AppGallery）
- `release/artifacts/AI本地音乐播放器-1.0.0-release-signed.hap`（备用/真机测试）
- 已使用 `release/签名请求/AI本地音乐播放器发布证书.cer` 与 `AI本地音乐播放器_ReleaseRelease.p7b` 签名。
- 密钥库在 `D:\Projects\signing\ailocalmusic-release.p12`，不要上传/提交。

## 10. 发布前再次确认

- [x] `vendor` 已改为 `AILocalMusic`
- [ ] `versionCode` 已递增
- [ ] `agent_config.agentId` 是平台实际 AgentID
- [ ] `iconUrl`/`documentationUrl`/`provider.url` 是真实 HTTPS
- [ ] 使用发布证书
- [ ] release 包冷启动不卡首页
- [ ] 隐私政策/用户协议 URL 可访问
- [ ] 没有把证书/密码/API Key 打进仓库
