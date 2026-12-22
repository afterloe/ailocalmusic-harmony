# Implementation Plan: 播放随机卡顿修复（Playback Stutter Fix）

**Feature**: playback-stutter-fix　**Branch**: 当前工作分支　**日期**: 2026-12-22

# Summary

消除本地音乐连续播放时"卡一下又继续"的音频断音（蓝牙耳机更明显）。核心思路：把音频渲染写回调改造为严格实时安全（零堆分配、零阻塞锁、无跨线程 JS 回调），把环形缓冲改为无锁 SPSC 结构并增加起播预填充，备路预加载不销毁渲染器以避免扰动在播输出，显式配置缓冲大小提升抗抖动，进度上报改为 JS 低频拉取。不改变播放业务语义、UI 与音效听感，不引入第三方依赖。

# Technical Context

- 语言/框架：C++（Native C++ 音频管线，CMake + NAPI）、ArkTS（JS 编排层）。
- 关键平台 API：`OH_AudioRenderer`（`ohaudio`）、`OH_AVDemuxer`/`OH_AudioCodec`（`multimedia/player_framework`）、`napi_threadsafe_function`。
- 关键源码：`entry/src/main/cpp/native_player.cpp/.h`、`dsp.cpp/.h`、`napi_init.cpp`；`entry/src/main/ets/service/MusicPlayerService.ets`、`MusicNativePlayer.ets`；类型声明 `entry/src/main/cpp/types/libentry/index.d.ts`。
- 构建/验证：`devecocli build`；真机 + 实际蓝牙耳机验证（模拟器不可替代）。
- 现状关键参数：环形缓冲容量 = `sampleRate * 2 * 4`（约 4 秒，int16 立体声）；`EVENT_TIME` 每 300ms 由音频线程 Emit；渲染器未显式设置 buffer size；双管线（主/备 2 路 NativePlayer）用于预加载与交叉淡化切歌。

# Project Structure

改动文件（planned touch points）：
- `entry/src/main/cpp/native_player.h`：新增 SPSC 环形缓冲成员与原子索引、`underrunCount_`、`completedPending_`、缓冲水位/回调耗时埋点字段；调整 `ringMutex_`/`ringCondition_` 使用范围（仅供生产端等待）。
- `entry/src/main/cpp/native_player.cpp`：重写 `PushToRing` 与 `HandleWriteData` 为 SPSC 无锁访问；移除音频线程内的 `Emit(EVENT_TIME)` 与事件对象堆分配；首次起播预填充到目标水位后再 Start；显式设置渲染器 buffer size；COMPLETED 改为原子标志；备路预加载复用渲染器；增加可开关的轻量埋点（欠载计数/水位/回调耗时）。
- `entry/src/main/cpp/napi_init.cpp`：维持低频、非音频线程的事件分发；如需新增查询接口（`getBufferLevel`/`getUnderrunCount`，调试用）在此注册。
- `entry/src/main/ets/service/MusicPlayerService.ets`：进度更新由 `EVENT_TIME` 事件改为低频定时器拉取 `getPosition()`；适配 COMPLETED 检测来源；其余业务语义不变。
- `entry/src/main/ets/service/MusicNativePlayer.ets`：如需新增查询方法封装。
- `entry/src/main/cpp/types/libentry/index.d.ts`：若新增 NAPI 方法需同步声明。
- `entry/src/main/cpp/dsp.cpp/.h`：默认不改；仅在验证确认为卡顿源时优化。

# Research & Decisions

**线程与数据流（目标形态）**
- 解码回调线程（生产 PCM）→ 环形缓冲 → 音频渲染线程（消费 PCM）；JS 主线程仅做控制与低频状态同步。
- 核心原则：音频渲染回调严格实时安全——无堆分配、无文件 I/O、无日志、无阻塞锁等待、无跨线程 JS 回调分配。

**AD-1 实时安全写回调（对应 H1）**
- 移除音频线程内 `Emit(EVENT_TIME)` 的堆分配与加锁：进度改由 JS 低频定时器（约 300–500ms）调用 `getPosition()` 拉取，`getPosition()` 只读原子变量。
- 仅保留低频状态事件（PREPARED/PLAYING/PAUSED/ERROR/INTERRUPT/DEVICE_CHANGE），且均在非音频渲染回调线程触发。
- 完成判定（COMPLETED）：音频线程仅置原子标志 `completedPending_`，不再在音频线程分配事件对象；由 JS 拉取位置或新增查询接口获知，避免音频线程堆分配。

**AD-2 无锁 SPSC 环形缓冲（对应 H2）**
- 环形缓冲改为单生产者单消费者无锁结构：生产（解码回调线程）与消费（音频线程）分别只用原子 head/tail 索引 + 内存屏障，移除音频线程对 `ringMutex_` 的加锁与竞争。
- 生产端满时以条件变量/让出等待（仅生产线程阻塞，绝不阻塞音频线程）；消费端永不等锁。
- 欠载时：先拷贝已有样本、其余补静音，并累加 `underrunCount_`（调试埋点，可开关）。

