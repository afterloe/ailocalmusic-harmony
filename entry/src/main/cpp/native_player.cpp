#include "native_player.h"

#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <chrono>
#include <cstring>
#include <string>

#include <hilog/log.h>
#include <multimedia/player_framework/native_avcodec_base.h>
#include <ohaudio/native_audiostreambuilder.h>
#include <ohaudio/native_audiostream_base.h>

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0x3200
#define LOG_TAG "NativePlayer"

namespace {
const int64_t DEMUX_BUFFER_SIZE = 2 * 1024 * 1024;
const int64_t RING_SECONDS = 4;
const int64_t TIME_EMIT_INTERVAL_MS = 300;

int64_t NowMs() {
    return std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count();
}
}

NativePlayer::NativePlayer() {
    ringCapacity_ = 48000 * 2 * RING_SECONDS;
    ringBuffer_.assign(ringCapacity_, 0);
    dsp_.Configure(48000);
}

NativePlayer::~NativePlayer() {
    Release();
}

void NativePlayer::SetEventCallback(EventCallback callback) {
    std::lock_guard<std::mutex> lock(callbackMutex_);
    callback_ = std::move(callback);
}

void NativePlayer::Emit(int event, int64_t value) {
    EventCallback callback;
    {
        std::lock_guard<std::mutex> lock(callbackMutex_);
        callback = callback_;
    }
    if (callback) {
        callback(event, value);
    }
}

int NativePlayer::SetSource(int32_t fd, int64_t offset, int64_t size) {
    DestroyPipeline();
    fd_ = fd;
    sourceOffset_ = offset;
    sourceSize_ = size;
    if (sourceSize_ <= 0 && fd_ >= 0) {
        struct stat st{};
        if (fstat(fd_, &st) == 0) {
            sourceSize_ = st.st_size;
        }
    }
    released_.store(false);
    prepared_.store(false);
    playing_.store(false);
    eosDemux_.store(false);
    eosDecode_.store(false);
    completed_.store(false);
    baseMs_.store(0);
    consumedFrames_.store(0);
    return 0;
}

