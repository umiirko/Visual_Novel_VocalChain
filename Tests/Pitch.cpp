#include "../Sources/Pitch.hpp"
#include "Check.hpp"
#include <cmath>
#include <cstdio>
#include <random>

using namespace waifu;

namespace {

constexpr double Pi = 3.14159265358979323846;

double measure(double rate, double frequency, int character, int key = 0, int scale = 0, float amount = 1, float speed = 40, bool early = false) {
    PitchDSP pitch;
    pitch.prepare(rate);
    State state;
    state.value[Pin] = 1;
    state.value[Character] = float(character);
    state.value[PitchKey] = float(key); state.value[PitchScale] = float(scale);
    state.value[PitchAmount] = amount; state.value[PitchSpeed] = speed;
    double firstCrossing = -1.0;
    double lastCrossing = -1.0;
    int crossings = 0;
    float previous = 0.0f;
    double squareSum = 0.0;
    int measuredSamples = 0;
    for (int i = 0; i < int(rate * (early ? .18 : 2.0)); ++i) {
        float left = float(0.43 * std::sin(2.0 * Pi * frequency * i / rate));
        float right = -0.25f * left;
        pitch.process(left, right, state);
        CHECK(std::isfinite(left) && std::isfinite(right));
        CHECK(std::abs(right + 0.25f * left) < 1.0e-6f);
        if (i > int(rate * (early ? .08 : .55))) {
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
    CHECK(left == 0 && right == 0);
}

void checkPinTransition(int rate) {
    PitchDSP pitch;
    pitch.prepare(rate);
    State state;
    const int delay = int(std::lround(rate * pitch.latencySeconds()));
    std::vector<float> input(rate);
    for (int i = 0; i < rate; ++i) {
        state.value[Pin] = ((i / 173) % 2) ? 1.f : 0.f;
        input[i] = float(.4 * std::sin(2 * Pi * 321 * i / rate));
        float left = input[i], right = -left, dryL = 1, dryR = 1;
        pitch.process(left, right, state, &dryL, &dryR);
        const float expected = i >= delay ? input[i - delay] : 0.f;
        CHECK(std::abs(left - expected) < 1e-6f && std::abs(right + expected) < 1e-6f);
        CHECK(dryL == expected && dryR == -expected);
    }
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
    auto fast=measure(48000,455,2,0,1,1,5,true);
    auto slow=measure(48000,455,2,0,1,1,250,true);
    CHECK(fast<slow-4.);
    std::printf("455 Hz 입력 첫 80~180 ms: 5 ms %.2f Hz, 250 ms %.2f Hz\n",fast,slow);
    CHECK(std::abs(measure(48000, 446, 2, 0, 0, 0) - 446) < 0.5);
    CHECK(std::abs(measure(48000, 455, 2, 0, 1) - 440) < 1.0);
    CHECK(std::abs(measure(48000, 455, 2, 1, 1) - 466.164) < 1.0);
    CHECK(std::abs(measure(48000, 310, 2, 0, 2) - 311.127) < 1.0);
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