**AD-3 起播预填充（对应 H2/H4）**
- 首次起播前预解码填充到目标水位（约 1–2 秒）后再 `OH_AudioRenderer_Start`，避免起播即欠载；切歌复用渲染器时新源起播前也做最小预填充。

**AD-4 预加载/渲染器复用去阻塞（对应 H3）**
- 备路预加载不再 `release()` 销毁渲染器：仅 `DestroyPipeline(false)` 复用渲染器，避免主路播放期间创建/销毁第二路 `OH_AudioRenderer` 扰动输出（蓝牙更敏感）。
- 预加载/换源重块尽量错峰，不与起播瞬间重叠，减少主线程阻塞时长。

**AD-5 显式缓冲/时延配置（对应 H4）**
- 为渲染器显式设置合适 buffer size（按采样率换算到约 20–40ms 或更大以提升抗抖动），降低调度抖动导致的欠载；参数集中定义便于调优。

**AD-6 DSP 与增益（对应 FR-6）**
- 保持现有音效算法听感不变；音量渐变继续在音频线程逐采样应用（计算量小、无分配）。

**AD-7 调试埋点**

- 增加 `underrunCount_`、单次回调耗时、缓冲水位等轻量计数，通过可编译开关控制的 `hilog` 输出，用于验证根因。

**AD-8 完成事件后台及时性（本轮，对应 FR-8/遗留 L1）**
- 自然播完时在音频渲染回调中**一次性** `Emit(EVENT_COMPLETED)`（每首最多一次，位于 ring 已排空的静音尾部），配合原有 `completedPending_` 原子标志双通道；事件路径保证后台也能即时处理，JS 轮询仅作兜底；两路通过标志与 500ms 去重避免重复处理。
- 取舍：该一次性 Emit 违反严格实时约束但发生频率极低（每首一次）且处于静音尾，用户不可感知，安全性优于新增常驻原生线程（避免进程退出期线程访问已销毁 NAPI 环境的风险）。

**AD-9 中断超时恢复（本轮，对应 FR-7）**
- 新增 `INTERRUPT_RESUME_MAX_MS = 60000`；焦点被抢占（PAUSE/STOP/MUTE）时记录 `interruptStartedAt`；焦点归还（RESUME/UNMUTE）时仅当“曾系统中断、非用户暂停、当前未播放、且 `Date.now()-interruptStartedAt ≤ 60000`”才自动续播，否则保持暂停并记录日志。

**备选方案与取舍**
- 备选：新增专用原生定时线程上报 TIME——否决，仍向音频路径引入额外线程与复杂度；改 JS 轮询更简单且彻底解耦。
- 备选：整体改用 `AVPlayer`——否决，超出范围且会重写播放能力。

# Data Model

原生 `NativePlayer` 状态字段调整（概念模型，非实现代码）：
- 环形缓冲：`std::vector<int16_t> ringBuffer_`；`std::atomic<size_t> ringHead_`、`ringTail_`（消费/生产各自写）；容量 `ringCapacity_` 保持不变（约 4 秒）。移除音频线程对该缓冲的互斥锁访问。
- `std::atomic<uint64_t> underrunCount_`：欠载次数计数（调试）。
- `std::atomic<bool> completedPending_`：完成标志，替代音频线程内直接 Emit(COMPLETED)。
- 预填充目标：`prefillFrames_`（按采样率由目标毫秒数换算）。
- 埋点：`std::atomic<int64_t> lastCallbackCostUs_`、`std::atomic<size_t> lastBufferLevel_`（调试用）。
- 保留 `ringMutex_`/`ringCondition_` 仅供生产端在 ring 满时等待，不参与音频线程路径。

JS 侧状态模型：
- 进度：由 `MusicPlayerService` 内低频定时器（约 300–500ms）拉取 `player.getPosition()` 后写入 `AppStorage(KEY_PLAYER_POSITION)`；移除对 `EVENT_TIME` 事件的依赖。
- 完成：由拉取路径或新查询接口检测 `completedPending_`，再走现有 `onCompleted()` 流程。

# Contracts & Interfaces

NAPI 接口（`nativePlayer` 对象）变化：
- 现有接口保持不变：`create/setCallback/setSource/prepare/play/pause/stop/release/seek/setVolume/startFade/cancelFade/setEffect/getPosition/getDuration`。
- 事件语义调整：`EVENT_TIME(6)` 不再由音频线程周期性触发（改为 JS 主动 `getPosition()`）；其余事件语义不变。
- 可选新增（调试/验证用，需同步 `index.d.ts`）：`getBufferLevel(): number`、`getUnderrunCount(): number`。
- `getPosition()`：保持返回 `baseMs + consumedFrames*1000/sampleRate`（只读原子），无副作用、可任意线程低频调用。

JS 接口（`MusicNativePlayer`/`MusicPlayerService`）变化：
- `MusicPlayerService` 新增/替换内部"进度轮询定时器"：播放中启动、暂停/停止时清除，仅调用 `getPosition()`。
- 对外方法签名（`play/pause/toggle/seek/next/previous/loadQueue/...`）保持不变，不改变调用方。
- `AppStorage` 键（`KEY_PLAYER_POSITION`、`KEY_PLAYER_IS_PLAYING` 等）保持兼容。