int NativePlayer::Prepare(bool autoPlay) {
    if (fd_ < 0 || sourceSize_ <= 0) {
        Emit(EVENT_ERROR, 1001);
        return -1;
    }
    // 切歌时保留渲染器，仅在采样率/声道变化时才重建
    DestroyPipeline(false);
    flushEpoch_.fetch_add(1);
    pipelineActive_.store(true);
    released_.store(false);
    prepared_.store(false);
    playing_.store(false);
    eosDemux_.store(false);
    eosDecode_.store(false);
    completed_.store(false);
    baseMs_.store(0);
    consumedFrames_.store(0);
    durationMs_ = 0;

    source_ = OH_AVSource_CreateWithFD(fd_, sourceOffset_, sourceSize_);
    if (source_ == nullptr) {
        Emit(EVENT_ERROR, 1002);
        return -1;
    }
    OH_AVFormat *sourceFormat = OH_AVSource_GetSourceFormat(source_);
    if (sourceFormat == nullptr) {
        Emit(EVENT_ERROR, 1003);
        DestroyPipeline();
        return -1;
    }
    int32_t trackCount = 0;
    if (!OH_AVFormat_GetIntValue(sourceFormat, OH_MD_KEY_TRACK_COUNT, &trackCount) || trackCount <= 0) {
        OH_AVFormat_Destroy(sourceFormat);
        Emit(EVENT_ERROR, 1004);
        DestroyPipeline();
        return -1;
    }
    int64_t durationUs = 0;
    if (OH_AVFormat_GetLongValue(sourceFormat, OH_MD_KEY_DURATION, &durationUs)) {
        durationMs_ = durationUs / 1000;
    }
    OH_AVFormat_Destroy(sourceFormat);

    bool found = false;
    for (int32_t i = 0; i < trackCount; i++) {
        OH_AVFormat *format = OH_AVSource_GetTrackFormat(source_, static_cast<uint32_t>(i));
        if (format == nullptr) {
            continue;
        }
        int32_t trackType = -1;
        OH_AVFormat_GetIntValue(format, OH_MD_KEY_TRACK_TYPE, &trackType);
        if (trackType == MEDIA_TYPE_AUD) {
            trackFormat_ = format;
            trackIndex_ = static_cast<uint32_t>(i);
            found = true;
            break;
        }
        OH_AVFormat_Destroy(format);
    }
    if (!found || trackFormat_ == nullptr) {
        Emit(EVENT_ERROR, 1005);
        DestroyPipeline();
        return -1;
    }

    const char *mime = nullptr;
    if (!OH_AVFormat_GetStringValue(trackFormat_, OH_MD_KEY_CODEC_MIME, &mime) || mime == nullptr) {
        Emit(EVENT_ERROR, 1006);
        DestroyPipeline();
        return -1;
    }
    std::string mimeString(mime);
    int32_t sampleRate = 44100;
    int32_t channelCount = 2;
    int32_t sampleFormat = 1;
    OH_AVFormat_GetIntValue(trackFormat_, OH_MD_KEY_AUD_SAMPLE_RATE, &sampleRate);
    OH_AVFormat_GetIntValue(trackFormat_, OH_MD_KEY_AUD_CHANNEL_COUNT, &channelCount);
    OH_AVFormat_GetIntValue(trackFormat_, OH_MD_KEY_AUDIO_SAMPLE_FORMAT, &sampleFormat);
    sampleRate_ = sampleRate > 0 ? sampleRate : 44100;
    channelCount_ = channelCount > 0 ? channelCount : 2;
    outputSampleFormat_ = sampleFormat;
    int64_t trackDurationUs = 0;
    if (durationMs_ <= 0 &&
        OH_AVFormat_GetLongValue(trackFormat_, OH_MD_KEY_DURATION, &trackDurationUs)) {
        durationMs_ = trackDurationUs / 1000;
    }

    demuxer_ = OH_AVDemuxer_CreateWithSource(source_);
    demuxBuffer_ = OH_AVBuffer_Create(static_cast<int32_t>(DEMUX_BUFFER_SIZE));
    if (demuxer_ == nullptr || demuxBuffer_ == nullptr ||
        OH_AVDemuxer_SelectTrackByID(demuxer_, trackIndex_) != 0) {
        Emit(EVENT_ERROR, 1007);
        DestroyPipeline();
        return -1;
    }
    OH_AVDemuxer_SeekToTime(demuxer_, 0, SEEK_MODE_CLOSEST_SYNC);
    OH_LOG_Print(LOG_APP, LOG_INFO, LOG_DOMAIN, LOG_TAG,
                 "source size=%{public}lld tracks=%{public}d audioTrack=%{public}u",
                 static_cast<long long>(sourceSize_), trackCount, trackIndex_);

    codec_ = OH_AudioCodec_CreateByMime(mimeString.c_str(), false);
    if (codec_ == nullptr) {
        Emit(EVENT_ERROR, 1008);
        DestroyPipeline();
        return -1;
    }
    OH_AVCodecCallback codecCallback{};
    codecCallback.onError = OnCodecError;
    codecCallback.onStreamChanged = OnStreamChanged;
    codecCallback.onNeedInputBuffer = OnNeedInputBuffer;
    codecCallback.onNewOutputBuffer = OnNewOutputBuffer;
    if (OH_AudioCodec_RegisterCallback(codec_, codecCallback, this) != 0 ||
        OH_AudioCodec_Configure(codec_, trackFormat_) != 0 ||
        OH_AudioCodec_Prepare(codec_) != 0 ||
        OH_AudioCodec_Start(codec_) != 0) {
        Emit(EVENT_ERROR, 1009);
        DestroyPipeline();
        return -1;
    }
    OH_AVFormat *outputFormat = OH_AudioCodec_GetOutputDescription(codec_);
    if (outputFormat != nullptr) {
        ApplyOutputFormat(outputFormat);
        OH_AVFormat_Destroy(outputFormat);
    }
    OH_LOG_Print(LOG_APP, LOG_INFO, LOG_DOMAIN, LOG_TAG,
                 "prepare ok mime=%{public}s rate=%{public}d ch=%{public}d fmt=%{public}d dur=%{public}lld",
                 mimeString.c_str(), sampleRate_, channelCount_, outputSampleFormat_,
                 static_cast<long long>(durationMs_));

    ringCapacity_ = static_cast<size_t>(sampleRate_ * 2 * RING_SECONDS);
    {
        std::lock_guard<std::mutex> lock(ringMutex_);
        ringBuffer_.assign(ringCapacity_, 0);
        ringHead_ = 0;
        ringTail_ = 0;
        ringCount_ = 0;
    }
    dsp_.Configure(sampleRate_);
    dsp_.SetMode(effectMode_.load());

    // 采样率/声道与现有渲染器不一致时按新格式重建，否则保留渲染器复用以减少切歌延迟
    if (renderer_ != nullptr &&
        (rendererSampleRate_ != sampleRate_ || rendererChannelCount_ != channelCount_)) {
        DestroyRenderer();
    }
    if (CreateRenderer() != 0) {
        Emit(EVENT_ERROR, 1010);
        DestroyPipeline();
        return -1;
    }
    // 音量统一由音频线程的 PCM 增益控制，这里不再设置渲染器音量，避免双重增益
    prepared_.store(true);
    Emit(EVENT_PREPARED, 0);
    Emit(EVENT_DURATION, durationMs_);
    if (autoPlay) {
        return Play();
    }
    return 0;
}

