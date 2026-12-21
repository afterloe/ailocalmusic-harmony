#ifndef AILOCALMUSIC_NATIVE_PLAYER_H
#define AILOCALMUSIC_NATIVE_PLAYER_H

#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <functional>
#include <mutex>
#include <vector>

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
    size_t ringHead_ = 0;
    size_t ringTail_ = 0;
    size_t ringCount_ = 0;

    std::atomic<bool> pipelineActive_{false};
    std::atomic<bool> eosDemux_{false};
    std::atomic<bool> eosDecode_{false};
    std::atomic<bool> playing_{false};
    std::atomic<bool> prepared_{false};
    std::atomic<bool> completed_{false};
    std::atomic<bool> released_{false};
    std::atomic<int> effectMode_{0};

    std::atomic<float> volume_{1.0f};
    std::atomic<float> fadeFrom_{1.0f};
    std::atomic<float> fadeTo_{1.0f};
    std::atomic<int64_t> fadeStartMs_{0};
    std::atomic<int64_t> fadeDurationMs_{0};
    std::atomic<bool> fading_{false};
    int64_t lastTimeEmit_ = 0;
    AudioDsp dsp_;
};

#endif
