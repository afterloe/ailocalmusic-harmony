#ifndef AILOCALMUSIC_NATIVE_PLAYER_H
#define AILOCALMUSIC_NATIVE_PLAYER_H

#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <functional>
#include <mutex>
#include <vector>

// 调试埋点开关：默认关闭。开启后音频线程会输出欠载/缓冲水位/回调耗时日志，仅供验证期使用，
// 长期开启会带来高频日志开销。关闭时相关埋点字段不产生任何额外行为。
#ifndef NP_DEBUG_METRICS
#define NP_DEBUG_METRICS 0
#endif

#include <multimedia/player_framework/native_avbuffer.h>
#include <multimedia/player_framework/native_avcodec_audiocodec.h>
#include <multimedia/player_framework/native_avcodec_base.h>
#include <multimedia/player_framework/native_avdemuxer.h>
#include <multimedia/player_framework/native_avformat.h>
#include <multimedia/player_framework/native_avsource.h>
#include <ohaudio/native_audiorenderer.h>
#include <ohaudio/native_audiostreambuilder.h>

#include "dsp.h"

enum PlayerEvent {
    EVENT_PREPARED = 1,
    EVENT_PLAYING = 2,
    EVENT_PAUSED = 3,
    EVENT_COMPLETED = 4,
    EVENT_ERROR = 5,
    EVENT_TIME = 6,
    EVENT_DURATION = 7,
    // 音频焦点被其他应用抢占/归还：value = type * 100 + hint
    EVENT_INTERRUPT = 8,
    // 音频输出设备变化：value = OH_AudioStream_DeviceChangeReason
    EVENT_DEVICE_CHANGE = 9
};

class NativePlayer {
public:
    using EventCallback = std::function<void(int event, int64_t value)>;

    NativePlayer();
    ~NativePlayer();

    int SetSource(int32_t fd, int64_t offset, int64_t size);
    int Prepare(bool autoPlay);
    int Play();
    int Pause();
    int Seek(int64_t ms);
    int Stop();
    int Release();
    void SetVolume(float volume);
    // 在音频线程上做逐采样平滑增益渐变，避免 JS 定时器步进造成的台阶与卡顿
    void StartFade(float targetVolume, int32_t durationMs);
    void CancelFade();
    float CurrentGain() const;
    void SetEffect(int mode);
    int64_t GetPosition();
    int64_t GetDuration();
    void SetEventCallback(EventCallback callback);
    // 调试/验证用查询接口（只读、可任意线程低频调用）
    size_t GetBufferLevel();
    uint64_t GetUnderrunCount();
    // 读取并清除「播放完成」挂起标志；音频线程只置位，不在实时回调里做跨线程事件分发
    bool ConsumeCompletedPending();

private:
    static void OnCodecError(OH_AVCodec *codec, int32_t errorCode, void *userData);
    static void OnStreamChanged(OH_AVCodec *codec, OH_AVFormat *format, void *userData);
    static void OnNeedInputBuffer(OH_AVCodec *codec, uint32_t index, OH_AVBuffer *buffer, void *userData);
    static void OnNewOutputBuffer(OH_AVCodec *codec, uint32_t index, OH_AVBuffer *buffer, void *userData);
    static OH_AudioData_Callback_Result OnWriteData(
        OH_AudioRenderer *renderer, void *userData, void *audioData, int32_t audioDataSize);
    static void OnInterrupt(OH_AudioRenderer *renderer, void *userData,
                            OH_AudioInterrupt_ForceType type, OH_AudioInterrupt_Hint hint);
    static void OnOutputDeviceChange(OH_AudioRenderer *renderer, void *userData,
                                     OH_AudioStream_DeviceChangeReason reason);