int NativePlayer::CreateRenderer() {
    if (renderer_ != nullptr) {
        // 切歌复用同一渲染器（采样率/声道一致），跳过音频服务重连，避免起播延迟
        return 0;
    }
    OH_AudioStreamBuilder *builder = nullptr;
    if (OH_AudioStreamBuilder_Create(&builder, AUDIOSTREAM_TYPE_RENDERER) != 0 || builder == nullptr) {
        return -1;
    }
    OH_AudioStreamBuilder_SetSamplingRate(builder, sampleRate_);
    OH_AudioStreamBuilder_SetChannelCount(builder, 2);
    OH_AudioStreamBuilder_SetSampleFormat(builder, AUDIOSTREAM_SAMPLE_S16LE);
    OH_AudioStreamBuilder_SetEncodingType(builder, AUDIOSTREAM_ENCODING_TYPE_RAW);
    OH_AudioStreamBuilder_SetRendererInfo(builder, AUDIOSTREAM_USAGE_MUSIC);
    OH_AudioStreamBuilder_SetRendererWriteDataCallback(builder, OnWriteData, this);
    // 音频焦点被其他应用（广告/短视频/来电等）抢占或归还时回调，事件转交 JS 层做暂停/自动续播
    OH_AudioStreamBuilder_SetRendererInterruptCallback(builder, OnInterrupt, this);
    // 输出设备变化（拔耳机/蓝牙断开等）时回调，事件转交 JS 层决定暂停
    OH_AudioStreamBuilder_SetRendererOutputDeviceChangeCallback(builder, OnOutputDeviceChange, this);
    int result = 0;
    if (OH_AudioStreamBuilder_GenerateRenderer(builder, &renderer_) != 0) {
        renderer_ = nullptr;
        result = -1;
    }
    OH_AudioStreamBuilder_Destroy(builder);
    if (result == 0) {
        rendererSampleRate_ = sampleRate_;
        rendererChannelCount_ = channelCount_;
    }
    return result;
}

void NativePlayer::OnInterrupt(OH_AudioRenderer *renderer, void *userData,
                               OH_AudioInterrupt_ForceType type, OH_AudioInterrupt_Hint hint) {
    auto *self = static_cast<NativePlayer *>(userData);
    if (self == nullptr) {
        return;
    }
    OH_LOG_Print(LOG_APP, LOG_INFO, LOG_DOMAIN, LOG_TAG,
                 "audio interrupt type=%{public}d hint=%{public}d",
                 static_cast<int32_t>(type), static_cast<int32_t>(hint));
    // 编码后上报：value = type * 100 + hint，由 JS 层决定暂停/自动续播策略
    self->Emit(EVENT_INTERRUPT, static_cast<int64_t>(type) * 100 + static_cast<int64_t>(hint));
}

void NativePlayer::OnOutputDeviceChange(OH_AudioRenderer *renderer, void *userData,
                                        OH_AudioStream_DeviceChangeReason reason) {
    auto *self = static_cast<NativePlayer *>(userData);
    if (self == nullptr) {
        return;
    }
    OH_LOG_Print(LOG_APP, LOG_INFO, LOG_DOMAIN, LOG_TAG,
                 "audio output device changed reason=%{public}d", static_cast<int32_t>(reason));
    self->Emit(EVENT_DEVICE_CHANGE, static_cast<int64_t>(reason));
}

