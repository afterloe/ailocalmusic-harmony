#include "dsp.h"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace {
const float PI_F = 3.14159265358979323846f;
const float BAND_FREQ[10] = {
    31.0f, 62.0f, 125.0f, 250.0f, 500.0f, 1000.0f, 2000.0f, 4000.0f, 8000.0f, 16000.0f
};
const float KIRIN_GAIN[10] = {
    4.0f, 3.0f, 2.0f, 0.5f, -1.0f, 1.0f, 3.0f, 3.0f, 2.0f, 1.0f
};
const float BAND_Q = 1.05f;
const float KIRIN_PRE_GAIN = 0.86f;
const float SPATIAL_GAIN = 0.88f;
const float SPATIAL_WIDTH = 1.9f;
const float SPATIAL_REFLECTION = 0.11f;
const float SPATIAL_CROSSFEED = 0.10f;
const float SPATIAL_DELAY_MS = 9.0f;
}

AudioDsp::AudioDsp() {
    Configure(48000);
}

void AudioDsp::Configure(int sampleRate) {
    sampleRate_ = sampleRate > 0 ? sampleRate : 48000;
    delaySize_ = static_cast<int>(sampleRate_ * SPATIAL_DELAY_MS / 1000.0f) + 1;
    delayLeft_.assign(static_cast<size_t>(delaySize_), 0.0f);
    delayRight_.assign(static_cast<size_t>(delaySize_), 0.0f);
    delayIndex_ = 0;
    sideLowpass_ = 0.0f;
    sideAlpha_ = 1.0f - std::exp(-2.0f * PI_F * 150.0f / static_cast<float>(sampleRate_));
    appliedMode_ = -1;
    ResetState();
}

void AudioDsp::SetMode(int mode) {
    mode_ = mode;
}

void AudioDsp::Reset() {
    ResetState();
}

void AudioDsp::ResetState() {
    for (int i = 0; i < BAND_COUNT; i++) {
        eqLeft_[i].Clear();
        eqRight_[i].Clear();
    }
    std::fill(delayLeft_.begin(), delayLeft_.end(), 0.0f);
    std::fill(delayRight_.begin(), delayRight_.end(), 0.0f);
    delayIndex_ = 0;
    sideLowpass_ = 0.0f;
}

void AudioDsp::Biquad::Peaking(float fs, float freq, float gainDb, float q) {
    const float a = std::pow(10.0f, gainDb / 40.0f);
    const float w0 = 2.0f * PI_F * freq / fs;
    const float cosw = std::cos(w0);
    const float alpha = std::sin(w0) / (2.0f * q);
    const float a0 = 1.0f + alpha / a;
    b0 = (1.0f + alpha * a) / a0;
    b1 = (-2.0f * cosw) / a0;
    b2 = (1.0f - alpha * a) / a0;
    a1 = (-2.0f * cosw) / a0;
    a2 = (1.0f - alpha / a) / a0;
}

float AudioDsp::Biquad::Process(float x) {
    const float y = b0 * x + z1;
    z1 = b1 * x - a1 * y + z2;
    z2 = b2 * x - a2 * y;
    return y;
}

void AudioDsp::Biquad::Clear() {
    z1 = 0.0f;
    z2 = 0.0f;
}

void AudioDsp::RebuildKirin() {
    for (int i = 0; i < BAND_COUNT; i++) {
        const float freq = std::min(BAND_FREQ[i], static_cast<float>(sampleRate_) * 0.45f);
        eqLeft_[i].Peaking(static_cast<float>(sampleRate_), freq, KIRIN_GAIN[i], BAND_Q);
        eqRight_[i].Peaking(static_cast<float>(sampleRate_), freq, KIRIN_GAIN[i], BAND_Q);
    }
}

float AudioDsp::SoftClip(float value) {
    const float limit = 0.92f;
    const float absValue = std::fabs(value);
    if (absValue <= limit) {
        return value;
    }
    const float compressed = limit + (absValue - limit) / (1.0f + (absValue - limit) * 6.0f);
    return value < 0.0f ? -compressed : compressed;
}

void AudioDsp::Process(int16_t *data, int frames) {
    if (data == nullptr || frames <= 0) {
        return;
    }
    if (mode_ != appliedMode_) {
        appliedMode_ = mode_;
        ResetState();
        if (mode_ == 2) {
            RebuildKirin();
        }
    }
    if (mode_ == 2) {
        ProcessKirin(data, frames);
    } else if (mode_ == 3) {
        ProcessSpatial(data, frames);
    }
}

void AudioDsp::ProcessKirin(int16_t *data, int frames) {
    for (int i = 0; i < frames; i++) {
        float left = static_cast<float>(data[i * 2]) / 32768.0f;
        float right = static_cast<float>(data[i * 2 + 1]) / 32768.0f;
        for (int band = 0; band < BAND_COUNT; band++) {
            left = eqLeft_[band].Process(left);
            right = eqRight_[band].Process(right);
        }
        left = SoftClip(left * KIRIN_PRE_GAIN);
        right = SoftClip(right * KIRIN_PRE_GAIN);
        const int32_t leftInt = static_cast<int32_t>(left * 32767.0f);
        const int32_t rightInt = static_cast<int32_t>(right * 32767.0f);
        data[i * 2] = static_cast<int16_t>(std::max(-32768, std::min(32767, leftInt)));
        data[i * 2 + 1] = static_cast<int16_t>(std::max(-32768, std::min(32767, rightInt)));
    }
}

void AudioDsp::ProcessSpatial(int16_t *data, int frames) {
    for (int i = 0; i < frames; i++) {
        float left = static_cast<float>(data[i * 2]) / 32768.0f;
        float right = static_cast<float>(data[i * 2 + 1]) / 32768.0f;

        float mid = (left + right) * 0.5f;
        float side = (left - right) * 0.5f;
        sideLowpass_ += sideAlpha_ * (side - sideLowpass_);
        const float sideHigh = side - sideLowpass_;
        side = sideHigh * SPATIAL_WIDTH + sideLowpass_ * 0.85f;

        float widenedLeft = mid + side;
        float widenedRight = mid - side;

        const float delayedLeft = delayLeft_[delayIndex_];
        const float delayedRight = delayRight_[delayIndex_];
        delayLeft_[delayIndex_] = widenedLeft;
        delayRight_[delayIndex_] = widenedRight;
        delayIndex_ = (delayIndex_ + 1) % delaySize_;

        float outLeft = widenedLeft + delayedRight * SPATIAL_REFLECTION;
        float outRight = widenedRight + delayedLeft * SPATIAL_REFLECTION;
        outLeft = outLeft - outRight * SPATIAL_CROSSFEED;
        outRight = outRight - widenedLeft * SPATIAL_CROSSFEED;

        outLeft = SoftClip(outLeft * SPATIAL_GAIN);
        outRight = SoftClip(outRight * SPATIAL_GAIN);

        const int32_t leftInt = static_cast<int32_t>(outLeft * 32767.0f);
        const int32_t rightInt = static_cast<int32_t>(outRight * 32767.0f);
        data[i * 2] = static_cast<int16_t>(std::max(-32768, std::min(32767, leftInt)));
        data[i * 2 + 1] = static_cast<int16_t>(std::max(-32768, std::min(32767, rightInt)));
    }
}
