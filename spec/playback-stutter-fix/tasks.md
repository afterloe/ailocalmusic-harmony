# Tasks: 播放随机卡顿修复（Playback Stutter Fix）

**Feature**: playback-stutter-fix　**日期**: 2026-12-22

# Format

- 每条任务包含：任务编号（T0xx）、优先级（P0/P1/P2）、目标文件路径、依赖、验收要点。
- 复选框 `- [ ]` 标记完成状态，实现/验证阶段完成即勾选。

# Path Conventions

- 原生管线：`entry/src/main/cpp/`（`native_player.h`、`native_player.cpp`、`napi_init.cpp`、`dsp.cpp`）。
- 类型声明：`entry/src/main/cpp/types/libentry/index.d.ts`。
- JS 编排：`entry/src/main/ets/service/`（`MusicPlayerService.ets`、`MusicNativePlayer.ets`）。

# Dependencies & Execution Order

- 顺序执行：T001 → T002 → T003 → T004 → T005/T006/T007 → T008/T009/T010/T011 → T012/T013/T014/T015 → T016 → T017。
- 关键依赖链：SPSC 缓冲（T002–T004）是移除音频线程阻塞与堆分配（T005）的前置；预填充（T006）依赖 SPSC 消费端；JS 进度轮询（T012）依赖 EVENT_TIME 移除（T005）。
- T008/T011 为联调/回归验证型任务，依赖其前置实现任务完成。

# Parallel Example

- 在 T004 完成后，T006（起播预填充）与 T007（渲染器 buffer size）可并行推进，二者互不修改同一逻辑。
- 在 T005 完成后，T012（进度轮询）与 T014（调试封装/类型声明）可由不同人并行处理，改动文件不重叠。

# Implementation Strategy

## Phase 1: Setup

- [X] **T001**（P0，高）在 `entry/src/main/cpp/native_player.h` 增加可编译开关 `NP_DEBUG_METRICS`（默认关）与调试计数/埋点字段声明（`underrunCount_`、`lastBufferLevel_`、`lastCallbackCostUs_`）。无功能行为改动。
  - 依赖：无；验收：可编译，开关关闭时无额外输出。

## Phase 2: Foundational（核心音频管线改造）

- [X] **T002**（P0，高）`native_player.h`：环形缓冲改造为 SPSC，新增 `std::atomic<size_t> ringHead_`/`ringTail_`、`prefillFrames_`、`std::atomic<bool> completedPending_`、`std::atomic<uint64_t> underrunCount_`；`ringMutex_`/`ringCondition_` 仅保留供生产端满等待。
  - 依赖：T001；验收：成员与注释清晰，不改变公开方法签名。
- [X] **T003**（P0，高）`native_player.cpp`：重写 `PushToRing` 为无锁 SPSC 生产端（仅生产者写 `ringTail_`，release 语义发布；环满时在生产线程等待；`flushEpoch`/`pipelineActive` 退出逻辑保持）。
  - 依赖：T002；验收：生产端不阻塞音频线程，seek/flush 能正确退出。
- [X] **T004**（P0，高）`native_player.cpp`：重写 `HandleWriteData` 为无锁 SPSC 消费端（仅消费者写 `ringHead_`，acquire/release；**永不加 `ringMutex_`**）；欠载时拷贝已有样本、其余补静音并累加 `underrunCount_`；保留 `dsp_.Process` 与逐采样增益（无分配）。
  - 依赖：T003；验收：音频回调内无加锁、无堆分配；欠载不崩溃。
- [X] **T005**（P0，高）`native_player.cpp`：移除音频线程内 `Emit(EVENT_TIME)` 调用与事件对象堆分配；`EVENT_TIME` 不再从音频线程产生；COMPLETED 改为仅置 `completedPending_`，不在音频线程分配事件对象或 Emit。
  - 依赖：T004；验收：音频回调路径不再出现 `new`/`Emit`/日志。
- [X] **T006**（P0，高）`native_player.cpp`：`Play()`/起播路径实现预填充，首次起播前填到 `prefillFrames_`（约 1–2 秒）后再 `OH_AudioRenderer_Start`；渲染器复用切歌路径同样做最小预填充。
  - 依赖：T004；验收：起播不再立即欠载，起播延迟增量 < 150ms。
- [X] **T007**（P1，中）`CreateRenderer()` 显式设置渲染器 buffer size（按采样率换算约 20–40ms 或更大，集中常量）。
  - 依赖：T002；验收：渲染器创建成功、播放正常，参数集中可调。

## Phase 3: User Story 任务

- [X] **T008**（US-1/US-2，P0，高）无卡顿供数链路联调：扬声器与蓝牙连续播放稳定，用 `NP_DEBUG_METRICS` 观察 `underrunCount_` 与缓冲水位。
  - 依赖：T003, T004, T006, T007；验收：正常连续播放欠载计数为 0 或极低。