    void HandleInputBuffer(uint32_t index, OH_AVBuffer *buffer);
    OH_AudioData_Callback_Result HandleWriteData(void *audioData, int32_t audioDataSize);
    void HandleOutputBuffer(uint32_t index, OH_AVBuffer *buffer);
    void BeginCallback();
    void EndCallback();
    void PushToRing(const uint8_t *data, int32_t size, int64_t epoch);
    void ApplyOutputFormat(OH_AVFormat *format);
    // 等待环形缓冲预填充到目标帧数（仅主线程/起播与 seek 路径调用，音频线程绝不调用）
    void WaitForPrefill(size_t targetFrames);

    int CreateRenderer();
    void DestroyRenderer();
    // releaseRenderer=false 时仅暂停并保留渲染器，切歌复用可省掉音频服务重建开销
    void DestroyPipeline(bool releaseRenderer = true);
    void Emit(int event, int64_t value);
    void UpdatePosition();
    int64_t CurrentPositionLocked();

    EventCallback callback_;
    std::mutex callbackMutex_;

    std::mutex demuxMutex_;
    std::mutex ringMutex_;
    std::condition_variable ringCondition_;
    std::mutex stateMutex_;
    std::atomic<int64_t> flushEpoch_{0};
    std::atomic<int> callbackCount_{0};
    std::condition_variable callbackCondition_;
    std::mutex callbackMutexForCount_;

    OH_AVSource *source_ = nullptr;
    OH_AVDemuxer *demuxer_ = nullptr;
    OH_AVCodec *codec_ = nullptr;
    OH_AudioRenderer *renderer_ = nullptr;
    OH_AVBuffer *demuxBuffer_ = nullptr;
    OH_AVFormat *trackFormat_ = nullptr;

    uint32_t trackIndex_ = 0;
    int32_t fd_ = -1;
    int64_t sourceOffset_ = 0;
    int64_t sourceSize_ = 0;
    int32_t sampleRate_ = 44100;
    int32_t channelCount_ = 2;
    int32_t outputSampleFormat_ = 1;
    /** 当前渲染器实际配置，用于切歌时判断能否复用 */
    int32_t rendererSampleRate_ = 0;
    int32_t rendererChannelCount_ = 0;

    int64_t durationMs_ = 0;
    std::atomic<int64_t> baseMs_{0};
    std::atomic<int64_t> consumedFrames_{0};

    std::vector<int16_t> ringBuffer_;
    size_t ringCapacity_ = 0;
    // 生产端复用的转换暂存缓冲：避免每块解码输出都重新堆分配，减少解码线程抖动
    std::vector<int16_t> pushScratch_;
    // 无锁 SPSC 环形缓冲：ringHead_ 只由消费端（音频渲染线程）写、ringTail_ 只由生产端（解码回调线程）写。
    // 两者均为“样本”索引（int16 计数），用响应式 acquire/release 发布，音频线程访问时绝不加锁。
    std::atomic<size_t> ringHead_{0};
    std::atomic<size_t> ringTail_{0};
    // 起播预填充目标（帧数，一帧含 2 个样本）
    size_t prefillFrames_ = 0;

    std::atomic<bool> pipelineActive_{false};
    std::atomic<bool> eosDemux_{false};
    std::atomic<bool> eosDecode_{false};
    std::atomic<bool> playing_{false};
    std::atomic<bool> prepared_{false};
    // 完成判定：completed_ 为“已完成”去重锁存，completedPending_ 为“待上报给 JS”的挂起标志
    std::atomic<bool> completed_{false};
    std::atomic<bool> completedPending_{false};
    std::atomic<bool> released_{false};
    std::atomic<int> effectMode_{0};

    // 调试埋点字段（NP_DEBUG_METRICS）
    std::atomic<uint64_t> underrunCount_{0};
    std::atomic<size_t> lastBufferLevel_{0};
    std::atomic<int64_t> lastCallbackCostUs_{0};

    std::atomic<float> volume_{1.0f};
    std::atomic<float> fadeFrom_{1.0f};
    std::atomic<float> fadeTo_{1.0f};
    std::atomic<int64_t> fadeStartMs_{0};
    std::atomic<int64_t> fadeDurationMs_{0};
    std::atomic<bool> fading_{false};
    AudioDsp dsp_;
};

#endif
