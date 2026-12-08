#ifndef AILOCALMUSIC_DSP_H
#define AILOCALMUSIC_DSP_H

#include <cstdint>
#include <vector>

class AudioDsp {
public:
    AudioDsp();
    void Configure(int sampleRate);
    void SetMode(int mode);
    void Reset();
    void Process(int16_t *data, int frames);

private:
    struct Biquad {
        float b0 = 1.0f;
        float b1 = 0.0f;
        float b2 = 0.0f;
        float a1 = 0.0f;
        float a2 = 0.0f;
        float z1 = 0.0f;
        float z2 = 0.0f;

        void Peaking(float fs, float freq, float gainDb, float q);
        float Process(float x);
        void Clear();
    };

    static const int BAND_COUNT = 10;
    int sampleRate_ = 48000;
    int mode_ = 0;
    int appliedMode_ = -1;
    Biquad eqLeft_[BAND_COUNT];
    Biquad eqRight_[BAND_COUNT];
    std::vector<float> delayLeft_;
    std::vector<float> delayRight_;
    int delaySize_ = 0;
    int delayIndex_ = 0;
    float sideLowpass_ = 0.0f;
    float sideAlpha_ = 0.0f;

    void RebuildKirin();
    void ResetState();
    void ProcessKirin(int16_t *data, int frames);
    void ProcessSpatial(int16_t *data, int frames);
    static float SoftClip(float value);
};

#endif