int NativePlayer::Play() {
    if (!prepared_.load() || renderer_ == nullptr) {
        return -1;
    }
    if (OH_AudioRenderer_Start(renderer_) != 0) {
        return -1;
    }
    playing_.store(true);
    Emit(EVENT_PLAYING, 0);
    return 0;
}

int NativePlayer::Pause() {
    if (renderer_ == nullptr) {
        return 0;
    }
    OH_AudioRenderer_Pause(renderer_);
    playing_.store(false);
    Emit(EVENT_PAUSED, 0);
    return 0;
}

int NativePlayer::Seek(int64_t ms) {
    if (!prepared_.load() || demuxer_ == nullptr || codec_ == nullptr) {
        baseMs_.store(ms);
        return 0;
    }
    const bool wasPlaying = playing_.load();
    if (renderer_ != nullptr && wasPlaying) {
        OH_AudioRenderer_Pause(renderer_);
    }
    flushEpoch_.fetch_add(1);
    {
        std::lock_guard<std::mutex> ringLock(ringMutex_);
        ringHead_ = 0;
        ringTail_ = 0;
        ringCount_ = 0;
    }
    ringCondition_.notify_all();
    int seekResult = 0;
    {
        std::lock_guard<std::mutex> demuxLock(demuxMutex_);
        eosDemux_.store(false);
        eosDecode_.store(false);
        completed_.store(false);
        baseMs_.store(ms);
        consumedFrames_.store(0);
        seekResult = OH_AVDemuxer_SeekToTime(demuxer_, ms, SEEK_MODE_CLOSEST_SYNC);
    }
    const int flushResult = OH_AudioCodec_Flush(codec_);
    const int startResult = OH_AudioCodec_Start(codec_);
    OH_LOG_Print(LOG_APP, LOG_INFO, LOG_DOMAIN, LOG_TAG,
                 "seek ms=%{public}lld seekRet=%{public}d flushRet=%{public}d startRet=%{public}d",
                 static_cast<long long>(ms), seekResult, flushResult, startResult);
    dsp_.Reset();
    if (renderer_ != nullptr && wasPlaying) {
        OH_AudioRenderer_Start(renderer_);
    }
    Emit(EVENT_TIME, ms);
    return 0;
}

int NativePlayer::Stop() {
    Pause();
    {
        std::lock_guard<std::mutex> lock(ringMutex_);
        ringHead_ = 0;
        ringTail_ = 0;
        ringCount_ = 0;
    }
    baseMs_.store(0);
    consumedFrames_.store(0);
    completed_.store(false);
    eosDemux_.store(false);
    eosDecode_.store(false);
    dsp_.Reset();
    Emit(EVENT_TIME, 0);
    return 0;
}

int NativePlayer::Release() {
    if (released_.exchange(true)) {
        return 0;
    }
    DestroyPipeline();
    return 0;
}

void NativePlayer::BeginCallback() {
    callbackCount_.fetch_add(1);
}

void NativePlayer::EndCallback() {
    if (callbackCount_.fetch_sub(1) == 1) {
        std::lock_guard<std::mutex> lock(callbackMutexForCount_);
        callbackCondition_.notify_all();
    }
}

void NativePlayer::DestroyPipeline(bool releaseRenderer) {
    pipelineActive_.store(false);
    ringCondition_.notify_all();
    prepared_.store(false);
    playing_.store(false);
    completed_.store(false);
    if (renderer_ != nullptr) {
        OH_AudioRenderer_Pause(renderer_);
        if (releaseRenderer) {
            DestroyRenderer();
        }
    }
    OH_AVCodec *codec = codec_;
    codec_ = nullptr;
    if (codec != nullptr) {
        OH_AudioCodec_Stop(codec);
    }
    {
        std::unique_lock<std::mutex> lock(callbackMutexForCount_);
        callbackCondition_.wait_for(lock, std::chrono::seconds(1), [this]() {
            return callbackCount_.load() == 0;
        });
    }
    if (codec != nullptr) {
        OH_AudioCodec_Destroy(codec);
    }
    {
        std::lock_guard<std::mutex> lock(demuxMutex_);
        if (demuxer_ != nullptr) {
            OH_AVDemuxer_Destroy(demuxer_);
            demuxer_ = nullptr;
        }
    }
    if (source_ != nullptr) {
        OH_AVSource_Destroy(source_);
        source_ = nullptr;
    }
    if (demuxBuffer_ != nullptr) {
        OH_AVBuffer_Destroy(demuxBuffer_);
        demuxBuffer_ = nullptr;
    }
    if (trackFormat_ != nullptr) {
        OH_AVFormat_Destroy(trackFormat_);
        trackFormat_ = nullptr;
    }
}