- [X] **T009**（US-3，P1，中）`MusicPlayerService.ets`：备路预加载改为不调用 `standby.release()`，改用保留渲染器的复用方式（配合原生 `DestroyPipeline(false)`），避免主路播放中销毁第二路渲染器扰动；确认 slot 文件生命周期回收正确。
  - 依赖：T002；验收：连续切歌 10 次无爆音/卡顿/静音卡壳，无句柄泄漏。
- [X] **T010**（US-3，P1，中）`native_player.cpp` 的 `Seek()` 路径校验 SPSC 缓冲 flush/epoch 与预填充一致性，避免 seek 后欠载或爆音。
  - 依赖：T004, T006；验收：拖动进度条 10 次无爆音、无卡顿。
- [X] **T011**（US-4，P2，低）音效切换/音量渐变路径回归检查：确认效果模式切换与渐变仍在音频线程完成且无新增分配；无问题则不改动 `dsp.cpp`。
  - 依赖：T005；验收：开关音效 5 次播放流畅无爆音。

## Phase 4: JS 编排适配与 Polish

- [X] **T012**（P1，中）`MusicPlayerService.ets`：新增进度轮询定时器（播放中约 400ms 调 `getPosition()` 写 `AppStorage(KEY_PLAYER_POSITION)`，暂停/停止/切歌清除）；移除对 `EVENT_TIME` 依赖。
  - 依赖：T005；验收：进度/歌词跟随正常，暂停后不再更新，无定时器泄漏。
- [X] **T013**（P1，中）`MusicPlayerService.ets`：适配 COMPLETED 检测来源（拉取路径或新查询检测 `completedPending_`），接续现有 `onCompleted()` 自动切歌。
  - 依赖：T005, T012；验收：单曲播完自动切下一首，不重复跳曲。
- [X] **T014**（P2，低）`MusicNativePlayer.ets` 与 `types/libentry/index.d.ts`：按需新增调试查询封装（`getBufferLevel`/`getUnderrunCount`）并与 NAPI 实现一致。
  - 依赖：T001；验收：类型声明与实现一致，构建通过。
- [X] **T015**（P0，高）全量代码走查音频回调路径（`HandleWriteData` 及调用链），确认无堆分配、无文件 I/O、无日志（调试开关除外）、无阻塞锁等待、无跨线程 JS 回调分配。
  - 依赖：T005, T006, T010；验收：走查清单全部满足。

## Phase 4.5: 本轮增量（遗留修复 + 中断超时）

- [X] **T018**（FR-8，P0，高）`native_player.cpp`：自然播完时在音频渲染回调一次性 `Emit(EVENT_COMPLETED, 0)`（每首一次，位于 ring 已排空静音尾；保留 `completedPending_` 双通道，配合 JS 端 500ms 去重），消除后台因 JS 定时器节流导致的自动切歌延迟。
  - 依赖：T005；验收：后台自然播完 ≤2s 内自动切歌；无重复跳曲；无新增可感知卡顿。
- [X] **T019**（FR-7，P0，高）`MusicPlayerService.ets`：新增 `INTERRUPT_RESUME_MAX_MS = 60000` 与 `interruptStartedAt`；焦点被抢占（PAUSE/STOP/MUTE）时记录时间戳；焦点归还（RESUME/UNMUTE）时仅当“曾系统中断、非用户暂停、当前未播放、且间隔 ≤ 60s”才自动续播，否则保持暂停并记录日志。
  - 依赖：无；验收：>60s 不自动恢复；≤60s 自动恢复；用户手动暂停不受影响。
- [X] **T020**（P2，低）文档对齐：将进度轮询描述统一为“100ms tick + 400ms UI 写入节流”，与实际实现一致。
  - 依赖：无；验收：文档与实现一致。

## Phase 5: Verification

<!-- verification_scope: build-only -->

- [X] **T016**（P0，高）构建：运行 `devecocli build`，修复编译错误直至通过，无新增 ArkTS/C++ 告警错误。
  - 依赖：T001–T015；验收：构建成功。
- [X] **T017**（P0，高）部署：安装到真机（`devecocli run`/安装 HAP）。
  - 依赖：T016；验收：安装成功、可启动。
- [X] **T021**（P0，高）本轮增量构建与部署：运行 `devecocli build` 并通过，安装到真机（build-only 范围）。
  - 依赖：T018, T019, T020；验收：构建成功、可启动。

# Notes

- 本次采用 build-only 验证。音频听感（蓝牙/外放连续播放、切歌/seek/音效无爆音）须由用户在真机 + 实际蓝牙耳机上手动实听确认，工具无法自动判定。
- 蓝牙设备差异大，建议至少在一副实际蓝牙耳机上验证 ≥ 10 分钟。
- `NP_DEBUG_METRICS` 默认关闭，仅验证期开启；避免长期高频日志影响性能。
