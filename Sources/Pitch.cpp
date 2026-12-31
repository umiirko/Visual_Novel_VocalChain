#include "Pitch.hpp"
#include <algorithm>
#include <cmath>

namespace waifu {
namespace {

constexpr double MinimumPitch = 65.0;
constexpr double MaximumPitch = 1000.0;
constexpr double DetectorTargetRate = 8000.0;
constexpr double TrackingThreshold = 0.14;
constexpr double MinimumMeanSquare = 1.0e-6;
constexpr double NoteHysteresis = 0.12;
constexpr double DelaySeconds = 0.032;
constexpr double SpliceSeconds = 0.006;
constexpr double WetTransitionSeconds = 0.008;

struct CharacterSettings {
    double amount;
    double responseSeconds;
};

constexpr std::array<CharacterSettings, 4> Characters{{
    {0.82, 0.038},
    {0.70, 0.062},
    {1.00, 0.014},
    {0.91, 0.025},
}};

int characterIndex(int character) {
    return std::clamp(character, 0, int(Characters.size()) - 1);
}

double smoothstep(double progress) {
    return progress * progress * (3.0 - 2.0 * progress);
}

float interpolate(float before, float at, float after, float following, double fraction) {
    const double linear = 0.5 * (after - before);
    const double quadratic = before - 2.5 * at + 2.0 * after - 0.5 * following;
    const double cubic = 0.5 * (following - before) + 1.5 * (at - after);
    return float(at + fraction * (linear + fraction * (quadratic + fraction * cubic)));
}

} // namespace

double pitchAmount(int character) {
    return Characters[characterIndex(character)].amount;
}

void PitchDSP::prepare(double sampleRate) {
    sampleRate_ = std::clamp(std::isfinite(sampleRate) ? sampleRate : 48000.0, 8000.0, 384000.0);
    audio_.resize(std::size_t(std::ceil(sampleRate_ * 0.065)) + 4);
    speedCoefficient_ = 0.0;
    nominalDelay_ = std::round(sampleRate_ * DelaySeconds);
    crossfadeLength_ = int(std::round(sampleRate_ * SpliceSeconds));
    wetLength_ = int(std::round(sampleRate_ * WetTransitionSeconds));

    decimation_ = std::max(1, int(sampleRate_ / DetectorTargetRate));
    detectorRate_ = sampleRate_ / decimation_;
    hop_ = int(std::round(detectorRate_ * 0.007));
    window_ = int(std::round(detectorRate_ * 0.020));
    minimumLag_ = int(detectorRate_ / MaximumPitch);
    maximumLag_ = int(std::ceil(detectorRate_ / MinimumPitch));
    reset();
}

void PitchDSP::reset() noexcept {
    write_ = audioCount_ = 0;
    detectorWrite_ = detectorCount_ = decimationCount_ = hopCount_ = 0;
    wetCount_ = crossfadeRemaining_ = unvoicedFrames_ = 0;
    note_ = -1;
    delay_ = nominalDelay_;
    decimationSum_ = measuredPeriod_ = jump_ = 0.0;
    targetRatio_ = ratio_ = 1.0;
}

double PitchDSP::latencyForRate(double rate) noexcept {
    const double sr = std::clamp(std::isfinite(rate) ? rate : 48000.0, 8000.0, 384000.0);
    return std::round(sr * DelaySeconds) / sr;
}

double PitchDSP::latencySeconds() const {
    return nominalDelay_ / sampleRate_;
}

void PitchDSP::analyze(int character) {
    int at = detectorWrite_ - window_;
    if (at < 0) at += int(detector_.size());
    const int mask = int(detector_.size()) - 1;
    double energy = 0.0;
    for (int index = 0; index < window_; ++index) {
        const double sample = detector_[(at + index) & mask];
        energy += sample * sample;
    }

    double fractionalLag = 0.0;
    if (energy > MinimumMeanSquare * window_) {
        // Cumulative mean-normalized squared difference favors the first
        // repeatable waveform period, even when its fundamental is weak.
        double olderDifference = 0.0;
        double previousDifference = 0.0;
        double olderNormalized = 1.0;
        double previousNormalized = 1.0;
        double accumulated = 0.0;
        for (int lag = 1; lag <= maximumLag_ + 1; ++lag) {
            double sum = 0.0;
            for (int index = 0; index < window_; ++index) {
                const int sampleIndex = at + index;
                const double delta = detector_[sampleIndex & mask] -
                                     detector_[(sampleIndex - lag) & mask];
                sum += delta * delta;
            }
            accumulated += sum;
            const double normalized = accumulated > 0.0 ? sum * lag / accumulated : 1.0;
            if (lag - 1 >= minimumLag_ && previousNormalized <= TrackingThreshold &&
                previousNormalized <= olderNormalized && previousNormalized <= normalized) {
                // Interpolate the raw difference. Its trough is locally more
                // symmetric than the cumulative-normalized detector statistic.
                const double curve = olderDifference - 2.0 * previousDifference + sum;
                const double fraction = curve > 0.0 ? 0.5 * (olderDifference - sum) / curve : 0.0;
                fractionalLag = lag - 1 + std::clamp(fraction, -0.5, 0.5);
                break;
            }
            olderDifference = previousDifference;
            previousDifference = sum;
            olderNormalized = previousNormalized;
            previousNormalized = normalized;
        }
    }

    if (fractionalLag <= 0.0) {
        unvoicedFrames_ = std::min(unvoicedFrames_ + 1, 2);
        if (unvoicedFrames_ == 2) {
            targetRatio_ = 1.0;
            note_ = -1;
        }
        return;
    }

    unvoicedFrames_ = 0;
    measuredPeriod_ = fractionalLag * decimation_;
    const double frequency = detectorRate_ / fractionalLag;
    const double midi = 69.0 + 12.0 * std::log2(frequency / 440.0);
    auto allowed = [this](int note) {
        const int pc = ((note - key_) % 12 + 12) % 12;
        constexpr int major = (1<<0)|(1<<2)|(1<<4)|(1<<5)|(1<<7)|(1<<9)|(1<<11);
        constexpr int minor = (1<<0)|(1<<2)|(1<<3)|(1<<5)|(1<<7)|(1<<8)|(1<<10);
        return scale_ == 0 || ((scale_ == 1 ? major : minor) & (1 << pc));
    };
    int nearest = int(std::lround(midi));
    double distance = 100.0;
    for (int candidate = int(std::floor(midi)) - 12; candidate <= int(std::ceil(midi)) + 12; ++candidate) {
        const double d = std::abs(candidate - midi);
        if (allowed(candidate) && d < distance) { nearest = candidate; distance = d; }
    }
    if (note_ < 0 || !allowed(note_) || std::abs(note_ - midi) > distance + NoteHysteresis)
        note_ = nearest;
    const double adjustment = std::clamp(note_ - midi, -2.0, 2.0) * pitchAmount(character) * amount_;
    targetRatio_ = std::exp2(adjustment / 12.0);
}

PitchDSP::StereoFrame PitchDSP::read(double delay) const {
    const auto frame = std::size_t(delay);
    const std::size_t size = audio_.size();
    const std::size_t at = (write_ + size - frame) % size;
    const auto& before = audio_[(at + 1) % size];
    const auto& after = audio_[(at + size - 1) % size];
    const auto& following = audio_[(at + size - 2) % size];
    const double fraction = delay - double(frame);
    return {interpolate(before[0], audio_[at][0], after[0], following[0], fraction),
            interpolate(before[1], audio_[at][1], after[1], following[1], fraction)};
}

void PitchDSP::process(float& left, float& right, const State& state,
                       float* alignedLeft, float* alignedRight) {
    if (audio_.empty()) {
        if (alignedLeft) *alignedLeft = left;
        if (alignedRight) *alignedRight = right;
        return;
    }
    auto safe = [](float x, float fallback, float lo, float hi) { return std::isfinite(x) ? std::clamp(x, lo, hi) : fallback; };
    key_ = int(safe(state.value[PitchKey], 0, 0, 11) + .5f);
    scale_ = int(safe(state.value[PitchScale], 0, 0, 2) + .5f);
    amount_ = safe(state.value[PitchAmount], 1, 0, 1);
    const double speed = safe(state.value[PitchSpeed], 40, 5, 250);
    if (speed != speedMs_ || speedCoefficient_ == 0.0) {
        speedMs_ = speed;
        speedCoefficient_ = -std::expm1(-1.0 / (sampleRate_ * speedMs_ * 0.001));
    }
    const bool enabled = state.value[Pin] >= 0.5f;
    if (!enabled && wetCount_ > 0) --wetCount_;
    const float selection = state.value[Character];
    const int character = std::isfinite(selection) ? int(std::clamp(selection, 0.0f, 3.0f) + 0.5f) : 0;

    // Keep input history continuously, even when the pitch effect is off.
    // The expensive pitch analysis is only needed when the effect is enabled.
    decimationSum_ += 0.5 * (double(left) + double(right));
    if (++decimationCount_ == decimation_) {
        detector_[detectorWrite_] = float(decimationSum_ / decimation_);
        detectorWrite_ = (detectorWrite_ + 1) % int(detector_.size());
        decimationSum_ = 0.0;
        decimationCount_ = 0;
        detectorCount_ = std::min(detectorCount_ + 1, int(detector_.size()));
        hopCount_ = std::min(hopCount_ + 1, hop_);
        if (enabled && hopCount_ >= hop_ && detectorCount_ >= window_ + maximumLag_ + 1) {
            hopCount_ = 0;
            analyze(character);
        }
    }
    audio_[write_] = {left, right};
    audioCount_ = std::min(audioCount_ + 1, audio_.size());
    const auto nominal = std::size_t(nominalDelay_);
    // AU always reports the nominal delay. Until that much input is available,
    // output silence, not an early copy; the bypass path uses this same frame.
    const StereoFrame dry = audioCount_ > nominal ? read(nominalDelay_) : StereoFrame{};
    left = dry[0]; right = dry[1];
    if (alignedLeft) *alignedLeft = left;
    if (alignedRight) *alignedRight = right;

    if (!enabled && wetCount_ == 0) {
        // Reset the correction state only: resetting the audio ring would
        // create a timing gap when an automated hairpin toggle is reversed.
        delay_ = nominalDelay_;
        ratio_ = targetRatio_ = 1.0;
        measuredPeriod_ = jump_ = 0.0;
        note_ = -1;
        crossfadeRemaining_ = unvoicedFrames_ = 0;
    } else if (audioCount_ > nominal + 2) {
        ratio_ += speedCoefficient_ * (targetRatio_ - ratio_);
        if (audioCount_ > nominal + 2 + std::size_t(wetLength_)) delay_ += 1.0 - ratio_;

        if (crossfadeRemaining_ == 0 && measuredPeriod_ > 0.0 &&
            std::abs(delay_ - nominalDelay_) > measuredPeriod_ * 0.5) {
            jump_ = delay_ > nominalDelay_ ? -measuredPeriod_ : measuredPeriod_;
            crossfadeRemaining_ = crossfadeLength_;
        }

        auto shifted = read(delay_);
        if (crossfadeRemaining_ > 0) {
            const auto other = read(delay_ + jump_);
            const double progress = 1.0 - double(crossfadeRemaining_ - 1) / crossfadeLength_;
            const double blend = smoothstep(progress);
            shifted[0] += float(blend * (other[0] - shifted[0]));
            shifted[1] += float(blend * (other[1] - shifted[1]));
            if (--crossfadeRemaining_ == 0) delay_ += jump_;
        }
        // Both paths share the nominal latency, so selecting the effect cannot
        // jump between the immediate input and the delayed signal.
        if (enabled && wetCount_ < wetLength_) ++wetCount_;
        const double wet = smoothstep(double(wetCount_) / wetLength_);
        left += float(wet * (shifted[0] - left));
        right += float(wet * (shifted[1] - right));
    }
    write_ = (write_ + 1) % audio_.size();
}

} // namespace waifu