void NativePlayer::DestroyRenderer() {
    OH_AudioRenderer *renderer = renderer_;
    renderer_ = nullptr;
    rendererSampleRate_ = 0;
    rendererChannelCount_ = 0;
    if (renderer != nullptr) {
        OH_AudioRenderer_Stop(renderer);
        OH_AudioRenderer_Release(renderer);
    }
}

void NativePlayer::SetVolume(float volume) {
    const float clamped = std::max(0.0f, std::min(1.0f, volume));
    fading_.store(false);
    volume_.store(clamped);
}

float NativePlayer::CurrentGain() const {
    if (!fading_.load()) {
        return volume_.load();
    }
    const int64_t duration = fadeDurationMs_.load();
    if (duration <= 0) {
        return fadeTo_.load();
    }
    const int64_t elapsed = NowMs() - fadeStartMs_.load();
    if (elapsed <= 0) {
        return fadeFrom_.load();
    }
    if (elapsed >= duration) {
        return fadeTo_.load();
    }
    const float progress = static_cast<float>(elapsed) / static_cast<float>(duration);
    return fadeFrom_.load() + (fadeTo_.load() - fadeFrom_.load()) * progress;
}

void NativePlayer::StartFade(float targetVolume, int32_t durationMs) {
    const float from = CurrentGain();
    const float to = std::max(0.0f, std::min(1.0f, targetVolume));
    fadeFrom_.store(from);
    fadeTo_.store(to);
    fadeStartMs_.store(NowMs());
    fadeDurationMs_.store(durationMs);
    if (durationMs <= 0) {
        volume_.store(to);
        fading_.store(false);
    } else {
        fading_.store(true);
    }
}

void NativePlayer::CancelFade() {
    // 冻结在当前增益，避免取消渐变时音量跳变
    volume_.store(CurrentGain());
    fading_.store(false);
}

void NativePlayer::SetEffect(int mode) {
    effectMode_.store(mode);
    OH_LOG_Print(LOG_APP, LOG_INFO, LOG_DOMAIN, LOG_TAG, "effect mode=%{public}d", mode);
}

int64_t NativePlayer::GetPosition() {
    const int64_t frames = consumedFrames_.load();
    if (sampleRate_ <= 0) {
        return baseMs_.load();
    }
    return baseMs_.load() + frames * 1000 / sampleRate_;
}

int64_t NativePlayer::GetDuration() {
    return durationMs_;
}

void NativePlayer::OnCodecError(OH_AVCodec *codec, int32_t errorCode, void *userData) {
    (void)codec;
    if (userData == nullptr) {
        return;
    }
    NativePlayer *self = static_cast<NativePlayer *>(userData);
    self->BeginCallback();
    self->Emit(EVENT_ERROR, 2000 + errorCode);
    self->EndCallback();
}

void NativePlayer::OnStreamChanged(OH_AVCodec *codec, OH_AVFormat *format, void *userData) {
    (void)codec;
    if (format == nullptr || userData == nullptr) {
        return;
    }
    NativePlayer *self = static_cast<NativePlayer *>(userData);
    self->BeginCallback();
    self->ApplyOutputFormat(format);
    self->EndCallback();
}

void NativePlayer::ApplyOutputFormat(OH_AVFormat *format) {
    int32_t sampleRate = 0;
    int32_t channelCount = 0;
    int32_t sampleFormat = 0;
    if (OH_AVFormat_GetIntValue(format, OH_MD_KEY_AUD_SAMPLE_RATE, &sampleRate) && sampleRate > 0) {
        sampleRate_ = sampleRate;
    }
    if (OH_AVFormat_GetIntValue(format, OH_MD_KEY_AUD_CHANNEL_COUNT, &channelCount) && channelCount > 0) {
        channelCount_ = channelCount;
    }
    if (OH_AVFormat_GetIntValue(format, OH_MD_KEY_AUDIO_SAMPLE_FORMAT, &sampleFormat)) {
        outputSampleFormat_ = sampleFormat;
    }
}

