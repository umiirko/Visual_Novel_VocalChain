#include "../Sources/Pitch.hpp"
#include "Check.hpp"
#include <cmath>
#include <cstdio>
#include <random>

using namespace waifu;

namespace {

constexpr double Pi = 3.14159265358979323846;

double measure(double rate, double frequency, int character) {
    PitchDSP pitch;
    pitch.prepare(rate);
    State state;
    state.value[Pin] = 1;
    state.value[Character] = float(character);
    double firstCrossing = -1.0;
    double lastCrossing = -1.0;
    int crossings = 0;
    float previous = 0.0f;
    double squareSum = 0.0;
    int measuredSamples = 0;
    for (int i = 0; i < int(rate * 2.0); ++i) {
        float left = float(0.43 * std::sin(2.0 * Pi * frequency * i / rate));
        float right = -0.25f * left;
        pitch.process(left, right, state);
        CHECK(std::isfinite(left) && std::isfinite(right));
        CHECK(std::abs(right + 0.25f * left) < 1.0e-6f);
        if (i > int(rate * 0.55)) {
            squareSum += left * left;
            ++measuredSamples;
            if (left >= 0.0f && previous < 0.0f) {
                const double at = i - left / double(left - previous);
                if (firstCrossing < 0.0) firstCrossing = at;
                lastCrossing = at;
                ++crossings;
            }
        }
        previous = left;
    }
    CHECK(crossings > 20);
    CHECK(std::abs(std::sqrt(squareSum / measuredSamples) - 0.43 / std::sqrt(2.0)) < 0.012);
    return (crossings - 1) * rate / (lastCrossing - firstCrossing);
}

double expected(double frequency, int character) {
    const double midi = 69.0 + 12.0 * std::log2(frequency / 440.0);
    return frequency * std::exp2((std::round(midi) - midi) * pitchAmount(character) / 12.0);
}

void checkBypassAndLatency() {
    PitchDSP pitch;
    constexpr int rate = 48000;
    pitch.prepare(rate);
    const int delay = int(std::lround(rate * pitch.latencySeconds()));
    CHECK(delay == 1536);
    State state;
    state.value[Pin] = 1;
    for (int i = 0; i < 6000; ++i) {
        float left = i == 4000 ? 0.5f : 0.0f;
        float right = -left;
        pitch.process(left, right, state);
        CHECK(left == (i == 4000 + delay ? 0.5f : 0.0f));
        CHECK(right == -left);
    }
    float left = 0.125f;
    float right = -0.25f;
    pitch.reset();
    pitch.process(left, right, state);
    CHECK(left == 0.125f && right == -0.25f);
}

void checkPinTransition(int rate) {
    PitchDSP pitch;
    pitch.prepare(rate);
    State state;
    const int transition = int(std::lround(rate * 0.008));

    const auto process = [&](float input) {
        float left = input;
        float right = -input;
        pitch.process(left, right, state);
        CHECK(right == -left);
        return left;
    };
    CHECK(process(0.125f) == 0.125f);

    state.value[Pin] = 1;
    for (int i = 0; i < int(rate * 0.06); ++i)
        CHECK(process(-0.5f) == -0.5f);

    // The delay still contains -0.5 during each fade while the dry input
    // stays at +0.5, making the effective wet gain directly observable.
    const auto checkWet = [&](int count) {
        const double progress = double(count) / transition;
        const double wet = progress * progress * (3.0 - 2.0 * progress);
        CHECK(std::abs(process(0.5f) - (0.5 - wet)) < 1.0e-6);
    };
    const int half = transition / 2;
    state.value[Pin] = 0;
    for (int count = transition - 1; count >= half; --count) checkWet(count);
    state.value[Pin] = 1;
    for (int count = half + 1; count <= transition; ++count) checkWet(count);
    state.value[Pin] = 0;
    for (int count = transition - 1; count >= 0; --count) checkWet(count);
    CHECK(process(-0.125f) == -0.125f);

    state.value[Pin] = 1;
    for (int i = 0; i < transition; ++i) CHECK(process(0.25f) == 0.25f);
    state.value[Pin] = 0;
    CHECK(process(0.125f) == 0.125f);
    state.value[Pin] = 1;
    const int delay = int(std::lround(rate * pitch.latencySeconds()));
    for (int i = 0; i < delay + 2; ++i) CHECK(process(-0.375f) == -0.375f);
}

void checkUnvoiced() {
    PitchDSP pitch;
    constexpr int rate = 48000;
    pitch.prepare(rate);
    const auto delay = std::size_t(std::lround(rate * pitch.latencySeconds()));
    State state;
    state.value[Pin] = 1;
    std::mt19937 generator(2906);
    std::uniform_real_distribution<float> noise(-0.2f, 0.2f);
    std::vector<float> input(2 * rate);
    for (std::size_t i = 0; i < input.size(); ++i) {
        input[i] = noise(generator);
        float left = input[i];
        float right = left;
        pitch.process(left, right, state);
        CHECK(right == left && std::isfinite(left));
        if (i >= 5000)
            CHECK(std::abs(left - input[i - delay]) < 1.0e-6f);
    }
}

} // namespace

int main() {
    checkBypassAndLatency();
    checkUnvoiced();
    for (double rate : {44100.0, 48000.0, 96000.0, 192000.0}) {
        checkPinTransition(int(rate));
        for (int character = 0; character < 4; ++character) {
            const double source = 446.0;
            const double actual = measure(rate, source, character);
            const double target = expected(source, character);
            std::printf("%.1f kHz 캐릭터 %d %.2f → %.3f Hz (목표 %.3f Hz)\n",
                        rate / 1000.0, character, source, actual, target);
            CHECK(std::abs(actual - target) < 0.55);
        }
    }
    for (double source : {105.0, 202.0, 432.0, 790.0, 440.0}) {
        const double actual = measure(48000, source, 2);
        const double target = expected(source, 2);
        std::printf("48 kHz %.2f → %.3f Hz (목표 %.3f Hz)\n", source, actual, target);
        CHECK(std::abs(actual - target) < 1.8);
    }
}
