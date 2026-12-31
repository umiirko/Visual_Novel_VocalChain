#pragma once
#include <algorithm>
#include <cmath>
namespace waifu {
// Stereo-linked, zero-lookahead sample-peak guard. It does not claim true-peak limiting.
class OutputGuard {
public:
    static constexpr float ceiling = 0.9660509f; // -0.3 dBFS
    void prepare(double rate) noexcept {
        const double sr = std::isfinite(rate) ? std::clamp(rate, 8000.0, 384000.0) : 48000.0;
        release_ = float(-std::expm1(-1.0 / (0.080 * sr)));
        gain_ = 1.f;
    }
    void process(float& left, float& right, bool mono = false) noexcept {
        if (!std::isfinite(left)) left = 0;
        if (!std::isfinite(right)) right = 0;
        const float peak = mono ? std::abs(left) : std::max(std::abs(left), std::abs(right));
        const float required = peak > ceiling ? ceiling / peak : 1.f;
        gain_ = std::min(required, gain_ + release_ * (1.f - gain_));
        left = std::clamp(left * gain_, -ceiling, ceiling);
        if (!mono) right = std::clamp(right * gain_, -ceiling, ceiling);
    }
private:
    float gain_ = 1.f, release_ = 1.f;
};
}