void NativePlayer::OnNeedInputBuffer(OH_AVCodec *codec, uint32_t index, OH_AVBuffer *buffer, void *userData) {
    (void)codec;
    if (userData == nullptr || buffer == nullptr) {
        return;
    }
    NativePlayer *self = static_cast<NativePlayer *>(userData);
    self->BeginCallback();
    self->HandleInputBuffer(index, buffer);
    self->EndCallback();
}

void NativePlayer::HandleInputBuffer(uint32_t index, OH_AVBuffer *buffer) {
    if (codec_ == nullptr || !pipelineActive_.load()) {
        return;
    }
    OH_AVCodecBufferAttr attr{};
    if (eosDemux_.load()) {
        attr.size = 0;
        attr.offset = 0;
        attr.flags = AVCODEC_BUFFER_FLAGS_EOS;
        OH_AVBuffer_SetBufferAttr(buffer, &attr);
        OH_AudioCodec_PushInputBuffer(codec_, index);
        return;
    }
    std::lock_guard<std::mutex> lock(demuxMutex_);
    if (demuxer_ == nullptr || demuxBuffer_ == nullptr) {
        return;
    }
    const int readResult = OH_AVDemuxer_ReadSampleBuffer(demuxer_, trackIndex_, demuxBuffer_);
    if (readResult != 0) {
        OH_LOG_Print(LOG_APP, LOG_WARN, LOG_DOMAIN, LOG_TAG,
                     "demux read ret=%{public}d -> eos", readResult);
        eosDemux_.store(true);
        attr.size = 0;
        attr.offset = 0;
        attr.flags = AVCODEC_BUFFER_FLAGS_EOS;
        OH_AVBuffer_SetBufferAttr(buffer, &attr);
        OH_AudioCodec_PushInputBuffer(codec_, index);
        return;
    }
    OH_AVBuffer_GetBufferAttr(demuxBuffer_, &attr);
    const int32_t capacity = OH_AVBuffer_GetCapacity(buffer);
    int32_t copySize = attr.size;
    if (copySize > capacity) {
        copySize = capacity;
    }
    if (copySize > 0) {
        uint8_t *destination = OH_AVBuffer_GetAddr(buffer);
        uint8_t *source = OH_AVBuffer_GetAddr(demuxBuffer_);
        if (destination != nullptr && source != nullptr) {
            std::memcpy(destination, source + attr.offset, static_cast<size_t>(copySize));
        }
    }
    attr.offset = 0;
    attr.size = copySize;
    OH_AVBuffer_SetBufferAttr(buffer, &attr);
    OH_AudioCodec_PushInputBuffer(codec_, index);
    if ((attr.flags & AVCODEC_BUFFER_FLAGS_EOS) != 0) {
        eosDemux_.store(true);
        OH_LOG_Print(LOG_APP, LOG_WARN, LOG_DOMAIN, LOG_TAG, "input eos size=%{public}d", copySize);
    }
}

void NativePlayer::OnNewOutputBuffer(OH_AVCodec *codec, uint32_t index, OH_AVBuffer *buffer, void *userData) {
    (void)codec;
    if (userData == nullptr || buffer == nullptr) {
        return;
    }
    NativePlayer *self = static_cast<NativePlayer *>(userData);
    self->BeginCallback();
    self->HandleOutputBuffer(index, buffer);
    self->EndCallback();
}

