#pragma once

#include "Contract.hpp"
#include <array>
#include <cstddef>
#include <vector>

namespace waifu {

double pitchAmount(int character);

class PitchDSP {
public:
    void prepare(double sampleRate);
    void reset() noexcept;
    void process(float& left, float& right, const State& state,
                 float* alignedLeft = nullptr, float* alignedRight = nullptr);
    static double latencyForRate(double sampleRate) noexcept;
    double latencySeconds() const;

private:
    using StereoFrame = std::array<float, 2>;

    void analyze(int character);
    StereoFrame read(double delay) const;

    std::vector<StereoFrame> audio_;
    std::array<float, 2048> detector_{};
    double sampleRate_ = 48000.0;
    double detectorRate_ = 8000.0;
    double decimationSum_ = 0.0;
    double nominalDelay_ = 1536.0;
    double delay_ = nominalDelay_;
    double jump_ = 0.0;
    double measuredPeriod_ = 0.0;
    double targetRatio_ = 1.0;
    double ratio_ = 1.0;
    double amount_ = 1.0, speedMs_ = 40.0, speedCoefficient_ = 0.0;
    int key_ = 0, scale_ = 0;
    std::size_t write_ = 0;
    std::size_t audioCount_ = 0;
    int detectorWrite_ = 0;
    int detectorCount_ = 0;
    int decimation_ = 6;
    int decimationCount_ = 0;
    int hopCount_ = 0;
    int hop_ = 56;
    int window_ = 160;
    int minimumLag_ = 8;
    int maximumLag_ = 124;
    int note_ = -1;
    int crossfadeRemaining_ = 0;
    int crossfadeLength_ = 1;
    int wetCount_ = 0;
    int wetLength_ = 1;
    int unvoicedFrames_ = 0;
};

} // namespace waifu