void NativePlayer::HandleOutputBuffer(uint32_t index, OH_AVBuffer *buffer) {
    OH_AVCodec *codec = codec_;
    if (codec == nullptr) {
        return;
    }
    if (!pipelineActive_.load()) {
        OH_AudioCodec_FreeOutputBuffer(codec, index);
        return;
    }
    OH_AVCodecBufferAttr attr{};
    OH_AVBuffer_GetBufferAttr(buffer, &attr);
    if ((attr.flags & AVCODEC_BUFFER_FLAGS_EOS) != 0) {
        eosDecode_.store(true);
        OH_LOG_Print(LOG_APP, LOG_WARN, LOG_DOMAIN, LOG_TAG, "decode eos");
    } else if (attr.size > 0) {
        uint8_t *data = OH_AVBuffer_GetAddr(buffer);
        if (data != nullptr) {
            PushToRing(data + attr.offset, attr.size, flushEpoch_.load());
        }
    }
    OH_AudioCodec_FreeOutputBuffer(codec, index);
}

void NativePlayer::PushToRing(const uint8_t *data, int32_t size, int64_t epoch) {
    if (data == nullptr || size <= 0) {
        return;
    }
    int32_t channels = channelCount_ > 0 ? channelCount_ : 2;
    const bool planar = outputSampleFormat_ >= 5;
    const int32_t baseFormat = planar ? outputSampleFormat_ - 5 : outputSampleFormat_;
    int bytesPerSample = 2;
    if (baseFormat == 0) {
        bytesPerSample = 1;
    } else if (baseFormat == 2) {
        bytesPerSample = 3;
    } else if (baseFormat == 3 || baseFormat == 4) {
        bytesPerSample = 4;
    }
    const int bytesPerFrame = bytesPerSample * channels;
    if (bytesPerFrame <= 0) {
        return;
    }
    int32_t frames = size / bytesPerFrame;
    if (frames <= 0) {
        return;
    }
    std::vector<int16_t> pcm(static_cast<size_t>(frames) * 2);
    for (int32_t frame = 0; frame < frames; frame++) {
        float left = 0.0f;
        float right = 0.0f;
        for (int32_t channel = 0; channel < channels && channel < 2; channel++) {
            const uint8_t *sample = nullptr;
            if (planar) {
                sample = data + static_cast<size_t>(channel) * frames * bytesPerSample +
                         static_cast<size_t>(frame) * bytesPerSample;
            } else {
                sample = data + static_cast<size_t>(frame) * bytesPerFrame +
                         static_cast<size_t>(channel) * bytesPerSample;
            }
            float value = 0.0f;
            if (baseFormat == 0) {
                value = (static_cast<float>(sample[0]) - 128.0f) / 128.0f;
            } else if (baseFormat == 2) {
                int32_t raw = (static_cast<int32_t>(sample[2]) << 16) |
                              (static_cast<int32_t>(sample[1]) << 8) |
                              static_cast<int32_t>(sample[0]);
                if ((raw & 0x800000) != 0) {
                    raw |= ~0xFFFFFF;
                }
                value = static_cast<float>(raw) / 8388608.0f;
            } else if (baseFormat == 3) {
                int32_t raw = static_cast<int32_t>(sample[0]) |
                              (static_cast<int32_t>(sample[1]) << 8) |
                              (static_cast<int32_t>(sample[2]) << 16) |
                              (static_cast<int32_t>(sample[3]) << 24);
                value = static_cast<float>(raw) / 2147483648.0f;
            } else if (baseFormat == 4) {
                float raw = 0.0f;
                std::memcpy(&raw, sample, sizeof(float));
                value = raw;
            } else {
                int16_t raw = 0;
                std::memcpy(&raw, sample, sizeof(int16_t));
                value = static_cast<float>(raw) / 32768.0f;
            }
            if (channel == 0) {
                left = value;
            } else {
                right = value;
            }
        }
        if (channels == 1) {
            right = left;
        }
        const int32_t leftInt = static_cast<int32_t>(std::max(-1.0f, std::min(1.0f, left)) * 32767.0f);
        const int32_t rightInt = static_cast<int32_t>(std::max(-1.0f, std::min(1.0f, right)) * 32767.0f);
        pcm[static_cast<size_t>(frame) * 2] = static_cast<int16_t>(leftInt);
        pcm[static_cast<size_t>(frame) * 2 + 1] = static_cast<int16_t>(rightInt);
    }

    std::unique_lock<std::mutex> lock(ringMutex_);
    size_t remaining = pcm.size();
    size_t offset = 0;
    while (remaining > 0) {
        ringCondition_.wait(lock, [this, epoch]() {
            return !pipelineActive_.load() || epoch != flushEpoch_.load() ||
                   ringCount_ < ringCapacity_;
        });
        if (!pipelineActive_.load() || epoch != flushEpoch_.load()) {
            return;
        }
        const size_t space = ringCapacity_ - ringCount_;
        if (space == 0) {
            continue;
        }
        const size_t chunk = std::min(remaining, space);
        const size_t tailSpace = ringCapacity_ - ringTail_;
        const size_t first = std::min(chunk, tailSpace);
        std::memcpy(ringBuffer_.data() + ringTail_, pcm.data() + offset, first * sizeof(int16_t));
        if (chunk > first) {
            std::memcpy(ringBuffer_.data(), pcm.data() + offset + first,
                        (chunk - first) * sizeof(int16_t));
        }
        ringTail_ = (ringTail_ + chunk) % ringCapacity_;
        ringCount_ += chunk;
        offset += chunk;
        remaining -= chunk;
    }
}

OH_AudioData_Callback_Result NativePlayer::OnWriteData(
    OH_AudioRenderer *renderer, void *userData, void *audioData, int32_t audioDataSize) {
    (void)renderer;
    if (userData == nullptr) {
        return AUDIO_DATA_CALLBACK_RESULT_INVALID;
    }
    NativePlayer *self = static_cast<NativePlayer *>(userData);
    self->BeginCallback();
    const OH_AudioData_Callback_Result result = self->HandleWriteData(audioData, audioDataSize);
    self->EndCallback();
    return result;
}

OH_AudioData_Callback_Result NativePlayer::HandleWriteData(void *audioData, int32_t audioDataSize) {
    if (audioData == nullptr || audioDataSize <= 0) {
        return AUDIO_DATA_CALLBACK_RESULT_INVALID;
    }
    const int frames = audioDataSize / 4;
    const size_t neededSamples = static_cast<size_t>(frames) * 2;
    int16_t *output = static_cast<int16_t *>(audioData);
    size_t copied = 0;
    bool ringEmpty = false;
    {
        std::lock_guard<std::mutex> lock(ringMutex_);
        copied = std::min(ringCount_, neededSamples);
        size_t first = std::min(copied, ringCapacity_ - ringHead_);
        if (first > 0) {
            std::memcpy(output, ringBuffer_.data() + ringHead_, first * sizeof(int16_t));
        }
        if (copied > first) {
            std::memcpy(output + first, ringBuffer_.data(), (copied - first) * sizeof(int16_t));
        }
        ringHead_ = (ringHead_ + copied) % ringCapacity_;
        ringCount_ -= copied;
        ringEmpty = ringCount_ == 0;
    }
    ringCondition_.notify_one();
    if (copied < neededSamples) {
        std::memset(output + copied, 0, (neededSamples - copied) * sizeof(int16_t));
    }
    if (copied > 0) {
        consumedFrames_.fetch_add(static_cast<int64_t>(copied / 2));
    }
    dsp_.SetMode(effectMode_.load());
    dsp_.Process(output, frames);

    const int64_t now = NowMs();
    // 渐变走到头后归位到稳定音量，避免音频线程每次都重复插值
    if (fading_.load() && now - fadeStartMs_.load() >= fadeDurationMs_.load()) {
        volume_.store(fadeTo_.load());
        fading_.store(false);
    }
    // 在音频线程按当前时刻计算增益并逐采样应用，渐变连续、不受主线程调度抖动影响
    const float gain = CurrentGain();
    if (gain < 0.999f) {
        const int32_t sampleCount = frames * 2;
        for (int32_t i = 0; i < sampleCount; ++i) {
            output[i] = static_cast<int16_t>(static_cast<int32_t>(output[i]) * gain);
        }
    }

    if (now - lastTimeEmit_ >= TIME_EMIT_INTERVAL_MS) {
        lastTimeEmit_ = now;
        Emit(EVENT_TIME, GetPosition());
    }
    if (eosDecode_.load() && ringEmpty && !completed_.exchange(true)) {
        OH_LOG_Print(LOG_APP, LOG_WARN, LOG_DOMAIN, LOG_TAG,
                     "play completed pos=%{public}lld", static_cast<long long>(GetPosition()));
        Emit(EVENT_COMPLETED, 0);
    }
    return AUDIO_DATA_CALLBACK_RESULT_VALID;
}
